import AppKit
@main struct Preview {
    static func main() throws {
        _ = NSApplication.shared
        let side = Sidebar()
        let win = side.window!
        let view = win.contentView!
        win.orderFrontRegardless()
        func capture(_ name:String) throws {
            win.displayIfNeeded()
            RunLoop.current.run(until:Date(timeIntervalSinceNow:0.18))
            view.layoutSubtreeIfNeeded()
            let rep = view.bitmapImageRepForCachingDisplay(in:view.bounds)!
            view.cacheDisplay(in:view.bounds,to:rep)
            try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/\(name).png"))
        }
        var db = Library()
        side.display(db,sessions:[:],force:true)
        try capture("empty")
        db.items = [Space(name:"Doris Development",path:"/tmp",favorite:true), Space(name:"Codex",path:"/tmp"), Space(name:"Personal Projects",path:"/tmp")]
        db.selected = db.items.first!.id
        side.display(db,sessions:[db.selected!:LiveSession(count:3,zoomed:false,ttys:["/dev/example"]),db.items[1].id:LiveSession(count:2,zoomed:false)])
        try capture("demo")
        side.search.stringValue = "No such workspace"
        side.controlTextDidChange(Notification(name:NSControl.textDidChangeNotification))
        for item in 0..<30 { db.items.append(Space(name:"Test \(item)",path:"/tmp")) }
        side.search.stringValue = ""
        side.display(db,sessions:[:])
        try capture("overflow")
        precondition(Keys.operation(2,[.maskCommand]) == "right")
        precondition(Keys.operation(2,[.maskCommand,.maskShift]) == "down")
        precondition(Keys.operation(2,[.maskCommand,.maskAlternate]) == nil)
        print("Preview and key mapping passed")
    }
}
