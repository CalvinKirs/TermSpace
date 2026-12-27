import AppKit

final class App:NSObject, NSApplicationDelegate {
    let sidebar = Sidebar()
    let terminal = Terminal()
    let keys = Keys()
    let popup = Popup()
    let store:Store
    let engine:Engine
    let testing:Bool
    var data = Library()
    var live:[String:LiveSession]?
    var pairs = [String:TermTab]()
    var opening = Set<String>()
    var verified: (String, TermTab, TimeInterval)?
    var loaded = false
    var following = true
    var busy = false
    var timer:Timer?
    var poll = 0
    var lastFrame = CGRect.zero

    override init() {
        let args = CommandLine.arguments
        let testID = args.count == 3 && args[1] == "--benchmark" ? UUID(uuidString:args[2]) : nil
        testing = testID != nil
        let socket = testID.map { "ts-bench-" + $0.uuidString } ?? "termspace"
        store = testing ? Store(folder:FileManager.default.temporaryDirectory.appendingPathComponent(socket)) : Store()
        engine = Engine(socket:socket,config:Bundle.main.path(forResource:"tmux",ofType:"conf") ?? "/dev/null")
        super.init()
    }

    func applicationDidFinishLaunching(_ notification:Notification) {
        menus()
        sidebar.onAction = { [weak self] in self?.handle($0,$1) }
        sidebar.window?.setFrame(frames().0,display:true)
        sidebar.showWindow(nil)
        NSApp.activate(ignoringOtherApps:true)
        do {
            data = try store.load()
            loaded = true
        } catch {
            ask("Could not load workspaces","The original file is unchanged. No new data was written.\n\(store.file.path)\n\(error.localizedDescription)",buttons:["Quit"])
            NSApp.terminate(nil)
            return
        }
        refresh(force:true)
        if !testing {
            keys.invoke = { [weak self] op in self?.shortcut(op) ?? false }
            if data.shortcuts && !keys.start() { sidebar.message("Shortcuts need Accessibility access",error:true) }
            if let id = data.selected, let info = live?[id], !info.ttys.isEmpty {
                if case .found(let tab) = Pairing.resolve(info.ttys,tabs:try? terminal.tabs()) { pairs[id] = tab }
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval:0.45,repeats:true) { [weak self] _ in
            autoreleasepool { self?.tick() }
        }
        timer?.tolerance = 0.1
        if !testing, CommandLine.arguments.contains("--open-home") {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let home = NSHomeDirectory()
                let item = self.data.items.first(where:{$0.path == home && $0.name == "Home"}) ?? Space(name:"Home",path:home)
                if !self.data.items.contains(where:{$0.id == item.id}) {
                    self.data.items.append(item)
                    self.persist()
                    self.refresh(force:true)
                }
                self.handle("open",item.id)
            }
        }
    }

    func applicationShouldHandleReopen(_ sender:NSApplication, hasVisibleWindows flag:Bool) -> Bool {
        sidebar.window?.makeKeyAndOrderFront(nil)
        return true
    }

    func applicationWillTerminate(_ notification:Notification) {
        timer?.invalidate()
        keys.stop()
        if loaded { sync() }
    }

    func persist() {
        guard loaded else { return }
        do { try store.save(data) }
        catch { sidebar.message("Save failed · \(error.localizedDescription)",error:true) }
    }

    func refresh(force:Bool = false) {
        do {
            live = try engine.sessions()
            for i in data.items.indices where data.items[i].restoring == true {
                let item = data.items[i]
                guard let saved = item.snapshot, let info = live?[item.id], !info.ttys.isEmpty else { continue }
                do {
                    try engine.reflow(item.id,from:saved)
                    try store.update(&data) { $0.items[i].restoring = nil }
                } catch {
                    data.items[i].restoring = nil
                    data.items[i].protected = true
                    persist()
                    sidebar.message("Snapshot kept. Save to replace.",error:true)
                }
            }
            sidebar.display(data,sessions:live,force:force)
        } catch {
            live = nil
            sidebar.display(data,sessions:nil,force:force)
            sidebar.message(error.localizedDescription,error:true)
        }
    }

    func sync() {
        guard let live else { return }
        var candidate = data
        for i in data.items.indices {
            let item = data.items[i]
            guard item.canSync, live[item.id] != nil else { continue }
            if let snap = try? engine.snapshot(item.id), snap != item.snapshot {
                candidate.items[i].autoSave(snap)
            }
        }
        if candidate != data {
            do { try store.update(&data) { $0 = candidate } }
            catch { sidebar.message("Save failed · " + error.localizedDescription,error:true) }
        }
    }

    private func tick() {
        guard !busy, loaded else { return }
        poll += 1
        let inFront = !testing && terminal.active
        if poll % ((inFront || NSApp.isActive) ? 8 : 28) == 0 {
            if !data.items.isEmpty || testing { refresh(); sync() }
        }
        verified = nil
        guard inFront, (following || data.shortcuts), let live,
              live.values.contains(where:{!$0.ttys.isEmpty}), let (tab,rect) = try? terminal.front(),
              let id = live.first(where:{ $0.value.ttys.contains(tab.tty) })?.key,
              data.items.contains(where:{ $0.id == id }) else { lastFrame = .zero; return }
        if pairs[id] != tab || data.selected != id || rect != lastFrame {
            guard let updated = try? engine.sessions()[id], updated.ttys.contains(tab.tty),
                  updated.ttys.count == 1 || pairs[id] == tab else { return }
        }
        if pairs[id] != tab {
            guard live[id]?.ttys.count == 1 else { return }
            pairs[id] = tab
            lastFrame = .zero
        }
        verified = (id,tab,ProcessInfo.processInfo.systemUptime)
        guard following, sidebar.window?.isVisible == true else { return }
        if data.selected != id {
            data.selected = id
            persist()
            sidebar.display(data,sessions:live)
            lastFrame = .zero
        }
        guard rect != lastFrame, let win = sidebar.window,
              let screen = NSScreen.screens.first(where:{ $0.frame.contains(NSPoint(x:rect.midX,y:rect.midY)) }),
              rect.height < screen.frame.height - 2 else { return }
        let visible = screen.visibleFrame
        let height = min(visible.height,max(win.minSize.height,rect.height))
        let width = win.frame.width
        var x = rect.minX - width - 6
        if x < visible.minX { x = rect.maxX + 6 }
        if x + width > visible.maxX { x = visible.minX + 8 }
        let y = max(visible.minY,min(rect.maxY - height,visible.maxY - height))
        win.setFrame(CGRect(x:x,y:y,width:width,height:height),display:true)
        win.order(.above,relativeTo:tab.window)
        lastFrame = rect
    }

    func frames() -> (CGRect,CGRect) {
        let area = (sidebar.window?.screen ?? NSScreen.main ?? NSScreen.screens[0]).visibleFrame.insetBy(dx:14,dy:14)
        let width = sidebar.window?.frame.width ?? 264
        let left = CGRect(x:area.minX,y:area.minY,width:width,height:area.height)
        let right = CGRect(x:left.maxX+6,y:area.minY,width:max(300,area.width-width-6),height:area.height)
        return (left,right)
    }

    private func shortcut(_ op:String) -> Bool {
        guard !busy, terminal.active, let (id,tab,when) = verified,
              ProcessInfo.processInfo.systemUptime - when < 0.65 else { return false }
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.busy, (try? self.terminal.front()?.0) == tab,
                  let clients = try? self.engine.sessions()[id]?.ttys, clients.contains(tab.tty) else { return }
            if op == "search" { self.sidebar.focusSearch() } else { self.handle(op,id) }
        }
        return true
    }

    func handle(_ op:String, _ id:String? = nil) {
        guard loaded,!busy else { return }
        busy = true
        defer { busy = false }
        do {
            switch op {
            case "+":
                guard let item = Editor().show(nil) else { return }
                data.items.append(item)
                sidebar.search.stringValue = ""
                data.collapsed.remove("g"+item.group)
                persist()
                refresh(force:true)
                try connect(item.id)
            case "open":
                if let id { try connect(id) }
            case "group":
                if let id {
                    if data.collapsed.remove(id) == nil { data.collapsed.insert(id) }
                    persist()
                    sidebar.display(data,sessions:live)
                }
            case "options": options()
            case "more": if let id { try more(id) }
            case "search": sidebar.focusSearch()
            default: if let current = id ?? data.selected { try perform(op,current) }
            }
        } catch {
            refresh()
            sidebar.message(error.localizedDescription,error:true)
            if (error as? TermFailure)?.message.contains("Automation") == true {
                if ask("Terminal Access",error.localizedDescription,buttons:["Open Settings","Cancel"]) == 0 { settings("Automation") }
            } else { ask("Could not complete the action",error.localizedDescription) }
        }
    }

    private func connect(_ id:String) throws {
        guard !opening.contains(id),let i = data.items.firstIndex(where:{$0.id == id}) else { return }
        let item = data.items[i]
        var info = try engine.sessions()[id]
        let (left,right) = frames()
        var warnings = [String]()
        if info == nil {
            if item.snapshot != nil {
                try store.update(&data) {
                    $0.items[i].protected = false
                    $0.items[i].restoring = true
                }
            }
            let width = max(40,Int(right.width/8))
            let height = max(12,Int((right.height-34)/16))
            do {
                warnings = try engine.create(id,path:item.path,snapshot:item.snapshot,width:width,height:height)
            } catch EngineError.layout {
                guard ask("The layout needs a larger window","Open a single pane while keeping your saved layout.",buttons:["Open One Pane","Cancel"]) == 0 else { return }
                try store.update(&data) {
                    $0.items[i].protected = true
                    $0.items[i].restoring = nil
                }
                warnings = try engine.create(id,path:item.path,snapshot:nil,width:width,height:height)
            }
            info = try engine.sessions()[id]
        }
        guard let info else { throw TermFailure.stale }
        let result = Pairing.resolve(info.ttys,tabs:info.ttys.isEmpty ? [] : try terminal.tabs())
        var existing:TermTab?
        switch result {
        case .unknown: throw TermFailure.stale
        case .choose(let tabs):
            guard let chosen = popup.show(tabs.map { ($0.tty,"Window \($0.window) · \($0.tty)") }) else { return }
            existing = tabs.first(where:{$0.tty == chosen})
            if existing == nil { return }
        case .found(let tab): existing = tab
        case .open: break
        }
        lastFrame = .zero
        if let existing {
            try terminal.focus(existing)
            pairs[id] = existing
        } else {
            sidebar.window?.setFrame(left,display:true)
            let tab = try terminal.open(command:engine.attachCommand(id),rect:right)
            pairs[id] = tab
            opening.insert(id)
            waitForClient(id,tab,remaining:40)
        }
        data.selected = id
        persist()
        refresh()
        if !warnings.isEmpty { ask("Some folders are unavailable","Using the home folder instead.\n" + warnings.joined(separator:"\n")) }
    }

    private func waitForClient(_ id:String,_ tab:TermTab,remaining:Int) {
        DispatchQueue.main.asyncAfter(deadline:.now()+0.25) { [weak self] in
            guard let self else { return }
            self.refresh()
            if self.live?[id]?.ttys.contains(tab.tty) == true {
                self.opening.remove(id)
                self.sync()
            } else if remaining > 0 {
                self.waitForClient(id,tab,remaining:remaining-1)
            } else {
                self.opening.remove(id)
                self.sidebar.message("Timed out. Check Terminal and retry.",error:true)
            }
        }
    }

    private func perform(_ op:String,_ id:String) throws {
        guard let i = data.items.firstIndex(where:{$0.id == id}),
              let info = try engine.sessions()[id], !info.ttys.isEmpty else { throw TermFailure.stale }
        let tabs = try terminal.tabs()
        var known = pairs[id]
        if known == nil, case .found(let tab) = Pairing.resolve(info.ttys,tabs:tabs) { known = tab }
        guard let tab = known, info.ttys.contains(tab.tty), tabs.contains(tab) else { throw TermFailure.stale }
        pairs[id] = tab
        if op == "save" {
            if data.items[i].protected && ask("Replace saved layout?","Saving this single pane will overwrite the previous layout.",buttons:["Cancel","Replace"]) != 1 { return }
            let saved = try engine.snapshot(id)
            try store.update(&data) {
                $0.items[i].snapshot = saved
                $0.items[i].protected = false
                $0.items[i].restoring = nil
            }
            sidebar.message("Layout saved")
        } else if op == "dock" {
            following = true
            lastFrame = .zero
            sidebar.window?.setFrame(frames().0,display:true)
            try terminal.focus(tab,rect:frames().1)
            return
        } else {
            try engine.action(id,op)
            refresh()
            sync()
        }
        if (try? terminal.front()?.0) != tab { try terminal.focus(tab) }
    }
}
