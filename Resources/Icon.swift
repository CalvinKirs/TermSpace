import AppKit
let dir = URL(fileURLWithPath:".build/TermSpace.iconset")
try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let n = size*scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        let ctx = NSGraphicsContext(bitmapImageRep:bitmap)!
        NSGraphicsContext.current = ctx
        ctx.cgContext.scaleBy(x:CGFloat(n)/1024,y:CGFloat(n)/1024)
        let base = NSBezierPath(roundedRect:NSRect(x:90,y:90,width:844,height:844),xRadius:190,yRadius:190)
        NSGradient(starting:NSColor(srgbRed:0.015,green:0.18,blue:0.19,alpha:1),ending:NSColor(srgbRed:0.025,green:0.51,blue:0.44,alpha:1))!.draw(in:base,angle:70)
        let path = NSBezierPath()
        path.lineWidth = 58
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.move(to:NSPoint(x:245,y:650))
        path.line(to:NSPoint(x:380,y:517))
        path.line(to:NSPoint(x:245,y:384))
        path.move(to:NSPoint(x:440,y:384))
        path.line(to:NSPoint(x:540,y:384))
        NSColor.white.setStroke()
        path.stroke()
        NSColor(srgbRed:0.51,green:0.98,blue:0.80,alpha:0.93).setFill()
        for y in [252,552] {
            NSBezierPath(roundedRect:NSRect(x:648,y:y,width:163,height:220),xRadius:40,yRadius:40).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        let file = "icon_\(size)x\(size)" + (scale==2 ? "@2x":"") + ".png"
        try bitmap.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent(file))
    }
}
