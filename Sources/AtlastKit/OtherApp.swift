import AppKit

/// Opens another app, or a file or link in its app, in front and ready for clicks. Since macOS 14 an app
/// comes forward only when the app in front hands it over; without that, Passwords opened over Shannon
/// but took no clicks until you went to another app and back.
@MainActor
public enum OtherApp {
    /// An app by its location.
    public static func launch(_ app: URL) {
        handOver(to: app)
        NSWorkspace.shared.openApplication(at: app, configuration: configuration) { running, _ in
            Task { @MainActor in running?.activate(from: .current, options: []) }
        }
    }

    /// A file, folder or link, in the app that opens it.
    public static func open(_ url: URL) {
        guard let app = NSWorkspace.shared.urlForApplication(toOpen: url) else { NSWorkspace.shared.open(url); return }
        handOver(to: app)
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: configuration) { running, _ in
            Task { @MainActor in running?.activate(from: .current, options: []) }
        }
    }

    /// A link in a given app (Safari, for a step Shannon can't do).
    public static func open(_ url: URL, in app: URL) {
        handOver(to: app)
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: configuration) { running, _ in
            Task { @MainActor in running?.activate(from: .current, options: []) }
        }
    }

    private static var configuration: NSWorkspace.OpenConfiguration {
        let c = NSWorkspace.OpenConfiguration()
        c.activates = true
        return c
    }

    private static func handOver(to app: URL) {
        if let id = Bundle(url: app)?.bundleIdentifier { NSApp.yieldActivation(toApplicationWithBundleIdentifier: id) }
    }
}
