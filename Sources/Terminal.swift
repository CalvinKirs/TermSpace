import SwiftTerm
import AppKit

final class Console: LocalProcessTerminalView {
    static let paper = NSColor(srgbRed:0.067,green:0.079,blue:0.099,alpha:1)
    var afterInteraction: (() -> Void)?
    var localCommand: ((String) -> Void)?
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
    override func mouseDown(with event:NSEvent) {
        window?.makeFirstResponder(self)
        super.mouseDown(with:event)
    }
    override func mouseUp(with event:NSEvent) {
        super.mouseUp(with:event)
        afterInteraction?()
    }
}

final class WorkspaceWindow: NSWindow {
    override func performKeyEquivalent(with event:NSEvent) -> Bool {
        if let console = firstResponder as? Console, let operation = Keys.operation(event.keyCode,event.modifierFlags) {
            console.localCommand?(operation)
            return true
        }
        return super.performKeyEquivalent(with:event)
    }
}
