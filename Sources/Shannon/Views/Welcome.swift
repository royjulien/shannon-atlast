import AppKit
import SwiftUI
import AtlastKit
import ShannonCore

/// The first time Shannon opens: five short steps on a card, over the window they set up. Which AI; Chat or the
/// terminal; your old browser brought over; how it looks, which the window behind shows as you pick; and how you know
/// it needs you. Everything can be left for later, and all of it is in Settings.
struct Welcome: View {
    let windowID: UUID
    @Bindable var model: AppModel
    @Bindable private var steps = Onboarding.shared
    private var step: Onboarding.Step { steps.step }
    @Environment(\.accessibilityReduceMotion) private var still
    /// In a window with little height: a smaller title, and less air.
    @State private var short = false
    private static let height: CGFloat = 628

    var body: some View {
        GeometryReader { room in
            // Clear of the window's own buttons, at the top left.
            let margin: CGFloat = room.size.width < 700 ? 16 : 24, above = room.size.height < Self.height + 88 ? 44 : margin
            ZStack {
                Color.look(Look.dim).contentShape(.rect).onTapGesture {}
                card
                    .frame(width: min(820, room.size.width - margin * 2), height: min(Self.height, room.size.height - above - margin))
                    .background(RoundedRectangle(cornerRadius: Look.large, style: .continuous).fill(.look(Look.card)).shadow(color: .black.opacity(0.45), radius: 44, y: 20))
                    .overlay(RoundedRectangle(cornerRadius: Look.large, style: .continuous).strokeBorder(.look(Look.fieldEdge)))
                    .padding(.top, above).padding(.bottom, margin)
            }
        }
        .onGeometryChange(for: Bool.self) { $0.size.height < 600 } action: { short = $0 }
        .ignoresSafeArea()
        .foregroundStyle(.look(Look.text))
        .tint(Color(Theme.accent))
        .background(CardKeyboard(go: main, back: back))
        .onAppear { ClaudeAccount.shared.refresh(); AIAccounts.shared.refresh(force: true); DefaultBrowser.shared.check(); MacPermissions.shared.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in DefaultBrowser.shared.check() }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    private var card: some View {
        VStack(spacing: 0) {
            top.padding(.horizontal, 28).frame(height: 60)
            // As tall as what's in it asks for, and in a small window it scrolls.
            GeometryReader { room in
                ScrollViewReader { scroller in
                    ScrollView {
                        page
                            .padding(.horizontal, 28)
                            .padding(.top, short ? 0 : 14)
                            .padding(.bottom, 20)
                            .frame(maxWidth: .infinity, minHeight: room.size.height, alignment: .topLeading)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    // What the AI you pick needs is under them all: into view, where it isn't.
                    .onChange(of: [steps.ai.rawValue, "\(steps.typingKey)"]) { if short { scroller.scrollTo("setup", anchor: .bottom) } }
                }
            }
            .id(step)
            .transition(still ? .opacity : .opacity.combined(with: .offset(y: 8)))
            Rectangle().fill(.look(Look.hairline)).frame(height: 1)
            foot.padding(.horizontal, 20).frame(height: 64)
        }
        .animation(.easeOut(duration: 0.2), value: step)
        .clipShape(.rect(cornerRadius: Look.large, style: .continuous))
    }

    // MARK: Around the steps

    private var top: some View {
        HStack(spacing: 10) {
            VoiceRing(mode: .working).frame(width: 24, height: 24).accessibilityHidden(true)
            WordmarkMark().frame(width: 118, height: 118 * Wordmark.viewBox.height / Wordmark.viewBox.width)
            Spacer(minLength: 12)
            HStack(spacing: 5) {
                ForEach(Onboarding.Step.allCases, id: \.self) { s in
                    Capsule().fill(.look(s.rawValue <= step.rawValue ? Look.text : Look.on)).frame(width: 26, height: 4)
                }
            }
            Text("\(step.rawValue + 1) of \(Onboarding.Step.allCases.count)").font(Look.label).monospacedDigit().foregroundStyle(.look(Look.muted))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(step.rawValue + 1) of \(Onboarding.Step.allCases.count)")
    }

    private var foot: some View {
        HStack(spacing: 8) {
            if step != .know { Button("Set up later") { model.endWelcome() }.buttonStyle(.look(.quiet)) }
            Spacer(minLength: 0)
            if step != .ai { Button("Back", action: back).buttonStyle(.look(.quiet)) }
            // Not the button that matters while the AI you picked still needs you.
            Button(action: next) {
                HStack(spacing: 8) {
                    Text(step == .know ? "Start using Shannon" : "Continue")
                    if !needsYou { Image(systemName: "return").font(.system(size: 11, weight: .semibold)).opacity(0.55).accessibilityHidden(true) }
                }
            }
            .buttonStyle(.look(needsYou ? .plain : .main))
        }
    }

    private var needsYou: Bool { step == .ai && (steps.typingKey || AISetUp.todo(steps.ai) != nil) }

    /// Return: the button that matters on the card.
    private func main() {
        if step == .ai, let todo = AISetUp.todo(steps.ai) { todo.run() } else { next() }
    }

    private func next() {
        if step == .ai { steps.pick(steps.ai) }
        if let next = Onboarding.Step(rawValue: step.rawValue + 1) { steps.step = next } else { model.endWelcome(finished: true) }
    }

    /// Esc too: the step before, never out of here by accident.
    private func back() {
        if steps.typingKey { steps.typingKey = false } else if let before = Onboarding.Step(rawValue: step.rawValue - 1) { steps.step = before }
    }

    private func heading(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).title(short ? Look.page : Look.hero).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            Text(detail).font(Look.reading).lineSpacing(2).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, short ? 14 : 24)
    }

    // MARK: The steps

    @ViewBuilder private var page: some View {
        switch step {
        case .ai: whichAI
        case .talk: talk
        case .browser: browser
        case .look: look
        case .know: know
        }
    }

    private var whichAI: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading("Which AI do you use?", "Shannon runs it with your own account and plan. Pick one to start with. You can use the others too, any time.")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                ForEach(AIAccounts.shared.offered) { ai in AITile(ai: ai, on: steps.ai == ai, short: short) { steps.pick(ai) } }
            }
            AISetUp(ai: steps.ai).padding(.top, 16).id("setup")
        }
    }

    private var talk: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading("How do you want to talk to it?", "It’s the same AI either way. ⇧⌘R switches a chat whenever you like.")
            HStack(alignment: .top, spacing: 16) {
                TalkChoice("Chat", "Messages, pictures and buttons. Easy to read.", tag: "Recommended", on: model.startInGodMode, pick: { model.startInGodMode = true }) { ChatDrawing() }
                TalkChoice("Terminal", "The AI’s own screen, for people who like the command line.", on: !model.startInGodMode, pick: { model.startInGodMode = false }) { TerminalDrawing(ai: steps.ai) }
            }
        }
    }

    private var browser: some View {
        let imported = AtlastHost.importedProfiles, chrome = AtlastHost.hasChrome, safari = AtlastHost.broughtSafariOver, coming = AtlastHost.bringingOver
        return VStack(alignment: .leading, spacing: 0) {
            heading("Bring your browser over", "Shannon is a browser too. Your sign-ins, passwords, bookmarks and history come with you, and stay on this Mac.")
            VStack(spacing: 0) {
                if chrome {
                    row(app: "com.google.Chrome", "From Chrome", coming.map { "Bringing over \($0)" } ?? (imported > 0 ? "\(imported == 1 ? "1 profile is" : "\(imported) profiles are") here" : ChromeFaces.names), extra: { ChromeFaces() }) {
                        if coming != nil { ProgressView().controlSize(.small) } else if imported > 0 { DoneMark() }
                        Button(coming != nil ? "Show" : imported > 0 ? "Bring more over" : "Bring it over") { model.atlast(windowID).importFromChrome() }.buttonStyle(.look)
                    }
                    line
                }
                row(app: "com.apple.Safari", "From Safari", safari ? "Your things are here" : "Safari saves them in a file, and Shannon reads it") {
                    if safari { DoneMark() }
                    Button(safari ? "Do it again" : "Bring it over") { model.atlast(windowID).importFromSafari() }.buttonStyle(.look)
                }
                line
                row(app: nil, "Open links here", "The ones in Mail, Messages and your other apps") {
                    if DefaultBrowser.shared.isShannon { DoneMark(); SettingsValue("On") } else { Button("Make it my browser") { DefaultBrowser.shared.make() }.buttonStyle(.look) }
                }
            }
            .settingsBox()
            Text("The right account, every time").font(Look.readingStrong).padding(.top, 24)
            Text("Each profile keeps its own sign-ins. A project remembers which one its AI uses.")
                .font(Look.body).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true).padding(.top, 2)
            AccountsDrawing().padding(.top, 14)
        }
    }

    private var look: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading("Make it feel like home", "The window behind this card changes as you pick.")
            Text("Light or dark").font(Look.readingStrong).padding(.bottom, 10)
            LookSwitch([.init(Mode.mac, "Like my Mac"), .init(.light, "Light"), .init(.dark, "Dark")], on: mode) { model.setLightMode($0 == .mac ? nil : $0 == .light) }
            Text("Where the tabs go").font(Look.readingStrong).padding(.top, 28).padding(.bottom, 12)
            BrowserStyles(model: model)
        }
    }
    private enum Mode { case mac, light, dark }
    private var mode: Mode { switch Appearance.shared.light { case nil: .mac; case true?: .light; case false?: .dark } }

    private var know: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading("Know when it needs you", "Start something, then get on with your day. The circle beside each chat says how it’s going.")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12, alignment: .top)], spacing: 12) {
                circle(.working, "Working", "Nothing for you to do")
                circle(.needsYou, "Needs you", "It has a question")
                circle(.done, "Done", "There’s an answer to read")
                circle(.background, "Still running", "Its helpers go on, and you can talk to it")
            }
            VStack(spacing: 0) {
                ForEach(MacPermission.first) { p in
                    if p != MacPermission.first.first { line }
                    PermissionRow(permission: p, welcome: true).padding(.horizontal, 14).padding(.vertical, 12).frame(minHeight: 68)
                }
            }
            .settingsBox()
            .padding(.top, 20)
            if !AIAccounts.shared.status(steps.ai).ready { AISetUp(ai: steps.ai, place: .reminder).padding(.top, 12) }
        }
    }

    // MARK: Parts

    private var line: some View { Rectangle().fill(.look(Look.hairline)).frame(height: 1) }

    private func row(app: String?, _ title: String, _ detail: String, @ViewBuilder extra: () -> some View = { EmptyView() }, @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 14) {
            Group {
                if let app, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) { Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable() }
                else { Image(systemName: app == nil ? "link" : "globe").font(.system(size: 17)).foregroundStyle(.look(Look.muted)) }
            }
            .frame(width: 32, height: 32)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Look.bodyStrong)
                HStack(spacing: 8) { extra(); Text(detail).font(Look.body).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 12)
            control()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(minHeight: 66)
    }

    private func circle(_ mode: VoiceRing.Mode, _ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VoiceRing(mode: mode).frame(width: 36, height: 36).accessibilityHidden(true)
            Text(title).font(Look.bodyStrong).padding(.top, 14)
            Text(detail).font(Look.body).foregroundStyle(.look(Look.muted)).lineLimit(2, reservesSpace: true).padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .settingsBox()
        .accessibilityElement(children: .combine)
    }
}

/// Done, beside what it's about.
private struct DoneMark: View {
    var body: some View { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.look(Look.text)).accessibilityLabel("Done") }
}

/// Picked, or not, at the corner of a card to pick.
private struct PickMark: View {
    let on: Bool
    var body: some View {
        Circle().fill(on ? .look(Look.main) : .clear).frame(width: 18, height: 18)
            .overlay(Circle().strokeBorder(.look(Look.fieldEdge), lineWidth: 1.5).opacity(on ? 0 : 1))
            .overlay(Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.look(Look.mainInk)).opacity(on ? 1 : 0))
            .accessibilityHidden(true)
    }
}

/// A card to pick, its edge saying which one is.
private struct PickCard<Content: View>: View {
    let name: String
    let on: Bool
    let pick: () -> Void
    @ViewBuilder let content: Content
    @State private var hovering = false

    var body: some View {
        Button(action: pick) {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).fill(.look(Look.raised)).brightness(hovering && !on ? 0.02 : 0))
                .clipShape(.rect(cornerRadius: Look.medium, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).strokeBorder(.look(on ? Look.text : hovering ? Look.fieldEdge : Look.hairline), lineWidth: on ? 2 : 1))
                .contentShape(.rect)
        }
        .buttonStyle(.pointer)
        .onHover { hovering = $0 }
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - Which AI

/// One AI, and whether it's ready on this Mac.
private struct AITile: View {
    let ai: AIProvider
    let on: Bool
    let short: Bool
    let pick: () -> Void

    var body: some View {
        PickCard(name: "\(ai.name), \(state)", on: on, pick: pick) {
            HStack(spacing: 12) {
                AIBadge(ai: ai, size: short ? 30 : 40)
                VStack(alignment: .leading, spacing: 1) {
                    Text(ai.name).font(Look.readingStrong)
                    HStack(spacing: 6) {
                        if AIAccounts.shared.status(ai).ready { LookDot(Look.running, size: 7) }
                        Text(state).font(Look.body).foregroundStyle(.look(Look.muted)).lineLimit(1).monospacedDigit()
                    }
                }
                Spacer(minLength: 4)
                PickMark(on: on)
            }
            .padding(short ? 11 : 18)
        }
    }

    private var state: String {
        if let job = AISetup.shared.job(ai) {
            if job.failure != nil { return "Didn’t work" }
            return job.kind == .installing ? "Installing" + (job.fraction.map { " \(Int($0 * 100))%" } ?? "…") : "Signing in…"
        }
        return switch AIAccounts.shared.status(ai) {
        // Many who pay for ChatGPT don't know that Codex comes with it.
        case .notInstalled where ai == .openai, .signedOut where ai == .openai: "With ChatGPT"
        case .notInstalled: "Not installed"
        case .checking: "Looking…"
        case .signedOut: ai == .google ? "Needs a key" : "Not signed in"
        case .subscription, .apiKey: "Ready"
        }
    }
}

/// What the AI you picked still needs, with one button that matters: to be installed, then to be signed in to.
struct AISetUp: View {
    let ai: AIProvider
    /// Under the AIs to pick from; on the last step, only a reminder; or on a card of its own over the window.
    enum Place { case step, reminder, card }
    var place = Place.step
    @State private var key = ""
    @Bindable private var steps = Onboarding.shared
    @FocusState private var typing: Bool
    private var accounts: AIAccounts { .shared }

    struct Todo { let title: String; let run: () -> Void }

    /// The button that matters, and what Return does. nil: nothing for you to do.
    static func todo(_ ai: AIProvider) -> Todo? {
        let setup = AISetup.shared, steps = Onboarding.shared
        guard !steps.typingKey else { return nil }
        if let job = setup.job(ai) {
            guard job.failure != nil else { return nil }
            return Todo(title: "Try again") { setup.dismiss(ai); job.kind == .installing ? setup.install(ai) : setup.signIn(ai) }
        }
        return switch AIAccounts.shared.status(ai) {
        case .notInstalled: Todo(title: "Install") { steps.pick(ai); setup.install(ai) }
        case .signedOut where ai == .google: Todo(title: "Add a key") { steps.pick(ai); steps.typingKey = true }
        case .signedOut: Todo(title: "Sign in") { steps.pick(ai); setup.signIn(ai) }
        case .checking, .subscription, .apiKey: nil
        }
    }

    var body: some View {
        let job = AISetup.shared.job(ai), status = accounts.status(ai)
        Group {
            if place == .card {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        LookDot(job == nil || job?.failure != nil ? Look.needsYou : Look.claude)
                        Text(title(status, job)).title(Look.dialog)
                    }
                    words(status, job, Look.reading)
                    if steps.typingKey, !status.ready { field.padding(.top, 4) }
                    HStack(spacing: 8) { Spacer(minLength: 0); buttons(status, job); if steps.typingKey, !status.ready { keyButtons } }.padding(.top, 8)
                }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(title(status, job)).font(Look.bodyStrong)
                            words(status, job, Look.body)
                        }
                        Spacer(minLength: 8)
                        buttons(status, job)
                    }
                    if steps.typingKey, !status.ready, place == .step { HStack(spacing: 8) { field; keyButtons } }
                }
                .padding(14)
                .frame(minHeight: 68)
                .settingsBox()
            }
        }
        .foregroundStyle(.look(Look.text))
        .onChange(of: ai) { key = "" }
        .animation(.snappy(duration: 0.2), value: steps.typingKey)
    }

    @ViewBuilder private func words(_ status: AIAccounts.Status, _ job: AISetup.Job?, _ font: Font) -> some View {
        if let job { JobLine(job: job) } else { Text(detail(status)).font(font).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true) }
    }

    @ViewBuilder private func buttons(_ status: AIAccounts.Status, _ job: AISetup.Job?) -> some View {
        if place == .card, job == nil, !steps.typingKey { Button("Not now") { steps.notNow = true }.buttonStyle(.look(.quiet)) }
        if job == nil, status == .checking { ProgressView().controlSize(.small) }
        if let job, job.failure == nil { Button("Stop") { AISetup.shared.cancel(ai) }.buttonStyle(.look(.quiet)) }
        if job?.failure != nil {
            LookMenu("ellipsis", "More", size: 13) {
                Button("Copy Details") { AISetup.shared.copyDetails(ai) }
                Button("Close") { AISetup.shared.dismiss(ai) }
            }
        }
        if place != .reminder, job == nil || job?.failure != nil, status == .signedOut, ai != .google, !steps.typingKey {
            Button("Use an API key") { steps.pick(ai); steps.typingKey = true }.buttonStyle(.look(.quiet))
        }
        if let todo = Self.todo(ai) { Button(todo.title, action: todo.run).buttonStyle(.look(place == .reminder ? .plain : .main)) }
    }

    private var field: some View {
        LookField("Paste your \(ai.maker) API key", text: $key, height: 32, secret: true, focus: $typing, submit: save)
            .task { try? await Task.sleep(for: .milliseconds(300)); typing = true } // once the card has the keyboard
    }

    @ViewBuilder private var keyButtons: some View {
        Button("Get one") { steps.gettingKey = ai; WebBrowser.openHere(ai.apiKeyPage) }.buttonStyle(.look(.quiet))
        Button("Cancel") { steps.typingKey = false }.buttonStyle(.look)
        Button("Save", action: save).buttonStyle(.look(.main)).disabled(key.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    private func save() {
        guard !key.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        accounts.setKey(key, for: ai)
        key = ""
        steps.typingKey = false
    }

    private func title(_ status: AIAccounts.Status, _ job: AISetup.Job?) -> String {
        if steps.typingKey, !status.ready { return "Use your \(ai.maker) key" }
        if let job, job.failure == nil { return job.kind == .installing ? "\(ai.name) is on its way" : "Signing in to \(ai.name)" }
        return switch status {
        case .notInstalled: place == .reminder ? "\(ai.name) isn’t on this Mac yet" : "Put \(ai.name) on this Mac"
        case .checking: "Looking for \(ai.name)"
        case .signedOut: ai == .google ? "Gemini needs a key" : "Sign in to \(ai.name)"
        case .subscription, .apiKey: "\(ai.name) is ready"
        }
    }

    private func detail(_ status: AIAccounts.Status) -> String {
        if steps.typingKey, !status.ready { return "Kept in a file only you can read, and given to \(ai.name) alone." }
        switch status {
        case .notInstalled: return "It runs on \(ai.appName), \(ai.maker)’s own app. Shannon installs it for you. No password needed."
        case .checking: return "This takes a second."
        case .signedOut:
            if ai == .google { return "An API key from Google. You make it on Google’s site and paste it here." }
            if ai == .claude, let problem = ClaudeAccount.shared.problem { return problem }
            return "With \(ai.subscription). Its page opens, and you’re back here once you’re in."
        case .subscription:
            if ai == .claude, let email = ClaudeAccount.shared.status?.email { return "Signed in as \(email)." }
            return ai == .antigravity ? "Signed in with your Google account." : "Signed in with your plan."
        case .apiKey: return "It uses your API key."
        }
    }
}

// MARK: - Drawings

/// Chat, or the terminal: what it looks like, and what it's called.
private struct TalkChoice<Drawing: View>: View {
    let title: String, detail: String
    let tag: String?
    let on: Bool
    let pick: () -> Void
    @ViewBuilder let drawing: Drawing

    init(_ title: String, _ detail: String, tag: String? = nil, on: Bool, pick: @escaping () -> Void, @ViewBuilder drawing: () -> Drawing) {
        self.title = title; self.detail = detail; self.tag = tag; self.on = on; self.pick = pick; self.drawing = drawing()
    }

    var body: some View {
        PickCard(name: "\(title). \(detail)", on: on, pick: pick) {
            VStack(alignment: .leading, spacing: 0) {
                drawing.frame(maxWidth: .infinity, minHeight: 252, maxHeight: 252, alignment: .topLeading).background(.look(Look.card)).clipped()
                Rectangle().fill(.look(Look.hairline)).frame(height: 1)
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(title).font(Look.readingStrong)
                            if let tag { Text(tag).font(Look.label).foregroundStyle(.look(Look.muted)).padding(.horizontal, 8).frame(height: 20).background(Capsule().fill(.look(Look.on))) }
                        }
                        .frame(height: 20)
                        Text(detail).font(Look.body).foregroundStyle(.look(Look.muted)).lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                    PickMark(on: on)
                }
                .padding(14)
            }
        }
    }
}

private let asked = "Find me a flight to Lisbon under $400"

private struct ChatDrawing: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(asked).font(Look.label).padding(.horizontal, 12).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.look(Look.raised)))
                .frame(maxWidth: .infinity, alignment: .trailing)
            HStack(spacing: 6) {
                Text("Looked at 4 sites").font(Look.label)
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
            }
            .foregroundStyle(.look(Look.faint)).padding(.top, 16)
            Text("Found one: Friday at 8:40 AM, no stops, for $362.").font(Look.label).lineSpacing(2).padding(.top, 8)
            HStack(spacing: 6) {
                ForEach(["Book it", "Show me more"], id: \.self) { words in
                    Text(words).font(Look.label).padding(.horizontal, 10).frame(height: 24)
                        .overlay(RoundedRectangle(cornerRadius: Look.small, style: .continuous).strokeBorder(.look(Look.fieldEdge)))
                }
            }
            .padding(.top, 12)
            Spacer(minLength: 0)
            HStack {
                Text("Ask for anything").font(Look.label).foregroundStyle(.look(Look.faint))
                Spacer()
                Circle().fill(.look(Look.on)).frame(width: 20, height: 20).overlay(Image(systemName: "arrow.up").font(.system(size: 9, weight: .bold)).foregroundStyle(.look(Look.muted)))
            }
            .padding(.leading, 12).padding(.trailing, 7).frame(height: 34)
            .overlay(Capsule().strokeBorder(.look(Look.fieldEdge)))
        }
        .multilineTextAlignment(.leading)
        .padding(16)
    }
}

private struct TerminalDrawing: View {
    let ai: AIProvider
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("% \(ai.programs[0])").foregroundStyle(.look(Look.faint))
            Text("> \(asked)").padding(.top, 14)
            Text("● Looked at 4 sites\n  └ fares, times, bags, seats").foregroundStyle(.look(Look.muted)).padding(.top, 14)
            Text("● Found one: Friday at 8:40 AM,\n  no stops, for $362.").padding(.top, 14)
            HStack(spacing: 6) { Text(">"); Rectangle().fill(.look(Look.text)).frame(width: 7, height: 14) }.padding(.top, 14)
        }
        .font(.system(size: 11.5, design: .monospaced))
        .lineSpacing(3)
        .multilineTextAlignment(.leading)
        .padding(16)
    }
}

/// Two projects, each with the account its AI signs in with.
private struct AccountsDrawing: View {
    var body: some View {
        HStack(spacing: 12) {
            pair("Online shop", "Work", Color(nsColor: NSColor(hex: 0x2F63C9)))
            pair("Taxes", "Home", Color(nsColor: NSColor(hex: 0x1F7A5F)))
        }
    }

    private func pair(_ project: String, _ profile: String, _ color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "folder").font(.system(size: 13, weight: .medium)).foregroundStyle(.look(Look.muted))
            Text(project).font(Look.body)
            Image(systemName: "arrow.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.look(Look.faint))
            Text(String(profile.prefix(1))).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white).frame(width: 20, height: 20).background(Circle().fill(color))
            Text(profile).font(Look.body)
            Spacer(minLength: 0)
        }
        .lineLimit(1)
        .padding(.horizontal, 14)
        .frame(height: 44)
        .overlay(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).strokeBorder(.look(Look.hairline)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("The project \(project) uses the profile \(profile)")
    }
}

// MARK: - The keyboard

/// While the card is up the keyboard is its own, not the terminal's under it: Return does what matters, Esc goes back.
/// Then it's where it was, or on the page you're sent to.
private struct CardKeyboard: NSViewRepresentable {
    let go: () -> Void
    let back: () -> Void

    func makeNSView(context: Context) -> Keys { Keys() }
    func updateNSView(_ view: Keys, context: Context) { view.go = go; view.back = back }

    final class Keys: NSView {
        var go: () -> Void = {}, back: () -> Void = {}
        private var watch: NSKeyValueObservation?
        override var acceptsFirstResponder: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewWillMove(toWindow new: NSWindow?) {
            super.viewWillMove(toWindow: new)
            guard new == nil, let window else { return }
            watch = nil
            DispatchQueue.main.async { NotificationCenter.default.post(name: AtlastHost.keyboardLost, object: window) }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // What's under the card may ask for it as it appears. A field of the card, or of a sheet over it, may have it.
            watch = window?.observe(\.firstResponder, options: [.initial]) { [weak self] window, _ in
                DispatchQueue.main.async {
                    guard let self, self.window === window, window.firstResponder !== self else { return }
                    let now = window.firstResponder
                    if now == nil || now === window || now is ShannonTerminalView || now is BlockCursorTextView { window.makeFirstResponder(self) }
                }
            }
        }

        override func keyDown(with event: NSEvent) {
            switch event.keyCode {
            case 36, 76: go()
            case 53: back()
            case 48: super.keyDown(with: event)
            default: break
            }
        }
    }
}

/// The wordmark, still.
struct WordmarkMark: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { context, size in
            let shapes = WordmarkShapes.shared
            let scale = size.width / Wordmark.viewBox.width
            let place = CGAffineTransform(translationX: -Wordmark.viewBox.x, y: -Wordmark.viewBox.y)
                .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            let ink = scheme == .dark ? Color(nsColor: NSColor(hex: 0xF3F1EF)) : Color(nsColor: NSColor(hex: 0x1A1715))
            for glyph in shapes.glyphs { context.fill(glyph.path.applying(place), with: .color(ink)) }
            context.fill(shapes.swash.applying(place), with: .color(Color(nsColor: Look.claude)))
        }
        .accessibilityLabel("Shannon Atlast")
    }
}
