import AppKit
import Sparkle

/// Updates for the app people download: Sparkle reads the feed of the newest release
/// (SUFeedURL), checks its signature against SUPublicEDKey, and installs it when Shannon
/// quits, or right away from "Check for Updates…". Only builds made for everyone
/// (scripts/release.sh) carry the feed, so a build from source never replaces itself.
@MainActor
enum Updater {
    private static var controller: SPUStandardUpdaterController?

    static var available: Bool {
        let info = Bundle.main.infoDictionary ?? [:]
        return info["SUFeedURL"] != nil && info["SUPublicEDKey"] != nil
    }

    static func start() {
        guard available, controller == nil else { return }
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    }

    static func checkNow() {
        controller?.checkForUpdates(nil)
    }

    static var canCheck: Bool { controller?.updater.canCheckForUpdates ?? false }
}
