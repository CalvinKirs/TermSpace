import AppKit

extension NSColor {
    static func ink(_ rgb:Int, _ alpha:CGFloat = 1) -> NSColor {
        NSColor(srgbRed:CGFloat(rgb>>16)/255,green:CGFloat((rgb>>8)&255)/255,blue:CGFloat(rgb&255)/255,alpha:alpha)
    }
    static let amber = NSColor.ink(0xffaa61)
    static let phosphor = NSColor.ink(0x56ff9f)
}

private func line(_ a:NSPoint, _ b:NSPoint, _ color:NSColor, _ width:CGFloat = 1) {
    let p = NSBezierPath()
    p.move(to:a)
    p.line(to:b)
    p.lineWidth = width
    color.setStroke()
    p.stroke()
}

final class SpaceMark:NSView {
    var green = false { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect:NSRect) {
        let p = NSBezierPath()
        if !green {
            p.move(to:.init(x:4,y:22))
            p.line(to:.init(x:11,y:15))
            p.line(to:.init(x:4,y:8))
            p.lineWidth = 2.6
            p.lineCapStyle = .round
            p.lineJoinStyle = .round
            NSColor.ink(0xf2f2ef).setStroke()
            p.stroke()
            NSColor.amber.setFill()
            NSRect(x:15,y:7,width:11,height:3).fill()
            return
        }
        for x:CGFloat in [2,11] {
            p.move(to:.init(x:x,y:23))
            p.line(to:.init(x:x+7,y:15))
            p.line(to:.init(x:x,y:7))
        }
        p.lineWidth = 3.7
        NSColor.phosphor.setStroke()
        p.stroke()
        line(.init(x:18,y:7),.init(x:28,y:7),.phosphor,3)
    }
}

// A static vector scene. Its height comes from the unused portion of the
// sidebar, so the artwork yields to the workspace list without scrolling.
final class SidebarLandscape:NSView {
    var green = false { didSet { needsDisplay = true } }
    var sceneHeight:CGFloat = 0 {
        didSet { if oldValue != sceneHeight { needsDisplay = true } }
    }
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
        NSColor.ink(0x63ffd1,0.075).setFill()
        for x in stride(from:8,to:Int(bounds.width),by:14) {
            for y in stride(from:58,to:Int(bounds.height),by:14) {
                NSRect(x:x,y:y,width:1,height:1).fill()
            }
        }
        let h = min(sceneHeight,330)
        guard h >= 112 else { return }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let t = NSAffineTransform()
        t.translateX(by:0,yBy:54)
        t.concat()
        let area = NSRect(x:0,y:0,width:bounds.width,height:h)
        NSBezierPath(rect:area).addClip()
        let horizon = min(100,h*0.40)
        let center = NSPoint(x:bounds.midX,y:horizon+min(h*0.12,33))
        let radius = min(39,h*0.17)
        let glow = NSGradient(starting:.ink(0x00ef7d,0.26),ending:.ink(0x00dc91,0))!
        glow.draw(fromCenter:center,radius:1,toCenter:center,radius:radius*3.1,options:[])
        drawCode(height:h,above:horizon)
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
    private func drawCode(height:CGFloat,above horizon:CGFloat) {
        let alphabet = Array("0123456789ABCDEF<>/+-")
        let font = NSFont.monospacedSystemFont(ofSize:8,weight:.medium)
        for col in 0..<19 {
            let x = CGFloat(5+col*12)
            let length = 3 + (col*7)%10
            let y = horizon+(height-horizon)*CGFloat((col*31+9)%17)/20
            for row in 0..<length {
                let pos = y + CGFloat(row)*10
                let fade = min(1,(height-10-pos)/50)
                guard fade > 0 else { continue }
                let value = String(alphabet[(col*17+row*11+col*row)%alphabet.count])
                let alpha = row == 0 ? 0.67 : 0.31*(1-CGFloat(row)/CGFloat(length))
                (value as NSString).draw(at:.init(x:x,y:pos),withAttributes:[
                    .font:font,.foregroundColor:NSColor.ink(0x45ffae,alpha*fade)])
            }
        }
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
