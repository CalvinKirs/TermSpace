import AppKit

@discardableResult
func ask(_ title:String, _ text:String, buttons:[String] = ["OK"]) -> Int {
    let panel = NSAlert()
    panel.messageText = title
    panel.informativeText = text
    for caption in buttons { panel.addButton(withTitle:caption) }
    NSApp.activate(ignoringOtherApps:true)
    return panel.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
}

final class Editor:NSObject {
    private let path = NSTextField(labelWithString:"")
    private var selected = NSHomeDirectory()
    @objc private func browse() {
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true
        picker.canChooseFiles = false
        picker.canCreateDirectories = true
        picker.directoryURL = URL(fileURLWithPath:selected)
        picker.prompt = "Choose"
        if picker.runModal() == .OK, let url = picker.url {
            selected = url.path
            path.stringValue = selected
            path.toolTip = selected
        }
    }
    func show(_ original:Space?) -> Space? {
        let panel = NSAlert()
        panel.messageText = original == nil ? "New Workspace" : "Edit Workspace"
        panel.informativeText = original == nil ? "Open a local shell. Your session stays active when you close the window." : "The name and group only affect the sidebar."
        let area = NSView(frame:NSRect(x:0,y:0,width:308,height:original == nil ? 108 : 70))
        func input(_ text:String,_ placeholder:String,offset:CGFloat) -> NSTextField {
            let field = NSTextField(frame:NSRect(x:0,y:area.frame.height-offset,width:308,height:25))
            field.placeholderString = placeholder
            field.stringValue = text
            area.addSubview(field)
            return field
        }
        let name = input(original?.name ?? "New Workspace","Workspace name",offset:26)
        let group = input(original?.group ?? "","Group (optional)",offset:60)
        if original == nil {
            let choose = NSButton(title:"Browse…",target:self,action:#selector(browse))
            choose.frame = NSRect(x:210,y:0,width:100,height:31)
            path.frame = NSRect(x:0,y:7,width:205,height:18)
            path.lineBreakMode = .byTruncatingMiddle
            path.stringValue = selected
            area.addSubview(path)
            area.addSubview(choose)
        }
        panel.accessoryView = area
        panel.addButton(withTitle:original == nil ? "Create and Open":"Save")
        panel.addButton(withTitle:"Cancel")
        panel.window.initialFirstResponder = name
        guard panel.runModal() == .alertFirstButtonReturn else { return nil }
        var item = original ?? Space(name:"",path:selected)
        let value = name.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        item.name = value.isEmpty ? URL(fileURLWithPath:item.path).lastPathComponent : value
        item.group = group.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        return item
    }
}

final class Popup:NSObject {
    var picked:String?
    @objc func pick(_ sender:NSMenuItem) { picked = sender.representedObject as? String }
    func show(_ options:[(String,String)]) -> String? {
        picked = nil
        let menu = NSMenu()
        for (key,title) in options {
            if key.isEmpty { menu.addItem(.separator()); continue }
            let item = menu.addItem(withTitle:title,action:#selector(pick(_:)),keyEquivalent:"")
            item.representedObject = key
            item.target = self
        }
        withExtendedLifetime(self) { _ = menu.popUp(positioning:nil,at:NSEvent.mouseLocation,in:nil) }
        return picked
    }
}

@MainActor func editPaneName(_ current:String) -> String? {
    let alert = NSAlert()
    alert.messageText = "Rename Pane"
    alert.informativeText = "Enter up to 80 characters. Leave the field blank to remove the name."
    let field = NSTextField(frame:NSRect(x:0,y:0,width:290,height:26))
    field.stringValue = current
    field.placeholderString = "Pane name"
    alert.accessoryView = field
    alert.addButton(withTitle:"Save")
    alert.addButton(withTitle:"Cancel")
    alert.window.initialFirstResponder = field
    field.selectText(nil)
    return alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil
}
