import AppKit
enum Keys {
    static func operation(_ key:UInt16, _ flags:NSEvent.ModifierFlags) -> String? {
        guard flags.contains(.command), flags.intersection([.control,.option]).isEmpty else { return nil }
        if flags.contains(.shift) { return [15:"renamePane",2:"down",36:"zoom",35:"search",24:"larger"][key] }
        return [2:"right",123:"L",124:"R",125:"D",126:"U",1:"save",11:"toggle",24:"larger",27:"smaller",29:"normal"][key]
    }
}
