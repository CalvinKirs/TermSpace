import Foundation

@main struct StoreTests {
    static func main() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = Store(folder: dir)
        let a = Space(name:"Same", path:"/tmp/a 'b'")
        var b = Space(name:"Same", path:"/tmp")
        let child = Snapshot.leaf(width:20,height:10,path:"/tmp")
        b.snapshot = .split(horizontal:true,children:[child,child])
        b.protected = true
        precondition(a.id != b.id)
        var state = Library()
        state.items = [a,b]
        state.selected = b.id
        try store.save(state)
        var again = try store.load()
        try store.update(&again) { $0.items[1].autoSave(child) }
        again = try store.load()
        precondition(again.items[1].snapshot == b.snapshot)
        let blocked = Store(folder:store.file)
        do {
            try blocked.update(&again) { $0.items[1].protected = false; $0.items[1].snapshot = child }
            fatalError("accepted failed save")
        } catch {}
        precondition(again.items[1].protected && again.items[1].snapshot == b.snapshot)
        precondition(again == state && !again.items[1].canSync)
        precondition(!again.canRemove(a.id, live:nil) && again.canRemove(a.id,live:[:]))
        try store.update(&again) { $0.items[1].restoring = true; $0.items[1].protected = false }
        var pending = try store.load()
        pending.items[1].autoSave(child)
        precondition(pending.items[1].snapshot == b.snapshot)
        pending.items[1].restoring = nil
        pending.items[1].autoSave(child)
        precondition(pending.items[1].snapshot == child)
        let fd = try FileManager.default.attributesOfItem(atPath:store.file.path)
        precondition(fd[.posixPermissions] as? Int == 0o600)
        let win = TermTab(window:3, tty:"/dev/ttys001")
        precondition(Pairing.resolve([], tabs:[]) == .open)
        precondition(Pairing.resolve([win.tty], tabs:[win]) == .found(win))
        precondition(Pairing.resolve([win.tty], tabs:nil) == .unknown)
        precondition(Pairing.resolve([win.tty], tabs:[]) == .unknown)
        precondition(Pairing.resolve([win.tty,"/dev/ttys002"], tabs:[win,TermTab(window:4,tty:"/dev/ttys002")]) == .choose([win, TermTab(window:4,tty:"/dev/ttys002")]))
        let bad = Data("unreadable".utf8)
        try bad.write(to:store.file)
        do { _ = try store.load(); fatalError("accepted bad data") } catch {}
        let saved = try Data(contentsOf:store.file)
        precondition(saved == bad)
        print("Store, protection and Terminal pairing passed")
    }
}
