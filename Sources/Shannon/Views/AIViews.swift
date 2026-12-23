import SwiftUI
import AtlastKit
import ShannonCore

/// An AI's mark: its initial on its color. Small enough for a sidebar row, a menu, a picker.
struct AIBadge: View {
    let ai: AIProvider
    var size: CGFloat = 16

    static func color(_ ai: AIProvider) -> Color {
        switch ai {
        case .claude: Color(Theme.claudeOrange)
        case .openai: Color(red: 0.06, green: 0.64, blue: 0.5)
        case .grok: Color(white: 0.2)
        case .google: Color(red: 0.26, green: 0.52, blue: 0.96)
        }
    }

    private var letter: String {
        switch ai {
        case .claude: "C"
        case .openai: "O"
        case .grok: "X"
        case .google: "G"
        }
    }

    var body: some View {
        Text(letter)
            .font(.system(size: size * 0.58, weight: .bold, design: .rounded))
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
        SettingsGroup("Your AIs", footer: "Each runs through its maker’s own app, signed in with your subscription or an API key. Pick one for a new session from the model name in the message field.") {
            ForEach(accounts.added) { ai in AIAccountRow(ai: ai, windowID: windowID) }
            let others = AIProvider.allCases.filter { !accounts.added.contains($0) }
            if !others.isEmpty {
                SettingsLine("Add an AI") {
                    ForEach(others) { ai in
                        Button { accounts.add(ai) } label: { Label(ai.name, systemImage: "plus") }
                    }
                }
            }
            if accounts.added.count > 1 {
                SettingsLine("New sessions start with") {
                    Picker("New sessions start with", selection: Binding(get: { accounts.defaultAI }, set: { accounts.defaultAI = $0 })) {
                        ForEach(accounts.added.filter { accounts.status($0).ready || $0 == .claude }) { ai in Text(ai.name).tag(ai) }
                    }
                    .labelsHidden().fixedSize()
                }
            }
        }
        .onAppear { accounts.refresh() }
    }
}

private struct AIAccountRow: View {
    let ai: AIProvider
    let windowID: UUID
    @State private var enteringKey = false
    @State private var key = ""
    private var accounts: AIAccounts { .shared }

    var body: some View {
        let status = accounts.status(ai)
        let job = AISetup.shared.job(ai)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                AIBadge(ai: ai, size: 26)
                VStack(alignment: .leading, spacing: 4) {
                    Text(ai.name).font(Look.bodyOn).foregroundStyle(.look(Look.text))
                    if let job { JobLine(job: job) } else {
                        Text(detail(status)).font(Look.label).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                if let job { jobButtons(job) } else { buttons(status) }
            }
            if enteringKey {
                HStack(spacing: 8) {
                    SecureField("\(ai.maker) API key", text: $key).textFieldStyle(.roundedBorder).onSubmit(saveKey)
                    Button("Save", action: saveKey).disabled(key.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button("Get a Key") { WebBrowser.openHere(ai.apiKeyPage) }
                    Button("Cancel") { enteringKey = false; key = "" }
                }
            }
        }
        .padding(.vertical, 6)
    }

    private func detail(_ status: AIAccounts.Status) -> String {
        switch status {
        case .notInstalled: "Install, then sign in with \(ai.subscription)\(ai == .google ? " or an API key" : "")."
        case .checking: "Checking whether you’re signed in…"
        case .signedOut: ai == .google ? "Use an API key from Google AI Studio." : "Sign in with \(ai.subscription), or use an API key."
        case .subscription: "Signed in with your subscription, through \(ai.appName)."
        case .apiKey: "Using your API key, through \(ai.appName)."
        }
    }

    @ViewBuilder private func buttons(_ status: AIAccounts.Status) -> some View {
        HStack(spacing: 6) {
            switch status {
            case .notInstalled:
                Button("Install") { accounts.install(ai, in: windowID) }
            case .checking:
                ProgressView().controlSize(.small)
            case .signedOut:
                if ai != .google { Button("Sign In") { accounts.signIn(ai, in: windowID) } }
                Button("Use API Key") { enteringKey = true }
            case .subscription:
                if ai.logoutCommand != nil, ai != .claude { Button("Sign Out") { accounts.signOut(ai, in: windowID) } }
            case .apiKey:
                Button("Remove Key") { accounts.removeKey(ai) }
            }
            if ai != .claude {
                Menu {
                    if status != .notInstalled, !accounts.hasKey(ai) { Button("Use an API Key Instead") { enteringKey = true } }
                    if ai != .google, status == .subscription || status == .apiKey { Button("Sign In Again") { accounts.signIn(ai, in: windowID) } }
                    Button("Remove from Shannon") { accounts.remove(ai) }
                } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel("More for \(ai.name)")
            }
        }
    }

    @ViewBuilder private func jobButtons(_ job: AISetup.Job) -> some View {
        let setup = AISetup.shared
        HStack(spacing: 6) {
            if job.failure != nil {
                Button("Try Again") {
                    setup.dismiss(ai)
                    job.kind == .installing ? setup.install(ai) : setup.signIn(ai)
                }
                Menu {
                    Button("Copy Details") { setup.copyDetails(ai) }
                    Button("Close") { setup.dismiss(ai) }
                } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel("More")
            } else {
                if job.kind == .signingIn, let page = job.page { Button("Open Page") { WebBrowser.openHere(page) } }
                if job.kind != .signingOut { Button("Cancel") { setup.cancel(ai) } }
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
            Label(failure, systemImage: "exclamationmark.triangle.fill")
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
                if let fraction = job.fraction {
                    ProgressView(value: fraction).progressViewStyle(.linear).controlSize(.small).frame(maxWidth: 260)
                }
            }
            .animation(.snappy(duration: 0.2), value: job.fraction == nil)
        }
    }
}
