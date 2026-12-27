import Foundation

@main struct EngineTests {
    static func check(_ test: @autoclosure () throws -> Bool, line: UInt = #line) throws {
        if try !test() { throw EngineError.failed("Assertion failed at line \(line)") }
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
        print("Engine sessions, PTY reattachment and layout restoration passed")
    }
}
