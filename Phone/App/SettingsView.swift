import LocalAuthentication
import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Bindable var link: MacLink
    @Environment(\.dismiss) private var dismiss
    @State private var needsYou = MacLink.shared.tellsNeedsYou
    @State private var done = MacLink.shared.tellsDone
    @State private var allowed: UNAuthorizationStatus?
    @State private var asks = false
    @Bindable private var lock = Lock.shared

    var body: some View {
        NavigationStack {
            Form {
                Group {
                Section {
                    LabeledContent("Mac", value: link.pair?.name ?? "")
                    LabeledContent("Now", value: now)
                } footer: { if let trouble = link.trouble { Text(trouble) } }
                Section {
                    if allowed == .authorized {
                        Toggle("When a chat needs you", isOn: $needsYou)
                        Toggle("When a chat is done", isOn: $done)
                    } else if allowed == .denied {
                        Button("Allow Notifications in Settings") { if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) } }
                    } else {
                        Button("Turn On Notifications") { Task { _ = await link.askToNotify(); await look() } }
                    }
                } header: { Text("Notifications") } footer: { Text("They come once you’ve been away from your Mac for a minute, and never say what a chat is about.") }
                if lock.kind != nil {
                    Section { Toggle("Ask for \(lock.kind ?? "")", isOn: $lock.isOn) } footer: { Text("Each time you open Shannon on this iPhone.") }
                }
                Section { Button("Disconnect This iPhone", role: .destructive) { asks = true }.foregroundStyle(Ink.danger) }
                }
                .listRowBackground(Ink.card)
            }
            .scrollContentBackground(.hidden)
            .background(Ink.page.ignoresSafeArea())
            .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", role: .close) { dismiss() } } }
            .confirmationDialog("Disconnect this iPhone?", isPresented: $asks, titleVisibility: .visible) {
                Button("Disconnect", role: .destructive) { dismiss(); link.disconnect() }
            } message: { Text("Your chats stay on your Mac. To see them here again, scan a new code.") }
        }
        .foregroundStyle(Ink.text)
        .tint(Ink.running)
        .task { await look() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in Task { await look() } }
        .onChange(of: needsYou) { link.tellsNeedsYou = needsYou; Task { await link.notify() } }
        .onChange(of: done) { link.tellsDone = done; Task { await link.notify() } }
    }

    private func look() async { allowed = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus }

    private var now: String {
        switch link.reach { case .near: "On the same Wi-Fi"; case .far: "Through iCloud"; case .looking: "Looking for it"; case .silent: "Not answering" }
    }
}

/// Face ID before the chats show, if you want it, and nothing of them in the list of open apps.
@MainActor @Observable
final class Lock {
    static let shared = Lock()
    var isOn = UserDefaults.standard.bool(forKey: "lock") { didSet { UserDefaults.standard.set(isOn, forKey: "lock"); isLocked = false } }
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
    var body: some View {
        VStack(spacing: 28) {
            VoiceRing(mode: .quiet).frame(width: 96, height: 96).accessibilityHidden(true)
            if lock.isLocked { Button("Open Shannon") { lock.ask() }.buttonStyle(WideButton(isMain: true)).frame(maxWidth: 240) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Ink.page.ignoresSafeArea())
    }
}
