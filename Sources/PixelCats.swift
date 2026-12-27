import AppKit

// All three cats follow one trail, spaced by sixteen four-point steps.
final class PixelCats: NSView {
    private var timer: Timer?
    private(set) var tick = 0
    private(set) var rolls = [-20,-20,-20]
    var running: Bool { timer != nil }
    private var reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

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
        if tick % 48 == 0 { rolls[(tick / 48 - 1) % 3] = tick }
        needsDisplay = true
    }

    // Walk around the perimeter of the space left by the list, turning on the grid.
    private func trail(_ step:Int) -> (point:CGPoint,facing:CGFloat) {
        let w = 42, h = max(11,(Int(bounds.height)-60)/4)
        let d = step % (2*(w+h))
        let x = min(d,w) - min(max(d-w-h,0),w)
        let y = min(max(d-w,0),h) - max(d-2*w-h,0)
        return (CGPoint(x:29+4*x,y:21+4*y),d < w+h/2 || d >= 2*w+h+h/2 ? 1 : -1)
    }

    private var head: Int { tick + 34 }
    private func pose(_ index:Int) -> (point:CGPoint,facing:CGFloat,angle:CGFloat) {
        let step = head-16*index
        let (center,direction) = trail(step)
        let t = reduced ? 1 : min(1,CGFloat(tick-rolls[index])/8)
        let facing = t < 1 ? trail(step-(tick-rolls[index])).facing : direction
        let height = t < 1 ? (44*t*(1-t)).rounded() : CGFloat((tick/2+index)%2)*2
        return (CGPoint(x:center.x,y:center.y+height),facing,t < 1 ? -2 * .pi * t : 0)
    }

    var centers: [CGPoint] { (0..<3).map { pose($0).point } }
    private func cat(at point:CGPoint) -> Int? {
        centers.firstIndex { abs($0.x-point.x) <= 19 && abs($0.y-point.y) <= 15 }
    }
    override func hitTest(_ point:NSPoint) -> NSView? {
        guard !isHiddenOrHasHiddenAncestor,!reduced,cat(at:convert(point,from:superview)) != nil else { return nil }
        return super.hitTest(point)
    }
    override func mouseDown(with event:NSEvent) {
        if let index = cat(at:convert(event.locationInWindow,from:nil)) {
            rolls[index] = tick
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect:NSRect) {
        guard let cg = NSGraphicsContext.current?.cgContext else { return }
        cg.setShouldAntialias(false)
        let remaining = 48 - tick % 48
        cg.setFillColor(NSColor.ink(0xffbf77,0.36).cgColor)
        for offset in stride(from:6,to:remaining-2,by:4) {
            let p = trail(head+offset).point
            cg.fill(CGRect(x:p.x-1,y:p.y-1,width:2,height:2))
        }
        let p = trail(head+remaining).point
        if remaining > 3 {
            cg.saveGState()
            cg.translateBy(x:p.x,y:p.y)
            cg.setFillColor(NSColor.ink(0xffac57,0.16).cgColor)
            cg.fill(CGRect(x:-7,y:-7,width:14,height:14))
            cg.setFillColor(NSColor.amber.cgColor)
            cg.fill(CGRect(x:-5,y:-2,width:10,height:4))
            cg.fill(CGRect(x:-2,y:-5,width:4,height:10))
            cg.setFillColor(NSColor.ink(0xffedbf).cgColor)
            cg.fill(CGRect(x:-2,y:-2,width:4,height:4))
            cg.restoreGState()
        }
        for i in 0..<3 {
            let (center,facing,angle) = pose(i)
            cg.saveGState()
            cg.translateBy(x:center.x,y:center.y)
            if tick-rolls[i] < 8 && !reduced {
                cg.setFillColor(NSColor.ink(0xff8a92).cgColor)
                cg.fill(CGRect(x:-4,y:19,width:8,height:4))
                cg.fill(CGRect(x:-4,y:23,width:3,height:2))
                cg.fill(CGRect(x:1,y:23,width:3,height:2))
                cg.fill(CGRect(x:-2,y:17,width:4,height:2))
            }
            cg.scaleBy(x:facing,y:1)
            cg.rotate(by:angle)
            let frame = (tick/2+i)%2
            for (color,path) in Self.sprites[i][frame] {
                cg.setFillColor(color)
                cg.addPath(path)
                cg.fillPath()
            }
            cg.restoreGState()
        }
    }

    // Two strides per coat. Batch the pixels by color once, outside the draw loop.
    private static let sprites: [[[(CGColor,CGPath)]]] = [
        [0xffac63,0xc7693e,0xffe9c8],
        [0xf2ece2,0xd49b70,0xffffff],
        [0x93a6c3,0x576884,0xf3f7ff]
    ].map { coat in
        [false,true].map { stride in
            let rows = [
                ".........a......a.",
                ".........aa....aa.",
                stride ? ".........apaabbpa." : ".bb......apaabbpa.",
                stride ? ".........aaabaaaa." : "baab.....aaabaaaa.",
                stride ? "bb.......aaaaaaaa." : "b..a.....aaaaaaaa.",
                stride ? "a.b..baabaaeaaaea." : "...a.baabaaeaaaea.",
                stride ? ".aaa.aabaaaeawaea." : "...aaaabaaaeawaea.",
                "....aaaaaawwppwww.",
                "....aaaaaaawwwww..",
                "....baaaawwwww....",
                stride ? "...baaawwwwwwa...." : "....baawwwwwa.....",
                stride ? "..baa.......aaa..." : ".....baa..aaa.....",
                stride ? "..ww.........ww..." : ".....ww...ww......"
            ]
            let palette:[Character:Int] = ["a":coat[0],"b":coat[1],"w":coat[2],"p":0xf38c89,"e":0x20202a]
            return palette.map { symbol,rgb in
                let path = CGMutablePath()
                for (y,row) in rows.enumerated() {
                    for (x,pixel) in row.enumerated() where pixel == symbol {
                        path.addRect(CGRect(x:x*2-18,y:11-y*2,width:2,height:2))
                    }
                }
                return (NSColor.ink(rgb).cgColor,path)
            }
        }
    }
}
