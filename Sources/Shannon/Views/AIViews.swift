import SwiftUI
import AtlastKit
import ShannonCore

/// An AI's mark: its initial on its color. Small enough for a sidebar row, a menu, a picker.
struct AIBadge: View {
    let ai: AIProvider
    var size: CGFloat = 16

    static func color(_ ai: AIProvider) -> Color {
        switch ai {
        case .claude: Color(nsColor: NSColor(hex: 0xB5502E))
        case .openai: Color(nsColor: NSColor(hex: 0x1F7A5F))
        case .grok: Color(nsColor: NSColor(hex: 0x4A4641))
        case .google: Color(nsColor: NSColor(hex: 0x2F63C9))
        }
    }

    private var letter: String {
        switch ai {
        case .claude: "C"
        case .openai: "G"
        case .grok: "X"
        case .google: "G"
        }
    }

    var body: some View {
        Text(letter)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(Self.color(ai)))
            .accessibilityLabel(ai.name)
    }
}

/// Settings › AI: each AI you can use, whether it's ready, and what it takes to get it ready.
struct AIAccountsGroup: View {
    let windowID: UUID
    private var accounts: AIAccounts { .shared }

    var body: some View {
        let ready = accounts.added.filter { accounts.status($0).ready || $0 == .claude }
        SettingsGroup("Your AIs") { ForEach(AIProvider.allCases) { AIAccountRow(ai: $0, windowID: windowID) } }
            .onAppear { accounts.refresh(); ClaudeAccount.shared.refresh() }
        if ready.count > 1 {
            SettingsGroup("New sessions") {
                SettingsLine("Start with") { LookSwitch(ready.map { .init($0, $0.name) }, on: accounts.defaultAI, box: Look.card) { accounts.defaultAI = $0 } }
            }
        }
    }
}

private struct AIAccountRow: View {
    let ai: AIProvider
    let windowID: UUID
    @State private var enteringKey = false
    @State private var key = ""
    private var accounts: AIAccounts { .shared }
    private var claude: ClaudeAccount { .shared }

    var body: some View {
        let status = accounts.status(ai), used = accounts.added.contains(ai)
        let job = AISetup.shared.job(ai)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                AIBadge(ai: ai, size: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(ai.name).font(Look.body).foregroundStyle(.look(Look.text))
                    if let job { JobLine(job: job) } else { SettingsNote(detail(status)) }
                }
                Spacer(minLength: 8)
                if let job { jobButtons(job) } else { buttons(status, used: used) }
            }
            if enteringKey {
                HStack(spacing: 8) {
                    LookField("\(ai.maker) API key", text: $key, height: 32, secret: true, submit: saveKey)
                    Button("Get one") { WebBrowser.openHere(ai.apiKeyPage) }.buttonStyle(.look(.quiet))
                    Button("Cancel") { enteringKey = false; key = "" }
                    Button("Save", action: saveKey).buttonStyle(.look(.main)).disabled(key.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func detail(_ status: AIAccounts.Status) -> String {
        if ai == .claude {
            if claude.state == .notInstalled { return "Your chats run on Claude Code, which isn’t here yet" }
            if status == .subscription { return ["Signed in with your plan", claude.status?.email].compactMap { $0 }.joined(separator: ", ") }
        }
        return switch status {
        case .notInstalled, .signedOut: plan
        case .checking: "Checking whether you’re signed in"
        case .subscription: "Signed in with your plan"
        case .apiKey: "Uses your API key"
        }
    }

    /// The plan it signs in with.
    private var plan: String {
        switch ai {
        case .claude: "Pro or Max"
        case .openai: "Plus, Pro or Business"
        case .grok: "SuperGrok or X Premium+"
        case .google: "An API key from Google"
        }
    }

    @ViewBuilder private func buttons(_ status: AIAccounts.Status, used: Bool) -> some View {
        HStack(spacing: 8) {
            if ai == .claude {
                if claude.state == .notInstalled { Button("Install") { SettingsPanel.shared.close(); claude.install(in: windowID) } }
                else if status.ready { SettingsValue("Ready"); more(status) }
                else if status == .checking { ProgressView().controlSize(.small) }
                else { Button("Sign in") { SettingsPanel.shared.close(); claude.signIn() }; more(status) }
            } else {
                switch status {
                case .notInstalled: Button("Install") { accounts.add(ai); accounts.install(ai, in: windowID) }
                case .checking: ProgressView().controlSize(.small)
                case .signedOut:
                    if ai == .google { Button("Add a key") { enteringKey = true } }
                    else { Button("Sign in") { accounts.add(ai); accounts.signIn(ai, in: windowID) }; more(status) }
                case .subscription, .apiKey:
                    if used { SettingsValue("Ready"); more(status) } else { Button("Use it here") { accounts.add(ai) } }
                }
            }
        }
    }

    @ViewBuilder private var keyButton: some View {
        if accounts.hasKey(ai) { Button("Remove the API Key") { accounts.removeKey(ai) } } else { Button("Use an API Key…") { enteringKey = true } }
    }

    private func more(_ status: AIAccounts.Status) -> some View {
        LookMenu("ellipsis", "More for \(ai.name)", size: 13) {
            if ai == .claude {
                if status.ready { Button("Sign In Again") { SettingsPanel.shared.close(); claude.signIn() } }
                keyButton
            } else {
                keyButton
                if ai != .google, status.ready { Button("Sign In Again") { accounts.signIn(ai, in: windowID) } }
                if ai.logoutCommand != nil, status == .subscription { Button("Sign Out") { accounts.signOut(ai, in: windowID) } }
                if accounts.added.contains(ai) {
                    Divider()
                    Button("Stop Using It Here") { accounts.remove(ai) }
                }
            }
        }
    }

    @ViewBuilder private func jobButtons(_ job: AISetup.Job) -> some View {
        let setup = AISetup.shared
        HStack(spacing: 8) {
            if job.failure != nil {
                Button("Try again") {
                    setup.dismiss(ai)
                    job.kind == .installing ? setup.install(ai) : setup.signIn(ai)
                }
                LookMenu("ellipsis", "More", size: 13) {
                    Button("Copy Details") { setup.copyDetails(ai) }
                    Button("Close") { setup.dismiss(ai) }
                }
            } else {
                if job.kind == .signingIn, let page = job.page { Button("Open the page") { WebBrowser.openHere(page) } }
                if job.kind != .signingOut { Button("Stop") { setup.cancel(ai) } }
            }
        }
    }

    private func saveKey() {
        accounts.setKey(key, for: ai)
        key = ""
        enteringKey = false
    }
}

/// What's happening for an AI while Shannon installs it or signs it in: a bar for a download, a spinner
/// otherwise, and what went wrong if something did.
private struct JobLine: View {
    let job: AISetup.Job

    var body: some View {
        if let failure = job.failure {
            Text(failure)
                .font(Look.label).foregroundStyle(.look(Look.danger))
                .fixedSize(horizontal: false, vertical: true)
        } else {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    if job.fraction == nil { ProgressView().controlSize(.mini) }
                    Text(job.step + (job.fraction.map { " \(Int($0 * 100))%" } ?? ""))
                        .font(Look.label).foregroundStyle(.look(Look.muted))
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let fraction = job.fraction { LookBar(fraction).frame(maxWidth: 260) }
            }
            .animation(.snappy(duration: 0.2), value: job.fraction == nil)
        }
    }
}
