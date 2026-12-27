import AppKit

// A button follows a tmux pane ID, even when another pane has keyboard focus.
final class PaneButton:NSButton {
    let pane:PaneTarget
    private let close:(PaneTarget) -> Void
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

    func place(in terminal:Console) {
        let size = terminal.getOptimalFrameSize().size
        let grid = terminal.terminalDimensions
        let w = size.width / CGFloat(max(1,grid.cols))
        let h = size.height / CGFloat(max(1,grid.rows))
        let side = min(21,CGFloat(pane.width)*w-2,CGFloat(pane.height)*h-1)
        isHidden = side < 10 || pane.left+pane.width > grid.cols || pane.top+pane.height > grid.rows
        guard !isHidden else { return }
        let right = CGFloat(pane.left+pane.width)*w
        let top = terminal.bounds.maxY - CGFloat(pane.top)*h
        frame = NSRect(x:floor(right-side-1),y:floor(top-side-1),width:side,height:side)
    }
}
