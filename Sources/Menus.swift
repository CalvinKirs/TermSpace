import AppKit

extension App {
    func menus() {
        let bar = NSMenu()
        func add(_ title:String) -> NSMenu {
            let item = NSMenuItem()
            let menu = NSMenu(title:title)
            bar.addItem(item)
            item.submenu = menu
            return menu
        }
        let main = add("TermSpace")
        main.addItem(withTitle:"About TermSpace",action:#selector(NSApplication.orderFrontStandardAboutPanel(_:)),keyEquivalent:"")
        main.addItem(withTitle:"Settings and Help…",action:#selector(showSettings),keyEquivalent:",").target = self
        main.addItem(.separator())
        main.addItem(withTitle:"Hide TermSpace",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        main.addItem(withTitle:"Quit TermSpace",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let file = add("Workspace")
        file.addItem(withTitle:"New Workspace…",action:#selector(newSpace),keyEquivalent:"n").target = self
        file.addItem(withTitle:"Search",action:#selector(findSpace),keyEquivalent:"f").target = self
        file.addItem(withTitle:"Close Window",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        let edit = add("Edit")
        for (title,action,key) in [("Cut","cut:","x"),("Copy","copy:","c"),("Paste","paste:","v"),("Select All","selectAll:","a"),("Undo","undo:","z")] {
            edit.addItem(withTitle:title,action:Selector(action),keyEquivalent:key)
        }
        let themes = NSMenuItem()
        bar.addItem(themes)
        themes.submenu = themeMenu
        NSApp.mainMenu = bar
    }
    @objc private func newSpace() { handle("+") }
    @objc private func findSpace() { handle("search") }
    @objc private func showSettings() { handle("options") }
    func options() {
        let green = data.phosphorSidebar == true
        var appearance = [("sidebarStyle",green ? "Use Graphite Sidebar" : "Use Phosphor Sidebar")]
        if !green { appearance.append(("cats",data.hideCats == true ? "Show Pixel Cats" : "Hide Pixel Cats")) }
        let cmd = popup.show(appearance + [
            ("theme","Change Terminal Theme…"),("toggle","Toggle Sidebar    ⌘B"),("larger","Increase Font Size    ⌘+"),("smaller","Decrease Font Size    ⌘−"),("normal","Reset Font Size    ⌘0"),
            ("retry","Refresh Sessions"),("",""),("help","Help"),("quit","Quit TermSpace")
        ])
        switch cmd {
        case "retry": refresh(force:true)
        case "help":
            ask("TermSpace","Select a pane and use the toolbar to split it. Drag a divider to resize or double-click a pane to zoom. Hold Shift and drag to select text. Press ⌘C to copy and ⌘V to paste.\n\n⌘D Split Right    ⇧⌘D Split Down\n⌘Arrow Switch panes    ⇧⌘Return Toggle Zoom\n⇧⌘P Search    ⌘B Toggle sidebar    ⌘S Save Layout\n\nClosing the window keeps tasks running. Type exit to end the current shell. Restarting your Mac restores directories and layouts.")
        case "quit": NSApp.terminate(nil)
        case let op?: DispatchQueue.main.async { [weak self] in self?.handle(op) }
        default: break
        }
    }
    func more(_ id:String) throws {
        guard let i = data.items.firstIndex(where:{$0.id == id}) else { return }
        let item = data.items[i]
        var options = [("edit","Edit Name and Group…"),("star",item.favorite ? "Remove from Favorites":"Add to Favorites"),("open","Open or Reconnect")]
        if data.canRemove(id,live:live) { options += [("",""),("delete","Remove Workspace…")] }
        switch popup.show(options) {
        case "edit":
            if let new = Editor().show(item) { data.items[i] = new }
        case "star": data.items[i].favorite.toggle()
        case "delete":
            guard ask("Remove “\(item.name)”?","Only the workspace entry will be removed. Your files and folder will stay in place.",buttons:["Cancel","Remove"]) == 1 else { return }
            guard data.canRemove(id,live:try engine.sessions()) else { throw EngineError.failed("Exit the running session first.") }
            data.items.remove(at:i)
            if data.selected == id { data.selected = nil }
        case "open":
            DispatchQueue.main.async { [weak self] in self?.handle("open",id) }
            return
        default:return
        }
        persist()
        sidebar.display(data,sessions:live)
    }
}
