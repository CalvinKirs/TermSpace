import AppKit

// Only the visible scene ticks. No work while the sidebar is collapsed,
// the list fills the window, or macOS requests reduced motion.
class SidebarAnimation: NSView {
    private var timer: Timer?
    private(set) var tick = 0
    var running: Bool { timer != nil }
    private(set) var reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

    override init(frame: NSRect) {
        super.init(frame:frame)
        wantsLayer = true
        isHidden = true
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(updateTimer),
            name:NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,object:nil)
    }
    required init?(coder:NSCoder) { fatalError() }
    deinit { timer?.invalidate() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let center = NotificationCenter.default
        center.removeObserver(self,name:NSWindow.didChangeOcclusionStateNotification,object:nil)
        if let window {
            center.addObserver(self,selector:#selector(updateTimer),
                name:NSWindow.didChangeOcclusionStateNotification,object:window)
        }
        updateTimer()
    }
    override func viewDidHide() { super.viewDidHide(); updateTimer() }
    override func viewDidUnhide() { super.viewDidUnhide(); updateTimer() }

    @objc private func updateTimer() {
        reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard !isHiddenOrHasHiddenAncestor, window?.occlusionState.contains(.visible) == true, !reduced else {
            timer?.invalidate()
            timer = nil
            needsDisplay = true
            return
        }
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval:0.1,repeats:true) { [weak self] _ in
            self?.advance()
        }
        timer?.tolerance = 0.02
    }

    func advance() {
        tick += 1
        needsDisplay = true
    }
}
