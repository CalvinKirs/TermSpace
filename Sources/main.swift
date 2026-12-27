import AppKit

MainActor.assumeIsolated {
    let application = NSApplication.shared
    application.setActivationPolicy(.regular)
    // Bypass stale Dock artwork without retaining the full Finder icon set.
    autoreleasepool {
        guard let file = Bundle.main.object(forInfoDictionaryKey:"CFBundleIconFile") as? String,
              let url = Bundle.main.url(forResource:file,withExtension:nil),
              let icon = NSImage(contentsOf:url) else { return }
        let dock = NSImage(size:NSSize(width:128,height:128))
        for rep in icon.representations where rep.pixelsWide <= 256 {
            dock.addRepresentation(rep)
        }
        application.applicationIconImage = dock.representations.isEmpty ? icon : dock
    }
    let delegate = App()
    application.delegate = delegate
    withExtendedLifetime(delegate) { application.run() }
}
