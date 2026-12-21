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

    /// A web link, or a web page on disk, in Shannon's browser. What isn't a page (an email address, another
    /// app's link) goes to the app for it.
    @MainActor static func open(_ url: URL) {
        guard isWeb(url) || url.isFileURL else { OtherApp.open(url); return }
        openHere(url)
    }

    @MainActor static func openHere(_ url: URL) { (NSApp.delegate as? AppDelegate)?.openInAtlast(url) }

    /// For SwiftUI links (`Text` with markdown links, `Link`): web links go to `open`.
    @MainActor static let action = OpenURLAction { url in
        guard isWeb(url) else { return .systemAction }
        open(url)
        return .handled
    }
}
