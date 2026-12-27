import Foundation

struct Space: Codable, Equatable {
    var id = UUID().uuidString
    var name: String
    var path: String
    var group = ""
    var favorite = false
    var snapshot: Snapshot?
    var protected = false
    var restoring: Bool?
    var canSync: Bool { !protected && restoring != true }
    mutating func autoSave(_ value:Snapshot) {
        if canSync { snapshot = value }
    }
}

struct Library: Codable, Equatable {
    var items = [Space]()
    var selected: String?
    var collapsed = Set<String>()
    var shortcuts = false
    var theme: String?
    var phosphorSidebar: Bool?
    var hideCats: Bool?
    func canRemove(_ id:String, live:[String:LiveSession]?) -> Bool {
        guard let live else { return false }
        return live[id] == nil && items.contains { $0.id == id }
    }
}

struct Store {
    var folder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/TermSpace")
    var file: URL { folder.appendingPathComponent("spaces.json") }
    func load() throws -> Library {
        guard FileManager.default.fileExists(atPath:file.path) else { return Library() }
        let lib = try JSONDecoder().decode(Library.self, from:Data(contentsOf:file))
        let ids = lib.items.map(\.id)
        guard ids.allSatisfy({UUID(uuidString:$0) != nil}), ids.count == Set(ids).count else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return lib
    }
    func update(_ state:inout Library, _ modify:(inout Library) -> Void) throws {
        var candidate = state
        modify(&candidate)
        try save(candidate)
        state = candidate
    }
    func save(_ state:Library) throws {
        let fm = FileManager.default
        try fm.createDirectory(at:folder, withIntermediateDirectories:true, attributes:[.posixPermissions:0o700])
        try fm.setAttributes([.posixPermissions:0o700], ofItemAtPath:folder.path)
        let data = try JSONEncoder().encode(state)
        try data.write(to:file,options:.atomic)
        try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:file.path)
    }
}
