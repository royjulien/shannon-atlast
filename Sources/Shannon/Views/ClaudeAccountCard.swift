import AppKit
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
                Text(title).title(Look.dialog).foregroundStyle(.look(Look.text))
            }
            Text(detail).font(Look.reading).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) { Spacer(minLength: 0); buttons() }
                .buttonStyle(.look(.plain, height: Look.button))
                .padding(.top, 8)
        }
    }

    private func primary(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(.look(.main, height: Look.button))
    }
}

/// Shannon as the browser links from other apps open in.
@MainActor @Observable
final class DefaultBrowser {
    static let shared = DefaultBrowser()
    private(set) var isShannon = false

    func check() {
        let now = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!)?.standardizedFileURL == Bundle.main.bundleURL.standardizedFileURL
        if now != isShannon { isShannon = now }
    }

    /// Your Mac asks you to say yes.
    func make() {
        Task {
            for scheme in ["http", "https"] { try? await NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpenURLsWithScheme: scheme) }
            check()
        }
    }
}

/// Everything Shannon needs once, in one place: your account, your old browser's things, and links from
/// other apps. After that there's nothing else to open.
struct SetupGuide: View {
    let windowID: UUID
    let model: AppModel
    private var account: ClaudeAccount { .shared }
    private var browser: DefaultBrowser { .shared }

    var body: some View {
        let status = account.status, signedIn = status?.signedIn == true, imported = AtlastHost.importedProfiles
        SettingsGroup {
            SettingsLine("Your Claude account", signedIn
                         ? [status?.email, status?.expires.map { "until " + $0.formatted(date: .abbreviated, time: .omitted) }].compactMap { $0 }.joined(separator: ", ")
                         : account.state == .notInstalled ? "Your chats run on Claude Code, which isn’t here yet" : "Your chats run on it") {
                Button(signedIn ? "Renew" : account.state == .notInstalled ? "Install" : "Sign in") {
                    SettingsPanel.shared.close()
                    if account.state == .notInstalled { account.install(in: windowID) } else { account.signIn() }
                }
                .buttonStyle(.look(signedIn ? .plain : .main))
            }
            SettingsLine("Your browser", imported > 0 ? "\(imported == 1 ? "1 profile" : "\(imported) profiles") from Chrome, with sign-ins, passwords, history and bookmarks" : "Sign-ins, passwords, history and bookmarks") {
                BringBrowser(windowID: windowID, model: model, title: imported > 0 ? "Bring more over" : "Bring it over")
            }
            SettingsLine("Open links here", "From Mail, Messages and other apps") {
                if browser.isShannon { SettingsValue("On") } else { Button("Make it my browser") { browser.make() } }
            }
            SettingsLine("What your Mac allows", PermissionSummary.line) {
                Button("See the list") { UserDefaults.standard.set("permissions", forKey: "settingsTab") }
            }
            SettingsLine("The first steps", "The ones you saw when Shannon opened for the first time") {
                Button("Show them") {
                    SettingsPanel.shared.close()
                    model.welcome(in: windowID)
                }
            }
        }
        .onAppear { browser.check(); account.refresh(); MacPermissions.shared.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in browser.check() }
    }
}

/// Bringing your old browser over: Chrome's profiles, or the file Safari makes.
private struct BringBrowser: View {
    let windowID: UUID
    let model: AppModel
    let title: String

    var body: some View {
        if AtlastHost.hasChrome {
            Menu(title) {
                Button("From Chrome…") {
                    SettingsPanel.shared.close()
                    model.atlast(windowID).importFromChrome()
                }
                Button("From Safari…") { model.atlast(windowID).importFromSafari() }
            }
            .menuStyle(.button).buttonStyle(.look).menuIndicator(.hidden).fixedSize()
        } else {
            Button("Bring Safari over") { model.atlast(windowID).importFromSafari() }
        }
    }
}
