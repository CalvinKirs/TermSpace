import AppKit

// A button follows a tmux pane ID, even when another pane has keyboard focus.
final class PaneButton:NSButton {
    let pane:PaneTarget
    private let close:(PaneTarget) -> Void
    private(set) var nameButton:NSButton?
    var rename:((PaneTarget) -> Void)?
    private var hovering = false { didSet { needsDisplay = true } }
    private var tracking:NSTrackingArea?

    init(_ pane:PaneTarget, close:@escaping (PaneTarget) -> Void) {
        self.pane = pane
        self.close = close
        super.init(frame:.zero)
        title = ""
        toolTip = "Close Pane"
        setAccessibilityLabel("Close Pane")
        isBordered = false
        focusRingType = .none
        target = self
        action = #selector(performClosePane)
    }
    @available(*,unavailable) required init?(coder:NSCoder) { fatalError() }
    @objc private func performClosePane() { close(pane) }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect:.zero,options:[.inVisibleRect,.activeInKeyWindow,.mouseEnteredAndExited],owner:self)
        addTrackingArea(area)
        tracking = area
        if let window { hovering = bounds.contains(convert(window.mouseLocationOutsideOfEventStream,from:nil)) }
    }
    override func mouseEntered(with event:NSEvent) { hovering = true }
    override func mouseExited(with event:NSEvent) { hovering = false }
    override func hitTest(_ point:NSPoint) -> NSView? {
        // Let Shift-drag select terminal text under a button.
        if NSApp.currentEvent?.modifierFlags.contains(.shift) == true { return nil }
        return super.hitTest(point)
    }
    override func resetCursorRects() { addCursorRect(bounds,cursor:.pointingHand) }
    override func draw(_ dirtyRect:NSRect) {
        let active = hovering || isHighlighted
        let ink:NSColor = effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua ? .white : .black
        let circle = NSBezierPath(ovalIn:bounds.insetBy(dx:2,dy:2))
        (active ? NSColor.systemRed : ink.withAlphaComponent(0.10)).setFill()
        circle.fill()
        let stroke = NSBezierPath()
        let c = NSPoint(x:bounds.midX,y:bounds.midY)
        let d = bounds.width * 0.14
        for sign:CGFloat in [-1,1] {
            stroke.move(to:NSPoint(x:c.x-d,y:c.y-sign*d))
            stroke.line(to:NSPoint(x:c.x+d,y:c.y+sign*d))
        }
        stroke.lineWidth = 1.45
        stroke.lineCapStyle = .round
        (active ? NSColor.white : ink.withAlphaComponent(0.63)).setStroke()
        stroke.stroke()
    }

    @objc private func editName() { rename?(pane) }

    func paneRect(in terminal:Console) -> NSRect {
        let size = terminal.getOptimalFrameSize().size
        let grid = terminal.terminalDimensions
        let w = size.width / CGFloat(max(1,grid.cols))
        let h = size.height / CGFloat(max(1,grid.rows))
        return NSRect(x:CGFloat(pane.left)*w,y:terminal.bounds.maxY-CGFloat(pane.top+pane.height)*h,
                      width:CGFloat(pane.width)*w,height:CGFloat(pane.height)*h)
    }

    func place(in terminal:Console) {
        let box = paneRect(in:terminal)
        let grid = terminal.terminalDimensions
        let side = min(21,box.width-2,box.height-1)
        isHidden = side < 10 || pane.left+pane.width > grid.cols || pane.top+pane.height > grid.rows
        guard !isHidden else { nameButton?.isHidden = true; return }
        frame = NSRect(x:floor(box.maxX-side-1),y:floor(box.maxY-side-1),width:side,height:side)
        guard let name = pane.name, box.width >= 70, side >= 17 else { nameButton?.isHidden = true; return }
        if nameButton == nil {
            let button = PaneNameButton(title:name,target:self,action:#selector(editName))
            button.font = .systemFont(ofSize:11,weight:.medium)
            button.toolTip = name
            button.isBordered = false
            button.lineBreakMode = .byTruncatingTail
            button.wantsLayer = true
            button.layer?.cornerRadius = 5
            button.setAccessibilityLabel("Rename Pane " + name)
            terminal.addSubview(button,positioned:.above,relativeTo:nil)
            nameButton = button
        }
        guard let button = nameButton else { return }
        let width = min(160,floor(box.width*0.36),ceil(button.intrinsicContentSize.width)+12)
        button.frame = NSRect(x:frame.minX-width-2,y:floor(frame.midY-8),width:width,height:17)
        let dark = TerminalTheme.isDark(terminal.nativeBackgroundColor)
        button.layer?.backgroundColor = NSColor.ink(dark ? 0x30363b : 0xe8ebee,0.94).cgColor
        button.contentTintColor = dark ? .white : .black
        button.isHidden = false
    }
}

private final class PaneNameButton:NSButton {
    override func hitTest(_ point:NSPoint) -> NSView? {
        if NSApp.currentEvent?.modifierFlags.contains(.shift) == true { return nil }
        return super.hitTest(point)
    }
    override func resetCursorRects() { addCursorRect(bounds,cursor:.pointingHand) }
}
