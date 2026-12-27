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
    private let padding:CGFloat = 14

    init() {
        let win = WorkspaceWindow(contentRect:NSRect(x:0,y:0,width:1180,height:752),
                           styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],
                           backing:.buffered,defer:false)
        super.init(window:win)
        win.minSize = NSSize(width:748,height:442)
        win.appearance = NSAppearance(named:.darkAqua)
        win.title = "TermSpace"
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.isReleasedWhenClosed = false
        win.isMovableByWindowBackground = false
        win.collectionBehavior = [.fullScreenPrimary]
        let bg = NSVisualEffectView()
        bg.material = .sidebar
        bg.state = .active
        bg.blendingMode = .withinWindow
        let root = NSView()
        win.backgroundColor = Console.paper
        win.contentView = root
        bg.material = .underWindowBackground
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
        body.spacing = 12
        body.translatesAutoresizingMaskIntoConstraints = false
        bg.addSubview(body)
        NSLayoutConstraint.activate([
            body.leadingAnchor.constraint(equalTo:bg.leadingAnchor,constant:padding),
            body.trailingAnchor.constraint(equalTo:bg.trailingAnchor,constant:-padding),
            body.topAnchor.constraint(equalTo:bg.topAnchor,constant:38),
            body.bottomAnchor.constraint(equalTo:bg.bottomAnchor,constant:-14)
        ])
        func append(_ view:NSView) {
            body.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo:body.widthAnchor).isActive = true
        }
        let brand = NSImageView(image:NSImage(systemSymbolName:"terminal.fill",accessibilityDescription:nil)!)
        brand.symbolConfiguration = .init(pointSize:21,weight:.medium)
        brand.contentTintColor = .mintInk
        let plus = make("+","plus","New Workspace  ⌘N")
        plus.dimensions(28,28)
        plus.fill(.mintInk,radius:9)
        plus.contentTintColor = .white
        append(row([brand,label("TermSpace",size:18,weight:.bold),NSView(),plus]))
        search.placeholderString = "Search workspaces"
        search.delegate = self
        search.controlSize = .large
        search.dimensions(nil,30)
        search.focusRingType = .none
        append(search)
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
        let line = NSBox()
        line.boxType = .separator
        append(line)
        let options = make("options","gearshape","Settings and Help")
        let theme = make("theme","paintpalette","Change Terminal Theme")
        theme.dimensions(26,24)
        options.dimensions(24,24)
        append(row([foot,NSView(),theme,options]))
        configurePanel()
        win.initialFirstResponder = nil
        if let screen = win.screen {
            let safe = screen.visibleFrame.insetBy(dx:15,dy:15)
            win.setContentSize(NSSize(width:min(1180,safe.width),height:min(752,safe.height)))
        }
        win.center()
    }
    @available(*, unavailable) required init?(coder:NSCoder) { fatalError() }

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
        window?.contentView?.layoutSubtreeIfNeeded()
        focus()
    }
    func focus() {
        guard connected != nil else { return }
        window?.makeFirstResponder(terminal)
    }
    func showSession(_ id:String?) {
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
        foot.textColor = error ? .systemRed : .secondaryLabelColor
    }
    func display(_ library:Library, sessions:[String:LiveSession]?, force:Bool = false) {
        let summary = sessions?.mapValues { "\($0.count)/\($0.zoomed)/\($0.ttys.count)" } ?? [:]
        let changed = library.items.map { [$0.id,$0.name,$0.path,$0.group,String($0.favorite)] } != state.items.map { [$0.id,$0.name,$0.path,$0.group,String($0.favorite)] }
        let redraw = force || changed || status != summary || library.selected != state.selected || library.collapsed != state.collapsed || known != (sessions != nil)
        status = summary
        state = library
        live = sessions ?? [:]
        known = sessions != nil
        guard redraw else { return }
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
            let group = CommandButton("  "+name+"   \(items.count)",icon:closed ? "chevron.right":"chevron.down") { [weak self] in self?.onAction("group",key) }
            group.alignment = .left
            group.font = .systemFont(ofSize:11,weight:.semibold)
            group.contentTintColor = .secondaryLabelColor
            group.dimensions(nil,25)
            group.lineBreakMode = .byTruncatingTail
            add(group)
            if closed { continue }
            for item in items {
                let id = item.id
                let selected = id == state.selected
                let info = live[id]
                let statusText = !known ? "Status unknown" : (info.map { "\($0.count) \($0.count == 1 ? "pane" : "panes") · " + (id == connected ? "Active" : "Background") } ?? "Click to open")
                let symbol = CommandButton("",icon: "circle.fill",tip:statusText) { [weak self] in self?.onAction("open",id) }
                symbol.contentTintColor = info != nil ? .mintInk : .tertiaryLabelColor
                symbol.image = symbol.image?.withSymbolConfiguration(.init(pointSize:8,weight:.medium))
                symbol.dimensions(14,24)
                let trigger = label(item.name,size:13,weight:selected ? .semibold : .medium)
                trigger.toolTip = item.path
                let detail = label(statusText,size:11,color:.secondaryLabelColor)
                let fields = NSStackView(views:[trigger,detail])
                fields.orientation = .vertical
                fields.alignment = .leading
                fields.spacing = 3
                fields.setHuggingPriority(.init(1),for:.horizontal)
                fields.setContentHuggingPriority(.init(1),for:.horizontal)
                let more = CommandButton("",icon:"ellipsis",tip:"More Actions") { [weak self] in self?.onAction("more",id) }
                more.dimensions(24,26)
                let line = WorkspaceRow(views:[symbol,fields,more])
                line.orientation = .horizontal
                line.alignment = .centerY
                line.spacing = 7
                line.open = { [weak self] in self?.onAction("open",id) }
                fields.widthAnchor.constraint(equalTo:line.widthAnchor,constant:-66).isActive = true
                trigger.widthAnchor.constraint(lessThanOrEqualTo:fields.widthAnchor).isActive = true
                line.dimensions(nil,52)
                line.edgeInsets = NSEdgeInsets(top:6,left:8,bottom:6,right:6)
                if selected { line.fill(.mintInk.withAlphaComponent(0.14),radius:10) }
                add(line)
            }
        }
    }
}
