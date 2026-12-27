import AppKit

// Regenerate with Resources/make-icon.sh. The app uses the prebuilt ICNS.
@main struct Icon {
    static func draw(pixels: Int, context cg: CGContext) {
        cg.scaleBy(x: CGFloat(pixels)/1024, y: CGFloat(pixels)/1024)
        func tile(_ inset: CGFloat) -> NSBezierPath {
            let rect = NSRect(x: 0, y: 0, width: 1024, height: 1024).insetBy(dx: inset, dy: inset)
            return NSBezierPath(roundedRect: rect, xRadius: 285-inset, yRadius: 285-inset)
        }
        let body = tile(100)
        cg.saveGState()
        cg.setShadow(offset: .init(width: 0, height: -CGFloat(pixels)*0.018),
                     blur: CGFloat(pixels)*0.034, color: NSColor.ink(0x000000, 0.38).cgColor)
        NSColor.ink(0x15161a).setFill()
        body.fill()
        cg.restoreGState()
        NSGradient(starting: NSColor.ink(0x0b0b0d), ending: NSColor.ink(0x64666b))!.draw(in: body, angle: 90)
        NSGradient(starting: NSColor.ink(0x101114), ending: NSColor.ink(0x36373c))!.draw(in: tile(111), angle: 90)
        if pixels >= 64 {
            NSColor.ink(0xffffff, 0.12).setStroke()
            let edge = tile(114)
            edge.lineWidth = 2
            edge.stroke()
        }

        let compact = pixels <= 32
        let scale: CGFloat = compact ? 6.9 : 6.45
        cg.translateBy(x: 512 - 50*scale, y: 530 - 50*scale)
        cg.scaleBy(x: scale, y: scale)
        let face = TerminalMark.path(compact: compact)
        cg.saveGState()
        cg.setShadow(offset: .init(width: 0, height: -CGFloat(pixels)*0.007),
                     blur: CGFloat(pixels)*0.012, color: NSColor.ink(0x000000, 0.55).cgColor)
        NSColor.ink(0xd77129).setFill()
        face.fill()
        cg.restoreGState()
        cg.translateBy(x: 0, y: compact ? 0 : 0.8)
        NSGradient(starting: NSColor.ink(0xff943d), ending: NSColor.ink(0xffd08b))!.draw(in: face, angle: 90)
    }

    static func main() throws {
        let dir = URL(fileURLWithPath: CommandLine.arguments[1])
        for size in [16,32,128,256,512] {
            for scale in [1,2] {
                let n = size*scale
                let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
                NSGraphicsContext.saveGraphicsState()
                let ctx = NSGraphicsContext(bitmapImageRep:bitmap)!
                NSGraphicsContext.current = ctx
                draw(pixels:n,context:ctx.cgContext)
                NSGraphicsContext.restoreGraphicsState()
                let file = "icon_\(size)x\(size)" + (scale==2 ? "@2x":"") + ".png"
                try bitmap.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent(file))
            }
        }
    }
}
