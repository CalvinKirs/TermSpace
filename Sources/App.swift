import AppKit
import SwiftTerm

@MainActor final class App:NSObject, NSApplicationDelegate, LocalProcessTerminalViewDelegate, NSWindowDelegate {
    let sidebar = Sidebar()
    let popup = Popup()
    let themeMenu = NSMenu(title:"Themes")
    var profiles = ProfileSet()
    var lastDark:Bool?
    var currentFont = NSFont.monospacedSystemFont(ofSize:14,weight:.regular)
    private var appearance: NSKeyValueObservation?
    let store:Store
    let engine:Engine
    var data = Library()
    var live:[String:LiveSession]?
    private var loaded = false
    private var busy = false
    var promptPaneName:(String) -> String? = { editPaneName($0) }
    var confirmClose: (Bool) -> Bool = { last in
        let title = last ? "Close the last pane?" : "Close this pane?"
        let note = last ? "This ends the shell and its running tasks. The workspace will stay in the sidebar." :
            "This ends the shell and its running tasks. Other panes will keep running."
        return ask(title,note,buttons:["Cancel","Close Pane"]) == 1
    }
    private var pending:String?
    private var queued:String?
    private var timer:Timer?
    private var shutdownRequested = false
    private var term: Console { sidebar.terminal }
    private var pid:Int32 { term.process.shellPid }
    private var fixture:Bool { engine.socket != "termspace" }

    init(engine:Engine,store:Store) {
        self.engine = engine
        self.store = store
        super.init()
    }

    convenience override init() {
        let args = CommandLine.arguments
        let token = args.count == 3 && args[1] == "--benchmark" ? UUID(uuidString:args[2]) : nil
        let socket = token.map { "ts-bench-"+$0.uuidString } ?? "termspace"
        let store = token == nil ? Store() : Store(folder:FileManager.default.temporaryDirectory.appendingPathComponent(socket))
        self.init(engine:Engine(socket:socket,config:Bundle.main.path(forResource:"tmux",ofType:"conf")!),store:store)
    }

    func applicationDidFinishLaunching(_ notification:Notification) { launch() }

    func launch() {
        menus()
        sidebar.onAction = { [weak self] in self?.handle($0,$1) }
        if !fixture { _ = sidebar.window?.setFrameAutosaveName("TermSpaceEmbedded") }
        sidebar.window?.delegate = self
        sidebar.onClosePane = { [weak self] pane in self?.closePane(pane) }
        term.onRenamePane = { [weak self] pane in self?.renamePane(pane) }
        term.themeMenu = themeMenu
        term.processDelegate = self
        term.localCommand = { [weak self] command in
            if command == "renamePane" { self?.renamePane() }
            else { self?.handle(command) }
        }
        term.afterInteraction = { [weak self] in
            DispatchQueue.main.asyncAfter(deadline:.now()+0.10) {
                guard let self, !self.busy, !self.shutdownRequested else { return }
                self.refresh()
                self.sync()
            }
        }
        sidebar.showWindow(nil)
        sidebar.window?.contentView?.layoutSubtreeIfNeeded()
        NSApp.activate(ignoringOtherApps:true)
        do {
            data = try store.load()
            loaded = true
        } catch {
            ask("Could not load workspaces","The original file is unchanged.\n\(store.file.path)\n\(error.localizedDescription)",buttons:["Quit"])
            NSApp.terminate(nil)
            return
        }
        refreshThemes(force:true)
        appearance = NSApp.observe(\.effectiveAppearance,options:[.new]) { [weak self] _,_ in
            DispatchQueue.main.async { self?.refreshThemes() }
        }
        do { try engine.configureEmbedded() }
        catch { report(error) }
        refresh(force:true)
        if let id = data.selected, data.items.contains(where:{$0.id == id}) {
            handle("open",id)
        } else if let id = data.items.first?.id {
            handle("open",id)
        } else if !fixture {
            do {
                let home = Space(name:"Home",path:NSHomeDirectory())
                try store.update(&data) { $0.items.append(home) }
                handle("open",home.id)
            } catch { report(error) }
        }
        timer = Timer.scheduledTimer(withTimeInterval:3,repeats:true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.busy, self.pending == nil else { return }
                self.refresh()
                self.sync()
            }
        }
        timer?.tolerance = 0.4
    }

    func applicationDidBecomeActive(_ notification:Notification) {
        if loaded && !shutdownRequested { refreshThemes() }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification:Notification) { shutdown() }
    func windowWillClose(_ notification:Notification) { shutdown() }
    func shutdown() {
        guard !shutdownRequested else { return }
        shutdownRequested = true
        appearance?.invalidate()
        timer?.invalidate()
        if loaded { sync() }
        term.processDelegate = nil
        if term.process.running { term.terminate() }
    }
    func windowDidEndLiveResize(_ notification:Notification) {
        if !busy && !shutdownRequested { sync() }
    }
    func windowDidBecomeKey(_ notification:Notification) {
        if !(sidebar.window?.firstResponder is NSTextView) { sidebar.focus() }
    }
    func sizeChanged(source:LocalProcessTerminalView,newCols:Int,newRows:Int) {
        sidebar.dimensionsChanged(newCols,newRows)
        guard !shutdownRequested, sidebar.connected != nil else { return }
        NSObject.cancelPreviousPerformRequests(withTarget:self,selector:#selector(syncSize),object:nil)
        perform(#selector(syncSize),with:nil,afterDelay:0.12)
    }
    @objc private func syncSize() {
        if !busy && !shutdownRequested && pending == nil { sync() }
    }
    func setTerminalTitle(source:LocalProcessTerminalView,title:String) {}
    func hostCurrentDirectoryUpdate(source:TerminalView,directory:String?) {}
    func processTerminated(source:TerminalView,exitCode:Int32?) {
        guard !shutdownRequested else { return }
        pending = nil
        sidebar.showSession(nil)
        refresh(force:true)
        sidebar.message("Disconnected · Click to reopen")
        if let next = queued { queued = nil; handle("open",next) }
    }
    func processFailedToStart(source:TerminalView,error:LocalProcessError) {
        pending = nil
        sidebar.showSession(nil)
        report(error)
    }
    func report(_ error:Error) {
        sidebar.message(error.localizedDescription,error:true)
        if fixture { print("Fixture error",error) }
        else { ask("Could not complete the action",error.localizedDescription) }
    }
    func persist() {
        guard loaded else { return }
        do { try store.save(data) }
        catch { report(error) }
    }
    func refresh(force:Bool = false) {
        do {
            live = try engine.sessions()
            if pending == nil, term.process.running,
               let attached = try engine.clientSession(pid:pid), data.selected != attached,
               data.items.contains(where:{$0.id == attached}) {
                data.selected = attached
                sidebar.showSession(attached)
                persist()
            }
            sidebar.display(data,sessions:live,force:force)
        } catch {
            live = nil
            sidebar.display(data,sessions:nil,force:force)
            sidebar.message(error.localizedDescription,error:true)
        }
    }
    func sync() {
        guard let id = sidebar.connected, pending == nil, let i = data.items.firstIndex(where:{$0.id == id}),
              live?[id] != nil else { sidebar.clearPaneTargets(); return }
        do {
            let view = try engine.inspect(id)
            sidebar.updatePanes(view.panes,layout:view.layout,for:id)
            if data.items[i].canSync && data.items[i].snapshot != view.layout {
                try store.update(&data) { $0.items[i].autoSave(view.layout) }
            }
        } catch {
            sidebar.clearPaneTargets()
            sidebar.message("Unsaved · " + error.localizedDescription,error:true)
        }
    }

    private func renamePane(_ target:PaneTarget? = nil) {
        guard !busy, !shutdownRequested, pending == nil, let id = sidebar.connected else { return }
        busy = true
        defer { busy = false; sidebar.focus() }
        do {
            guard try engine.clientSession(pid:pid) == id else { return }
            let view = try engine.inspect(id)
            guard let pane = view.panes.first(where:{ candidate in
                if let target { return candidate.id == target.id && candidate.pid == target.pid }
                return candidate.id == view.activeID
            }), let text = promptPaneName(pane.name ?? ""), !shutdownRequested,
                try engine.clientSession(pid:pid) == id else { return }
            try engine.rename(pane,in:id,to:text)
            sync()
        } catch { sync(); report(error) }
    }

    private func closePane(_ pane:PaneTarget) {
        guard !busy, !shutdownRequested, pending == nil, let id = sidebar.connected else { return }
        busy = true
        defer { busy = false; sidebar.focus() }
        do {
            guard try engine.clientSession(pid:pid) == id, try engine.inspect(id).panes.contains(pane) else {
                refresh(); sync(); return
            }
            guard confirmClose(live?[id]?.count == 1), !shutdownRequested,
                  try engine.clientSession(pid:pid) == id else { return }
            try engine.close(pane,in:id)
            sidebar.clearPaneTargets()
            refresh(force:true)
            sync()
        } catch { refresh(); sync(); report(error) }
    }

    func handle(_ op:String, _ id:String? = nil) {
        guard loaded,!busy,!shutdownRequested else { return }
        busy = true
        defer { busy = false }
        do {
            switch op {
            case "+":
                guard let item = Editor().show(nil) else { return }
                try store.update(&data) {
                    $0.items.append(item)
                    $0.collapsed.remove("g"+item.group)
                }
                sidebar.search.stringValue = ""
                refresh(force:true)
                try connect(item.id)
            case "open","reopen":
                if let target = id ?? data.selected ?? data.items.first?.id { try connect(target) }
                else { DispatchQueue.main.async { [weak self] in self?.handle("+") } }
            case "group":
                if let id {
                    if data.collapsed.remove(id) == nil { data.collapsed.insert(id) }
                    persist()
                    sidebar.display(data,sessions:live)
                }
            case "sidebarStyle","cats":
                try store.update(&data) { library in
                    if op == "cats" { library.hideCats = library.hideCats != true }
                    else { library.phosphorSidebar = library.phosphorSidebar != true }
                }
                sidebar.display(data,sessions:live)
                sidebar.focus()
            case "theme":
                refreshThemes()
                themeMenu.popUp(positioning:nil,at:NSEvent.mouseLocation,in:nil)
            case "options": options()
            case "more": if let id { try more(id) }
            case "search": sidebar.focusSearch()
            case "toggle": sidebar.toggle()
            case "smaller","larger","normal":
                let size = op == "normal" ? currentFont.pointSize : min(30,max(10,term.font.pointSize + (op == "larger" ? 1 : -1)))
                term.font = NSFontManager.shared.convert(currentFont,toSize:size)
                sidebar.focus()
            default:
                guard let current = sidebar.connected, pending == nil,
                      try engine.clientSession(pid:pid) == current else { return }
                if op == "save" {
                    guard let i = data.items.firstIndex(where:{$0.id == current}) else { return }
                    if data.items[i].protected && ask("Replace saved layout?","This will overwrite your saved layout.",buttons:["Cancel","Replace"]) != 1 { return }
                    let snap = try engine.snapshot(current)
                    try store.update(&data) {
                        $0.items[i].snapshot = snap
                        $0.items[i].protected = false
                        $0.items[i].restoring = nil
                    }
                    sidebar.message("Layout saved")
                } else {
                    try engine.action(current,op)
                    refresh()
                    sync()
                }
                sidebar.focus()
            }
        } catch {
            refresh()
            report(error)
        }
    }

    private func connect(_ id:String) throws {
        guard let i = data.items.firstIndex(where:{$0.id == id}) else { return }
        if let pending {
            queued = id == pending ? nil : id
            return
        }
        if sidebar.connected == id, try engine.clientSession(pid:pid) == id {
            sidebar.focus()
            return
        }
        sync()
        let item = data.items[i]
        let dimensions = term.terminalDimensions
        var warnings = [String]()
        if try engine.sessions()[id] == nil {
            let width = max(30,dimensions.cols)
            let height = max(8,dimensions.rows)
            if item.snapshot != nil {
                try store.update(&data) {
                    $0.items[i].protected = false
                    $0.items[i].restoring = true
                }
            }
            do {
                warnings = try engine.create(id,path:item.path,snapshot:item.snapshot,width:width,height:height)
            } catch EngineError.layout {
                guard !fixture, ask("Window too small","Your layout is safe. Open a single pane for now?",buttons:["Open One Pane","Cancel"]) == 0 else { throw EngineError.layout }
                try store.update(&data) {
                    $0.items[i].protected = true
                    $0.items[i].restoring = nil
                }
                warnings = try engine.create(id,path:item.path,snapshot:nil,width:width,height:height)
            }
        }
        if term.process.running {
            try engine.switchClient(pid:pid,to:id)
            attached(id)
        } else {
            let spec = try engine.launch(id)
            pending = id
            sidebar.terminal.isHidden = false
            sidebar.placeholder.isHidden = true
            sidebar.window?.contentView?.layoutSubtreeIfNeeded()
            term.startProcess(executable:spec.path,args:spec.args,environment:spec.env,currentDirectory:NSHomeDirectory())
            waitForClient(id,remaining:60)
        }
        if !warnings.isEmpty && !fixture { ask("Some folders are unavailable","Using the home folder instead.\n"+warnings.joined(separator:"\n")) }
    }

    private func waitForClient(_ id:String,remaining:Int) {
        DispatchQueue.main.asyncAfter(deadline:.now()+0.06) { [weak self] in
            guard let self, self.pending == id, !self.shutdownRequested else { return }
            if (try? self.engine.clientSession(pid:self.pid)) == id { self.attached(id) }
            else if remaining > 0 { self.waitForClient(id,remaining:remaining-1) }
            else {
                self.pending = nil
                self.sidebar.showSession(nil)
                if self.term.process.running { self.term.terminate() }
                self.sidebar.message("Timed out. Select a workspace to retry.",error:true)
            }
        }
    }

    private func attached(_ id:String) {
        pending = nil
        data.selected = id
        if let i = data.items.firstIndex(where:{$0.id == id}), data.items[i].restoring == true,
           let snap = data.items[i].snapshot {
            do { try engine.reflow(id,from:snap) }
            catch { data.items[i].protected = true }
            data.items[i].restoring = nil
        }
        persist()
        sidebar.showSession(id)
        let grid = term.terminalDimensions
        sidebar.dimensionsChanged(grid.cols,grid.rows)
        refresh(force:true)
        sync()
        if data.items.first(where:{$0.id == id})?.protected == true {
            sidebar.message("Snapshot kept · ⌘S to replace")
        }
        if let next = queued {
            queued = nil
            DispatchQueue.main.async { [weak self] in self?.handle("open",next) }
        }
    }
}
