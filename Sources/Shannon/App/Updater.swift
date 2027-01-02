import AppKit
import AtlastKit
import Sparkle

/// Updates for the app people download: Sparkle reads the feed of the newest release
/// (SUFeedURL), checks its signature against SUPublicEDKey, and installs it when Shannon
/// quits. Once it's downloaded, the sidebar offers to restart for it (`UpdateLine`): many leave
/// Shannon open for weeks. Only builds made for everyone (scripts/release.sh) carry the feed, so
/// a build from source never replaces itself.
@MainActor @Observable
final class Updater: NSObject, SPUUpdaterDelegate {
    static let shared = Updater()

    enum Stage: Equatable {
        case none
        /// Downloaded and checked: it goes in when Shannon quits.
        case ready(version: String)
        /// You asked for it: Shannon quits, and the new one opens.
        case restarting
    }
    private(set) var stage = Stage.none
    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    @ObservationIgnored private var install: () -> Void = {}

    static var available: Bool {
        let info = Bundle.main.infoDictionary ?? [:]
        return info["SUFeedURL"] != nil && info["SUPublicEDKey"] != nil
    }

    func start() {
        guard Self.available, controller == nil else { return }
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
    }

    func check() { controller?.checkForUpdates(nil) }
    var canCheck: Bool { controller?.updater.canCheckForUpdates ?? false }

    /// Puts the new version in place and opens it, with what was open here.
    func restart() {
        guard case .ready = stage else { return }
        stage = .restarting
        install() // it quits Shannon as ⌘Q does
    }

    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem, immediateInstallationBlock install: @escaping () -> Void) -> Bool {
        self.install = install
        stage = .ready(version: item.displayVersionString)
        return true
    }

    func updater(_ updater: SPUUpdater, didAbortWithError error: any Error) {
        let asked = stage == .restarting
        stage = .none
        guard asked else { return }
        (NSApp.delegate as? AppDelegate)?.quitWithoutAsking = false
        NSLog("Shannon: the update didn't go in: %@", error.localizedDescription)
        Task { await Dialogs.shared.tell("The update didn’t go in", "Nothing changed, and Shannon tries again later. Don’t want to wait? Pick Check for Updates… in the Shannon menu.") }
    }

    #if DEBUG
    /// Stands for a downloaded update, in a copy being tested.
    func pretend(_ version: String?) { stage = version.map { .ready(version: $0) } ?? .none }
    #endif
}
