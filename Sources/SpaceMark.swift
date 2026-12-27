import AppKit

extension NSColor {
    static func ink(_ rgb:Int, _ alpha:CGFloat = 1) -> NSColor {
        NSColor(srgbRed:CGFloat(rgb>>16)/255,green:CGFloat((rgb>>8)&255)/255,blue:CGFloat(rgb&255)/255,alpha:alpha)
    }
    static let amber = NSColor.ink(0xffaa61)
    static let phosphor = NSColor.ink(0x56ff9f)
}

// A single outline for the Dock and sidebar, in a 100-point, y-up grid.
// The prompt is cut out so it takes on the color of the surface underneath.
enum TerminalMark {
    static func path(compact: Bool = false) -> NSBezierPath {
        let p = NSBezierPath()
        p.windingRule = .evenOdd
        p.move(to: .init(x: 3, y: 44))
        p.line(to: .init(x: 6, y: 86))
        p.curve(to: .init(x: 13, y: 89), controlPoint1: .init(x: 6.4, y: 90.4), controlPoint2: .init(x: 9.5, y: 92))
        p.line(to: .init(x: 34, y: 73))
        p.curve(to: .init(x: 66, y: 73), controlPoint1: .init(x: 45, y: 74.5), controlPoint2: .init(x: 55, y: 74.5))
        p.line(to: .init(x: 87, y: 89))
        p.curve(to: .init(x: 94, y: 86), controlPoint1: .init(x: 90.5, y: 92), controlPoint2: .init(x: 93.6, y: 90.4))
        p.line(to: .init(x: 97, y: 44))
        p.curve(to: .init(x: 65, y: 10), controlPoint1: .init(x: 98.5, y: 22), controlPoint2: .init(x: 85, y: 10))
        p.line(to: .init(x: 35, y: 10))
        p.curve(to: .init(x: 3, y: 44), controlPoint1: .init(x: 15, y: 10), controlPoint2: .init(x: 1.5, y: 22))
        p.close()

        let prompt = CGMutablePath()
        prompt.move(to: CGPoint(x: 26, y: 54))
        prompt.addLine(to: CGPoint(x: 39, y: 42))
        prompt.addLine(to: CGPoint(x: 26, y: 30))
        p.append(NSBezierPath(cgPath: prompt.copy(strokingWithWidth: compact ? 11 : 9,
                                                  lineCap: .round, lineJoin: .round, miterLimit: 1).normalized(using: .winding)))
        let h: CGFloat = compact ? 11 : 9
        p.append(NSBezierPath(roundedRect: NSRect(x: 50, y: 30-h/2, width: 29, height: h),
                              xRadius: h/2, yRadius: h/2))
        return p
    }
}

final class SpaceMark: NSView {
    var green = false { didSet { needsDisplay = true } }
    private let mark = TerminalMark.path()
    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current?.cgContext.scaleBy(x: bounds.width/100, y: bounds.height/100)
        (green ? NSColor.phosphor : NSColor.amber).setFill()
        mark.fill()
    }
}
