import SwiftUI
import AtlastKit
import ShannonCore

/// An AI's own mark, in its color, or the text's for those that have none.
struct AIBadge: View {
    let ai: AIProvider
    var size: CGFloat = 16

    private var color: Color {
        switch ai {
        case .claude: Color(nsColor: NSColor(hex: 0xD97757))
        case .openai, .grok: .look(Look.text)
        case .antigravity, .google: Color(nsColor: NSColor(hex: 0x4285F4))
        }
    }

    var body: some View {
        AIMark(ai: ai).fill(color, style: FillStyle(eoFill: true))
            .frame(width: size, height: size)
            .accessibilityElement()
            .accessibilityLabel(ai.name)
    }
}

private struct AIMark: Shape {
    let ai: AIProvider
    private static let paths: [AIProvider: Path] = [
        .claude: SVGPath.parse(AIMarkPaths.claude), .openai: SVGPath.parse(AIMarkPaths.openai),
        .grok: SVGPath.parse(AIMarkPaths.grok), .antigravity: SVGPath.parse(AIMarkPaths.antigravity), .google: SVGPath.parse(AIMarkPaths.google),
    ]

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 24
        return (Self.paths[ai] ?? Path()).applying(CGAffineTransform(translationX: rect.midX - 12 * scale, y: rect.midY - 12 * scale).scaledBy(x: scale, y: scale))
    }
}

/// Settings › AI: each AI you can use, whether it's ready, and what it takes to get it ready.
struct AIAccountsGroup: View {
    let windowID: UUID
    private var accounts: AIAccounts { .shared }

    var body: some View {
        let ready = accounts.added.filter { accounts.status($0).ready || $0 == .claude }
        SettingsGroup("Your AIs") { ForEach(accounts.offered) { AIAccountRow(ai: $0, windowID: windowID) } }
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
    @State private var showsPlan = false
    @State private var key = ""
    private var accounts: AIAccounts { .shared }
    private var claude: ClaudeAccount { .shared }

    var body: some View {
        let status = accounts.status(ai), used = accounts.added.contains(ai)
        let job = AISetup.shared.job(ai)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                AIBadge(ai: ai, size: 28)
                WordsAndControl(gap: 14) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(ai.name).font(Look.body).foregroundStyle(.look(Look.text))
                        if let job { JobLine(job: job) } else { SettingsNote(detail(status)) }
                    }
                    HStack(spacing: 0) { if let job { jobButtons(job) } else { buttons(status, used: used) } }
                }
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
        .task(id: [status.ready ? 1 : 0, claude.status?.email.hashValue ?? 0]) { PlanWatch.shared.refreshPlan(ai) }
    }

    /// Its plan, as its app told; nil for a key, and until it's asked.
    private var plan: AIPlan? { PlanWatch.shared.plans[ai] }

    private func detail(_ status: AIAccounts.Status) -> String {
        if ai == .claude {
            if claude.state == .notInstalled { return "Your chats run on Claude Code, which isn’t here yet" }
            if status == .subscription { return (plan ?? AIPlan(name: nil, email: claude.status?.email)).line(ai) }
        }
        if status == .subscription, ai != .google { return (plan ?? AIPlan(name: nil)).line(ai) }
        return switch status {
        case .notInstalled, .signedOut: takes
        case .checking: "Checking whether you’re signed in"
        case .subscription: "Signed in with your company license"
        case .apiKey: "Uses your API key"
        }
    }

    /// The plan it signs in with.
    private var takes: String {
        switch ai {
        case .claude: "Pro, Max or Ultra"
        case .openai: "ChatGPT Plus, Pro or Business"
        case .grok: "SuperGrok or X Premium+"
        case .antigravity: "Your Google account"
        case .google: "An API key from Google"
        }
    }

    @ViewBuilder private func buttons(_ status: AIAccounts.Status, used: Bool) -> some View {
        HStack(spacing: 8) {
            if ai == .claude {
                if claude.state == .notInstalled { Button("Install") { SettingsPanel.shared.close(); claude.install(in: windowID) } }
                else if status.ready { ready(status); more(status) }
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
                    if used { ready(status); more(status) } else { Button("Use it here") { accounts.add(ai) } }
                }
            }
        }
    }

    /// With a plan, what you can do about it; a key or a license has none.
    @ViewBuilder private func ready(_ status: AIAccounts.Status) -> some View {
        if status == .subscription, AIPlan.page(ai, free: false) != nil {
            Button(plan?.isYoursToChange == false ? "See plan" : "Change plan") { showsPlan = true }
                .popover(isPresented: $showsPlan, arrowEdge: .bottom) { PlanUsageDetails(ai: ai) { showsPlan = false } }
        } else {
            SettingsValue("Ready")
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
                if ai != .google, status.ready { Button("Sign In Again") { accounts.signIn(ai, in: windowID) } }
                keyButton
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
struct JobLine: View {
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
