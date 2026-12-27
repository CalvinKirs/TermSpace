import AppKit
import SwiftTerm

@main struct EmbeddedChecks {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        app.finishLaunching()
        let fake = ProfileSet(preferences:["Default Window Settings":"Lab",
            "Window Settings":["Lab":["BackgroundColor":try NSKeyedArchiver.archivedData(withRootObject:NSColor.white,requiringSecureCoding:true)],
                               "Basic":[:]]])
        precondition(fake.defaultName == "Lab")
        precondition(!fake.resolve(nil, dark:true).dark)
        precondition(fake.resolve("terminal:Basic",dark:true).dark)
        precondition(!fake.resolve("terminal:Basic",dark:false).dark)
        precondition(fake.resolve("terminal:removed",dark:true).name == "Lab")
        precondition(fake.resolve("termspace",dark:false).dark)
        print("PASS Default, appearance, removed profile and fallback")
        let token = UUID().uuidString
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tests-"+token)
        let engine = Engine(socket:"ts-test-"+token,config:FileManager.default.currentDirectoryPath+"/Resources/tmux.conf")
        func command(_ args:String...) -> String {
            let task = Process(), out = Pipe()
            task.executableURL = URL(fileURLWithPath:"/usr/bin/env")
            task.arguments = ["tmux","-L",engine.socket]+args
            task.standardOutput = out
            try! task.run()
            let result=out.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            return String(decoding:result,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
        }
        defer {
            _ = command("kill-server")
            try? FileManager.default.removeItem(at:directory)
        }
        let store = Store(folder:directory)
        let a = Space(name:"Development",path:directory.path)
        let b = Space(name:"Sandbox",path:directory.path)
        try store.save(Library(items:[a,b],selected:a.id))
        let ui = App(engine:engine,store:store)
        ui.launch()
        let win = ui.sidebar.window!
        let term = ui.sidebar.terminal
        func wait(_ seconds:Double = 0.18) {
            let end = Date(timeIntervalSinceNow:seconds)
            while Date() < end {
                if let e = app.nextEvent(matching:.any,until:end,inMode:.default,dequeue:true) { app.sendEvent(e) }
                app.updateWindows()
            }
        }
        func check(_ condition:@autoclosure () throws -> Bool,_ name:String) throws {
            let until = Date(timeIntervalSinceNow:6)
            while Date() < until {
                if (try? condition()) == true { print("PASS",name); return }
                wait(0.06)
            }
            throw NSError(domain:name,code:1)
        }
        func picture(_ tag:String) throws {
            wait(0.75)
            print("App window visible",win.occlusionState.contains(.visible),win.isVisible)
            let lines = term.visibleRowsText(0..<term.terminalDimensions.rows)
            precondition(lines.contains(where:{$0.contains("│")}))
            let v=win.contentView!
            let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(v.bounds.width*2),pixelsHigh:Int(v.bounds.height*2),bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
            rep.size = v.bounds.size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:rep)!
            win.backgroundColor.setFill()
            NSRect(origin:.zero,size:v.bounds.size).fill()
            v.displayIgnoringOpacity(v.bounds,in:NSGraphicsContext.current!)
            // SwiftTerm leaves empty cells transparent over its backing layer.
            let backing = term.convert(term.bounds,to:v)
            term.nativeBackgroundColor.setFill()
            backing.fill(using:.destinationOver)
            NSGraphicsContext.restoreGraphicsState()
            try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/\(tag).png"))
        }
        defer { ui.shutdown(); win.orderOut(nil) }
        try check(engine.clientSession(pid:term.process.shellPid) == a.id,"Embedded PTY attached")
        // A PTY can attach before login-shell initialization finishes.
        try check(term.visibleRowsText(0..<term.terminalDimensions.rows).contains { !$0.trimmingCharacters(in:.whitespaces).isEmpty },"Shell prompt visible")
        wait(0.15)
        let pid=command("display-message","-p","#{pane_pid}")
        term.send(txt:"printf 'UTF-8 🚀 %d\\n' 2468\r")
        try check(term.visibleRowsText(0..<term.terminalDimensions.rows).joined().contains("UTF-8 🚀 2468"),"UTF-8 shell round trip")
        let w = term.frame.width
        let cats = ui.sidebar.cats
        let rain = ui.sidebar.rain
        try check(rain.isHidden && !rain.running,"New workspaces default to Graphite without rain")
        try check(!cats.isHidden && cats.frame.height >= 104,"Graphite has space for the cats")
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let point = cats.convert(cats.centers[1],to:nil)
            try check(win.contentView?.hitTest(point) === cats,"Middle cat is clickable")
            for type in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
                win.sendEvent(NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                    windowNumber:win.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!)
            }
            try check(cats.rolls[1] == cats.tick && win.firstResponder === term,"Cat rolls without taking keyboard focus")
        } else {
            try check(!cats.running,"Reduce Motion stops the cat animation")
        }
        ui.handle("cats")
        try check(try store.load().hideCats == true && cats.isHidden && !cats.running,"Cat preference saves and stops animation")
        ui.handle("cats")
        try check(!cats.isHidden && term.frame.width == w,"Showing cats preserves terminal width")
        var crowded = ui.data
        for i in 1...20 { crowded.items.append(Space(name:"Item \(i)",path:directory.path)) }
        ui.sidebar.display(crowded,sessions:ui.live)
        try check(cats.isHidden && !cats.running,"Cats yield to a full list")
        ui.sidebar.display(ui.data,sessions:ui.live)
        try check(!cats.isHidden,"Cats return when space is available")
        ui.handle("toggle")
        wait(0.35)
        try check(cats.isHidden && !cats.running,"Collapsed sidebar pauses cats")
        try check(term.frame.width > w && win.firstResponder === term,"Sidebar collapse and focus")
        ui.handle("toggle")
        wait(0.35)
        try check(abs(term.frame.width-w)<2,"Sidebar expansion")
        func key(_ code:UInt16,_ flags:NSEvent.ModifierFlags,_ characters:String) -> Bool {
            let event=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:win.windowNumber,context:nil,characters:characters,charactersIgnoringModifiers:characters,isARepeat:false,keyCode:code)!
            return win.performKeyEquivalent(with:event)
        }
        try check(key(2,[.command],"d"),"Command D")
        try check(key(2,[.command,.shift],"D"),"Command Shift D")
        try check(engine.sessions()[a.id]?.count == 3,"Nested splits")
        wait(0.65)
        for (j, p) in command("list-panes","-F","#{pane_id}").components(separatedBy:"\n").enumerated() {
            let demo=["printf 'UTF-8 🚀 %d\\n' 2468","uname -m","tmux -V"][j]
            _ = command("send-keys","-t",p,"-l","PS1='%F{cyan}local%f %F{green}❯%f '; clear")
            _ = command("send-keys","-t",p,"Enter")
            _ = command("send-keys","-t",p,"-l",demo)
            _ = command("send-keys","-t",p,"Enter")
        }
        try check(term.visibleRowsText(0..<term.terminalDimensions.rows).joined().contains("├"),"SwiftTerm renders a split junction")
        try picture("embedded")
        let layout = try engine.snapshot(a.id)
        func mouse(_ type:NSEvent.EventType, x:CGFloat, y:CGFloat, clicks:Int=1) {
            let pt=term.convert(NSPoint(x:x,y:y),to:nil)
            let event=NSEvent.mouseEvent(with:type,location:pt,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                windowNumber:win.windowNumber,context:nil,eventNumber:0,clickCount:clicks,pressure:1)!
            switch type {
            case .leftMouseDown: term.mouseDown(with:event)
            case .leftMouseUp: term.mouseUp(with:event)
            default: term.mouseDragged(with:event)
            }
            wait(0.02)
        }
        func targetsVisible(_ count:Int) -> Bool {
            let buttons = ui.sidebar.paneButtons
            guard buttons.count == count else { return false }
            return buttons.allSatisfy { button in
                let center = button.convert(NSPoint(x:button.bounds.midX,y:button.bounds.midY),to:nil)
                return !button.isHidden && win.contentView?.hitTest(center) === button
            }
        }
        try check(targetsVisible(3),"Three clickable pane controls")
        let originalTheme = ui.data.theme
        for green in [true,false,true] {
            ui.handle("sidebarStyle")
            try check(rain.isHidden != green && (green || !rain.running),"Rain only plays on Phosphor")
            try check(cats.isHidden == green && (!green || !cats.running),"Cats only play on Graphite")
            try check(store.load().phosphorSidebar == green && ui.data.theme == originalTheme,"Sidebar style saved independently")
            try check(targetsVisible(3) && term.frame.width == w,"Sidebar style preserves pane geometry")
        }
        try check(rain.bounds.height > 0 && rain.hitTest(.zero) == nil,"Rain leaves mouse input alone")
        func rainFrame() -> Data? {
            guard let rep = rain.bitmapImageRepForCachingDisplay(in:rain.bounds) else { return nil }
            rain.cacheDisplay(in:rain.bounds,to:rep)
            return rep.representation(using:.png,properties:[:])
        }
        let firstFrame = rainFrame()
        for _ in 0..<5 { rain.advance() }
        let nextFrame = rainFrame()
        try check(firstFrame != nil && nextFrame != nil && firstFrame != nextFrame,"Phosphor renders distinct rain frames")
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            try check(!rain.running,"Reduce Motion pauses rain")
        } else if win.occlusionState.contains(.visible) {
            let start = rain.tick
            try check(rain.tick > start,"Visible Phosphor advances")
        }
        ui.handle("toggle")
        try check(!rain.running && rain.isHidden,"Collapsed sidebar pauses rain")
        ui.handle("toggle")
        try check(!rain.isHidden && term.frame.width == w,"Phosphor returns after expanding")
        crowded.phosphorSidebar = true
        ui.sidebar.display(crowded,sessions:ui.live)
        try check(rain.isHidden && !rain.running,"Rain yields to a crowded list")
        ui.sidebar.display(ui.data,sessions:ui.live)
        try check(!rain.isHidden && targetsVisible(3),"Rain resumes without covering pane controls")
        wait(0.35)
        let x0=CGFloat(Int(command("list-panes","-F","#{pane_width}").components(separatedBy:"\n")[0])!)
        let cw = term.frame.width / CGFloat(term.terminalDimensions.cols)
        let edge = (x0+0.3)*cw
        mouse(.leftMouseDown,x:edge,y:90)
        mouse(.leftMouseDragged,x:edge+cw*12,y:90)
        mouse(.leftMouseUp,x:edge+cw*12,y:90)
        try check(try engine.snapshot(a.id) != layout,"Mouse divider drag")
        for zoom in [true,false] {
            wait(0.65)
            for click in 1...2 {
                mouse(.leftMouseDown,x:70,y:120,clicks:click)
                mouse(.leftMouseUp,x:70,y:120,clicks:click)
            }
            try check(engine.sessions()[a.id]?.zoomed == zoom,"Double click zoom = \(zoom)")
            try check(targetsVisible(zoom ? 1 : 3),"Close buttons follow zoom")
        }
        let panes=command("list-panes","-F","#{pane_height}").components(separatedBy:"\n")
        let ch=term.frame.height/CGFloat(term.terminalDimensions.rows)
        let splitY=term.frame.height-(CGFloat(Int(panes[1])!)+0.3)*ch
        let right=term.frame.width-65
        mouse(.leftMouseDown,x:right,y:splitY)
        mouse(.leftMouseDragged,x:right,y:splitY+ch*4)
        mouse(.leftMouseUp,x:right,y:splitY+ch*4)
        try check(command("list-panes","-F","#{pane_height}").components(separatedBy:"\n")[1] != panes[1],"Horizontal divider drag")
        try picture("resized")
        let allPIDs = command("list-panes","-t",a.id,"-F","#{pane_pid}")
        let appPID = term.process.shellPid
        let original = ui.profiles.defaultName
        print("Terminal profiles",ui.profiles.names.count,original)
        precondition(ui.themeMenu.items.contains(where:{$0.state == .on && $0.title.contains(original)}))
        func clickEvent(_ kind:NSEvent.EventType, _ flags:NSEvent.ModifierFlags = []) -> NSEvent {
            NSEvent.mouseEvent(with:kind,location:term.convert(NSPoint(x:85,y:145),to:nil),
                modifierFlags:flags,timestamp:ProcessInfo.processInfo.systemUptime,
                windowNumber:win.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
        }
        let event = clickEvent(.rightMouseDown)
        precondition(term.menu(for:clickEvent(.rightMouseDown,.option)) == nil)
        @MainActor final class TrackedMenu { var value:NSMenu? }
        for click in [event,clickEvent(.leftMouseDown,.control)] {
            let tracked = TrackedMenu()
            let observer = NotificationCenter.default.addObserver(forName:NSMenu.didBeginTrackingNotification,
                object:nil,queue:.main) { note in
                MainActor.assumeIsolated {
                    guard let menu = note.object as? NSMenu, menu.item(withTitle:"Terminal Themes") != nil else { return }
                    tracked.value = menu
                    RunLoop.main.perform(inModes:[.eventTracking]) { menu.cancelTracking() }
                }
            }
            win.sendEvent(click)
            NotificationCenter.default.removeObserver(observer)
            guard let menu = tracked.value else { throw NSError(domain:"Context menu did not open",code:1) }
            precondition(menu.items.filter { ($0.representedObject as? String)?.hasPrefix("terminal:") == true }.count == ui.profiles.names.count)
            precondition(menu.items.filter { $0.state == .on }.count == 1)
            precondition(["Copy","Paste","Split Right","Split Down"].allSatisfy { menu.item(withTitle:$0) != nil })
            print("PASS Context menu tracking",click.type.rawValue)
        }
        let activePane = try engine.inspect(a.id).activeID
        let otherPane = ui.sidebar.paneButtons.first { $0.pane.id != activePane }!
        let box = otherPane.paneRect(in:term)
        let location = term.convert(NSPoint(x:box.midX,y:box.midY),to:nil)
        let rightClick = NSEvent.mouseEvent(with:.rightMouseDown,location:location,modifierFlags:[],
            timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:win.windowNumber,context:nil,eventNumber:2,clickCount:1,pressure:1)!
        let renameMenu = term.menu(for:rightClick)!
        ui.promptPaneName = { _ in "API Logs" }
        renameMenu.performActionForItem(at:renameMenu.indexOfItem(withTitle:"Rename Pane…"))
        try check(ui.sidebar.paneButtons.contains { $0.pane.id == otherPane.pane.id && $0.nameButton?.title == "API Logs" },"Rename the clicked inactive pane")
        try check(engine.inspect(a.id).activeID == activePane && win.firstResponder === term,"Rename preserves input focus")
        ui.promptPaneName = { _ in "Shell" }
        try check(key(15,[.command,.shift],"R"),"Rename shortcut")
        try check(ui.sidebar.paneButtons.contains { $0.pane.id == activePane && $0.nameButton?.title == "Shell" },"Active pane renamed")
        let chip = ui.sidebar.paneButtons.first { $0.pane.id == activePane }!.nameButton!
        for shift in [true,false] {
            let change = NSEvent.keyEvent(with:.flagsChanged,location:.zero,modifierFlags:shift ? [.shift] : [],
                timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:win.windowNumber,context:nil,
                characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:56)!
            win.sendEvent(change)
            let alpha:CGFloat = shift ? 0 : 1
            try check(chip.alphaValue == alpha && ui.sidebar.paneButtons.allSatisfy { $0.alphaValue == alpha },"Shift temporarily reveals text under controls")
        }
        ui.promptPaneName = { current in precondition(current == "Shell"); return nil }
        chip.performClick(nil)
        try check(chip.superview === term,"Cancel rename")
        ui.promptPaneName = { _ in "" }
        chip.performClick(nil)
        try check(chip.superview == nil,"Clear pane name")
        for name in ui.profiles.names {
            let key = "terminal:"+name
            let menu = term.menu(for:event)!
            let choice = menu.items.first(where:{$0.representedObject as? String == key})!
            precondition(choice.image != nil && choice.isEnabled && choice.submenu == nil)
            menu.performActionForItem(at:menu.index(of:choice))
            precondition(term.menu(for:event)?.items.first(where:{$0.state == .on})?.representedObject as? String == key)
            precondition(ui.themeMenu.items.first(where:{$0.state == .on})?.representedObject as? String == key)
            wait(0.08)
            let style = ui.profiles.resolve(key,dark:false)
            try check(store.load().theme == key,"Saved "+name)
            try check(term.font.pointSize == style.font.pointSize,"Font "+name)
            try check(win.firstResponder === term && term.process.shellPid == appPID,"Live switch "+name)
            if ["Homebrew","Ocean","Clear Light"].contains(name) { try picture("theme-"+name) }
        }
        try check(command("list-panes","-t",a.id,"-F","#{pane_pid}") == allPIDs,"Theme change preserved all shell PIDs")
        ui.selectTheme(nil)
        try check(store.load().theme == nil,"Return to follow mode")
        ui.selectTheme("termspace")
        try check(store.load().theme == "termspace","Original dark theme")
        wait(0.4)
        ui.handle("save")
        ui.handle("open",b.id)
        try check(engine.clientSession(pid:term.process.shellPid) == b.id,"Switch workspace")
        wait(0.5)
        let started = Date()
        for _ in 0..<5 { ui.handle("open",a.id); ui.handle("open",b.id) }
        ui.handle("open",a.id)
        print("Switch ms",Date().timeIntervalSince(started)*1000/11)
        try check(command("list-panes","-t",a.id,"-F","#{pane_pid}").contains(pid),"Original shell survived switches")
        try check(engine.sessions()[a.id]?.ttys.count == 1 && engine.sessions()[b.id]?.ttys.isEmpty == true,"One embedded client")
        try check(store.load().items[0].snapshot != nil,"Layout saved to disk")
        ui.handle("open",b.id)
        wait(0.3)
        term.send(txt:"exit\r")
        try check(engine.sessions()[b.id] == nil,"Shell exit")
        wait(0.5)
        ui.handle("open",a.id)
        try check(engine.clientSession(pid:term.process.shellPid) == a.id,"Reattach after shell exit")
        wait(0.3)
        let previous = try engine.snapshot(a.id)
        win.performClose(nil)
        try check(engine.sessions()[a.id]?.ttys.isEmpty == true,"Closing window detaches PTY")
        let relaunched = App(engine:engine,store:store)
        relaunched.launch()
        defer { relaunched.shutdown(); relaunched.sidebar.window?.orderOut(nil) }
        try check(relaunched.data.theme == "termspace" && relaunched.sidebar.window?.appearance?.name == .darkAqua,"Theme after restart")
        try check(engine.clientSession(pid:relaunched.sidebar.terminal.process.shellPid) == a.id,"Reopened same workspace")
        try check(command("list-panes","-t",a.id,"-F","#{pane_pid}").contains(pid),"Same shell after window close")
        try check(engine.snapshot(a.id) == previous,"Reopened at same layout")
        try check(relaunched.data.phosphorSidebar == true,"Sidebar choice survives restart")
        let panel = relaunched.sidebar
        try check(panel.paneButtons.count == 3,"Controls after restart")
        try check(panel.paneButtons.first { $0.pane.id == otherPane.pane.id }?.nameButton?.title == "API Logs","Name survived relaunch and theme switches")
        let before = command("list-panes","-t",a.id,"-F","#{pane_pid}").components(separatedBy:"\n")
        let active = command("display-message","-pt",a.id+":","#{pane_pid}")
        let close = panel.paneButtons.first { String($0.pane.pid) != active }!
        var prompted = false
        relaunched.confirmClose = { last in precondition(!last); prompted = true; return false }
        close.performClick(nil)
        try check(engine.sessions()[a.id]?.count == 3 && prompted,"Cancel keeps all panes")
        relaunched.confirmClose = { _ in true }
        close.performClick(nil)
        let survivors = before.filter { $0 != String(close.pane.pid) }
        try check(command("list-panes","-t",a.id,"-F","#{pane_pid}").components(separatedBy:"\n") == survivors,"Close only the inactive target")
        try check(panel.paneButtons.count == 2,"Remaining controls reflow")
        do {
            try engine.close(close.pane,in:a.id)
            fatalError("Stale pane accepted")
        } catch EngineError.invalid {}
        relaunched.handle("open",b.id)
        try check(panel.connected == b.id && panel.paneButtons.count == 1,"Single pane has a control")
        var warned = false
        relaunched.confirmClose = { last in warned = last; return last }
        panel.paneButtons.first!.performClick(nil)
        try check(engine.sessions()[b.id] == nil && warned && panel.connected == nil,"Last pane ends only this session")
        try check(store.load().items.count == 2 && panel.paneButtons.isEmpty,"Workspace retained with no stale controls")
        relaunched.handle("open",a.id)
        try check(panel.connected == a.id && panel.paneButtons.count == 2,"Other session remains available")
        relaunched.handle("open",b.id)
        try check(panel.connected == b.id && panel.paneButtons.count == 1,"Reopen the previously closed workspace")
        print("Embedded terminal tests complete")
    }
}
