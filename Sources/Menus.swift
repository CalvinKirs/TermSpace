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
        file.addItem(withTitle:"Close Sidebar",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        let edit = add("Edit")
        for (title,action,key) in [("Cut","cut:","x"),("Copy","copy:","c"),("Paste","paste:","v"),("Select All","selectAll:","a"),("Undo","undo:","z")] {
            edit.addItem(withTitle:title,action:Selector(action),keyEquivalent:key)
        }
        NSApp.mainMenu = bar
    }
    @objc private func newSpace() { handle("+") }
    @objc private func findSpace() { handle("search") }
    @objc private func showSettings() { handle("options") }
    func settings(_ name:String) {
        if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_"+name) {
            NSWorkspace.shared.open(url)
        }
    }
    func options() {
        let cmd = Popup().show([
            ("keys",(data.shortcuts ? "Disable ":"Enable ")+"Terminal Shortcuts"),
            ("follow",following ? "Pause Window Following" : "Resume Window Following"),
            ("retry","Refresh Sessions"),("",""),("help","Help"),("quit","Quit TermSpace")
        ])
        switch cmd {
        case "keys":
            if data.shortcuts { keys.stop(); data.shortcuts = false }
            else if keys.start() { data.shortcuts = true }
            else if ask("Enable Terminal Shortcuts","Grant Accessibility access in System Settings to TermSpace, then enable shortcuts again. The sidebar buttons also work without this permission.",buttons:["Open Settings","Cancel"]) == 0 {
                settings("Accessibility")
            }
            persist()
        case "follow": following.toggle(); lastFrame = .zero
        case "retry": refresh(force:true)
        case "help":
            ask("TermSpace","Select a workspace to open or reconnect. Select a pane and use the sidebar to split it right or down. Drag dividers to resize.\n\n⌘D Split Right    ⇧⌘D Split Down\n⌘Arrow Switch panes    ⇧⌘Return Toggle Zoom\n⇧⌘P Search workspaces\n\nEnable shortcuts in Settings. Press Ctrl+B, release, then press D to detach. Closing a window keeps tasks running. Type exit to end the current shell. Restarting your Mac restores only directories and layouts.")
        case "quit": NSApp.terminate(nil)
        default: break
        }
    }
    func more(_ id:String) throws {
        guard let i = data.items.firstIndex(where:{$0.id == id}) else { return }
        let item = data.items[i]
        var options = [("edit","Edit Name and Group…"),("star",item.favorite ? "Remove from Favorites":"Add to Favorites"),("open","Open or Reconnect")]
        if data.canRemove(id,live:live) { options += [("",""),("delete","Remove Workspace…")] }
        switch Popup().show(options) {
        case "edit":
            if let new = Editor().show(item) { data.items[i] = new }
        case "star": data.items[i].favorite.toggle()
        case "delete":
            guard ask("Remove “\(item.name)”?","Only the workspace entry will be removed. Your files and folder will stay in place.",buttons:["Cancel","Remove"]) == 1 else { return }
            guard data.canRemove(id,live:try engine.sessions()) else { throw TermFailure.stale }
            data.items.remove(at:i)
            pairs[id] = nil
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
