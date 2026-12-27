import AppKit

final class CodeRain: SidebarAnimation {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    // Rasterize each symbol only once, at Retina resolution. The animation
    // composites these tiny tiles at varying opacity on a fixed text grid.
    private static let symbols = Array("0123456789ABCDEF:/+<>*{}=ｱｲｳｴｶｷｺｼﾀﾂﾃﾅﾊﾐﾒﾘﾜ")
    private static let glyphs = tiles(color:.ink(0x38ff91))
    private static let tips = tiles(color:.ink(0xbaffd3))

    private static func tiles(color:NSColor) -> [CGImage] {
        let font = NSFont.monospacedSystemFont(ofSize:9,weight:.medium)
        let attributes: [NSAttributedString.Key:Any] = [.font:font,.foregroundColor:color]
        return symbols.map { symbol in
            let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:22,pixelsHigh:24,
                bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,
                colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            let context = NSGraphicsContext(bitmapImageRep:bitmap)!
            NSGraphicsContext.current = context
            context.cgContext.scaleBy(x:2,y:2)
            let text = String(symbol) as NSString
            let size = text.size(withAttributes:attributes)
            text.draw(at:NSPoint(x:round(11-size.width)/2,y:round(12-size.height)/2),withAttributes:attributes)
            return bitmap.cgImage!
        }
    }

    override func draw(_ dirtyRect:NSRect) {
        guard let cg = NSGraphicsContext.current?.cgContext else { return }
        let rows = Int(bounds.height/12)
        guard rows > 0 else { return }
        cg.saveGState()
        defer { cg.restoreGState() }
        for column in 0..<19 {
            let seed = column*column*13 + column*71 + 43
            let length = 6 + seed%11
            let period = rows + length + 3 + seed%6
            let step = tick*(3 + seed%5)/10 + seed
            let head = step%period
            let x = 8 + column*11
            for trail in 0..<length {
                let row = head-trail
                guard row >= 0, row < rows else { continue }
                let y = (rows-1-row)*12
                let edge = min(1,CGFloat(min(row+1,rows-row))/3)
                let fade = 1-CGFloat(trail)/CGFloat(length)
                let alpha = trail == 0 ? 0.95 : 0.58*fade*fade
                let symbol = (seed + row*17 + step/period*7 + (tick+seed+row*13)/31) % Self.symbols.count
                let image = trail == 0 ? Self.tips[symbol] : Self.glyphs[symbol]
                cg.setAlpha(alpha*edge)
                cg.draw(image,in:CGRect(x:x,y:y,width:11,height:12))
            }
        }
    }
}
