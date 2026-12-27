import AppKit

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
    private let hint = label("Workspace",size:12,weight:.semibold)
    private var tools = [String:NSButton]()
    private var state = Library()
    private var status = [String:String]()
    private var live = [String:LiveSession]()
    private var known = false
    private let padding:CGFloat = 14

    init() {
        let win = NSWindow(contentRect:NSRect(x:0,y:0,width:264,height:642),
                           styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],
                           backing:.buffered,defer:false)
        super.init(window:win)
        win.minSize = NSSize(width:238,height:440)
        win.maxSize = NSSize(width:390,height:9999)
        win.title = "TermSpace"
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.isReleasedWhenClosed = false
        win.isMovableByWindowBackground = true
        win.collectionBehavior = [.fullScreenNone]
        let bg = NSVisualEffectView()
        bg.material = .sidebar
        bg.state = .active
        bg.blendingMode = .withinWindow
        win.contentView = bg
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
        let save = make("save","square.and.arrow.down","Save Current Layout")
        save.dimensions(24,22)
        append(row([hint,NSView(),save]))
        let actions = row([make("right","rectangle.split.2x1","Split Right  ⌘D"),
                           make("down","rectangle.split.1x2","Split Down  ⇧⌘D"),
                           make("zoom","arrow.up.left.and.arrow.down.right","Toggle Zoom  ⇧⌘↩")])
        actions.distribution = .fillEqually
        for v in actions.arrangedSubviews {
            v.dimensions(nil,36)
            v.fill(.labelColor.withAlphaComponent(0.065),radius:9)
        }
        append(actions)
        let dock = make("dock","sidebar.left","Dock Again")
        let options = make("options","gearshape","Settings and Help")
        [options,dock].forEach { $0.dimensions(22,22) }
        append(row([foot,NSView(),dock,options]))
        win.initialFirstResponder = nil
        win.center()
    }
    @available(*, unavailable) required init?(coder:NSCoder) { fatalError() }

    private func make(_ key:String,_ symbol:String,_ tip:String) -> NSButton {
        let button = CommandButton("",icon:symbol,tip:tip) { [weak self] in self?.onAction(key,nil) }
        button.image?.isTemplate = true
        button.contentTintColor = .labelColor
        tools[key] = button
        return button
    }
    func controlTextDidChange(_ obj:Notification) { rebuild() }
    func focusSearch() {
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
        let info = live[state.selected ?? ""]
        hint.stringValue = current?.name ?? "Pane Controls"
        hint.toolTip = current?.name
        for op in ["right","down","save","zoom","dock"] {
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
                let statusText = !known ? "Status unknown" : (info.map { "\($0.count) \($0.count == 1 ? "pane" : "panes") · " + ($0.ttys.isEmpty ? "Background" : "Connected") } ?? "Click to open")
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
