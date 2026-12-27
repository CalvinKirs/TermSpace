import AppKit

struct TermTab: Equatable {
    let window: Int
    let tty: String
}

enum Pairing: Equatable {
    case open, found(TermTab), choose([TermTab]), unknown
    static func resolve(_ clients: [String], tabs: [TermTab]?) -> Pairing {
        if clients.isEmpty { return .open }
        guard let tabs else { return .unknown }
        let matches = tabs.filter { clients.contains($0.tty) }
        guard matches.count == clients.count, Set(matches.map(\.tty)) == Set(clients) else { return .unknown }
        return matches.count == 1 ? .found(matches[0]) : .choose(matches)
    }
}

struct TermFailure: LocalizedError {
    let message:String
    var errorDescription:String? { message }
    static let stale = TermFailure(message:"Could not identify the Terminal window. Reconnect from the sidebar.")
}

final class Terminal {
    var active:Bool { NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.Terminal" }
    var running:Bool { !NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.Terminal").isEmpty }
    private var scripts = [String:NSAppleScript]()
    private func run(_ source:String, cache:Bool = false) throws -> NSAppleEventDescriptor {
        let text = """
        with timeout of 3 seconds
        tell application id "com.apple.Terminal"
        \(source)
        end tell
        end timeout
        """
        guard let script = scripts[text] ?? NSAppleScript(source:text) else { throw TermFailure.stale }
        if cache { scripts[text] = script }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error {
            if (error[NSAppleScript.errorNumber] as? Int) == -1743 {
                throw TermFailure(message:"In System Settings → Privacy & Security → Automation, allow TermSpace to control Terminal and reconnect.")
            }
            throw TermFailure(message:error[NSAppleScript.errorMessage] as? String ?? "Terminal did not respond. Try again.")
        }
        return result
    }
    func tabs() throws -> [TermTab] {
        guard running else { return [] }
        let result = try run("""
        set rowsList to {}
        repeat with w in windows
            set wid to id of w
            repeat with t in tabs of w
                set end of rowsList to {wid, tty of t}
            end repeat
        end repeat
        return rowsList
        """,cache:true)
        return (0..<result.numberOfItems).compactMap { index in
            guard let item = result.atIndex(index+1), let tty = item.atIndex(2)?.stringValue,
                  let wid = item.atIndex(1)?.int32Value else { return nil }
            return TermTab(window:Int(wid),tty:tty)
        }
    }
    func front() throws -> (TermTab,CGRect)? {
        guard active else { return nil }
        let result = try run("""
        if (count windows) is 0 then return {}
        set w to front window
        if miniaturized of w then return {}
        return {id of w, tty of selected tab of w} & (bounds of w)
        """,cache:true)
        guard result.numberOfItems == 6, let tty = result.atIndex(2)?.stringValue else { return nil }
        func n(_ i:Int) -> Int { Int(result.atIndex(i)?.int32Value ?? 0) }
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        return (TermTab(window:n(1),tty:tty),CGRect(x:CGFloat(n(3)), y:top-CGFloat(n(6)),width:CGFloat(n(5)-n(3)),height:CGFloat(n(6)-n(4))))
    }
    private func bounds(_ rect:CGRect) -> String {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        return "{\(Int(rect.minX)),\(Int(top-rect.maxY)),\(Int(rect.maxX)),\(Int(top-rect.minY))}"
    }
    private func literal(_ s:String) -> String {
        "\"" + s.replacingOccurrences(of:"\\",with:"\\\\").replacingOccurrences(of:"\"",with:"\\\"") + "\""
    }
    func open(command:String, rect:CGRect) throws -> TermTab {
        let result = try run("""
        set newTab to do script \(literal(command))
        set newTTY to tty of newTab
        repeat with w in windows
            if (tty of selected tab of w) is newTTY then
                set newID to id of w
                try
                    set bounds of w to \(bounds(rect))
                end try
                activate
                return {newID, newTTY}
            end if
        end repeat
        return {}
        """)
        guard let tty = result.atIndex(2)?.stringValue, let wid = result.atIndex(1)?.int32Value else { throw TermFailure.stale }
        return TermTab(window:Int(wid),tty:tty)
    }
    func focus(_ tab:TermTab, rect:CGRect? = nil) throws {
        let move = rect.map { "set bounds of w to " + bounds($0) } ?? ""
        let result = try run("""
        set w to window id \(tab.window)
        repeat with t in tabs of w
            if (tty of t) is \(literal(tab.tty)) then
                set miniaturized of w to false
                set selected of t to true
                set index of w to 1
                \(move)
                activate
                return true
            end if
        end repeat
        return false
        """)
        if !result.booleanValue { throw TermFailure.stale }
    }
}
