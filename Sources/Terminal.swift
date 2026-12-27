import SwiftTerm
import AppKit

final class Console: LocalProcessTerminalView {
    static let paper = NSColor(srgbRed:0.067,green:0.079,blue:0.099,alpha:1)
    var afterInteraction: (() -> Void)?
    var localCommand: ((String) -> Void)?
    var onRenamePane: ((PaneTarget) -> Void)?
    weak var themeMenu:NSMenu?
    private var forwardRightClick = false
    private var controlClick = false
    init() {
        super.init(frame:NSRect(x:0,y:0,width:780,height:570),font:NSFont.monospacedSystemFont(ofSize:14,weight:.regular),
                   options:TerminalOptions(scrollback:100))
        nativeForegroundColor = NSColor(srgbRed:0.89,green:0.91,blue:0.94,alpha:1)
        nativeBackgroundColor = Console.paper
        caretColor = NSColor(srgbRed:0.38,green:0.89,blue:0.74,alpha:1)
        allowMouseReporting = true
        scrollerStyle = .overlay
    }
    @available(*,unavailable) required init?(coder:NSCoder) { fatalError() }
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
    override func menu(for event:NSEvent) -> NSMenu? {
        guard let themeMenu, !event.modifierFlags.contains(.option) else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        let point = convert(event.locationInWindow,from:nil)
        if let target = subviews.compactMap({ $0 as? PaneButton }).first(where:{ $0.paneRect(in:self).contains(point) }) {
            let item = menu.addItem(withTitle:"Rename Pane…",action:#selector(renamePane(_:)),keyEquivalent:"")
            item.target = self
            item.representedObject = target.pane
            menu.addItem(.separator())
        }
        menu.addItem(.sectionHeader(title:"Terminal Themes"))
        for item in themeMenu.items {
            if let copy = item.copy() as? NSMenuItem { menu.addItem(copy) }
        }
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title:"Active Pane"))
        let copyItem = menu.addItem(withTitle:"Copy",action:#selector(copy(_:)),keyEquivalent:"c")
        copyItem.target = self
        copyItem.isEnabled = selectionActive
        menu.addItem(withTitle:"Paste",action:#selector(paste(_:)),keyEquivalent:"v").target = self
        for (label,op) in [("Split Right","right"),("Split Down","down")] {
            let item = menu.addItem(withTitle:label,action:#selector(split(_:)),keyEquivalent:"d")
            item.target = self
            item.representedObject = op
            item.keyEquivalentModifierMask = op == "right" ? [.command] : [.command,.shift]
        }
        return menu
    }
    @objc private func renamePane(_ item:NSMenuItem) {
        if let pane = item.representedObject as? PaneTarget { onRenamePane?(pane) }
    }
    @objc private func split(_ sender:NSMenuItem) {
        if let op = sender.representedObject as? String { localCommand?(op) }
    }
    private func showMenu(_ event:NSEvent) {
        window?.makeFirstResponder(self)
        if let menu = menu(for:event) { NSMenu.popUpContextMenu(menu,with:event,for:self) }
    }
    // SwiftTerm normally forwards all three mouse phases to tmux.
    override func rightMouseDown(with event:NSEvent) {
        forwardRightClick = event.modifierFlags.contains(.option)
        if forwardRightClick { super.rightMouseDown(with:event) }
        else { showMenu(event) }
    }
    override func rightMouseDragged(with event:NSEvent) {
        if forwardRightClick { super.rightMouseDragged(with:event) }
    }
    override func rightMouseUp(with event:NSEvent) {
        if forwardRightClick { super.rightMouseUp(with:event) }
        forwardRightClick = false
    }
    override func mouseDown(with event:NSEvent) {
        controlClick = event.modifierFlags.intersection([.control,.option,.shift,.command]) == .control
        if controlClick { showMenu(event); return }
        window?.makeFirstResponder(self)
        super.mouseDown(with:event)
    }
    override func mouseDragged(with event:NSEvent) {
        if !controlClick { super.mouseDragged(with:event) }
    }
    override func mouseUp(with event:NSEvent) {
        if controlClick { controlClick = false; return }
        super.mouseUp(with:event)
        afterInteraction?()
    }
}

final class WorkspaceWindow: NSWindow {
    var shiftChanged:((Bool) -> Void)?
    override func sendEvent(_ event:NSEvent) {
        if event.type == .flagsChanged { shiftChanged?(event.modifierFlags.contains(.shift)) }
        super.sendEvent(event)
    }
    override func becomeKey() {
        super.becomeKey()
        shiftChanged?(NSEvent.modifierFlags.contains(.shift))
    }
    override func resignKey() {
        super.resignKey()
        shiftChanged?(false)
    }

    override func performKeyEquivalent(with event:NSEvent) -> Bool {
        if let console = firstResponder as? Console, let operation = Keys.operation(event.keyCode,event.modifierFlags) {
            console.localCommand?(operation)
            return true
        }
        return super.performKeyEquivalent(with:event)
    }
}
