import SwiftUI
import AtlastKit
import ShannonCore

/// Over the window when your Claude account needs you: to sign in, to renew before it ends, or to go on
/// with chats a lapsed sign-in left unanswered.
struct ClaudeAccountCard: View {
    let windowID: UUID
    private var account: ClaudeAccount { .shared }

    var body: some View {
        ZStack {
            if let card = account.card {
                content(card)
                    .padding(18)
                    .frame(width: 400, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: Look.large, style: .continuous).fill(.look(Look.card)))
                    .overlay(RoundedRectangle(cornerRadius: Look.large, style: .continuous).strokeBorder(.look(Look.hairline)))
                    .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.3), value: account.card)
    }

    @ViewBuilder private func content(_ card: ClaudeAccount.Card) -> some View {
        switch card {
        case .install:
            layout("Shannon needs Claude Code", "It’s what your chats run on. This takes about a minute.") {
                Button("Check again") { account.refresh() }
                primary("Install") { account.install(in: windowID) }
            }
        case .signIn:
            layout("Sign in to Claude", account.problem ?? "The page opens right here, in Shannon’s browser. Your chats go on once you’re in.") {
                primary("Sign in") { account.signIn() }
            }
        case .finish:
            layout("Finish signing in", "Approve in the page that opened. This goes away by itself.") {
                Button("Cancel") { account.cancel() }
                Button("Open the page again") { account.openPageAgain() }
            }
        case .renew(let date):
            layout("Renew your Claude sign-in", account.problem
                   ?? "It ends \(date.formatted(.relative(presentation: .named))). Renew now and no chat gets interrupted.") {
                Button("Later") { account.renewLater() }
                primary("Renew") { account.signIn() }
            }
        case .resume(let count):
            layout("Pick up where Claude stopped", account.problem
                   ?? (count == 1 ? "A chat wasn’t answered" : "\(count) chats weren’t answered") + " because Claude was signed out.") {
                Button("Sign in again") { account.signIn() }
                primary("Continue") { account.resumeChats() }
            }
        }
    }

    private func layout(_ title: String, _ detail: String, @ViewBuilder buttons: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                LookDot(Look.needsYou)
                Text(title).font(Look.dialog).foregroundStyle(.look(Look.text))
            }
            Text(detail).font(Look.reading).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) { Spacer(minLength: 0); buttons() }
                .buttonStyle(.look(.plain, height: 34))
                .padding(.top, 8)
        }
    }

    private func primary(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(.look(.main, height: 34))
    }
}

/// Everything Shannon needs once, in one place: your account, your old browser's things, and links from
/// other apps. After that there's nothing else to open.
struct SetupGuide: View {
    let windowID: UUID
    let model: AppModel
    @State private var isDefault = false
    private var account: ClaudeAccount { .shared }

    var body: some View {
        let status = account.status
        let imported = AtlastHost.importedProfiles
        SettingsGroup(footer: "Set this up once and it’s all here: Claude and your browser both live in Shannon.") {
            step("Your Claude account", done: status?.signedIn == true,
                 detail: status?.signedIn == true
                    ? [status?.email, status?.expires.map { "signed in until " + $0.formatted(date: .abbreviated, time: .omitted) }].compactMap { $0 }.joined(separator: " · ")
                    : account.state == .notInstalled ? "Claude Code, which your chats run on, isn’t installed." : "Sign in here; the page opens in Shannon’s browser.",
                 button: status?.signedIn == true ? "Renew" : account.state == .notInstalled ? "Install" : "Sign In") {
                SettingsPanel.shared.close()
                if account.state == .notInstalled { account.install(in: windowID) } else { account.signIn() }
            }
            step("Your browser", done: imported > 0,
                 detail: imported > 0 ? "\(imported) profile\(imported == 1 ? "" : "s") from Chrome, with their sign-ins, passwords, history and bookmarks."
                    : "Bring over what Chrome or Safari has: sign-ins, passwords, history and bookmarks.",
                 controls: {
                    if AtlastHost.hasChrome {
                        Button("Chrome…") {
                            SettingsPanel.shared.close()
                            model.atlast(windowID).importFromChrome()
                        }
                    }
                    Button("Safari…") { model.atlast(windowID).importFromSafari() }
                 })
            step("Links from other apps", done: isDefault,
                 detail: isDefault ? "Links open in Shannon." : "Links in Mail, Messages and pages Claude opens go to another browser for now.",
                 button: isDefault ? nil : "Make Default…") {
                Task {
                    for scheme in ["http", "https"] {
                        try? await NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpenURLsWithScheme: scheme)
                    }
                    check()
                }
            }
            step("Mac permissions", done: MacPermissions.shared.missing.isEmpty, detail: PermissionSummary.line,
                 button: MacPermissions.shared.missing.isEmpty ? nil : "Review…") {
                UserDefaults.standard.set("permissions", forKey: "settingsTab")
            }
            step("Claude in the browser", done: true,
                 detail: "Every chat uses Shannon’s browser, never Chrome. Each project picks which profile Claude is signed in as.", button: nil) {}
        }
        SettingsGroup {
            SettingsLine("The welcome", "How it looks, bringing your browser over, and four things worth knowing.") {
                Button("Show Again") {
                    SettingsPanel.shared.close()
                    model.welcome(in: windowID)
                }
            }
        }
        .onAppear { check(); account.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in check() }
    }

    private func check() {
        isDefault = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!)?.standardizedFileURL
            == Bundle.main.bundleURL.standardizedFileURL
    }

    private func step(_ title: String, done: Bool, detail: String, button: String?, action: @escaping () -> Void) -> some View {
        step(title, done: done, detail: detail) { if let button { Button(button, action: action) } }
    }

    private func step(_ title: String, done: Bool, detail: String, @ViewBuilder controls: () -> some View) -> some View {
        HStack(spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 17))
                .foregroundStyle(done ? Color(Theme.blue) : Color(Theme.textFaint))
            SettingsLine(title, detail, control: controls)
        }
        .padding(.vertical, 3)
    }
}
