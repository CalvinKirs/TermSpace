import Foundation

@main struct EngineTests {
    static func check(_ test: @autoclosure () throws -> Bool, line: UInt = #line) throws {
        if try !test() { throw EngineError.failed("Assertion failed at line \(line)") }
    }

    static func eventually(line: UInt = #line, _ condition: () throws -> Bool) throws {
        for _ in 0..<80 {
            if try condition() { return }
            Thread.sleep(forTimeInterval: 0.025)
        }
        throw EngineError.failed("Timed out at line \(line)")
    }

    // Run the exact command handed to SwiftTerm with a real terminal and known PID.
    static func attach(_ engine: Engine, to id: String) throws -> (Process, FileHandle) {
        let launch = try engine.launch(id)
        try check(launch.path.hasPrefix("/") && launch.path.hasSuffix("/tmux"))
        let env = Dictionary(uniqueKeysWithValues: launch.env.map {
            let parts = $0.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            return (String(parts[0]), String(parts[1]))
        })
        try check(env["TERM"] == "xterm-256color" && env["COLORTERM"] == "truecolor")
        try check(env["LC_CTYPE"] == "UTF-8")
        try check(!env.keys.contains { $0.hasPrefix("TMUX") || $0.hasPrefix("CODEX_") })

        var master: Int32 = -1, slave: Int32 = -1
        var size = winsize(ws_row: 31, ws_col: 101, ws_xpixel: 0, ws_ypixel: 0)
        try check(openpty(&master, &slave, nil, nil, &size) == 0)
        let control = FileHandle(fileDescriptor: master, closeOnDealloc: true)
        let terminal = FileHandle(fileDescriptor: slave, closeOnDealloc: true)
        let client = Process()
        client.executableURL = URL(fileURLWithPath: launch.path)
        client.arguments = launch.args
        client.environment = env
        client.standardInput = terminal
        client.standardOutput = terminal
        client.standardError = terminal
        control.readabilityHandler = { handle in
            if handle.availableData.isEmpty { handle.readabilityHandler = nil }
        }
        try client.run()
        try terminal.close()
        try eventually { try engine.clientSession(pid: client.processIdentifier) == id }
        return (client, control)
    }

    static func main() throws {
        let socket = UUID().uuidString
        let fileManager = FileManager.default
        let config = fileManager.currentDirectoryPath + "/Resources/tmux.conf"
        let engine = Engine(socket: socket, config: config)
        let temp = realpath(fileManager.temporaryDirectory.path, nil)!
        defer { free(temp) }
        let dir = URL(fileURLWithPath: String(cString: temp)).appendingPathComponent(socket)
        let a = dir.appendingPathComponent("Café 'foo' \"bar\" #{pid}").path
        let b = dir.appendingPathComponent("other").path
        for path in [a,b] { try fileManager.createDirectory(atPath: path, withIntermediateDirectories: true) }
        defer { try? fileManager.removeItem(at: dir) }

        @discardableResult func tmux(_ args: String...) throws -> String {
            let p = Process(), pipe = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            p.arguments = ["tmux", "-L", socket, "-f", config] + args
            p.environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("TMUX") }
            p.standardOutput = pipe
            try p.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            precondition(p.terminationStatus == 0)
            return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines)
        }
        defer { _ = try? tmux("kill-server") }
        let id = UUID().uuidString, other = UUID().uuidString
        do {
            _ = try Snapshot.leaf(width: Int.max, height: 1, path: a).resized(width: 100, height: 20)
            fatalError("out-of-range persisted layout accepted")
        } catch EngineError.layout {}
        try check(engine.sessions().isEmpty)
        try check(engine.clientSession(pid: getpid()) == nil)
        try engine.configureEmbedded()
        do { _ = try engine.launch("bad"); fatalError("invalid id accepted") } catch EngineError.invalid {}
        do {
            _ = try Engine(socket: socket, config: config, executable: dir.path + "/missing").sessions()
            fatalError("missing tmux reported as stopped")
        } catch EngineError.missing {}
        do { _ = try engine.attachCommand("a; echo foo"); fatalError("invalid id accepted") } catch {}
        do {
            _ = try Engine(socket: socket, config: config, executable: "/usr/bin/false").sessions()
            fatalError("failed query reported as stopped")
        } catch EngineError.failed {}
        try check(engine.create(id, path: a, snapshot: nil, width: 101, height: 31).isEmpty)
        try check(engine.create(other, path: a, snapshot: nil, width: 101, height: 31).isEmpty)
        try check(engine.sessions().count == 2)
        try check(tmux("show-options", "-gv", "mouse") == "on")
        try check(tmux("show-options", "-gv", "history-limit") == "2000")
        try check(tmux("show-options", "-gv", "status") == "off")
        try check(!tmux("show-environment", "-g").contains("CODEX_"))
        func checkEmbeddedOptions() throws {
            for workspace in [id, other] {
                try check(tmux("show-options", "-Av", "-t", workspace, "mouse") == "on")
                try check(tmux("show-options", "-Av", "-t", workspace, "status") == "off")
                try check(tmux("show-options", "-Awv", "-t", workspace, "window-size") == "latest")
                try check(tmux("show-options", "-Awv", "-t", workspace, "pane-border-style") == "fg=#53606f")
                try check(tmux("show-options", "-Awv", "-t", workspace, "pane-active-border-style") == "fg=#51d4b1")
            }
            let keys = try tmux("list-keys", "-T", "root").split(separator: "\n")
            try check(keys.contains { $0.contains("DoubleClick1Pane") && $0.contains("resize-pane -Z") })
            try check(keys.contains { $0.contains("MouseDrag1Border") && $0.contains("resize-pane -M") })
        }
        try checkEmbeddedOptions()
        try engine.action(id, "right")
        try tmux("resize-pane", "-t", id, "-x", "30")
        try engine.action(id, "down")
        try tmux("resize-pane", "-t", id, "-y", "20")
        try check(engine.sessions()[other]?.count == 1)
        try check(engine.sessions()[id]?.count == 3)
        for op in ["L","R","U","D"] { try engine.action(id, op) }
        try check(tmux("display-message", "-p", "-t", id, "#{pane_index}") == "2")
        let pids = try tmux("list-panes", "-t", id, "-F", "#{pane_pid}")
        try engine.action(id, "zoom")
        try check(engine.sessions()[id]?.zoomed == true)
        let saved = try engine.snapshot(id)
        func layout(_ unit: Int, _ last: String) -> Snapshot {
            .split(horizontal: true, children: [
                .leaf(width: 70*unit, height: 30*unit+1, path: a),
                .split(horizontal: false, children: [
                    .leaf(width: 30*unit, height: 10*unit, path: a),
                    .leaf(width: 30*unit, height: 20*unit, path: last)
                ])
            ])
        }
        try check(saved == layout(1, a))
        try engine.action(id, "zoom")
        try check(engine.snapshot(id) == saved)
        try check(tmux("list-panes", "-t", id, "-F", "#{pane_pid}") == pids)

        // Simulate a server started by the previous app, with one external client.
        try tmux("set-option", "-g", "mouse", "off", ";", "set-option", "-g", "status", "on",
                 ";", "set-option", "-wg", "pane-border-style", "default",
                 ";", "set-option", "-w", "-t", other, "window-size", "manual",
                 ";", "unbind-key", "-T", "root", "DoubleClick1Pane")
        let (external, outside) = try attach(engine, to: id)
        defer { try? outside.close() }
        try engine.configureEmbedded()
        try checkEmbeddedOptions()
        let (client, input) = try attach(engine, to: id)
        defer { try? input.close() }
        let pid = client.processIdentifier
        try check(tmux("list-clients", "-F", "#{client_termfeatures}").contains("RGB"))
        try check(engine.clientSession(pid: getpid()) == nil)
        do {
            try engine.switchClient(pid: getpid(), to: other)
            fatalError("unknown PID switched a client")
        } catch {}
        do {
            try engine.switchClient(pid: pid, to: "bad")
            fatalError("invalid target accepted")
        } catch EngineError.invalid {}
        try check(engine.sessions()[id]?.ttys.count == 2)
        let historyPane = try tmux("split-window", "-t", other, "-h", "-P", "-F", "#{pane_id}",
                                   "/bin/sh", "-c", "echo keep-history; /usr/bin/seq 200; exec /bin/cat")
        func history() throws -> String { try tmux("capture-pane", "-p", "-S", "-", "-t", historyPane) }
        try eventually { try history().contains("200") }
        try check(!tmux("capture-pane", "-p", "-t", historyPane).contains("keep-history"))
        try engine.switchClient(pid: pid, to: other)
        try check(engine.clientSession(pid: pid) == other)
        try check(engine.clientSession(pid: external.processIdentifier) == id)
        try engine.switchClient(pid: pid, to: id)
        try check(engine.clientSession(pid: pid) == id)
        try check(history().contains("keep-history"))

        // SGR mouse reports, using one-based terminal coordinates.
        let click = "\u{1b}[<0;5;5M\u{1b}[<0;5;5m"
        try input.write(contentsOf: Data((click + click).utf8))
        try eventually { try engine.sessions()[id]?.zoomed == true }
        try check(tmux("display-message", "-p", "-t", id, "#{pane_index}") == "0")
        Thread.sleep(forTimeInterval: 0.45) // Let tmux's triple-click timer expire.
        try input.write(contentsOf: Data((click + click).utf8))
        try eventually { try engine.sessions()[id]?.zoomed == false }

        func leftWidth() throws -> Int {
            Int(try tmux("display-message", "-p", "-t", id + ":.0", "#{pane_width}"))!
        }
        let start = try leftWidth() + 1, end = start - 5
        let drag = "\u{1b}[<0;\(start);4M\u{1b}[<32;\(end);4M\u{1b}[<0;\(end);4m"
        try input.write(contentsOf: Data(drag.utf8))
        try eventually { try leftWidth() == end - 1 }
        try check(tmux("list-panes", "-t", id, "-F", "#{pane_pid}") == pids)
        try tmux("detach-client", "-s", id)
        try eventually { !external.isRunning && !client.isRunning }
        try check(external.terminationStatus == 0 && client.terminationStatus == 0)
        try check(engine.clientSession(pid: pid) == nil)

        // A real PTY client detaches and reattaches without replacing any shells.
        for _ in 0..<2 {
            let client = Process(), input = Pipe()
            client.executableURL = URL(fileURLWithPath: "/usr/bin/script")
            client.arguments = ["-q", "/dev/null", "/bin/sh", "-c", try engine.attachCommand(id)]
            client.standardInput = input
            client.standardOutput = FileHandle.nullDevice
            var env = ProcessInfo.processInfo.environment
            env["TERM"] = "xterm-256color"
            client.environment = env
            try client.run()
            defer { if client.isRunning { client.terminate() } }
            for _ in 0..<60 {
                if try engine.sessions()[id]?.ttys.count == 1 { break }
                Thread.sleep(forTimeInterval: 0.03)
            }
            try check(engine.sessions()[id]?.ttys.count == 1)
            try tmux("detach-client", "-s", id)
            client.waitUntilExit()
            try check(engine.sessions()[id]?.ttys.isEmpty == true)
            try check(tmux("list-panes", "-t", id, "-F", "#{pane_pid}") == pids)
        }
        try tmux("kill-server")
        let restore = layout(1,b)
        for scale in [1,2] {
            let paths = try engine.create(id, path: a, snapshot: restore, width: 100*scale+1, height: 30*scale+1)
            try check(paths.isEmpty)
            try check(engine.snapshot(id) == layout(scale,b))
            try check(tmux("list-panes", "-t", id, "-F", "#{pane_pid}") != pids)
            let freshPids = try tmux("list-panes", "-t", id, "-F", "#{pane_pid}")
            let next = 3 - scale
            try tmux("resize-window", "-t", id, "-x", String(100*next+1), "-y", String(30*next+1))
            try engine.reflow(id, from: restore)
            try check(engine.snapshot(id) == layout(next,b))
            try check(tmux("list-panes", "-t", id, "-F", "#{pane_pid}") == freshPids)
            try tmux("kill-server")
        }
        try fileManager.removeItem(atPath: b)
        try check(engine.create(id, path: a, snapshot: restore, width: 101, height: 31) == [b])
        try check(engine.snapshot(id) == layout(1, fileManager.homeDirectoryForCurrentUser.path))
        do {
            _ = try engine.create(other, path: a, snapshot: restore, width: 2, height: 2)
            fatalError("incompatible layout accepted")
        } catch EngineError.layout {}
        try check(Set(engine.sessions().keys) == [id])
        do {
            _ = try engine.create(id, path: a, snapshot: restore, width: 101, height: 31)
            fatalError("duplicate session")
        } catch {}
        try check(engine.sessions()[id]?.count == 3)
        try engine.action(id, "zoom")
        try engine.action(id, "right")
        try check(engine.sessions()[id]?.zoomed == false)
        try check(engine.sessions()[id]?.count == 4)
        let session = try engine.inspect(id)
        let chosen = session.panes[1]
        let literal = "API 🚀 #{pane_id} 'logs';"
        try engine.rename(chosen,in:id,to:"  "+literal+" ")
        let named = try engine.inspect(id)
        try check(named.panes.compactMap(\.name) == [literal])
        try check(named.panes[1].pid == chosen.pid && named.activeID == session.activeID)
        try engine.action(id,"zoom")
        try check(engine.snapshot(id) == named.layout)
        try tmux("kill-server")
        _ = try engine.create(id,path:a,snapshot:named.layout,width:160,height:50)
        let restored = try engine.inspect(id)
        try check(restored.layout == named.layout.resized(width:160,height:50))
        try check(restored.panes.compactMap(\.name) == [literal])
        do {
            try engine.rename(chosen,in:id,to:"stale")
            fatalError("Renamed a stale target")
        } catch EngineError.invalid {}
        try engine.rename(restored.panes.first { $0.name == literal }!,in:id,to:" ")
        try check(engine.inspect(id).panes.allSatisfy { $0.name == nil })
        print("Pane names follow layout restoration and clear safely")
        print("Engine sessions, PTY switching, mouse, history and layout restoration passed")
    }
}
