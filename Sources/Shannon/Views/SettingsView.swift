import AppKit
import SwiftUI
import AtlastKit
import ShannonCore

/// Opens Settings. The first time Shannon opens, the welcome shows instead (Welcome.swift).
struct SettingsButton: View {
    let windowID: UUID
    let model: AppModel
    private var panel: SettingsPanel { .shared }

    var body: some View {
        LookIcon("sliders", "Settings", keys: "⌘,", size: 15) { panel.toggle(windowID: windowID, model: model) }
            .onAppear {
                // Back after macOS had Shannon reopen in the middle of it: the welcome goes on where it was.
                if !Welcome.resumed, UserDefaults.standard.object(forKey: Welcome.resumeKey) != nil {
                    Welcome.resumed = true
                    return model.welcome(in: windowID)
                }
                guard !UserDefaults.standard.bool(forKey: "featuresShown") else { return }
                UserDefaults.standard.set(true, forKey: "featuresShown")
                model.welcome(in: windowID)
            }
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
        dim.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.45).cgColor
        dim.layer?.cornerRadius = parent.styleMask.contains(.fullScreen) ? 0 : Self.windowCorner
        dim.layer?.cornerCurve = .continuous
        b.contentView = dim
        parent.addChildWindow(b, ordered: .above)

        let size = NSSize(width: min(820, parent.frame.width - 48), height: min(640, parent.frame.height - 80))
        let p = KeyPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless],
                         backing: .buffered, defer: false)
        p.isReleasedWhenClosed = false
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.hidesOnDeactivate = false
        p.onCancel = { [weak self] in self?.close() }
        p.contentView = NSHostingView(rootView: SettingsView(windowID: windowID, model: model)
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color(Theme.hairline))))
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
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

/// Settings: the pages down the left, the page on the right.
struct SettingsView: View {
    let windowID: UUID
    let model: AppModel
    @AppStorage("settingsTab") private var tab = "general"

    struct Page: Identifiable { let id, title, symbol: String }
    /// By what you came to change, not by which part of Shannon does it: Shannon is the browser, so its
    /// settings sit with the rest (the default browser in General, how pages look in Appearance).
    private static let pages: [(title: String?, pages: [Page])] = [
        (nil, [
            Page(id: "setup", title: "Get Started", symbol: "checklist"),
            Page(id: "general", title: "General", symbol: "gearshape"),
            Page(id: "appearance", title: "Appearance", symbol: "paintbrush"),
            Page(id: "chat", title: "Chat", symbol: "bubble.left"),
            Page(id: "commands", title: "Commands", symbol: "command"),
            Page(id: "ai", title: "AI", symbol: "sparkle"),
            Page(id: "permissions", title: "Permissions", symbol: "lock.shield"),
        ]),
        ("Autofill and privacy", [
            Page(id: "browser.passwords", title: "Passwords", symbol: "key"),
            Page(id: "browser.cards", title: "Cards", symbol: "creditcard"),
            Page(id: "browser.entries", title: "Form Entries", symbol: "character.cursor.ibeam"),
            Page(id: "browser.privacy", title: "Privacy", symbol: "hand.raised"),
        ]),
    ]

    static var allPages: [Page] { pages.flatMap(\.pages) }

    /// Pages from versions that had other ones. "What Shannon can do" is in the Help menu.
    static let renamed = ["claude": "ai", "layout": "appearance", "browser": "general", "browser.general": "general", "browser.history": "browser.privacy"]

    private var current: String {
        let id = Self.renamed[tab] ?? tab
        return id == "features" || Self.allPages.contains { $0.id == id } ? id : "general"
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 1) {
                ForEach(Array(Self.pages.enumerated()), id: \.offset) { i, section in
                    if let title = section.title {
                        Text(title).font(Look.labelStrong).foregroundStyle(.look(Look.muted)).accessibilityAddTraits(.isHeader)
                            .padding(.leading, 10).padding(.top, i == 0 ? 0 : 14).padding(.bottom, 4)
                    }
                    ForEach(section.pages) { page in SettingsNavRow(title: page.title, symbol: page.symbol, on: current == page.id) { tab = page.id } }
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .padding(.top, 8)
            .frame(width: 176)
            .background(.look(Look.chrome))
            page
                .buttonStyle(.look(.plain, height: 28))
                .id(current) // each page starts at its top
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Color(Theme.terminal))
        }
        .foregroundStyle(Color(Theme.text))
        .tint(Color(Theme.accent))
        .focusEffectDisabled()
        .overlay { DialogLayer() }
    }

    @ViewBuilder private var page: some View {
        switch current {
        case "setup": SettingsPage("Get Started") { SetupGuide(windowID: windowID, model: model) }
        case "features": SettingsPage("What Shannon can do") { FeaturesGuide() }
        case "permissions":
            SettingsPage("Permissions") {
                SettingsGroup(footer: "Change any of these later in System Settings → Privacy & Security. Shannon only checks whether each is on.") {
                    PermissionList()
                }
            }
        case let id where id.hasPrefix("browser."): AtlastHost.settingsView(String(id.dropFirst(8)))
        default: SettingsList(windowID: windowID, model: model, commands: model.commands, page: current)
        }
    }
}

private struct SettingsNavRow: View {
    let title: String
    let symbol: String
    let on: Bool
    let pick: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: pick) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 12)).foregroundStyle(Color(on ? Theme.text : Theme.textMuted)).frame(width: 18)
                Text(title).font(on ? Look.bodyOn : Look.body).foregroundStyle(Color(Theme.text))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .lookRow(selected: on, hovering: hovering)
            .contentShape(Rectangle())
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

    var body: some View {
        switch page {
        case "appearance": appearance
        case "chat": chat
        case "commands": commandsPage
        case "ai": claude
        default: general
        }
    }

    /// What Shannon does when it opens, and as the Mac's browser.
    private var general: some View {
        SettingsPage("General") {
            SettingsGroup("When Shannon opens") {
                SettingsLine("Pick up where you left off", "Windows, chats and pages come back, and Claude goes on where it was.") {
                    Toggle("Pick up where you left off", isOn: $model.resumeOnLaunch).settingsSwitch()
                }
                SettingsLine("Open new sessions in Chat", "Showing Claude’s answers. Off shows the terminal.") {
                    Toggle("Open new sessions in Chat", isOn: $model.startInGodMode).settingsSwitch()
                }
            }
            SettingsGroup("Long tasks") {
                SettingsLine("Keep this Mac awake", keepAwakeDetail) {
                    Picker("Keep this Mac awake", selection: Bindable(KeepAwake.shared).choice) {
                        Text("While AI works").tag(StayAwake.Choice.working)
                        Text("Always").tag(StayAwake.Choice.always)
                        Text("Never").tag(StayAwake.Choice.never)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
            }
            AtlastHost.settingsView("general.browser")
            ImportGroup(windowID: windowID, model: model)
        }
    }

    private var keepAwakeDetail: String {
        let awake = KeepAwake.shared
        let what = switch awake.choice {
        case .working: "Work goes on all night, on battery too. The screen still turns off. Closing the lid stops it."
        case .always: "As long as Shannon is open, so scheduled tasks run on time. Uses more battery. Closing the lid stops it."
        case .never: "The Mac goes to sleep as usual, and work stops until it wakes."
        }
        return [what, awake.now].compactMap { $0 }.joined(separator: " ")
    }

    private var appearance: some View {
        SettingsPage("Appearance") {
            SettingsGroup {
                SettingsLine("Light or dark") {
                    Picker("Light or dark", selection: Binding(get: { Appearance.shared.light }, set: { model.setLightMode($0) })) {
                        Text("As the Mac").tag(Bool?.none)
                        Text("Light").tag(Bool?.some(true))
                        Text("Dark").tag(Bool?.some(false))
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                SettingsLine("Accent color", "The cursor, switches and what’s selected.") {
                    AccentSwatches(model: model)
                }
                SettingsLine("Text size", "The chat and the terminal (⌘+ and ⌘−).") {
                    if abs(ReaderZoom.shared.scale - 1) > 0.01 { Button("Reset") { model.sessions.setFontSize(nil) } }
                    Stepper("\(Int((13 * ReaderZoom.shared.scale).rounded())) pt",
                            onIncrement: { model.sessions.setFontSize(model.sessions.fontSize + 1) },
                            onDecrement: { model.sessions.setFontSize(model.sessions.fontSize - 1) })
                        .fixedSize()
                }
            }
            SettingsGroup("Web pages") {
                BrowserStyles(model: model)
                SettingsLine("Chat on a page", "When a page has the window to itself. ⌘J shows or hides it.") {
                    Picker("Chat on a page", selection: $model.pageChat) {
                        Text("Floating").tag(AppModel.PageChat.floating)
                        Text("Below").tag(AppModel.PageChat.below)
                        Text("Hidden").tag(AppModel.PageChat.hidden)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
            }
            SettingsGroup("Sidebar") {
                SettingsLine("Sessions on the left", "Off puts them in a strip along the top.") {
                    Toggle("Sessions on the left", isOn: $model.tabsOnLeft).settingsSwitch()
                }
                SettingsLine("Compact", "Smaller text and tighter rows, to see more at once.") {
                    Toggle("Compact sidebar", isOn: $compactSidebar).settingsSwitch()
                }
            }
        }
    }

    private var chat: some View {
        SettingsPage("Chat") {
            SettingsGroup {
                SettingsLine("Answer Claude’s questions in Chat", "Its questions, /model and /permissions. Off switches to the terminal for them.") {
                    Toggle("Answer Claude’s questions in Chat", isOn: $model.dialogsInGodMode).settingsSwitch()
                }
                SettingsLine("Show agents and shells", "As cards under the session that started them.") {
                    Toggle("Show agents and shells", isOn: $model.showAgentStrip).settingsSwitch()
                }
                SettingsLine("Copy on select", "Selecting text copies it, as in the terminal.") {
                    Toggle("Copy on select", isOn: $model.copyOnSelect).settingsSwitch()
                }
            }
            SettingsGroup("Terminal") {
                SettingsLine("Pane below", "Its height, for ⇧⌘D and the terminal a Run button opens.") {
                    Picker("Pane below", selection: $model.bottomPaneHeight) {
                        ForEach(AppModel.bottomPaneHeights, id: \.self) { Text("\(Int($0 * 100))%").tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
            }
        }
    }

    /// Your account, and the other apps that can use Shannon's browser.
    private var claude: some View {
        SettingsPage("AI") {
            AIAccountsGroup(windowID: windowID)
            ClaudeAccountGroup(windowID: windowID)
            AtlastHost.settingsView("claude.apps")
        }
    }

    /// The same list as the right panel's, made and changed the same way.
    private var commandsPage: some View {
        VStack(spacing: 0) {
            SettingsTitle("Commands") { EmptyView() }
            Text("Click one in the right panel (⌃⌘S), or find it with ⌘K.").font(Look.body).foregroundStyle(.look(Look.muted))
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(.bottom, 12)
            CommandsPanel(windowID: windowID, model: model, commands: commands).padding(.horizontal, 12)
        }
    }
}

/// Bringing your old browser over: Chrome's profiles, Safari's export.
struct ImportGroup: View {
    let windowID: UUID
    let model: AppModel
    var title: String? = "Import"

    var body: some View {
        let imported = AtlastHost.importedProfiles
        SettingsGroup(title) {
            if AtlastHost.hasChrome {
                SettingsLine("Chrome", imported > 0 ? "\(imported) profile\(imported == 1 ? "" : "s") brought over. Each keeps its sign-ins, passwords, history, bookmarks and tabs."
                                                    : "Each profile with its sign-ins, passwords, history, bookmarks and open tabs.") {
                    Button(imported > 0 ? "Add More…" : "Import…") {
                        SettingsPanel.shared.close()
                        model.atlast(windowID).importFromChrome()
                    }
                }
            }
            SettingsLine("Safari", "Bookmarks, history and passwords, into the profile on screen.") {
                Button("Import…") { model.atlast(windowID).importFromSafari() }
            }
        }
    }
}

/// Signed in or not, and until when.
private struct ClaudeAccountGroup: View {
    let windowID: UUID
    private var account: ClaudeAccount { .shared }

    var body: some View {
        let status = account.status
        SettingsGroup("Account", footer: "Your chats run on Claude Code, signed in with this account.") {
            if account.state == .notInstalled {
                SettingsLine("Claude Code", "Not installed yet. It takes about a minute.") {
                    Button("Install") { SettingsPanel.shared.close(); account.install(in: windowID) }
                }
            } else if status?.signedIn == true {
                SettingsLine(status?.email ?? "Signed in", status?.expires.map { "Signed in until " + $0.formatted(date: .abbreviated, time: .omitted) }) {
                    Button("Renew") { SettingsPanel.shared.close(); account.signIn() }
                }
            } else {
                SettingsLine("Not signed in", "The page opens in Shannon’s browser.") {
                    Button("Sign In") { SettingsPanel.shared.close(); account.signIn() }
                }
            }
        }
        .onAppear { account.refresh() }
    }
}

/// The accent colors, as swatches.
struct AccentSwatches: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Appearance.swatches, id: \.hex) { swatch in
                let on = Appearance.shared.accent == swatch.hex
                Button {
                    Appearance.shared.accent = swatch.hex
                    model.sessions.applyAccent()
                } label: {
                    Circle().fill(Color(NSColor(hex: swatch.hex))).padding(5)
                        .overlay(Circle().strokeBorder(.look(Look.text), lineWidth: 2).opacity(on ? 1 : 0))
                        .frame(width: 28, height: 28)
                        .contentShape(Circle())
                }
                .buttonStyle(.pointer)
                .help(swatch.name)
                .accessibilityLabel("Accent: \(swatch.name)")
                .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            }
        }
    }
}

/// The three ways the browser can sit in the window, drawn small.
struct BrowserStyles: View {
    @Bindable var model: AppModel
    var alignment: Alignment = .center

    var body: some View {
        HStack(spacing: 18) {
            ForEach(BrowserVibe.allCases, id: \.self) { vibe in
                VibeChoice(vibe: vibe, on: model.browserVibe == vibe) { model.browserVibe = vibe }
            }
        }
        .frame(maxWidth: .infinity, alignment: alignment)
        .padding(.vertical, 6)
    }
}

// MARK: - Building blocks

// MARK: - Features

/// Everything Shannon does, grouped, with its shortcuts.
private struct FeaturesGuide: View {
    struct Feature { let title: String; let detail: String; let keys: [String] }

    static let sections: [(title: String, items: [Feature])] = [
        ("The window", [
            Feature(title: "Chat, side by side, or web", detail: "Pick a view at the top left or with ⌃⌘1, 2, 3. ⌘\\ goes back to the one before, as ⌘Tab does with apps. A page you open comes up beside the chat.", keys: ["⌘\\", "⌃⌘1", "⌃⌘2", "⌃⌘3"]),
            Feature(title: "Search everything", detail: "Sessions, web tabs, places you’ve been, commands and Settings, or ask Claude right there.", keys: ["⌘K"]),
            Feature(title: "Next window", detail: "Round all of them, whatever has the keyboard.", keys: ["⌘`", "⇧⌘`"]),
            Feature(title: "Edges", detail: "A blue line shows what you can drag. Push one all the way to fold that side; double-click does the same.", keys: []),
        ]),
        ("Sessions", [
            Feature(title: "New session", detail: "In the project you’re in. Or a plain terminal.", keys: ["⇧⌘N", "⌥⌘T"]),
            Feature(title: "At a glance", detail: "Orange while Claude works, blue when it’s done, amber when it needs you: those move to the top until you answer.", keys: ["⌘1…9"]),
            Feature(title: "Split", detail: "Another pane right or down; drag the line between them.", keys: ["⌘D", "⇧⌘D", "⌥⌘←→↑↓"]),
            Feature(title: "Groups", detail: "Colored groups of sessions; click the name to fold one.", keys: ["⌥⌘G", "⌥⌘C"]),
            Feature(title: "They come back", detail: "Windows, sessions and folders come back when you open Shannon, and Claude picks up where it was.", keys: []),
        ]),
        ("Made by Claude", [
            Feature(title: "Library", detail: "Every page, design and doc Claude made in your chats, with the chat it came from.", keys: []),
            Feature(title: "Design", detail: "Describe something to design; Claude makes it in a new session.", keys: []),
            Feature(title: "Scheduled", detail: "Routines: Claude does something every day, weekday, week or hour, here in Shannon. Or ask for one in a chat.", keys: []),
            Feature(title: "Plugins", detail: "Turn Claude’s plugins on or off, and add new ones.", keys: []),
        ]),
        ("Chat", [
            Feature(title: "Chat or terminal", detail: "The conversation, easy to read, or Claude Code itself.", keys: ["⇧⌘R"]),
            Feature(title: "Show steps", detail: "What Claude did along with its answers: files read, commands, changes.", keys: []),
            Feature(title: "Its questions", detail: "They come up right above the message field, on a page too.", keys: []),
            Feature(title: "Run in terminal", detail: "Run a command Claude gives you; errors go back to it.", keys: []),
            Feature(title: "Files", detail: "Drop, paste or pick up to 5; they go with your next message.", keys: []),
            Feature(title: "As you type", detail: "/ for commands, @ for files, and Claude’s own suggestion.", keys: ["⇥", "↑↓"]),
        ]),
        ("Web", [
            Feature(title: "New web tab", detail: "A website, a search, or a task for Claude.", keys: ["⌘T", "⌘L"]),
            Feature(title: "Reopen a closed tab", detail: "The last tab you closed comes back where it was, as in Chrome; again for the one before. Tabs closed together come back together.", keys: ["⇧⌘T"]),
            Feature(title: "The chat on a page", detail: "Floating, below, or away. Below, drag its edge up for the whole conversation.", keys: ["⌘J"]),
            Feature(title: "Claude’s tabs", detail: "One group per chat, in the profile it’s signed in as. Keep or close them once it’s done.", keys: ["⇧⌘K"]),
            Feature(title: "History and bookmarks", detail: "Where you’ve been, what you kept with the star, what you downloaded.", keys: ["⌘Y", "⌥⌘B"]),
            Feature(title: "Several devices", detail: "One page on a phone, a tablet and a laptop at once.", keys: ["⌥⌘R"]),
        ]),
        ("Typing", [
            Feature(title: "Mac editing keys in the terminal", detail: "Word and line jumps and deletes.", keys: ["⌥←→", "⌘←→", "⌥⌫", "⌘⌫"]),
            Feature(title: "Text size", detail: "The terminal and the chat together.", keys: ["⌘+", "⌘−", "⌘0"]),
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

/// One way Atlast can sit in the window, drawn small: Chrome's tabs on top of a toolbar, or
/// Safari's floating capsules.
struct VibeChoice: View {
    let vibe: BrowserVibe
    let on: Bool
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            VStack(spacing: 6) {
                preview
                    .frame(width: 92, height: 58)
                    .clipShape(.rect(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(on ? Color(Theme.accent) : Color(Theme.hairline), lineWidth: on ? 2 : 1))
                Text(vibe.title)
                    .fixedSize()
                    .font(Theme.ui(12, on ? .semibold : .regular))
                    .foregroundStyle(Color(on ? Theme.text : Theme.textMuted))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.pointer)
        .help(vibe.help)
        .accessibilityLabel(vibe.title)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder private var preview: some View {
        let page = Color(Theme.terminal)
        if vibe == .chrome {
            VStack(spacing: 0) {
                HStack(spacing: 3) {
                    Circle().fill(Color.red.opacity(0.8)).frame(width: 4)
                    Circle().fill(Color.yellow.opacity(0.8)).frame(width: 4)
                    Circle().fill(Color.green.opacity(0.8)).frame(width: 4)
                    UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3).fill(page).frame(width: 22, height: 9)
                        .padding(.leading, 4)
                    RoundedRectangle(cornerRadius: 2).fill(Color.blue).frame(width: 10, height: 5)
                    Spacer()
                }
                .padding(.horizontal, 5)
                .frame(height: 12, alignment: .bottom)
                HStack(spacing: 3) {
                    Capsule().fill(Color(Theme.raised)).frame(height: 5)
                    Circle().fill(Color.blue).frame(width: 5)
                }
                .padding(.horizontal, 5)
                .frame(height: 10)
                .background(page)
                HStack(spacing: 0) {
                    Rectangle().fill(Color(Theme.raised)).frame(width: 20)
                    Rectangle().fill(page)
                }
            }
            .background(Color(Theme.chrome))
        } else if vibe == .safariFull {
            ZStack(alignment: .leading) {
                VStack(spacing: 0) {
                    HStack(spacing: 3) {
                        Capsule().fill(Color(Theme.raised)).frame(width: 12, height: 5)
                        Spacer(minLength: 2)
                        Capsule().fill(Color(Theme.raised)).frame(width: 24, height: 5)
                        Spacer(minLength: 2)
                    }
                    .padding(.leading, 30)
                    .frame(height: 12)
                    // The page, from edge to edge behind the sidebar.
                    LinearGradient(colors: [Color.blue.opacity(0.55), Color.cyan.opacity(0.35)], startPoint: .leading, endPoint: .trailing)
                        .background(page)
                }
                RoundedRectangle(cornerRadius: 4).fill(Color(Theme.chrome).opacity(0.85))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color(Theme.hairline), lineWidth: 0.5))
                    .overlay(alignment: .topLeading) {
                        HStack(spacing: 2) {
                            Circle().fill(Color.red.opacity(0.8)).frame(width: 3)
                            Circle().fill(Color.yellow.opacity(0.8)).frame(width: 3)
                            Circle().fill(Color.green.opacity(0.8)).frame(width: 3)
                        }
                        .frame(height: 3)
                        .padding(4)
                    }
                    .frame(width: 24)
                    .padding(3)
            }
            .background(Color(Theme.chrome))
        } else {
            VStack(spacing: 3) {
                HStack(spacing: 3) {
                    Capsule().fill(Color(Theme.raised)).frame(width: 18, height: 6)
                    Spacer(minLength: 2)
                    Capsule().fill(Color(Theme.raised)).frame(width: 30, height: 6)
                    Spacer(minLength: 2)
                }
                .padding(.leading, 14)
                HStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 3).fill(Color(Theme.raised)).frame(width: 20)
                    VStack(spacing: 3) {
                        RoundedRectangle(cornerRadius: 2).fill(Color(Theme.raised)).frame(height: 6)
                        RoundedRectangle(cornerRadius: 3).fill(page)
                    }
                }
            }
            .padding(4)
            .background(Color(Theme.chrome))
        }
    }
}
