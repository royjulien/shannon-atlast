import AppKit
import AtlastKit
import SwiftUI

/// Where Shannon opens web links: its own browser. Shannon is the browser, so there's no other to pick.
enum WebBrowser {
    /// A pick of another browser, from versions that had one. Cleared at launch.
    static let key = "linkBrowser"

    static func isWeb(_ url: URL) -> Bool {
        ["http", "https"].contains(url.scheme?.lowercased() ?? "")
    }

    /// A web link, or a web page on disk, in Shannon's browser. An email address goes to the app for it. Another
    /// app's link can make that app do something, and its words can say anything: you see where it leads first.
    @MainActor static func open(_ url: URL) {
        if isWeb(url) || (url.isFileURL && AppModel.isWebPage(url.path)) { return openHere(url) }
        if url.isFileURL { return NSWorkspace.shared.activateFileViewerSelecting([url]) }
        if ["mailto", "tel", "sms"].contains(url.scheme?.lowercased() ?? "") { return OtherApp.open(url) }
        guard let app = NSWorkspace.shared.urlForApplication(toOpen: url) else { return NSSound.beep() }
        let name = FileManager.default.displayName(atPath: app.path)
        Task {
            guard await Dialogs.shared.confirm("Open this link in \(name)?", String(url.absoluteString.prefix(600)), action: "Open", quiet: true) else { return }
            OtherApp.open(url, in: app)
        }
    }

    @MainActor static func openHere(_ url: URL) { (NSApp.delegate as? AppDelegate)?.openInAtlast(url) }

    /// In one of your browser's profiles, whichever window that takes.
    @MainActor static func open(_ url: URL, inProfile id: String) { here?.open(url, for: nil, profile: id) }
    /// The profile the window in front is in.
    @MainActor static var profileHere: String? { here?.homeProfileID }
    @MainActor private static var here: AtlastWindow? {
        (NSApp.delegate as? AppDelegate).map { $0.model.atlast($0.keyWindowID ?? $0.model.emptyWindow()) }
    }

    /// For SwiftUI links (`Text` with markdown links, `Link`): web links go to `open`.
    @MainActor static let action = OpenURLAction { url in
        open(url)
        return .handled
    }
}
