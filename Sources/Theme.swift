import AppKit
import SwiftTerm

struct TerminalTheme {
    let name:String
    let background:NSColor
    let foreground:NSColor
    let cursor:NSColor
    let selection:NSColor
    let font:NSFont
    let palette:[SwiftTerm.Color]
    var dark:Bool { Self.isDark(background) }
    static func isDark(_ color:NSColor) -> Bool {
        guard let rgb = color.usingColorSpace(.sRGB) else { return false }
        return rgb.redComponent * 0.299 + rgb.greenComponent * 0.587 + rgb.blueComponent * 0.114 < 0.55
    }

    static var original:TerminalTheme {
        TerminalTheme(name:"TermSpace Dark",background:Console.paper,
                      foreground:NSColor(srgbRed:0.89,green:0.91,blue:0.94,alpha:1),
                      cursor:NSColor(srgbRed:0.38,green:0.89,blue:0.74,alpha:1),
                      selection:NSColor(srgbRed:0.12,green:0.38,blue:0.42,alpha:1),
                      font:.monospacedSystemFont(ofSize:14,weight:.regular),
                      palette:SwiftTerm.Color.terminalAppColors)
    }

    func sample() -> NSImage {
        let image = NSImage(size:NSSize(width:26,height:17),flipped:false) { rect in
            let path = NSBezierPath(roundedRect:rect.insetBy(dx:0.5,dy:0.5),xRadius:4,yRadius:4)
            background.setFill()
            path.fill()
            NSColor.secondaryLabelColor.withAlphaComponent(0.4).setStroke()
            path.stroke()
            let glyph = NSBezierPath()
            glyph.move(to:NSPoint(x:7,y:12))
            glyph.line(to:NSPoint(x:10.5,y:8.5))
            glyph.line(to:NSPoint(x:7,y:5))
            glyph.move(to:NSPoint(x:13,y:5))
            glyph.line(to:NSPoint(x:19,y:5))
            foreground.setStroke()
            glyph.lineWidth = 1.5
            glyph.stroke()
            return true
        }
        return image
    }
}

struct ProfileSet {
    private static let ansi = ["","Bright"].flatMap { prefix in
        ["Black","Red","Green","Yellow","Blue","Magenta","Cyan","White"].map { "ANSI"+prefix+$0+"Color" }
    }
    private let settings:[String:[String:Data]]
    let defaultName:String
    var names:[String] { settings.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending } }

    init(preferences:[String:Any] = UserDefaults.standard.persistentDomain(forName:"com.apple.Terminal") ?? [:]) {
        let raw = preferences["Window Settings"] as? [String:[String:Any]] ?? [:]
        let fields = Set(Self.ansi+["BackgroundColor","TextColor","CursorColor","SelectionColor","Font"])
        var settings = raw.mapValues { profile in
            profile.filter { fields.contains($0.key) }.compactMapValues { $0 as? Data }
        }
        if settings["Basic"] == nil { settings["Basic"] = [:] }
        let name = preferences["Default Window Settings"] as? String ?? "Basic"
        defaultName = settings[name] != nil ? name : "Basic"
        self.settings = settings
    }

    func hasSameProfiles(as other:ProfileSet) -> Bool {
        defaultName == other.defaultName && settings == other.settings
    }
    func contains(_ choice:String) -> Bool {
        choice == "termspace" || (choice.hasPrefix("terminal:") && settings[String(choice.dropFirst(9))] != nil)
    }
    func resolve(_ choice:String?,dark:Bool) -> TerminalTheme {
        if choice == "termspace" { return .original }
        let name = choice.flatMap { contains($0) ? String($0.dropFirst(9)) : nil } ?? defaultName
        let raw = settings[name] ?? [:]
        func color(_ key:String) -> NSColor? {
            guard let data = raw[key],
                  let c = try? NSKeyedUnarchiver.unarchivedObject(ofClass:NSColor.self,from:data) else { return nil }
            return c.usingColorSpace(.sRGB)?.withAlphaComponent(1)
        }
        let savedText = color("TextColor")
        let needsDark = savedText.map { !TerminalTheme.isDark($0) } ?? dark
        let bg = color("BackgroundColor") ?? (needsDark ? .black : .white)
        let fg = savedText ?? (TerminalTheme.isDark(bg) ? .white : .black)
        let cursor = color("CursorColor") ?? fg.withAlphaComponent(0.7)
        let selection = color("SelectionColor") ?? (TerminalTheme.isDark(bg)
            ? NSColor(srgbRed:0.19,green:0.34,blue:0.55,alpha:1)
            : NSColor(srgbRed:0.69,green:0.83,blue:1,alpha:1))
        let archived = raw["Font"].flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass:NSFont.self,from:$0) }
        let font = archived.flatMap { $0.isFixedPitch ? $0 : nil }
            ?? NSFont.monospacedSystemFont(ofSize:archived?.pointSize ?? 11,weight:.regular)
        var palette = SwiftTerm.Color.terminalAppColors
        for (index,key) in Self.ansi.enumerated() {
            guard let value = color(key) else { continue }
            func channel(_ n:CGFloat) -> UInt16 { UInt16((min(1,max(0,n))*65535).rounded()) }
            palette[index] = SwiftTerm.Color(red:channel(value.redComponent),green:channel(value.greenComponent),blue:channel(value.blueComponent))
        }
        return TerminalTheme(name:name,background:bg,foreground:fg,cursor:cursor,selection:selection,font:font,palette:palette)
    }
}

extension App {
    private var systemDark: Bool { NSApp.effectiveAppearance.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua }

    func refreshThemes(force:Bool = false) {
        let current = ProfileSet()
        if !force && profiles.hasSameProfiles(as:current) && lastDark == systemDark { return }
        profiles = current
        lastDark = systemDark
        themeMenu.removeAllItems()
        func add(_ key:String,_ label:String) {
            let item = themeMenu.addItem(withTitle:label,action:#selector(pickTheme(_:)),keyEquivalent:"")
            item.target = self
            item.representedObject = key
            item.image = profiles.resolve(key,dark:systemDark).sample()
        }
        add("","Follow Terminal Default · "+profiles.defaultName)
        add("termspace","TermSpace Dark")
        themeMenu.addItem(.separator())
        for name in profiles.names { add("terminal:"+name,name) }
        themeMenu.addItem(.separator())
        themeMenu.addItem(withTitle:"Reload Terminal Themes",action:#selector(reloadThemes),keyEquivalent:"").target = self
        let available = data.theme.flatMap { profiles.contains($0) ? $0 : nil }
        applyTheme(available)
    }
    @objc private func reloadThemes() { refreshThemes(force:true) }
    @objc private func pickTheme(_ sender:NSMenuItem) {
        if let key = sender.representedObject as? String { selectTheme(key.isEmpty ? nil : key) }
    }
    func selectTheme(_ choice:String?) {
        do {
            try store.update(&data) { $0.theme = choice }
            applyTheme(choice)
            sidebar.focus()
        } catch { report(error) }
    }
    private func applyTheme(_ choice:String?) {
        let style = profiles.resolve(choice,dark:systemDark)
        for item in themeMenu.items {
            item.state = item.representedObject as? String == (choice ?? "") ? .on : .off
        }
        currentFont = style.font
        sidebar.apply(style)
        if sidebar.connected != nil { sync() }
    }
}
