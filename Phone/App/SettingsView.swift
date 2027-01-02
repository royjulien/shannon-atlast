import ActivityKit
import LocalAuthentication
import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Bindable var link: MacLink
    @State private var needsYou = MacLink.shared.tellsNeedsYou
    @State private var done = MacLink.shared.tellsDone
    @State private var allowed: UNAuthorizationStatus?
    @State private var asks = false
    @Bindable private var lock = Lock.shared

    @AppStorage(IslandKeeper.key) private var island = true
    @AppStorage("look") private var look = Look.mac
    @AppStorage(MacSize.key) private var sizedAsMac = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Heading("Look").padding(.bottom, 10)
                Segments(name: "Look", all: Look.allCases.map { ($0, $0.name) }, chosen: $look)
                Box { Toggle("Text and rows sized as on my Mac", isOn: $sizedAsMac).boxRow() }.padding(.top, 12)
                if link.list != nil, link.list?.look == nil, !link.isDemo {
                    note("Shannon on your Mac is an older version, so the look can’t follow it yet. Update it there, then quit it and open it again.")
                }
                note("Changes with the size of the sidebar and the chats there, and Smaller rows in its Appearance settings.")
                Heading("Notifications").padding(.top, 28).padding(.bottom, 10)
                Box {
                    if allowed == .authorized {
                        Toggle("When a chat needs you", isOn: $needsYou).boxRow()
                        Toggle("When a chat is done", isOn: $done).boxRow()
                    } else if allowed == .denied {
                        Button("Allow Notifications in Settings") { if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) } }.fontWeight(.semibold).boxRow()
                    } else {
                        Button("Turn On Notifications") { Task { _ = await link.askToNotify(); await check() } }.fontWeight(.semibold).boxRow().disabled(link.isDemo)
                    }
                }
                .buttonStyle(.plain)
                note(lock.isOn ? "They come once you’ve been away from your Mac for a minute. With \(lock.kind ?? "Face ID") on, they don’t say what a chat is about."
                     : "They come once you’ve been away from your Mac for a minute. Hold one to answer it.")
                if ActivityAuthorizationInfo().areActivitiesEnabled {
                    Box { Toggle("In the Dynamic Island", isOn: $island).boxRow() }.padding(.top, 12)
                    note("How many chats work or need you, also on the Lock Screen, once you leave the app.")
                }
                if let kind = lock.kind {
                    Box { Toggle("Ask for \(kind)", isOn: $lock.isOn).boxRow() }.padding(.top, 28)
                    note("Each time you open Shannon on this iPhone.")
                }
                Button { asks = true } label: {
                    Text(link.isDemo ? "Leave the Example" : "Disconnect This iPhone").fontWeight(.semibold).foregroundStyle(Ink.danger).frame(maxWidth: .infinity, minHeight: 52)
                        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Ink.card)).contentShape(.rect)
                }
                .buttonStyle(.plain).padding(.top, 28)
                HStack(spacing: 20) {
                    Link("Help", destination: URL(string: "https://royjulien.github.io/shannon-atlast/docs/")!)
                    Link("Privacy", destination: URL(string: "https://royjulien.github.io/shannon-atlast/docs/reference/privacy/")!)
                }
                .font(.subheadline).foregroundStyle(Ink.muted).frame(maxWidth: .infinity, minHeight: 44).padding(.top, 14)
            }
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 24)
        }
        .background(Ink.sheet.ignoresSafeArea())
        .tint(Ink.running)
        .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(link.isDemo ? "Leave the example?" : "Disconnect this iPhone?", isPresented: $asks, titleVisibility: .visible) {
            Button(link.isDemo ? "Leave" : "Disconnect", role: .destructive) { link.disconnect() }
        } message: { if !link.isDemo { Text("Your chats stay on your Mac. To see them here again, scan a new code.") } }
        .task { await check() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in Task { await check() } }
        .onChange(of: island) { link.showOutside() }
        .onChange(of: needsYou) { link.tellsNeedsYou = needsYou; Task { await link.notify() } }
        .onChange(of: done) { link.tellsDone = done; Task { await link.notify() } }
    }

    private func note(_ words: String) -> some View { Text(words).font(.subheadline).foregroundStyle(Ink.muted).padding(.horizontal, 16).padding(.top, 10) }

    private func check() async { allowed = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus }
}

/// Face ID before the chats show, if you want it, and nothing of them in the list of open apps.
@MainActor @Observable
final class Lock {
    static let shared = Lock()
    var isOn = UserDefaults.standard.bool(forKey: "lock") { didSet { UserDefaults.standard.set(isOn, forKey: "lock"); isLocked = false; MacLink.shared.shareKey(); MacLink.shared.showOutside() } }
    private(set) var isLocked = UserDefaults.standard.bool(forKey: "lock")
    private var isAsking = false

    /// What this iPhone has; nil without even a passcode.
    let kind: String? = {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return nil }
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        return switch context.biometryType { case .faceID: "Face ID"; case .touchID: "Touch ID"; default: "your passcode" }
    }()

    func covers(_ phase: ScenePhase) -> Bool { isOn && (isLocked || phase != .active) }

    func phase(_ phase: ScenePhase) {
        if phase == .background, isOn { isLocked = true }
        if phase == .active { ask() }
    }

    func ask() {
        guard isOn, isLocked, !isAsking else { return }
        isAsking = true
        Task {
            let yes = (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Show your chats")) ?? false
            isAsking = false
            if yes { isLocked = false }
        }
    }
}

struct LockView: View {
    let lock: Lock
    /// Opening, the circle draws itself, as on the Mac. Over the chats as you leave, it's whole at once: iOS takes a
    /// picture of it for the list of open apps.
    @State private var mode: VoiceRing.Mode
    init(lock: Lock) { self.lock = lock; _mode = State(initialValue: lock.isLocked ? .loading : .working) }

    var body: some View {
        VStack(spacing: 28) {
            VoiceRing(mode: mode).frame(width: 96, height: 96).accessibilityHidden(true)
            if lock.isLocked { Button("Open Shannon") { lock.ask() }.buttonStyle(WideButton(isMain: true)).frame(maxWidth: 240) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Ink.page.ignoresSafeArea())
    }
}
