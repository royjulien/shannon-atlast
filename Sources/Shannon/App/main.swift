import AppKit

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    #if DEBUG
    BackgroundCopy.start()
    app.setActivationPolicy(BackgroundCopy.on ? .accessory : .regular) // no Dock icon, no menu bar of its own
    #else
    app.setActivationPolicy(.regular)
    #endif
    app.run()
}
