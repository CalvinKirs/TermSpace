import Foundation

enum EngineError: LocalizedError {
    case missing, layout, invalid, failed(String)

    var errorDescription: String? {
        switch self {
        case .missing: return "Could not find tmux. Use Homebrew to install tmux and try again."
        case .layout: return "Make the window larger and try restoring the layout again."
        case .invalid: return "Invalid workspace ID or action."
        case .failed(let message): return "tmux failed. \(message)"
        }
    }
}

struct LiveSession {
    let count: Int
    let zoomed: Bool
    var ttys: [String] = []
}

struct PaneTarget: Equatable {
    let id:Int, pid:Int, left:Int, top:Int, width:Int, height:Int
    let zoomed:Bool
    let name:String?
}

struct Engine {
    let socket: String
    let config: String
    private let executable: String?

    init(socket: String, config: String, executable: String? = nil) {
        self.socket = socket
        self.config = config
        self.executable = executable
    }

    private var options: [String] { ["-L", socket, "-f", config] }

    private func binary() throws -> String {
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        let dirs = ["/opt/homebrew/bin", "/usr/local/bin"] + path.components(separatedBy: ":")
        let candidates = executable.map { [$0] } ?? dirs.filter { $0.hasPrefix("/") }.map { $0 + "/tmux" }
        guard let found = candidates.first(where: FileManager.default.isExecutableFile(atPath:)) else {
            throw EngineError.missing
        }
        return URL(fileURLWithPath: found).path
    }

    private func target(_ id: String) throws -> String {
        guard UUID(uuidString: id) != nil else { throw EngineError.invalid }
        return "=" + id
    }

    // Launch services with the account's login shell and a small environment,
    // independent of a parent tmux client, editor or automation session.
    private var environment: [String: String] {
        let inherited = ProcessInfo.processInfo.environment
        let shell = getpwuid(getuid()).map { String(cString: $0.pointee.pw_shell) } ?? "/bin/zsh"
        var env = inherited.filter { ["HOME","USER","LOGNAME","TMPDIR","SSH_AUTH_SOCK","LANG"].contains($0.key) }
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        env["SHELL"] = shell
        env["LC_CTYPE"] = "UTF-8"
        return env
    }

    @discardableResult
    private func run(_ args: [String], allowAbsent: Bool = false) throws -> String {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: try binary())
        p.arguments = options + args
        p.environment = environment
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = pipe
        p.standardError = pipe
        // waitUntilExit spins the caller's run loop, reentering sidebar actions.
        let done = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in done.signal() }
        try p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        done.wait()
        var output = String(decoding: data, as: UTF8.self)
        if output.last == "\n" { output.removeLast() }
        if p.terminationStatus != 0 {
            if allowAbsent && (output.hasPrefix("no server running on ") ||
                (output.hasPrefix("error connecting to ") && output.hasSuffix("(No such file or directory)"))) {
                return ""
            }
            if output.contains("no space for new pane") { throw EngineError.layout }
            throw EngineError.failed(output)
        }
        return output
    }

    func sessions() throws -> [String: LiveSession] {
        let output = try run(["list-sessions", "-F", "S #{session_name} #{window_panes} #{window_zoomed_flag}",
                              ";", "list-clients", "-F", "C #{session_name} #{client_tty}"], allowAbsent: true)
        var live = [String: LiveSession]()
        for line in output.split(separator: "\n") {
            let fields = line.split(separator: " ")
            guard fields.count >= 2 else { throw EngineError.invalid }
            let id = String(fields[1])
            guard UUID(uuidString: id) != nil else { continue }
            if fields[0] == "S", fields.count == 4, let count = Int(fields[2]) {
                live[id] = LiveSession(count: count, zoomed: fields[3] == "1")
            } else if fields[0] == "C", fields.count == 3, live[id] != nil {
                live[id]?.ttys.append(String(fields[2]))
            } else {
                throw EngineError.failed("Could not read session status.")
            }
        }
        return live
    }

    func launch(_ id: String) throws -> (path: String, args: [String], env: [String]) {
        var env = environment
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        return (try binary(), options + ["attach-session", "-t", try target(id)],
                env.map { "\($0.key)=\($0.value)" })
    }

    private func client(pid: Int32) throws -> (session: String, tty: String)? {
        guard pid > 0 else { return nil }
        let rows = try run(["list-clients", "-F", "#{client_pid}\t#{session_name}\t#{client_tty}"],
                           allowAbsent: true)
        for row in rows.split(separator: "\n") {
            let fields = row.split(separator: "\t")
            guard fields.count == 3, Int32(fields[0]) == pid,
                  UUID(uuidString: String(fields[1])) != nil, fields[2].hasPrefix("/dev/") else { continue }
            return (String(fields[1]), String(fields[2]))
        }
        return nil
    }

    func clientSession(pid: Int32) throws -> String? {
        try client(pid: pid)?.session
    }

    func switchClient(pid: Int32, to id: String) throws {
        let destination = try target(id)
        guard let attached = try client(pid: pid) else { throw EngineError.failed("Terminal disconnected.") }
        try run(["switch-client", "-c", attached.tty, "-t", destination])
        guard try clientSession(pid: pid) == id else { throw EngineError.failed("Could not switch sessions.") }
    }

    // -f only applies when tmux starts. Reload the bundled defaults on an existing
    // server and clear any local window-size override left by resize-window.
    func configureEmbedded() throws {
        let windows = try run(["source-file", config, ";", "list-windows", "-a", "-F", "#{window_id}"],
                              allowAbsent: true)
        let commands = windows.split(separator: "\n").map {
            ["set-option", "-uw", "-t", String($0), "window-size"]
        }
        if !commands.isEmpty { try run(Array(commands.joined(separator: [";"]))) }
    }

    func attachCommand(_ id: String) throws -> String {
        let command = try launch(id)
        let args = [command.path] + command.args
        let quoted = args.map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        return "exec /usr/bin/env -u TMUX -u TMUX_PANE -u TMUX_TMPDIR " + quoted.joined(separator: " ")
    }

    func action(_ id: String, _ op: String) throws {
        let t = try target(id) + ":"
        switch op {
        case "right", "down":
            try run(["split-window", "-t", t, op == "right" ? "-h" : "-v", "-c", "#{pane_current_path}"])
        case "zoom":
            try run(["resize-pane", "-Z", "-t", t])
        case "L", "R", "U", "D":
            try run(["select-pane", "-" + op, "-t", t])
        default: throw EngineError.invalid
        }
    }

    func snapshot(_ id:String) throws -> Snapshot { try inspect(id).layout }

    // One tmux query supplies both the unzoomed layout and the visible hit targets.
    func inspect(_ id:String) throws -> (layout:Snapshot, panes:[PaneTarget], activeID:Int) {
        let t = try target(id) + ":"
        let format = "#{pane_id}\t#{pane_pid}\t#{pane_left}\t#{pane_top}\t#{pane_width}\t#{pane_height}\t#{window_zoomed_flag}\t#{pane_active}\t#{@termspace_name}\t#{pane_current_path}"
        let raw = try run(["display-message","-pt",t,"#{window_layout}",";",
                           "list-panes","-t",t,"-F",format])
        var lines = raw.split(separator:"\n").makeIterator()
        guard let layout = lines.next() else { throw EngineError.layout }
        var paths = [Int:String]()
        var panes = [PaneTarget]()
        var names = [Int:String]()
        var activeID:Int?
        while let line = lines.next() {
            let fields = line.split(separator:"\t",maxSplits:9,omittingEmptySubsequences:false)
            guard fields.count == 10, fields[0].first == "%", let pane = Int(fields[0].dropFirst()),
                  let pid = Int(fields[1]), let left = Int(fields[2]), let top = Int(fields[3]),
                  let width = Int(fields[4]), let height = Int(fields[5]), fields[9].first == "/" else {
                throw EngineError.failed("Could not read pane directories. Try again.")
            }
            paths[pane] = String(fields[9])
            if fields[7] == "1" { activeID = pane }
            if !fields[8].isEmpty, let bytes = Data(base64Encoded:String(fields[8])) {
                names[pane] = String(data:bytes,encoding:.utf8)
            }
            let zoomed = fields[6] == "1"
            if !zoomed || fields[7] == "1" {
                panes.append(PaneTarget(id:pane,pid:pid,left:left,top:top,width:width,height:height,zoomed:zoomed,name:names[pane]))
            }
        }
        guard let activeID else { throw EngineError.invalid }
        return (try Snapshot.parse(layout,paths:paths,names:names),panes,activeID)
    }

    // Keep the label separate from the shell-controlled terminal title. Encoding
    // protects literal names from tmux formatting, separators, and tab parsing.
    private func setName(_ value:String, on target:String) throws {
        if value.isEmpty {
            try run(["set-option","-pu","-t",target,"@termspace_name"])
        } else {
            let text = Data(value.utf8).base64EncodedString()
            try run(["set-option","-p","-t",target,"@termspace_name",text])
        }
    }

    func rename(_ pane:PaneTarget, in id:String, to text:String) throws {
        guard try inspect(id).panes.contains(where:{
            $0.id == pane.id && $0.pid == pane.pid && $0.name == pane.name
        }) else { throw EngineError.invalid }
        let name = text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard name.count <= 80, name.utf8.count <= 1024,
              name.rangeOfCharacter(from:.controlCharacters) == nil else {
            throw EngineError.failed("Use a single line with up to 80 characters.")
        }
        try setName(name,on:"%\(pane.id)")
    }

    func close(_ pane:PaneTarget, in id:String) throws {
        // Recheck after the confirmation dialog. Never target the focused pane implicitly.
        guard try inspect(id).panes.contains(pane) else { throw EngineError.invalid }
        try run(["kill-pane","-t","%\(pane.id)"])
    }

    // The first real client may have a different size than the detached window.
    // Apply the entire tree atomically, without replacing any running shells.
    func reflow(_ id: String, from snapshot: Snapshot) throws {
        let target = try target(id) + ":"
        let raw = try run(["display-message", "-pt", target, "#{window_id} #{window_width} #{window_height}", ";",
                           "list-panes", "-t", target, "-F", "#{pane_id}"])
        var lines = raw.split(separator: "\n").makeIterator()
        guard let header = lines.next()?.split(separator: " "), header.count == 3,
              let width = Int(header[1]), let height = Int(header[2]) else { throw EngineError.layout }
        let tree = try snapshot.resized(width: width, height: height)
        let paneIDs = lines.compactMap { Int($0.dropFirst()) }
        let layout = try tree.tmuxLayout(panes: paneIDs)
        try run(["select-layout", "-t", String(header[0]), layout])
    }

    func create(_ id: String, path: String, snapshot: Snapshot?, width: Int, height: Int) throws -> [String] {
        let t = try target(id)
        let tree = try snapshot?.resized(width: width, height: height)
        var missing = [String]()
        func directory(_ requested: String) -> String {
            var isDir: ObjCBool = false
            let fm = FileManager.default
            guard requested.hasPrefix("/"), fm.fileExists(atPath: requested, isDirectory: &isDir),
                  isDir.boolValue, fm.isExecutableFile(atPath: requested) else {
                if !missing.contains(requested) { missing.append(requested) }
                return fm.homeDirectoryForCurrentUser.path
            }
            // tmux -c treats # as a format prefix and a trailing ; as a command separator.
            return requested.replacingOccurrences(of: "#", with: "##") + "/"
        }

        func restore(_ node: Snapshot, in pane: String) throws {
            guard case .split(let horizontal, let children) = node else {
                if case .leaf(_,_,_,let name?) = node { try setName(name,on:pane) }
                return
            }
            var current = pane
            var remaining = horizontal ? node.width : node.height
            for (i, child) in children.enumerated() {
                let previous = current
                if i + 1 < children.count {
                    remaining -= (horizontal ? child.width : child.height) + 1
                    current = try run(["split-window", "-d", "-t", current, horizontal ? "-h" : "-v",
                                       "-l", String(remaining), "-c", directory(children[i+1].firstPath),
                                       "-P", "-F", "#{pane_id}"])
                }
                try restore(child, in: previous)
            }
        }

        let pane = try run(["new-session", "-d", "-s", id, "-x", String(width), "-y", String(height),
                            "-c", directory(tree?.firstPath ?? path), "-P", "-F", "#{pane_id}"])
        do {
            if let tree { try restore(tree, in: pane) }
        } catch {
            _ = try? run(["kill-session", "-t", t])
            throw error
        }
        return missing
    }
}
