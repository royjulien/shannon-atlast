import AppKit
import SwiftUI
import AtlastKit
import ShannonCore

/// Opens Settings.
struct SettingsButton: View {
    let windowID: UUID
    let model: AppModel
    private var panel: SettingsPanel { .shared }

    var body: some View {
        LookIcon("sliders", "Settings", keys: "⌘,", size: 15) { panel.toggle(windowID: windowID, model: model) }
    }
}

extension AppModel {
    /// Light or dark mode, for the whole app: windows, menus, Settings and the terminals. Nil follows the Mac.
    func setLightMode(_ light: Bool?) {
        Appearance.shared.light = light
        Appearance.shared.applyMode()
        sessions.applyMode()
    }
}

/// Settings in a plain borderless panel centered on the window, which dims behind
/// it (a popover brings the system's rounded, blue-tinted chrome). Closes on Esc, a click
/// outside it, or the gear again.
@MainActor @Observable
final class SettingsPanel {
    static let shared = SettingsPanel()
    /// macOS's, for a window with no toolbar.
    private static let windowCorner: CGFloat = 16
    private(set) var openWindowID: UUID?
    @ObservationIgnored private var panel: KeyPanel?
    @ObservationIgnored private var backdrop: NSWindow?
    @ObservationIgnored private var closedAt = Date.distantPast
    @ObservationIgnored private var observer: NSObjectProtocol?

    func toggle(windowID: UUID, model: AppModel) {
        if openWindowID == windowID { close(); return }
        // The click on the gear already closed it (the panel lost the keyboard): don't reopen.
        if Date().timeIntervalSince(closedAt) < 0.25 { return }
        close()
        guard let parent = NSApp.windows.first(where: { ($0 as? TerminalWindow)?.windowID == windowID }) else { return }

        // The whole window dims, toolbar and all; a click there closes Settings.
        let b = NSWindow(contentRect: parent.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        b.isReleasedWhenClosed = false
        b.isOpaque = false
        b.backgroundColor = .clear
        b.hasShadow = false
        let dim = BackdropView { [weak self] in self?.close() }
        dim.wantsLayer = true
        parent.effectiveAppearance.performAsCurrentDrawingAppearance { dim.layer?.backgroundColor = Look.dim.cgColor }
        dim.layer?.cornerRadius = parent.styleMask.contains(.fullScreen) ? 0 : Self.windowCorner
        dim.layer?.cornerCurve = .continuous
        b.contentView = dim
        parent.addChildWindow(b, ordered: .above)

        let size = NSSize(width: min(900, parent.frame.width - 48), height: min(640, parent.frame.height - 48))
        let p = KeyPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless],
                         backing: .buffered, defer: false)
        p.isReleasedWhenClosed = false
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.hidesOnDeactivate = false
        p.onCancel = { [weak self] in self?.close() }
        p.contentView = NSHostingView(rootView: SettingsView(windowID: windowID, model: model, narrow: size.width < 720)
            .frame(width: size.width, height: size.height)
            .environment(\.closeSettings) { [weak self] in self?.close() }
            .clipShape(RoundedRectangle(cornerRadius: Look.large, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Look.large, style: .continuous).strokeBorder(.look(Look.hairline))))
        p.setFrameOrigin(NSPoint(x: (parent.frame.midX - size.width / 2).rounded(), y: (parent.frame.midY - size.height / 2).rounded()))
        b.addChildWindow(p, ordered: .above)
        p.makeKeyAndOrderFront(nil)
        observer = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: p, queue: .main) { [weak self] _ in
            // Only for another of Shannon's windows: Touch ID, a file picker or another app takes the
            // keyboard for a moment, and Settings must still be there afterwards.
            DispatchQueue.main.async { if NSApp.keyWindow is TerminalWindow { self?.close() } }
        }
        panel = p
        backdrop = b
        openWindowID = windowID
    }

    /// Opens on a tab, in the window in use ("Manage…" under a password box).
    func show(tab: String, model: AppModel) {
        UserDefaults.standard.set(tab, forKey: "settingsTab")
        guard openWindowID == nil else { return }
        let window = (NSApp.keyWindow as? TerminalWindow) ?? NSApp.orderedWindows.lazy.compactMap { $0 as? TerminalWindow }.first
        if let id = window?.windowID { toggle(windowID: id, model: model) }
    }

    func close() {
        guard let p = panel else { return }
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        panel = nil
        openWindowID = nil
        closedAt = Date()
        Dialogs.shared.closed(p) // a question still up in it is answered by its way out
        p.parent?.removeChildWindow(p)
        p.orderOut(nil)
        if let b = backdrop {
            b.parent?.removeChildWindow(b)
            b.orderOut(nil)
        }
        backdrop = nil
    }
}

/// The dimmed window behind Settings: a click closes it.
private final class BackdropView: NSView {
    let onClick: () -> Void
    init(onClick: @escaping () -> Void) { self.onClick = onClick; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onClick() }
}

/// A borderless panel that takes the keyboard (for the command fields) and closes on Esc.
final class KeyPanel: NSPanel {
    var onCancel: (() -> Void)?
    /// Not a test's, which would take your keys from the app you're in.
    var takesKeys = true
    override var canBecomeKey: Bool { takesKeys }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

/// Settings: the pages down the left, the page on the right.
struct SettingsView: View {
    let windowID: UUID
    let model: AppModel
    /// In a small window: a slimmer list and less space at the sides.
    var narrow = false
    @AppStorage("settingsTab") private var tab = "general"

    struct Page: Identifiable { let id, title, symbol: String }
    /// By what you came to change, not by which part of Shannon does it: Shannon is the browser, so its
    /// settings sit with the rest (the default browser in Get started, how pages look in Appearance).
    private static var pages: [(title: String?, pages: [Page])] { [
        (nil, [
            Page(id: "setup", title: "Get started", symbol: "checklist"),
            Page(id: "general", title: "General", symbol: "gearshape"),
            Page(id: "appearance", title: "Appearance", symbol: "circle.lefthalf.filled"),
            Page(id: "chat", title: "Chat", symbol: "bubble.left"),
            Page(id: "sound", title: "Sound", symbol: "bell"),
            Page(id: "commands", title: "Commands", symbol: "bolt"),
            Page(id: "ai", title: "AI", symbol: "sparkle"),
            Page(id: "permissions", title: "Permissions", symbol: "checkmark.shield"),
        ] + (PhoneDesk.shared.isOffered ? [Page(id: "phone", title: "iPhone", symbol: "iphone")] : [])),
        ("Filled in for you", [
            Page(id: "browser.passwords", title: "Passwords", symbol: "key"),
            Page(id: "browser.cards", title: "Cards", symbol: "creditcard"),
            Page(id: "browser.entries", title: "Form entries", symbol: "text.cursor"),
            Page(id: "browser.privacy", title: "Privacy", symbol: "hand.raised"),
        ]),
    ] }

    static var allPages: [Page] { pages.flatMap(\.pages) }

    /// Pages from versions that had other ones. "What Shannon can do" is in the Help menu.
    static let renamed = ["claude": "ai", "layout": "appearance", "browser": "general", "browser.general": "general", "browser.history": "browser.privacy"]

    private var current: String {
        let id = Self.renamed[tab] ?? tab
        return id == "features" || Self.allPages.contains { $0.id == id } ? id : "general"
    }

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(Array(Self.pages.enumerated()), id: \.offset) { _, section in
                        if let title = section.title { SettingsHeading(title).padding(.leading, 10).padding(.top, 16).padding(.bottom, 6) }
                        ForEach(section.pages) { page in SettingsNavRow(title: page.title, on: current == page.id) { tab = page.id } }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 14)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(width: narrow ? 146 : 208)
            .background(.look(Look.chrome))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Settings pages")
            page
                .frame(minWidth: 0)
                .buttonStyle(.look)
                .id(current) // each page starts at its top
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(.look(Look.card))
        }
        .foregroundStyle(.look(Look.text))
        .tint(Color(Theme.accent))
        .focusEffectDisabled()
        .environment(\.settingsMargin, narrow ? 18 : 28)
        .overlay { DialogLayer() }
        .task { await PhoneDesk.shared.lookInStore() }
    }

    @ViewBuilder private var page: some View {
        switch current {
        case "setup": SettingsPage("Get started") { SetupGuide(windowID: windowID, model: model) }
        case "features": SettingsPage("What Shannon can do") { FeaturesGuide() }
        case "permissions": SettingsPage("Permissions") { PermissionGroups() }
        case "sound": SettingsPage("Sound") { SoundSettings() }
        case "phone": SettingsPage("iPhone") { PhoneSettings() }
        case let id where id.hasPrefix("browser."): AtlastHost.settingsView(String(id.dropFirst(8)), in: model.atlast(windowID))
        default: SettingsList(windowID: windowID, model: model, commands: model.commands, page: current)
        }
    }
}

private struct SettingsNavRow: View {
    let title: String
    let on: Bool
    let pick: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: pick) {
            Text(title).font(Look.body).foregroundStyle(.look(Look.text))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.on)).opacity(on || hovering ? 1 : 0))
                .contentShape(.rect)
        }
        .buttonStyle(.pointer)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Settings

private struct SettingsList: View {
    let windowID: UUID
    @Bindable var model: AppModel
    let commands: QuickCommands
    let page: String
    @AppStorage(SidebarDensity.key) private var compactSidebar = false
    @AppStorage(PlanWatch.shownKey) private var showsPlanUsage = true

    var body: some View {
        switch page {
        case "appearance": appearance
        case "chat": chat
        case "commands": commandsPage
        case "ai": claude
        default: general
        }
    }

    /// A setting that's on or off. `said`: its name to VoiceOver, where the title alone doesn't say enough.
    private func switchLine(_ title: String, _ detail: String?, _ on: Binding<Bool>, said: String? = nil) -> some View {
        SettingsLine(title, detail) { Toggle(said ?? title, isOn: on).settingsSwitch() }
    }

    /// What Shannon does when it opens, and as the Mac's browser.
    private var general: some View {
        SettingsPage("General") {
            SettingsGroup("When Shannon opens") {
                switchLine("Pick up where you left off", "Windows, chats and pages come back", $model.resumeOnLaunch)
                switchLine("Open new sessions in Chat", "Off shows the terminal", $model.startInGodMode)
            }
            AtlastHost.settingsView("general.browser", in: model.atlast(windowID))
            SettingsGroup("Long jobs") {
                SettingsLine("Keep this Mac awake", keepAwakeDetail) {
                    LookSwitch([.init(StayAwake.Choice.working, "While AI works"), .init(.always, "Always"), .init(.never, "Never")],
                               on: KeepAwake.shared.choice, box: Look.card) { KeepAwake.shared.choice = $0 }
                }
                switchLine("Make room for games", "AIs work slower while a game or another heavy app is in front. Turn this off if an AI works in that app.",
                           Binding { GameRoom.shared.isOn } set: { GameRoom.shared.isOn = $0 })
            }
        }
    }

    private var keepAwakeDetail: String {
        let awake = KeepAwake.shared
        let what = switch awake.choice {
        case .working: "Work goes on all night. The screen still turns off, and closing the lid stops it."
        case .always: "As long as Shannon is open, so scheduled jobs run on time. Uses more battery."
        case .never: "Your Mac sleeps as usual, and work stops until it wakes."
        }
        return [what, awake.now].compactMap { $0 }.joined(separator: " ")
    }

    private var appearance: some View {
        SettingsPage("Appearance") {
            SettingsGroup {
                SettingsLine("Light or dark") {
                    LookSwitch([.init(Bool?.none, "Like my Mac"), .init(.some(true), "Light"), .init(.some(false), "Dark")],
                               on: Optional(Appearance.shared.light), box: Look.card) { model.setLightMode($0) }
                }
                SettingsLine("Color of switches and what’s picked") { AccentSwatches(model: model) }
                SettingsLine("Text size", "Chat and terminal") {
                    HStack(spacing: 2) {
                        if abs(ReaderZoom.shared.scale - 1) > 0.01 { Button("Reset") { model.sessions.setFontSize(nil) }.buttonStyle(.look(.quiet)) }
                        LookIcon("minus", "Smaller text", keys: "⌘−", size: 12) { model.sessions.setFontSize(model.sessions.fontSize - 1) }
                        Text("\(Int((14 * ReaderZoom.shared.scale).rounded()))").font(Look.body).monospacedDigit().foregroundStyle(.look(Look.text)).frame(minWidth: 22)
                            .accessibilityLabel("Text size \(Int((14 * ReaderZoom.shared.scale).rounded()))")
                        LookIcon("plus", "Bigger text", keys: "⌘+", size: 12) { model.sessions.setFontSize(model.sessions.fontSize + 1) }
                    }
                }
            }
            SettingsGroup("Browser style") { BrowserStyles(model: model) }
            SettingsGroup("Sessions") {
                switchLine("On the left", "Off puts them in a row at the top", $model.tabsOnLeft, said: "Sessions on the left")
                switchLine("Smaller rows", nil, $compactSidebar)
            }
        }
    }

    private var chat: some View {
        SettingsPage("Chat") {
            SettingsGroup {
                switchLine("Answer Claude’s questions in Chat", "Off shows them in the terminal", $model.dialogsInGodMode)
                switchLine("Show agents", "Under the session that started them", $model.showAgentStrip)
                switchLine("Show how much of your plan is used", "Under the message field, for Claude and Codex", $showsPlanUsage)
                switchLine("Copy what I select", nil, $model.copyOnSelect)
            }
            SettingsGroup("Terminal") {
                SettingsLine("Height of the lower pane", "The one ⇧⌘D and Run in terminal open") {
                    LookSwitch(AppModel.bottomPaneHeights.map { .init($0, "\(Int(($0 * 100).rounded()))%") }, on: model.bottomPaneHeight, box: Look.card) { model.bottomPaneHeight = $0 }
                }
            }
        }
    }

    /// Your account, and the other apps that can use Shannon's browser.
    private var claude: some View {
        SettingsPage("AI") {
            AIAccountsGroup(windowID: windowID)
            AtlastHost.settingsView("claude.apps", in: model.atlast(windowID))
        }
    }

    /// The same list as the + menu's in the message field, made and changed here.
    private var commandsPage: some View {
        VStack(spacing: 0) {
            SettingsTitle("Commands") { EmptyView() }
            CommandsPanel(windowID: windowID, model: model, commands: commands)
        }
    }
}

/// The sound when a chat is done or needs you: whether it plays, and which. A click picks one and plays it, and turns
/// the sound on if it was off.
private struct SoundSettings: View {
    @AppStorage(NewsSound.key) private var on = false
    @AppStorage(NewsSound.pickedKey) private var saved = BellSound.standard.rawValue

    var body: some View {
        SettingsGroup {
            SettingsLine("Play a sound", "When a chat is done or needs you, and you’re not looking at it") {
                Toggle("Play a sound when a chat is done or needs you", isOn: Binding { on } set: { on = $0; NewsSound.play(trying: true) }).settingsSwitch()
            }
        }
        VStack(alignment: .leading, spacing: 8) {
            SettingsHeading("Which one")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 8)], spacing: 8) {
                ForEach(BellSound.allCases) { sound in
                    SoundChoice(title: sound.title, on: BellSound(saved: saved) == sound) {
                        saved = sound.rawValue
                        on = true
                        NewsSound.play(trying: true)
                    }
                }
            }
            SettingsNote("Click one to hear it and use it.")
        }
    }
}

private struct SoundChoice: View {
    let title: String
    let on: Bool
    let pick: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: pick) {
            HStack(spacing: 8) {
                Text(title).font(Look.body).lineLimit(1)
                Spacer(minLength: 0)
                if on { LookSymbol("checkmark", size: 12) }
            }
            .foregroundStyle(.look(Look.text))
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).fill(.look(on || hovering ? Look.on : Look.raised)))
            .overlay(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).strokeBorder(.look(Theme.accent), lineWidth: 2).opacity(on ? 1 : 0))
            .contentShape(.rect)
        }
        .buttonStyle(.pointer)
        .onHover { hovering = $0 }
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

/// The colors for switches and what's picked, as swatches.
struct AccentSwatches: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Appearance.swatches, id: \.hex) { swatch in
                let on = Appearance.shared.accent == swatch.hex
                Button {
                    Appearance.shared.accent = swatch.hex
                    model.sessions.applyAccent()
                } label: {
                    Circle().fill(.look(swatch.hex == Appearance.plain ? Look.main : NSColor(hex: swatch.hex)))
                        .overlay(Circle().strokeBorder(Color.gray.opacity(0.5)))
                        .frame(width: 18, height: 18)
                        .frame(width: 28, height: 28)
                        .overlay(Circle().strokeBorder(.look(Look.text), lineWidth: 2).opacity(on ? 1 : 0))
                        .contentShape(Circle())
                }
                .buttonStyle(.pointer)
                .help(swatch.name)
                .accessibilityLabel(swatch.name)
                .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            }
        }
    }
}

/// The three ways the browser can sit in the window, drawn small.
struct BrowserStyles: View {
    @Bindable var model: AppModel

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            ForEach(BrowserVibe.allCases, id: \.self) { vibe in
                StyleChoice(vibe: vibe, on: model.browserVibe == vibe) { model.browserVibe = vibe }
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Features

/// Everything Shannon does, grouped, with its shortcuts.
private struct FeaturesGuide: View {
    struct Feature { let title: String; let detail: String; let keys: [String] }

    static let sections: [(title: String, items: [Feature])] = [
        ("The window", [
            Feature(title: "Four ways to see it", detail: "Chat, side by side, stacked or web, from the row at the top. ⌘\\ goes back to the one before.", keys: ["⌘\\", "⌃⌘1…4"]),
            Feature(title: "Stacked", detail: "Both fill the window. Rest the pointer on the strip at the side and the other one comes to the front.", keys: ["⌃⌘3"]),
            Feature(title: "Search everything", detail: "Sessions, web tabs, places you’ve been, your commands and Settings, or ask Claude right there.", keys: ["⌘K"]),
            Feature(title: "More room", detail: "Drag the line between two parts. All the way folds one; a double click brings it back.", keys: []),
            Feature(title: "Next window", detail: "Goes round all of them.", keys: ["⌘`", "⇧⌘`"]),
        ]),
        ("Sessions", [
            Feature(title: "New session", detail: "In the project you’re in. Or a plain terminal.", keys: ["⇧⌘N", "⌥⌘T"]),
            Feature(title: "The circle", detail: "Orange and moving while Claude works, amber when it needs you, blue when there’s an answer to read, green while its helpers go on.", keys: ["⌘1…9"]),
            Feature(title: "Kept together", detail: "A chat and the page beside it come back together. The link between them undoes it.", keys: []),
            Feature(title: "Groups", detail: "Put sessions in a group with a color. Click its name to fold it.", keys: ["⌥⌘G", "⌥⌘C"]),
            Feature(title: "Split", detail: "Another pane, right or down.", keys: ["⌘D", "⇧⌘D"]),
            Feature(title: "They come back", detail: "Windows, sessions and pages come back when you open Shannon, and Claude goes on where it was.", keys: []),
        ]),
        ("Your project, on the right", [
            Feature(title: "What changed", detail: "Every file Claude changed, ready to look at beside the chat.", keys: ["⌃⌘S"]),
            Feature(title: "Send it", detail: "Name your changes and send them as a pull request, with one button.", keys: []),
            Feature(title: "Files", detail: "The project’s folder, to open, change or add to your message.", keys: []),
        ]),
        ("Made by Claude", [
            Feature(title: "Library", detail: "Every page, design and doc Claude made in your chats, and the chat each one came from.", keys: []),
            Feature(title: "Design", detail: "Say what you need. Claude draws it in a new session.", keys: []),
            Feature(title: "Scheduled", detail: "Jobs Claude does by itself, every day or every week. Or ask for one in a chat.", keys: []),
            Feature(title: "Plugins", detail: "New skills for Claude, and other apps it can use.", keys: []),
        ]),
        ("Chat", [
            Feature(title: "Chat or terminal", detail: "The conversation, easy to read, or Claude Code itself.", keys: ["⇧⌘R"]),
            Feature(title: "Steps", detail: "What Claude did for an answer, in words. Click the line to see each one.", keys: []),
            Feature(title: "Its questions", detail: "They come up right above the message field, on a page too.", keys: []),
            Feature(title: "Run in terminal", detail: "Run a command Claude gives you. If it fails, Claude sees why.", keys: []),
            Feature(title: "Files", detail: "Drop, paste or pick up to 5. They go with your next message.", keys: []),
            Feature(title: "As you type", detail: "/ for commands, @ for files, and what Claude thinks you’ll say next.", keys: ["⇥", "↑↓"]),
        ]),
        ("Web", [
            Feature(title: "New web tab", detail: "A site, a search, or something to ask Claude.", keys: ["⌘T", "⌘L"]),
            Feature(title: "Closed one by mistake", detail: "It comes back where it was. Again for the one before.", keys: ["⇧⌘T"]),
            Feature(title: "The chat beside a page", detail: "Bring it up next to the page you’re on, or put it away.", keys: ["⌘J"]),
            Feature(title: "Claude’s tabs", detail: "One group per chat, at the end of your tabs. Click it to see all of them at work, live.", keys: ["⇧⌘K"]),
            Feature(title: "Private window", detail: "Nothing you do there is kept.", keys: ["⌥⌘N"]),
            Feature(title: "History and bookmarks", detail: "Where you’ve been, and what you kept with the star.", keys: ["⌘Y", "⌥⌘B"]),
            Feature(title: "On other screens", detail: "The page on a phone, a tablet, or all sizes at once.", keys: ["⌥⌘R"]),
        ]),
        ("Typing", [
            Feature(title: "Text size", detail: "The chat and the terminal together.", keys: ["⌘+", "⌘−", "⌘0"]),
            Feature(title: "In the terminal", detail: "Word and line jumps and deletes, as everywhere on your Mac.", keys: ["⌥←→", "⌘←→", "⌥⌫", "⌘⌫"]),
            Feature(title: "Clear the terminal", detail: "", keys: ["⌥⌘K"]),
        ]),
    ]

    var body: some View {
        ForEach(Self.sections, id: \.title) { section in
            SettingsGroup(section.title) {
                ForEach(section.items, id: \.title) { item in
                    SettingsLine(item.title, item.detail.isEmpty ? nil : item.detail) {
                        HStack(spacing: 4) {
                            ForEach(item.keys, id: \.self) { key in
                                LookKey(key)
                            }
                        }
                        .fixedSize()
                    }
                }
            }
        }
    }
}

/// One style of the browser: the window drawn small, its name, and where the tabs and the address go.
private struct StyleChoice: View {
    let vibe: BrowserVibe
    let on: Bool
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            VStack(alignment: .leading, spacing: 2) {
                StyleDrawing(vibe: vibe)
                    .aspectRatio(180 / 112, contentMode: .fit)
                    .clipShape(.rect(cornerRadius: Look.small, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Look.small, style: .continuous)
                        .strokeBorder(.look(on ? Theme.accent : Look.hairline), lineWidth: on ? 2 : 1).padding(on ? -2 : -1))
                    .padding(.bottom, 8)
                Text(vibe.title).font(Look.bodyStrong).foregroundStyle(.look(Look.text))
                Text(vibe.help).font(Look.label).foregroundStyle(.look(Look.muted)).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.pointer)
        .accessibilityLabel("\(vibe.title). \(vibe.help)")
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

/// A window in one of the styles, in a frame of 180 by 112, in the colors the window has now.
private struct StyleDrawing: View {
    let vibe: BrowserVibe
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { ctx, size in
            ctx.scaleBy(x: size.width / 180, y: size.height / 112)
            let ground = Color.look(Look.chrome), card = Color.look(Look.card), raised = Color.look(Look.raised), on = Color.look(Look.on)
            let line = Color.look(Look.faint), paper = Color(nsColor: NSColor(hex: 0xF6F2EC)), ink = Color(nsColor: NSColor(hex: 0x22201D))
            func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: Color, _ radius: CGFloat = 2) {
                ctx.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: radius), with: .color(color))
            }
            func round(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: Color, top: CGFloat = 0, bottom: CGFloat = 0) {
                ctx.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadii: .init(topLeading: top, bottomLeading: bottom, bottomTrailing: bottom, topTrailing: top)), with: .color(color))
            }
            func lights(_ x: CGFloat, _ y: CGFloat) {
                for (i, hex) in [UInt32(0xFF5F57), 0xFEBC2E, 0x28C840].enumerated() {
                    ctx.fill(Path(ellipseIn: CGRect(x: x + CGFloat(i) * 5 - 1.6, y: y - 1.6, width: 3.2, height: 3.2)), with: .color(Color(nsColor: NSColor(hex: hex))))
                }
            }
            func sidebar(_ x: CGFloat, _ y: CGFloat) { for (i, w) in [CGFloat(22), 18, 24, 16].enumerated() { box(x, y + CGFloat(i) * 8, w, 2.5, line, 1.2) } }
            func chat(_ x: CGFloat, _ y: CGFloat) {
                box(x + 14, y, 22, 7, raised, 3.5)
                box(x, y + 13, 30, 2.5, line, 1.2); box(x, y + 19, 24, 2.5, line, 1.2); box(x, y + 25, 28, 2.5, line, 1.2)
            }
            func page(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat) {
                box(x, y, w * 0.7, 5, ink, 1)
                for (i, hex) in [UInt32(0x8B3F2C), 0x8E9C86, 0x5B7FA6].enumerated() { box(x + CGFloat(i) * (w / 3 + 1), y + 13, w / 3 - 3, 18, Color(nsColor: NSColor(hex: hex)), 1.5) }
            }
            box(0, 0, 180, 112, ground, 0)
            switch vibe {
            case .safari:
                lights(8, 9)
                box(46, 5, 26, 8, on, 3); box(76, 5, 28, 8, on, 3)
                sidebar(8, 24)
                box(42, 18, 48, 89, card, 5); chat(48, 30)
                round(94, 18, 81, 12, on, top: 5); box(99, 21.5, 60, 5, line, 2.5)
                round(94, 30, 81, 77, paper, bottom: 5); page(101, 40, 66)
            case .safariFull:
                lights(8, 9)
                box(64, 5, 80, 8, on, 4); box(70, 8, 40, 2.5, line, 1.2)
                box(48, 17, 60, 7, on, 3); box(112, 17, 60, 7, raised, 3)
                box(0, 28, 180, 84, paper, 0); page(54, 40, 110)
                box(4, 20, 40, 88, card, 6)
                ctx.stroke(Path(roundedRect: CGRect(x: 4, y: 20, width: 40, height: 88), cornerRadius: 6), with: .color(.look(Look.fieldEdge)), lineWidth: 0.7)
                sidebar(11, 30)
            case .chrome:
                lights(8, 8)
                round(31, 4, 36, 11, on, top: 3); box(74, 8, 22, 2.5, line, 1.2)
                box(0, 15, 180, 12, on, 0); box(6, 18, 24, 6, ground, 3); box(38, 18, 120, 6, ground, 3)
                sidebar(8, 36)
                box(42, 27, 1, 85, on, 0); box(43, 27, 48, 85, card, 0); chat(50, 37)
                box(92, 27, 88, 85, paper, 0); page(100, 38, 70)
            }
        }
        .accessibilityHidden(true)
    }
}
