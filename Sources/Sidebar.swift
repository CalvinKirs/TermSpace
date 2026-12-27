import AppKit
import SwiftTerm

extension NSColor {
    static let mintInk = NSColor(name:nil) { appearance in
        appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
        ? NSColor(srgbRed:0.32,green:0.84,blue:0.72,alpha:1)
        : NSColor(srgbRed:0.02,green:0.43,blue:0.36,alpha:1)
    }
}

private final class TopClip:NSClipView {
    override var isFlipped:Bool { true }
}

private final class WorkspaceRow:NSStackView {
    var selected = false
    var green = false
    private var hovered = false { didSet { needsDisplay = true } }
    private var tracking:NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect:.zero,options:[.inVisibleRect,.activeInKeyWindow,.mouseEnteredAndExited],owner:self)
        addTrackingArea(area)
        tracking = area
    }
    override func mouseEntered(with event:NSEvent) { hovered = true }
    override func mouseExited(with event:NSEvent) { hovered = false }
    override func draw(_ dirtyRect:NSRect) {
        let box = bounds.insetBy(dx:0.5,dy:0.5)
        if !green {
            if selected || hovered {
                NSColor.ink(selected ? (hovered ? 0x3a3b3e : 0x323336) : 0x28292c).setFill()
                NSBezierPath(roundedRect:box,xRadius:7,yRadius:7).fill()
            }
            return
        }
        let path = NSBezierPath()
        path.move(to:.init(x:box.minX,y:box.minY))
        path.line(to:.init(x:box.maxX-11,y:box.minY))
        path.line(to:.init(x:box.maxX,y:box.minY+11))
        path.line(to:.init(x:box.maxX,y:box.maxY))
        path.line(to:.init(x:box.minX,y:box.maxY))
        path.close()
        if selected {
            NSGradient(starting:.ink(hovered ? 0x134a33 : 0x0b3a29),ending:.ink(0x0b1d19))!.draw(in:path,angle:0)
            NSColor.phosphor.withAlphaComponent(hovered ? 0.9 : 0.48).setStroke()
            path.stroke()
            NSColor.phosphor.setFill()
            NSRect(x:0,y:0,width:3,height:bounds.height).fill()
        } else if hovered {
            NSColor.phosphor.withAlphaComponent(0.08).setFill()
            path.fill()
        }
    }

    override func hitTest(_ point:NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        return hit is NSButton ? hit : self
    }
    var open: (() -> Void)?
    override func mouseDown(with event:NSEvent) { open?() }
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds,cursor:.pointingHand) }
}

private final class CommandButton: NSButton {
    let command: () -> Void
    init(_ title:String, icon:String? = nil, tip:String = "", _ command:@escaping () -> Void) {
        self.command = command
        super.init(frame:.zero)
        self.title = title
        font = .systemFont(ofSize:13,weight:.medium)
        if let icon {
            image = NSImage(systemSymbolName:icon,accessibilityDescription:tip)
            imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        }
        if !tip.isEmpty { toolTip = tip; setAccessibilityLabel(tip) }
        isBordered = false
        bezelStyle = .regularSquare
        target = self
        action = #selector(fire)
        setButtonType(.momentaryChange)
        focusRingType = .none
    }
    @available(*, unavailable) required init?(coder:NSCoder) { fatalError() }
    @objc private func fire() { command() }
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
    override func resetCursorRects() {
        if isEnabled { addCursorRect(bounds,cursor:.pointingHand) }
    }
}

private func label(_ text:String, size:CGFloat = 13, weight:NSFont.Weight = .regular,
                   color:NSColor = .labelColor) -> NSTextField {
    let item = NSTextField(labelWithString:text)
    item.font = .systemFont(ofSize:size,weight:weight)
    item.textColor = color
    item.lineBreakMode = .byTruncatingTail
    item.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
    return item
}

private func row(_ views:[NSView], spacing:CGFloat = 8) -> NSStackView {
    let stack = NSStackView(views:views)
    stack.orientation = .horizontal
    stack.alignment = .centerY
    stack.spacing = spacing
    return stack
}

private extension NSView {
    func dimensions(_ width:CGFloat? = nil,_ height:CGFloat? = nil) {
        if let width { widthAnchor.constraint(equalToConstant:width).isActive = true }
        if let height { heightAnchor.constraint(equalToConstant:height).isActive = true }
    }
    func fill(_ color:NSColor, radius:CGFloat) {
        wantsLayer = true
        layer?.cornerRadius = radius
        layer?.backgroundColor = color.cgColor
    }
}

final class Sidebar:NSWindowController, NSSearchFieldDelegate {
    var onAction: (String,String?) -> Void = {_,_ in}
    let search = NSSearchField()
    private let bg = SidebarLandscape()
    let cats = PixelCats()
    let rain = CodeRain()
    private let landscape = PhosphorLandscape()
    private let brand = SpaceMark()
    private let name = label("TermSpace",size:16,weight:.semibold,color:.ink(0xf1f2f4))
    private let indicator = NSImageView()
    private var green:Bool { state.phosphorSidebar == true }
    private var maps = [String:PaneMap]()
    private(set) var paneButtons = [PaneButton]()
    var onClosePane: (PaneTarget) -> Void = {_ in}
    private var selectingText = false
    private var activeLayout:Snapshot?
    private let searchBox = NSView()
    private let searchKey = label("⌘F",size:11,weight:.medium,color:.secondaryLabelColor)
    private let list = NSStackView()
    private let scroll = NSScrollView()
    private let foot = label("Disconnected",size:11,weight:.medium,color:.secondaryLabelColor)
    private let hint = label("Workspace",size:14,weight:.semibold)
    let terminal = Console()
    let placeholder = NSStackView()
    let panel = NSView()
    private var sidebarOffset: NSLayoutConstraint!
    private let badge = label("Local",size:11,weight:.medium,color:.secondaryLabelColor)
    private let details = label("",size:11,color:.secondaryLabelColor)
    var connected:String?
    var hiddenList = false
    private var tools = [String:NSButton]()
    private var state = Library()
    private var status = [String:String]()
    private var live = [String:LiveSession]()
    private var known = false
    private let padding:CGFloat = 12

    init() {
        let win = WorkspaceWindow(contentRect:NSRect(x:0,y:0,width:1180,height:752),
                           styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],
                           backing:.buffered,defer:false)
        super.init(window:win)
        win.shiftChanged = { [weak self] shift in
            guard let self, shift != self.selectingText else { return }
            self.selectingText = shift
            self.showControls()
        }
        win.minSize = NSSize(width:748,height:442)
        win.appearance = NSAppearance(named:.darkAqua)
        win.title = "TermSpace"
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.isReleasedWhenClosed = false
        win.isMovableByWindowBackground = false
        win.collectionBehavior = [.fullScreenPrimary]
        let root = NSView()
        win.backgroundColor = Console.paper
        win.contentView = root
        bg.wantsLayer = true
        bg.appearance = NSAppearance(named:.darkAqua)
        for v in [bg,panel] {
            v.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(v)
        }
        sidebarOffset = bg.leadingAnchor.constraint(equalTo:root.leadingAnchor)
        NSLayoutConstraint.activate([
            sidebarOffset,bg.widthAnchor.constraint(equalToConstant:226),
            bg.topAnchor.constraint(equalTo:root.topAnchor),
            bg.bottomAnchor.constraint(equalTo:root.bottomAnchor),
            panel.leadingAnchor.constraint(equalTo:bg.trailingAnchor),
            panel.topAnchor.constraint(equalTo:root.topAnchor),
            panel.bottomAnchor.constraint(equalTo:root.bottomAnchor),
            panel.trailingAnchor.constraint(equalTo:root.trailingAnchor)
        ])
        let body = NSStackView()
        body.orientation = .vertical
        body.alignment = .leading
        body.spacing = 14
        body.translatesAutoresizingMaskIntoConstraints = false
        landscape.wantsLayer = true
        landscape.isHidden = true
        bg.addSubview(rain)
        bg.addSubview(landscape)
        bg.addSubview(body)
        bg.addSubview(cats)
        NSLayoutConstraint.activate([
            body.leadingAnchor.constraint(equalTo:bg.leadingAnchor,constant:padding),
            body.trailingAnchor.constraint(equalTo:bg.trailingAnchor,constant:-padding),
            body.topAnchor.constraint(equalTo:bg.topAnchor,constant:37),
            body.bottomAnchor.constraint(equalTo:bg.bottomAnchor,constant:-13)
        ])
        func append(_ view:NSView) {
            body.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo:body.widthAnchor).isActive = true
        }
        brand.dimensions(29,29)
        let plus = make("+","plus","New Workspace  ⌘N")
        plus.dimensions(29,29)
        let heading = row([brand,name,NSView(),plus],spacing:9)
        heading.edgeInsets = .init(top:0,left:3,bottom:0,right:3)
        append(heading)
        search.placeholderString = "Search workspaces"
        search.delegate = self
        search.controlSize = .regular
        search.focusRingType = .none
        search.isBordered = false
        search.isBezeled = false
        search.drawsBackground = false
        searchBox.dimensions(nil,33)
        searchBox.wantsLayer = true
        searchBox.layer?.borderWidth = 1
        for v in [search,searchKey] {
            searchBox.addSubview(v)
            v.translatesAutoresizingMaskIntoConstraints = false
        }
        NSLayoutConstraint.activate([
            search.leadingAnchor.constraint(equalTo:searchBox.leadingAnchor,constant:6),
            search.trailingAnchor.constraint(equalTo:searchBox.trailingAnchor,constant:-5),
            search.centerYAnchor.constraint(equalTo:searchBox.centerYAnchor),
            searchKey.trailingAnchor.constraint(equalTo:searchBox.trailingAnchor,constant:-10),
            searchKey.centerYAnchor.constraint(equalTo:searchBox.centerYAnchor)
        ])
        append(searchBox)
        scroll.contentView = TopClip()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.setContentHuggingPriority(.defaultLow, for:.vertical)
        list.orientation = .vertical
        list.alignment = .leading
        list.spacing = 5
        list.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = list
        list.widthAnchor.constraint(equalTo:scroll.contentView.widthAnchor).isActive = true
        list.topAnchor.constraint(equalTo:scroll.contentView.topAnchor).isActive = true
        list.leadingAnchor.constraint(equalTo:scroll.contentView.leadingAnchor).isActive = true
        append(scroll)
        list.postsFrameChangedNotifications = true
        scroll.postsFrameChangedNotifications = true
        for view in [list,scroll] {
            NotificationCenter.default.addObserver(self,selector:#selector(fitLandscape),name:NSView.frameDidChangeNotification,object:view)
        }
        let line = NSBox()
        line.boxType = .separator
        append(line)
        let options = make("options","gearshape","Settings and Help")
        let theme = make("theme","paintpalette","Change Terminal Theme")
        theme.dimensions(29,27)
        options.dimensions(29,27)
        indicator.dimensions(14,16)
        styleSidebar()
        let controls = row([indicator,foot,NSView(),theme,options],spacing:6)
        controls.edgeInsets = .init(top:0,left:5,bottom:0,right:0)
        append(controls)
        configurePanel()
        win.initialFirstResponder = nil
        if let screen = win.screen {
            let safe = screen.visibleFrame.insetBy(dx:15,dy:15)
            win.setContentSize(NSSize(width:min(1180,safe.width),height:min(752,safe.height)))
        }
        win.center()
    }
    @available(*, unavailable) required init?(coder:NSCoder) { fatalError() }

    private func styleSidebar() {
        bg.green = green
        brand.green = green
        tools["+"]?.fill(.ink(green ? 0x142821 : 0x303134),radius:8)
        tools["+"]?.contentTintColor = green ? .phosphor : .ink(0xf4f4f2)
        search.font = green ? .monospacedSystemFont(ofSize:11.5,weight:.regular) : .systemFont(ofSize:12)
        search.textColor = .ink(0xefefef)
        searchKey.textColor = green ? .ink(0x7eac99) : .ink(0x95969a)
        searchBox.fill(.ink(green ? 0x0e1b19 : 0x252628),radius:green ? 5 : 7)
        searchBox.layer?.borderColor = NSColor.ink(green ? 0x27413b : 0x37383b).cgColor
        indicator.image = NSImage(systemSymbolName:green ? "waveform" : "circle.fill",accessibilityDescription:nil)
        indicator.symbolConfiguration = .init(pointSize:green ? 12 : 7,weight:.semibold)
        indicator.contentTintColor = green ? .phosphor : .amber
        foot.font = green ? .monospacedSystemFont(ofSize:11,weight:.medium) : .systemFont(ofSize:12,weight:.medium)
        for key in ["theme","options"] {
            tools[key]?.contentTintColor = green ? .ink(0xb0d6c6) : .ink(0xc0c1c6)
            tools[key]?.fill(green ? .ink(0x122421) : .clear,radius:5)
        }
    }

    private var headerInset:NSLayoutConstraint!
    private func configurePanel() {
        let divider = NSBox()
        divider.boxType = .separator
        let sep = NSBox()
        sep.boxType = .separator
        let header = row([make("toggle","sidebar.left","Toggle Sidebar  ⌘B"),hint,NSView(),
                          make("right","rectangle.split.2x1","Split Right  ⌘D"),
                          make("down","rectangle.split.1x2","Split Down  ⇧⌘D"),
                          make("zoom","arrow.up.left.and.arrow.down.right","Toggle Zoom  ⇧⌘↩"),
                          make("save","square.and.arrow.down","Save Layout  ⌘S")],spacing:9)
        for key in ["toggle","right","down","zoom","save"] {
            let caption = ["right":"Right","down":"Down"][key]
            if let caption {
                let button = tools[key]!
                button.imagePosition = .imageLeading
                button.imageHugsTitle = true
                button.title = " "+caption
                button.font = .systemFont(ofSize:12,weight:.medium)
            }
            tools[key]?.dimensions(caption == nil ? 32 : 68,29)
            tools[key]?.fill(NSColor.white.withAlphaComponent(0.065),radius:7)
        }
        let guide = label("Drag dividers to resize    ·    Double-click to zoom",size:11,color:.secondaryLabelColor)
        guide.setContentCompressionResistancePriority(.init(240),for:.horizontal)
        let footer = row([badge,guide,NSView(),details],spacing:16)
        let reopen = CommandButton("Open Workspace") { [weak self] in self?.onAction("reopen",nil) }
        reopen.dimensions(148,38)
        reopen.fill(.mintInk.withAlphaComponent(0.16),radius:9)
        let emblem = NSImageView(image:NSImage(systemSymbolName:"terminal",accessibilityDescription:nil)!)
        emblem.symbolConfiguration = .init(pointSize:36,weight:.regular)
        emblem.contentTintColor = .mintInk
        placeholder.orientation = .vertical
        placeholder.spacing = 18
        [emblem,label("TermSpace",size:22,weight:.semibold),reopen].forEach{placeholder.addArrangedSubview($0)}
        for v in [header,divider,terminal,sep,footer,placeholder] {
            v.translatesAutoresizingMaskIntoConstraints = false
            panel.addSubview(v)
        }
        headerInset = header.leadingAnchor.constraint(equalTo:panel.leadingAnchor,constant:16)
        NSLayoutConstraint.activate([
            headerInset,header.trailingAnchor.constraint(equalTo:panel.trailingAnchor,constant:-14),
            header.topAnchor.constraint(equalTo:panel.topAnchor),header.heightAnchor.constraint(equalToConstant:50),
            divider.topAnchor.constraint(equalTo:header.bottomAnchor),
            divider.leadingAnchor.constraint(equalTo:panel.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo:panel.trailingAnchor),
            terminal.topAnchor.constraint(equalTo:divider.bottomAnchor,constant:10),
            terminal.leadingAnchor.constraint(equalTo:panel.leadingAnchor,constant:12),
            terminal.trailingAnchor.constraint(equalTo:panel.trailingAnchor,constant:-10),
            terminal.bottomAnchor.constraint(equalTo:sep.topAnchor,constant:-6),
            sep.leadingAnchor.constraint(equalTo:panel.leadingAnchor),sep.trailingAnchor.constraint(equalTo:panel.trailingAnchor),
            footer.topAnchor.constraint(equalTo:sep.bottomAnchor),footer.bottomAnchor.constraint(equalTo:panel.bottomAnchor),
            footer.heightAnchor.constraint(equalToConstant:28),
            footer.leadingAnchor.constraint(equalTo:panel.leadingAnchor,constant:14),
            footer.trailingAnchor.constraint(equalTo:panel.trailingAnchor,constant:-14),
            placeholder.centerXAnchor.constraint(equalTo:panel.centerXAnchor),
            placeholder.centerYAnchor.constraint(equalTo:panel.centerYAnchor)
        ])
        terminal.isHidden = true
    }
    func apply(_ style:TerminalTheme) {
        window?.appearance = NSAppearance(named:style.dark ? .darkAqua : .aqua)
        window?.backgroundColor = style.background
        terminal.installColors(style.palette)
        terminal.nativeForegroundColor = style.foreground
        terminal.nativeBackgroundColor = style.background
        terminal.selectedTextBackgroundColor = style.selection
        terminal.selectedTextForegroundColor = TerminalTheme.isDark(style.selection) ? .white : .black
        terminal.caretColor = style.cursor
        terminal.caretTextColor = style.background
        if terminal.font != style.font { terminal.font = style.font }
        terminal.minimumContrastRatio = 3
        terminal.requestRedraw()
        tools["theme"]?.toolTip = "Change Terminal Theme · " + style.name
        for key in ["toggle","right","down","zoom","save"] {
            tools[key]?.fill((style.dark ? NSColor.white : NSColor.black).withAlphaComponent(0.075),radius:7)
        }
        window?.contentView?.layoutSubtreeIfNeeded()
        rebuild()
    }
    func toggle() {
        hiddenList.toggle()
        sidebarOffset.constant = hiddenList ? -226 : 0
        headerInset.constant = hiddenList ? 87 : 16
        fitLandscape()
        window?.contentView?.layoutSubtreeIfNeeded()
        focus()
    }
    func focus() {
        guard connected != nil else { return }
        window?.makeFirstResponder(terminal)
    }
    @objc private func fitLandscape() {
        let free = max(0,scroll.bounds.height-list.bounds.height)
        let hidden = hiddenList || free < 112
        cats.isHidden = hidden || green || state.hideCats == true
        rain.isHidden = hidden || !green
        landscape.isHidden = rain.isHidden
        guard !hidden else { return }
        let bottom = ceil(scroll.convert(scroll.bounds,to:bg).minY)
        let space = floor(free)-8
        if green {
            landscape.frame = NSRect(x:0,y:bottom,width:226,height:min(330,space))
            rain.frame = NSRect(x:0,y:bottom+landscape.horizon,width:226,height:space-landscape.horizon)
        } else {
            cats.frame = NSRect(x:0,y:bottom,width:226,height:min(178,space))
        }
    }
    private func showControls() {
        for button in paneButtons {
            button.alphaValue = selectingText ? 0 : 1
            button.nameButton?.alphaValue = button.alphaValue
        }
    }
    func clearPaneTargets() {
        paneButtons.forEach { $0.nameButton?.removeFromSuperview(); $0.removeFromSuperview() }
        paneButtons = []
    }
    func updatePanes(_ panes:[PaneTarget],layout:Snapshot,for id:String) {
        guard connected == id else { return }
        activeLayout = layout
        maps[id]?.snapshot = layout
        if paneButtons.map({ $0.pane }) != panes {
            clearPaneTargets()
            paneButtons = panes.map { pane in
                let button = PaneButton(pane) { [weak self] in self?.onClosePane($0) }
                button.rename = terminal.onRenamePane
                terminal.addSubview(button,positioned:.above,relativeTo:nil)
                return button
            }
        }
        paneButtons.forEach { $0.place(in:terminal) }
        showControls()
    }
    func showSession(_ id:String?) {
        if id != connected { clearPaneTargets(); activeLayout = nil }
        connected = id
        terminal.isHidden = id == nil
        placeholder.isHidden = id != nil
        window?.contentView?.layoutSubtreeIfNeeded()
        if id != nil { focus() }
    }
    func dimensionsChanged(_ cols:Int,_ rows:Int) {
        details.stringValue = "\(cols) × \(rows)"
    }
    private func make(_ key:String,_ symbol:String,_ tip:String) -> NSButton {
        let button = CommandButton("",icon:symbol,tip:tip) { [weak self] in self?.onAction(key,nil) }
        button.image?.isTemplate = true
        button.contentTintColor = .labelColor
        tools[key] = button
        return button
    }
    func controlTextDidChange(_ obj:Notification) { rebuild() }
    func focusSearch() {
        if hiddenList { toggle() }
        NSApp.activate(ignoringOtherApps:true)
        window?.makeKeyAndOrderFront(nil)
        search.selectText(nil)
    }
    func message(_ text:String, error:Bool = false) {
        foot.stringValue = text
        foot.toolTip = text
        foot.textColor = error ? .systemRed : .ink(green ? 0xa4eaca : 0xbbbcc0)
    }
    func display(_ library:Library, sessions:[String:LiveSession]?, force:Bool = false) {
        let summary = sessions?.mapValues { "\($0.count)/\($0.zoomed)/\($0.ttys.count)" } ?? [:]
        let changed = library.items.map { [$0.id,$0.name,$0.path,$0.group,String($0.favorite)] } != state.items.map { [$0.id,$0.name,$0.path,$0.group,String($0.favorite)] }
        let styleChanged = green != (library.phosphorSidebar == true)
        let redraw = styleChanged || force || changed || status != summary || library.selected != state.selected || library.collapsed != state.collapsed || known != (sessions != nil)
        status = summary
        state = library
        fitLandscape()
        live = sessions ?? [:]
        known = sessions != nil
        guard redraw else { return }
        if styleChanged { styleSidebar() }
        indicator.contentTintColor = live.isEmpty ? .tertiaryLabelColor : (green ? .phosphor : .amber)
        let current = state.items.first { $0.id == state.selected }
        let info = live[connected ?? ""]
        badge.stringValue = info.map { $0.zoomed ? "Zoomed" : "\($0.count) \($0.count == 1 ? "pane" : "panes")" } ?? "Disconnected"
        badge.textColor = info == nil ? .secondaryLabelColor : .mintInk
        hint.stringValue = current?.name ?? "Pane Controls"
        hint.toolTip = current?.path
        for op in ["right","down","save","zoom"] {
            tools[op]?.isEnabled = !(info?.ttys.isEmpty ?? true)
        }
        tools["zoom"]?.isEnabled = (info?.count ?? 0) > 1 && info?.ttys.isEmpty == false
        tools["zoom"]?.image = NSImage(systemSymbolName:info?.zoomed == true ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",accessibilityDescription:"Toggle Zoom")
        message(known ? "\(live.count) running" : "Status unknown")
        rebuild()
    }
    private func add(_ view:NSView) {
        list.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo:list.widthAnchor).isActive = true
    }
    private func rebuild() {
        maps.removeAll(keepingCapacity:true)
        searchKey.isHidden = !search.stringValue.isEmpty
        for v in list.arrangedSubviews { list.removeArrangedSubview(v); v.removeFromSuperview() }
        let filter = search.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        let shown = state.items.filter { filter.isEmpty || [$0.name,$0.group,$0.path].joined(separator:" ").localizedCaseInsensitiveContains(filter) }
        if shown.isEmpty {
            let empty = filter.isEmpty
            let spacer = NSView()
            spacer.dimensions(nil,22)
            add(spacer)
            let title = label(empty ? "No workspaces yet" : "No matches",size:14,weight:.semibold)
            title.alignment = .center
            add(title)
            if empty {
                let text = label("Choose a folder to open.",size:12,color:.secondaryLabelColor)
                text.alignment = .center
                add(text)
                let gap = NSView()
                gap.dimensions(nil,6)
                add(gap)
                let start = CommandButton("+ New Workspace"){[weak self] in self?.onAction("+",nil)}
                start.contentTintColor = .mintInk
                start.fill(.mintInk.withAlphaComponent(0.11),radius:9)
                start.dimensions(nil,36)
                add(start)
            }
            return
        }
        let groups = Dictionary(grouping:shown) { $0.favorite ? "★" : "g"+$0.group }
        for key in groups.keys.sorted(by:{ $0 != $1 && ($0 == "★" || ($1 != "★" && $0 < $1)) }) {
            guard let items = groups[key] else { continue }
            let closed = filter.isEmpty && state.collapsed.contains(key)
            let name = key == "★" ? "Favorites" : (key == "g" ? "Workspaces" : String(key.dropFirst()))
            let group = CommandButton("  "+(green ? name.uppercased() : name)+"   \(items.count)",icon:closed ? "chevron.right":"chevron.down") { [weak self] in self?.onAction("group",key) }
            group.alignment = .left
            group.font = green ? .monospacedSystemFont(ofSize:11,weight:.semibold) : .systemFont(ofSize:12,weight:.medium)
            group.contentTintColor = .ink(green ? 0x8bb0a4 : 0xa4a5aa)
            group.dimensions(nil,25)
            group.lineBreakMode = .byTruncatingTail
            add(group)
            if closed { continue }
            for item in items {
                let id = item.id
                let selected = id == state.selected
                let info = live[id]
                let statusText = !known ? "Status unknown" : (info.map { "\($0.count) \($0.count == 1 ? "pane" : "panes") · " + (id == connected ? "Active" : "Background") } ?? "Click to open")
                let symbol = PaneMap()
                symbol.dimensions(32,27)
                symbol.green = green
                symbol.selected = selected
                symbol.snapshot = id == connected ? (activeLayout ?? item.snapshot) : item.snapshot
                maps[id] = symbol
                let trigger = label(item.name,size:13,weight:selected ? .semibold : .medium,color:selected ? .white : .ink(0xd4d5d7))
                if green { trigger.font = .monospacedSystemFont(ofSize:13,weight:.semibold) }
                trigger.toolTip = item.path
                let detail = label(statusText,size:11,color:selected ? .phosphor : .ink(0x84aa9e))
                if green { detail.font = .monospacedSystemFont(ofSize:10.5,weight:.regular) }
                else { detail.textColor = .ink(selected ? 0xc1c2c4 : 0x9d9ea4) }
                detail.toolTip = statusText
                let fields = NSStackView(views:[trigger,detail])
                fields.orientation = .vertical
                fields.alignment = .leading
                fields.spacing = 3
                fields.setHuggingPriority(.init(1),for:.horizontal)
                fields.setContentHuggingPriority(.init(1),for:.horizontal)
                let more = CommandButton("",icon:"ellipsis",tip:"More Actions") { [weak self] in self?.onAction("more",id) }
                more.dimensions(22,26)
                more.contentTintColor = green ? (selected ? .phosphor : .ink(0x9abaa9)) : .ink(0xb5b6ba)
                let line = WorkspaceRow(views:[symbol,fields,more])
                line.orientation = .horizontal
                line.alignment = .centerY
                line.spacing = 9
                line.green = green
                line.selected = selected
                line.toolTip = item.path
                line.open = { [weak self] in self?.onAction("open",id) }
                fields.widthAnchor.constraint(equalTo:line.widthAnchor,constant:-88).isActive = true
                trigger.widthAnchor.constraint(lessThanOrEqualTo:fields.widthAnchor).isActive = true
                detail.widthAnchor.constraint(lessThanOrEqualTo:fields.widthAnchor).isActive = true
                line.dimensions(nil,green ? 58 : 52)
                line.edgeInsets = NSEdgeInsets(top:6,left:10,bottom:6,right:6)
                add(line)
            }
        }
    }
}
