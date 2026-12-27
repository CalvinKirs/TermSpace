import AppKit

final class Keys {
    private var tap:CFMachPort?
    var invoke: (String) -> Bool = { _ in false }

    static func operation(_ key:Int64, _ flags:CGEventFlags) -> String? {
        guard flags.contains(.maskCommand), flags.intersection([.maskControl,.maskAlternate]).isEmpty else { return nil }
        if flags.contains(.maskShift) { return [2:"down",36:"zoom",35:"search"][key] }
        return [2:"right",123:"L",124:"R",125:"D",126:"U"][key]
    }

    func start() -> Bool {
        if tap != nil { return true }
        guard AXIsProcessTrusted() else { return false }
        let callback:CGEventTapCallBack = { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let keys = Unmanaged<Keys>.fromOpaque(context).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let tap = keys.tap { CGEvent.tapEnable(tap:tap,enable:true) }
            } else if type == .keyDown,
                      let op = Keys.operation(event.getIntegerValueField(.keyboardEventKeycode),event.flags),
                      keys.invoke(op) { return nil }
            return Unmanaged.passUnretained(event)
        }
        guard let port = CGEvent.tapCreate(tap:.cgSessionEventTap,place:.headInsertEventTap,options:.defaultTap,
                                           eventsOfInterest:1 << CGEventType.keyDown.rawValue,callback:callback,
                                           userInfo:Unmanaged.passUnretained(self).toOpaque()) else { return false }
        tap = port
        CFRunLoopAddSource(CFRunLoopGetMain(),CFMachPortCreateRunLoopSource(nil,port,0),.commonModes)
        return true
    }
    func stop() {
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
    }
}
