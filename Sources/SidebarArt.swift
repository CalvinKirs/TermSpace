import AppKit

private func line(_ a:NSPoint, _ b:NSPoint, _ color:NSColor, _ width:CGFloat = 1) {
    let p = NSBezierPath()
    p.move(to:a)
    p.line(to:b)
    p.lineWidth = width
    color.setStroke()
    p.stroke()
}

final class SidebarLandscape:NSView {
    var green = false { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect:NSRect) {
        guard green else {
            NSColor.ink(0x1b1c1e).setFill()
            bounds.fill()
            line(.init(x:bounds.maxX-0.5,y:0),.init(x:bounds.maxX-0.5,y:bounds.height),.ink(0x363739))
            return
        }
        let base = NSColor.ink(0x060e0e)
        base.setFill()
        bounds.fill()
        var grid = [CGRect]()
        for x in stride(from:8,to:Int(bounds.width),by:14) {
            for y in stride(from:58,to:Int(bounds.height),by:14) {
                grid.append(NSRect(x:x,y:y,width:1,height:1))
            }
        }
        NSColor.ink(0x63ffd1,0.075).setFill()
        NSGraphicsContext.current?.cgContext.fill(grid)
    }
}

// The static foreground has its own backing layer. Falling glyphs behind
// the sun and terrain can refresh without rebuilding the landscape mesh.
final class PhosphorLandscape: NSView {
    var horizon: CGFloat { min(100, bounds.height*0.40) }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect:NSRect) {
        // Flatten the terrain once per size so the window does not have to
        // retain thousands of vector segments for the static foreground.
        guard !bounds.isEmpty, let destination = NSGraphicsContext.current?.cgContext else { return }
        let scale = window?.backingScaleFactor ?? 2
        guard let bitmap = CGContext(data:nil,width:Int(bounds.width*scale),height:Int(bounds.height*scale),
            bitsPerComponent:8,bytesPerRow:0,space:CGColorSpace(name:CGColorSpace.sRGB)!,
            bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return paint() }
        bitmap.scaleBy(x:scale,y:scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext:bitmap,flipped:false)
        paint()
        NSGraphicsContext.restoreGraphicsState()
        if let frame = bitmap.makeImage() { destination.draw(frame,in:bounds) }
    }

    private func paint() {
        let h = bounds.height
        guard h > 0 else { return }
        let base = NSColor.ink(0x060e0e)
        let center = NSPoint(x:bounds.midX,y:horizon+min(h*0.12,33))
        let radius = min(39,h*0.17)
        let glow = NSGradient(starting:.ink(0x00ef7d,0.26),ending:.ink(0x00dc91,0))!
        glow.draw(fromCenter:center,radius:1,toCenter:center,radius:radius*3.1,options:[])
        // Horizontal scan lines get wider toward the horizon.
        NSGraphicsContext.saveGraphicsState()
        let disc = NSRect(x:center.x-radius,y:center.y-radius,width:2*radius,height:2*radius)
        NSBezierPath(ovalIn:disc).addClip()
        NSGradient(starting:.ink(0x02bca2),ending:.ink(0x9bff96))!.draw(in:disc,angle:90)
        for i in 0..<16 {
            let f = CGFloat(i)/16
            NSColor.ink(0x06241c,0.93).setFill()
            NSRect(x:disc.minX,y:disc.minY+f*disc.height,width:disc.width,height:(1-f)*disc.height/21+0.35).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        drawTerrain(horizon:horizon)
        NSGradient(starting:base,ending:base.withAlphaComponent(0))!.draw(in:NSRect(x:0,y:0,width:bounds.width,height:25),angle:90)
    }
    private func drawTerrain(horizon:CGFloat) {
        let w = bounds.width
        let middle = w/2
        var previous = [NSPoint]()
        for row in 0...26 {
            let depth = CGFloat(row)/26
            let z = depth*depth
            var ridge = [NSPoint]()
            let mesh = NSBezierPath()
            for i in -36...36 {
                let x = CGFloat(i)*(3.6+z*10)
                let u = x/middle
                let a = u + 0.32*sin(depth*5+1)
                let peak = exp(-pow((a+0.65)*3.0,2)) + 0.95*exp(-pow((a-0.86)*3.5,2))
                let ripple = sin(u*11+depth*18)*0.055 + cos(u*17-depth*13)*0.032
                let elevation = (peak*0.48+ripple)*max(0,1.0-depth*1.16)
                let point = NSPoint(x:middle+x,y:horizon*(1+elevation-z*1.12))
                ridge.append(point)
                if !previous.isEmpty {
                    mesh.move(to:previous[i+36])
                    mesh.line(to:point)
                }
            }
            let edge = NSBezierPath()
            edge.move(to:ridge[0])
            for v in ridge.dropFirst() { edge.line(to:v) }
            let ground = edge.copy() as! NSBezierPath
            ground.line(to:.init(x:ridge.last!.x,y:-5))
            ground.line(to:.init(x:ridge[0].x,y:-5))
            ground.close()
            NSColor.ink(0x061513).setFill()
            ground.fill()
            mesh.lineWidth = 0.55
            NSColor.ink(0x35ffb3,0.43).setStroke()
            mesh.stroke()
            edge.lineWidth = row == 0 ? 1.15 : 0.65
            NSColor.ink(0x47ffa4,row == 0 ? 0.96 : 0.58-depth*0.30).setStroke()
            edge.stroke()
            previous = ridge
        }
    }
}
final class PaneMap:NSView {
    var green = false
    var snapshot:Snapshot? { didSet { if oldValue != snapshot { needsDisplay = true } } }
    var selected = false
    override var isFlipped:Bool { true }
    override func draw(_ dirtyRect:NSRect) {
        let ink:NSColor = green ? (selected ? .phosphor : .ink(0x70b49c)) : (selected ? .amber : .ink(0xa0a1a7))
        func paint(_ node:Snapshot?, _ box:NSRect) {
            guard box.width > 2, box.height > 2 else { return }
            if case let .split(horizontal,children) = node, !children.isEmpty {
                let weights = children.map { max(1,CGFloat(horizontal ? $0.width : $0.height)) }
                let extent = horizontal ? box.width : box.height
                let sum = weights.reduce(0,+)
                var offset:CGFloat = 0
                for (child,w) in zip(children,weights) {
                    let span = extent*w/sum
                    let cell = horizontal ? NSRect(x:box.minX+offset,y:box.minY,width:span,height:box.height)
                                          : NSRect(x:box.minX,y:box.minY+offset,width:box.width,height:span)
                    paint(child,cell)
                    offset += span
                }
                return
            }
            let r = box.insetBy(dx:1,dy:1)
            let tile = NSBezierPath(roundedRect:r,xRadius:2,yRadius:2)
            ink.withAlphaComponent(selected && green ? 0.27 : 0.08).setFill()
            tile.fill()
            ink.withAlphaComponent(0.9).setStroke()
            tile.lineWidth = 1.1
            tile.stroke()
            if r.width >= 11 && r.height >= 10 && (green || r.width >= 22) {
                let arrow = NSBezierPath()
                arrow.move(to:.init(x:r.minX+3,y:r.minY+3))
                arrow.line(to:.init(x:r.minX+5,y:r.minY+5))
                arrow.line(to:.init(x:r.minX+3,y:r.minY+7))
                arrow.lineWidth = 1.25
                arrow.stroke()
            }
        }
        paint(snapshot,bounds.insetBy(dx:1,dy:1))
    }
}
