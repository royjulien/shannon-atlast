import AppKit

// Writing to something that's gone (an AI that ended, a closed connection) fails, and must not take the app down, which
// is what macOS does otherwise, without a crash report. A handler that does nothing, not SIG_IGN: programs started
// from here would inherit that, and `yes | head` in a terminal would never end.
signal(SIGPIPE) { _ in }

MainActor.assumeIsolated {
    #if DEBUG
    FirstRunCopy.start()
    #endif
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    #if DEBUG
    BackgroundCopy.start()
    app.setActivationPolicy(BackgroundCopy.on ? .accessory : .regular) // no Dock icon, no menu bar of its own
    #else
    app.setActivationPolicy(.regular)
    #endif
    // Each time you switch to an app with Accessibility › Zoom on, macOS asks it, on its main thread, which element has
    // the keyboard. With the keyboard in a web page it passes that on to the page's process, which first checks with
    // Shannon, which is waiting for the page: neither answers, and the window came up 1.5 s late, or 3. Shannon asks
    // other processes nothing else this way, so it never waits longer than a blink.
    AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.05)
    app.run()
}
