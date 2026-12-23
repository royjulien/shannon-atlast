import AppKit
import SwiftUI
import AtlastKit

extension AppModel {
    /// The welcome, in this window, once Shannon has finished opening.
    func welcome(in windowID: UUID) {
        Task { @MainActor [weak self] in
            while self?.launching == true { try? await Task.sleep(for: .milliseconds(200)) }
            try? await Task.sleep(for: .milliseconds(300))
            self?.welcoming = windowID // WindowContentView fades it
        }
    }

    func endWelcome() {
        UserDefaults.standard.removeObject(forKey: Welcome.resumeKey)
        welcoming = nil
        MacPermissions.shared.stopWaiting()
        MacPermissions.shared.askNotificationsIfNew()
        startFirstChat()
    }

    /// A new Shannon opens on a chat with Claude, not on a bare terminal: once the welcome is over and you're
    /// signed in, and only while nothing was done in the session it opened with.
    func startFirstChat() {
        guard let pane = firstChat, welcoming == nil, ClaudeAccount.shared.status?.signedIn == true else { return }
        firstChat = nil
        guard layout.location(ofPane: pane) != nil, agents[pane] == nil, let session = sessions.existing(pane),
              session.runningCommand == nil, session.screenRows().filter({ !$0.isEmpty }).count <= 3 else { return }
        session.view.send(txt: "claude\r")
    }
}

/// The first time Shannon opens: five short steps over the whole window. Hello; light or dark; your old browser
/// brought over; the two things Claude needs from your Mac; what the circles mean. All of it is in Settings later.
struct Welcome: View {
    let windowID: UUID
    let model: AppModel
    /// The step it was on, so it comes back there when macOS has Shannon reopen for a permission.
    static let resumeKey = "welcomeStep"
    @MainActor static var resumed = false
    @State private var step = Step(rawValue: UserDefaults.standard.integer(forKey: Welcome.resumeKey)) ?? .hello
    private var browserHere: DefaultBrowser { .shared }

    enum Step: Int, CaseIterable { case hello, look, browser, access, set }

    @State private var height: CGFloat = 900

    var body: some View {
        ZStack {
            Color.look(Look.chrome).ignoresSafeArea()
            VStack(spacing: 0) {
                // As tall as the room there is, and taller in a small window, where it scrolls.
                GeometryReader { room in
                    ScrollView {
                        page
                            .padding(.horizontal, 4)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, minHeight: room.size.height, alignment: step == .hello ? .center : .topLeading)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
                .transition(.opacity)
                .id(step)
                footer
            }
            .frame(maxWidth: 680, maxHeight: 620)
            .padding(.horizontal, 24)
            // Under the window's buttons, and in the middle where there's room.
            .padding(.top, 52)
            .padding(.bottom, height < 700 ? 12 : 52)
            .foregroundStyle(.look(Look.text))
            .tint(Color(Theme.accent))
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .onAppear { ClaudeAccount.shared.refresh(); browserHere.check(); MacPermissions.shared.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in browserHere.check() }
        .onReceive(NotificationCenter.default.publisher(for: .init("welcomeStep"))) { note in
            if let n = note.object as? Int, let s = Step(rawValue: n) { step = s }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .onChange(of: step, initial: true) { UserDefaults.standard.set(step.rawValue, forKey: Welcome.resumeKey) }
    }

    // MARK: Steps

    @ViewBuilder private var page: some View {
        switch step {
        case .hello: hello
        case .look: look
        case .browser: browser
        case .access: access
        case .set: set
        }
    }

    private var hello: some View {
        let short = height < 520, mark: CGFloat = short ? 220 : 288
        return VStack(spacing: 0) {
            VoiceRing(mode: .working).frame(width: short ? 72 : 128, height: short ? 72 : 128)
            WordmarkMark().frame(width: mark, height: mark * Wordmark.viewBox.height / Wordmark.viewBox.width).padding(.top, short ? 22 : 52)
            Text("Claude and the web, in one window").title(Look.hero).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .padding(.top, short ? 20 : 44).accessibilityAddTraits(.isHeader)
            Text("Talk to Claude, open any site, and let Claude use the page beside you. Setting up takes a minute.")
                .font(Look.reading).lineSpacing(3).foregroundStyle(.look(Look.muted))
                .multilineTextAlignment(.center).frame(maxWidth: 440)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
        }
        .frame(maxWidth: .infinity)
    }

    private var look: some View {
        VStack(alignment: .leading, spacing: 24) {
            heading("How should it look?", "You can change this later in Settings.")
            HStack(spacing: 16) {
                ThemeTile(title: "Light", light: true, on: Appearance.shared.light == true) { model.setLightMode(true) }
                ThemeTile(title: "Dark", light: false, on: Appearance.shared.light == false) { model.setLightMode(false) }
                ThemeTile(title: "Like my Mac", light: nil, on: Appearance.shared.light == nil) { model.setLightMode(nil) }
            }
        }
    }

    private var browser: some View {
        let imported = AtlastHost.importedProfiles
        return VStack(alignment: .leading, spacing: 24) {
            heading("Bring your browser over", "Your sign-ins, passwords, history and bookmarks. Shannon is your browser now.")
            VStack(spacing: 0) {
                if AtlastHost.hasChrome {
                    row("From Chrome", imported > 0 ? "\(imported == 1 ? "1 profile" : "\(imported) profiles") brought over" : "Every profile, still signed in") {
                        Button(imported > 0 ? "Bring more over" : "Bring it over") { model.atlast(windowID).importFromChrome() }.buttonStyle(.look(imported > 0 ? .plain : .main))
                    }
                    line
                }
                row("From Safari", "From a file Safari makes for you") {
                    Button("Bring it over") { model.atlast(windowID).importFromSafari() }.buttonStyle(.look(AtlastHost.hasChrome ? .plain : .main))
                }
                line
                row("Open links here", "From Mail, Messages and other apps") {
                    if browserHere.isShannon { SettingsValue("On") } else { Button("Make it my browser") { browserHere.make() }.buttonStyle(.look) }
                }
            }
            .settingsBox()
        }
    }

    /// The two things worth allowing from the start. The rest is asked when it's needed.
    private var access: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading("Two things Claude needs", "Your Mac asks once for each.").padding(.bottom, 24)
            VStack(spacing: 0) {
                ForEach(MacPermission.first) { p in
                    if p != MacPermission.first.first { line }
                    PermissionRow(permission: p, welcome: true).padding(.horizontal, 14).padding(.vertical, 12).frame(minHeight: 68)
                }
            }
            .settingsBox()
            Text("Microphone, camera, location and screen can wait. Shannon asks the first time a site or Claude needs one.")
                .font(Look.body).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true).padding(.top, 18)
        }
    }

    private var set: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading("You’re set", "The circle beside each chat tells you what Claude is doing.").padding(.bottom, 24)
            VStack(spacing: 0) {
                circle(.working, "Working", "Nothing for you to do")
                line
                circle(.needsYou, "Needs you", "Claude has a question, or wants a yes")
                line
                circle(.done, "Done", "There’s an answer you haven’t read")
                line
                circle(.background, "Still running", "You can talk to Claude, its helpers keep going")
            }
            .settingsBox()
            (Text("Lost something? Press ") + Text("⌘K").fontWeight(.semibold).foregroundStyle(.look(Look.text)) + Text(" and type its name."))
                .font(Look.body).foregroundStyle(.look(Look.muted)).padding(.top, 18)
        }
    }

    // MARK: Parts

    private var line: some View { Rectangle().fill(.look(Look.hairline)).frame(height: 1) }

    private func row(_ title: String, _ detail: String, @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(Look.bodyStrong)
                Text(detail).font(Look.body).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            control()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(minHeight: 68)
    }

    private func circle(_ mode: VoiceRing.Mode, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 14) {
            VoiceRing(mode: mode).frame(width: 28, height: 28).accessibilityHidden(true)
            Text(title).font(Look.bodyStrong).frame(width: 130, alignment: .leading)
            Text(detail).font(Look.body).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(minHeight: 60)
        .accessibilityElement(children: .combine)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                ForEach(Step.allCases, id: \.self) { s in
                    Capsule().fill(.look(s == step ? Look.text : Look.fieldEdge)).frame(width: s == step ? 18 : 6, height: 6)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(step.rawValue + 1) of \(Step.allCases.count)")
            Spacer(minLength: 0)
            Button(step == .hello ? "Skip for now" : "Back") {
                if let before = Step(rawValue: step.rawValue - 1) { go(before) } else { model.endWelcome() }
            }
            .buttonStyle(.look(.quiet))
            Button(step == .hello ? "Set up Shannon" : step == .set ? "Start using Shannon" : "Continue") {
                if let next = Step(rawValue: step.rawValue + 1) { go(next) } else { model.endWelcome() }
            }
            .buttonStyle(.look(.main))
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 4)
        .animation(.snappy(duration: 0.25), value: step)
        .frame(height: 64)
    }

    private func go(_ next: Step) { withAnimation(.easeOut(duration: 0.2)) { step = next } }

    private func heading(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).title(Look.hero).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            Text(detail).font(Look.reading).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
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

/// Light, dark or as the Mac, drawn as a small window.
private struct ThemeTile: View {
    let title: String
    let light: Bool?
    let on: Bool
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            VStack(spacing: 10) {
                ZStack {
                    if let light { window(light: light) } else { window(light: true).overlay(window(light: false).mask(RightHalf())) }
                }
                .aspectRatio(200 / 130, contentMode: .fit)
                .clipShape(.rect(cornerRadius: Look.medium, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Look.medium, style: .continuous)
                    .strokeBorder(.look(on ? Look.text : Look.hairline), lineWidth: on ? 2 : 1).padding(on ? -2 : -1))
                Text(title).font(on ? Look.bodyStrong : Look.body).foregroundStyle(.look(on ? Look.text : Look.muted))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.pointer)
        .frame(maxWidth: .infinity)
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    /// In a frame of 200 by 130: the sidebar with a chat at work, and the card beside it.
    private func window(light: Bool) -> some View {
        func color(_ light_: UInt32, _ dark: UInt32) -> Color { Color(nsColor: NSColor(hex: light ? light_ : dark)) }
        return Canvas { ctx, size in
            ctx.scaleBy(x: size.width / 200, y: size.height / 130)
            func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ c: Color) {
                ctx.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r), with: .color(c))
            }
            let ink = color(0x1A1715, 0xF3F1EF), dim = color(0xD8D2CC, 0x4A4641)
            box(0, 0, 200, 130, 0, color(0xEFECE9, 0x000000))
            box(58, 16, 134, 106, 8, color(0xFFFFFF, 0x1C1A18))
            ctx.stroke(Path(ellipseIn: CGRect(x: 14, y: 22, width: 8, height: 8)), with: .color(color(0xB5502E, 0xF08A5D)), lineWidth: 2)
            box(28, 24, 22, 4, 2, ink); box(28, 40, 18, 4, 2, dim); box(28, 56, 22, 4, 2, dim)
            box(116, 30, 62, 16, 8, dim)
            box(72, 58, 90, 4, 2, ink); box(72, 70, 70, 4, 2, ink)
            ctx.stroke(Path(roundedRect: CGRect(x: 72, y: 98, width: 106, height: 14), cornerRadius: 7), with: .color(dim), lineWidth: 1)
        }
    }
}

/// The right half of a rectangle, cut on a slant.
private struct RightHalf: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: rect.midX + rect.width * 0.08, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.midX - rect.width * 0.08, y: rect.maxY))
            p.closeSubpath()
        }
    }
}
