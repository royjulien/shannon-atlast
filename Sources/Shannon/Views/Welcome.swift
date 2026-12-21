import AppKit
import SwiftUI
import AtlastKit

extension AppModel {
    /// The welcome, in this window, once Shannon has finished opening.
    func welcome(in windowID: UUID) {
        Task { @MainActor [weak self] in
            while self?.launching == true { try? await Task.sleep(for: .milliseconds(200)) }
            try? await Task.sleep(for: .milliseconds(300))
            withAnimation(.easeOut(duration: 0.25)) { self?.welcoming = windowID }
        }
    }

    func endWelcome() {
        UserDefaults.standard.removeObject(forKey: Welcome.resumeKey)
        withAnimation(.easeOut(duration: 0.2)) { welcoming = nil }
        MacPermissions.shared.stopWaiting()
        MacPermissions.shared.askNotificationsIfNew()
    }
}

/// The first time Shannon opens: four short steps over the window. Hello; how it looks; your old browser
/// brought over; the few things worth knowing. Every step can be skipped, and all of it is in Settings later.
struct Welcome: View {
    let windowID: UUID
    let model: AppModel
    /// The step it was on, so it comes back there when macOS has Shannon reopen for a permission.
    static let resumeKey = "welcomeStep"
    @MainActor static var resumed = false
    @State private var step = Step(rawValue: UserDefaults.standard.integer(forKey: Welcome.resumeKey)) ?? .hello
    private var account: ClaudeAccount { .shared }

    enum Step: Int, CaseIterable { case hello, look, browser, access, tour }

    var body: some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea()
            VStack(spacing: 0) {
                Group {
                    switch step {
                    case .hello: hello
                    case .look: look
                    case .browser: browser
                    case .access: access
                    case .tour: tour
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: 16)), removal: .opacity))
                .id(step)
                if step != .hello { footer }
            }
            .padding(28)
            .frame(width: 640, height: 540)
            .background(RoundedRectangle(cornerRadius: Look.large, style: .continuous).fill(.look(Look.card)))
            .overlay(RoundedRectangle(cornerRadius: Look.large, style: .continuous).strokeBorder(.look(Look.hairline)))
            .shadow(color: .black.opacity(0.35), radius: 30, y: 12)
            .foregroundStyle(.look(Look.text))
            .tint(Color(Theme.accent))
        }
        .onAppear { account.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .init("welcomeStep"))) { note in
            if let n = note.object as? Int, let s = Step(rawValue: n) { step = s }
        }
        .accessibilityAddTraits(.isModal)
        .onChange(of: step, initial: true) { UserDefaults.standard.set(step.rawValue, forKey: Welcome.resumeKey) }
    }

    // MARK: Steps

    private var hello: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            WordmarkMark().frame(width: 340, height: 340 * Wordmark.viewBox.height / Wordmark.viewBox.width)
            Text("Claude and the web, in one window.")
                .font(Theme.ui(22, .semibold))
                .padding(.top, 36)
            Text("Chat with Claude, browse signed in as yourself, and let Claude work in the pages beside you. Setting it up takes a minute.")
                .font(Look.reading).foregroundStyle(.look(Look.muted))
                .multilineTextAlignment(.center).frame(maxWidth: 420)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
            Spacer(minLength: 0)
            Button("Set Up Shannon") { go(.look) }
                .buttonStyle(.look(.main, height: 36))
                .keyboardShortcut(.defaultAction)
            Button { model.endWelcome() } label: {
                Text("Skip, I’ll look around").font(Look.body).foregroundStyle(.look(Look.muted))
                    .frame(minHeight: 28).contentShape(Rectangle())
            }
            .buttonStyle(.pointer)
            .padding(.top, 10)
        }
    }

    private var look: some View {
        VStack(alignment: .leading, spacing: 22) {
            heading("Make it yours", "Change any of this later in Settings → Appearance.")
            HStack(spacing: 14) {
                ThemeTile(title: "As the Mac", light: nil, on: Appearance.shared.light == nil) { model.setLightMode(nil) }
                ThemeTile(title: "Light", light: true, on: Appearance.shared.light == true) { model.setLightMode(true) }
                ThemeTile(title: "Dark", light: false, on: Appearance.shared.light == false) { model.setLightMode(false) }
            }
            VStack(alignment: .leading, spacing: 8) {
                label("Accent color")
                AccentSwatches(model: model)
            }
            VStack(alignment: .leading, spacing: 4) {
                label("Web pages")
                BrowserStyles(model: model, alignment: .leading)
            }
        }
    }

    private var browser: some View {
        let imported = AtlastHost.importedProfiles
        return VStack(alignment: .leading, spacing: 22) {
            heading("Bring your browser over", "Shannon is your browser now: Claude uses it too, signed in as you. Bring over what you already have.")
            VStack(spacing: 0) {
                if AtlastHost.hasChrome {
                    BrowserRow(app: "com.google.Chrome", title: "Chrome",
                               detail: imported > 0 ? "\(imported) profile\(imported == 1 ? "" : "s") brought over, signed in as before."
                                                    : "Each profile, still signed in, with its passwords, history, bookmarks and tabs.",
                               done: imported > 0, button: imported > 0 ? "Add More…" : "Import…") {
                        model.atlast(windowID).importFromChrome()
                    }
                    Divider().padding(.leading, 52)
                }
                BrowserRow(app: "com.apple.Safari", title: "Safari", detail: "Bookmarks, history and passwords, from a file Safari makes for you.",
                           done: false, button: "Import…") {
                    model.atlast(windowID).importFromSafari()
                }
                Divider().padding(.leading, 52)
                DefaultBrowserRow()
            }
            .padding(.horizontal, 14)
            .background(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).fill(.look(Look.raised)))
        }
    }

    /// What macOS asks you for, all in one place, in the order you'd meet them.
    private var access: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                heading("Let Shannon work for you", "macOS asks once for each. Allow what you’ll use; the rest can wait for Settings → Permissions.")
                Spacer(minLength: 16)
                if !MacPermissions.shared.missing.isEmpty {
                    Button("Allow All") { MacPermissions.shared.allowAll() }
                        .buttonStyle(.look(.plain, height: 30))
                }
            }
            PermissionList()
                .padding(.horizontal, 14)
                .background(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).fill(.look(Look.raised).opacity(0.5)))
        }
    }

    private var tour: some View {
        VStack(alignment: .leading, spacing: 22) {
            heading("Four things worth knowing", "The rest is in Help → What Shannon Can Do.")
            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    TourCard(symbol: "rectangle.split.2x1", title: "Chat, side by side, or web",
                             detail: "Switch views at the top left. ⌘\\ goes back to the last one, as ⌘Tab does.", keys: ["⌃⌘1", "⌃⌘2", "⌃⌘3"])
                    TourCard(symbol: "magnifyingglass", title: "Find anything",
                             detail: "Chats, tabs, history, commands and settings, or ask Claude right there.", keys: ["⌘K"])
                }
                GridRow {
                    TourCard(symbol: "link", title: "Tie a chat to its page",
                             detail: "The knob between them links the two: switch one and the other follows.", keys: [])
                    TourCard(symbol: "books.vertical", title: "What Claude made",
                             detail: "Pages, designs and docs from your chats, and routines it runs for you, in the sidebar.", keys: [])
                }
            }
        }
    }

    // MARK: Parts

    private var footer: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                ForEach(Step.allCases.dropFirst(), id: \.self) { s in
                    Capsule().fill(s == step ? Color(Theme.accent) : Color(Theme.textFaint).opacity(0.5))
                        .frame(width: s == step ? 18 : 6, height: 6)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(step.rawValue) of \(Step.allCases.count - 1)")
            Spacer(minLength: 0)
            Button("Back") { go(Step(rawValue: step.rawValue - 1) ?? .hello) }
                .buttonStyle(.look(.plain, height: 34))
            if step == .tour {
                if account.status?.signedIn == true || account.state == .notInstalled {
                    Button("Start Using Shannon") { model.endWelcome() }
                        .buttonStyle(.look(.main, height: 34)).keyboardShortcut(.defaultAction)
                } else {
                    Button("Sign In to Claude") { model.endWelcome(); account.signIn() }
                        .buttonStyle(.look(.main, height: 34)).keyboardShortcut(.defaultAction)
                }
            } else {
                Button("Continue") { go(Step(rawValue: step.rawValue + 1) ?? .tour) }
                    .buttonStyle(.look(.main, height: 34)).keyboardShortcut(.defaultAction)
            }
        }
        .animation(.snappy(duration: 0.25), value: step)
        .padding(.top, 16)
    }

    private func go(_ next: Step) {
        withAnimation(.easeOut(duration: 0.22)) { step = next }
    }

    private func heading(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(Theme.ui(22, .semibold)).accessibilityAddTraits(.isHeader)
            Text(detail).font(Look.reading).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(Look.labelStrong).foregroundStyle(.look(Look.muted))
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
            context.fill(shapes.swash.applying(place), with: .color(Color(nsColor: NSColor(hex: 0xD97757))))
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
            VStack(spacing: 8) {
                ZStack {
                    if let light { window(light: light) } else {
                        window(light: true)
                            .overlay(window(light: false).mask(DiagonalHalf()))
                    }
                }
                .frame(height: 96)
                .clipShape(.rect(cornerRadius: Look.small, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Look.small, style: .continuous)
                    .strokeBorder(on ? Color(Theme.accent) : Color(Theme.hairline), lineWidth: on ? 2 : 1))
                Text(title).font(on ? Look.bodyOn : Look.body).foregroundStyle(.look(on ? Look.text : Look.muted))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.pointer)
        .frame(maxWidth: .infinity)
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    private func window(light: Bool) -> some View {
        let base = light ? Color(white: 0.96) : Color(white: 0.13)
        let side = light ? Color(white: 0.90) : Color(white: 0.09)
        let line = light ? Color(white: 0.80) : Color(white: 0.26)
        return HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 3) {
                    Circle().fill(Color.red.opacity(0.8)).frame(width: 5)
                    Circle().fill(Color.yellow.opacity(0.8)).frame(width: 5)
                    Circle().fill(Color.green.opacity(0.8)).frame(width: 5)
                }
                .padding(.bottom, 4)
                ForEach(0..<4, id: \.self) { i in
                    Capsule().fill(i == 0 ? Color(Theme.accent).opacity(0.8) : line).frame(width: i == 0 ? 34 : 28, height: 5)
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(side)
            VStack(alignment: .leading, spacing: 6) {
                Capsule().fill(line).frame(width: 70, height: 6)
                Capsule().fill(line).frame(width: 90, height: 6)
                Capsule().fill(line).frame(width: 54, height: 6)
                Spacer(minLength: 0)
                RoundedRectangle(cornerRadius: 4).strokeBorder(line).frame(height: 14)
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(base)
        }
    }
}

/// The bottom right half of a rectangle.
private struct DiagonalHalf: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: rect.maxX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            p.closeSubpath()
        }
    }
}

/// A browser on this Mac to bring over, with its icon.
private struct BrowserRow: View {
    let app: String
    let title: String
    let detail: String
    let done: Bool
    let button: String
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            AppIcon(bundleID: app).frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title).font(Look.bodyStrong)
                    if done { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(Theme.blue)).font(.system(size: 12)) }
                }
                Text(detail).font(Look.label).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            Button(button, action: action).buttonStyle(.look(.plain, height: 30))
        }
        .padding(.vertical, 12)
    }
}

/// Shannon as the browser links from other apps open in.
private struct DefaultBrowserRow: View {
    @State private var isDefault = false

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("Your default browser").font(Look.bodyStrong)
                    if isDefault { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(Theme.blue)).font(.system(size: 12)) }
                }
                Text(isDefault ? "Links in Mail, Messages and other apps open in Shannon." : "So links in Mail, Messages and other apps open here.")
                    .font(Look.label).foregroundStyle(.look(Look.muted))
            }
            Spacer(minLength: 12)
            if !isDefault {
                Button("Make Default…") {
                    Task {
                        for scheme in ["http", "https"] {
                            try? await NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpenURLsWithScheme: scheme)
                        }
                        check()
                    }
                }
                .buttonStyle(.look(.plain, height: 30))
            }
        }
        .padding(.vertical, 12)
        .onAppear(perform: check)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in check() }
    }

    private func check() {
        isDefault = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!)?.standardizedFileURL
            == Bundle.main.bundleURL.standardizedFileURL
    }
}

/// An app's icon by its bundle id, or a globe if it isn't on this Mac.
private struct AppIcon: View {
    let bundleID: String
    var body: some View {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
        } else {
            Image(systemName: "globe").font(.system(size: 20)).foregroundStyle(.look(Look.muted))
        }
    }
}

private struct TourCard: View {
    let symbol: String
    let title: String
    let detail: String
    let keys: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol).font(.system(size: 17)).foregroundStyle(Color(Theme.accent)).frame(height: 22)
            Text(title).font(Look.bodyStrong)
            Text(detail).font(Look.label).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if !keys.isEmpty {
                HStack(spacing: 4) { ForEach(keys, id: \.self) { LookKey($0) } }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).fill(.look(Look.raised)))
    }
}
