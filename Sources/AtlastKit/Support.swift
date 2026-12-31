import AppKit
import SwiftUI
import WebKit
import Observation

extension NSObject {
    /// Turns one of WebKit's private switches on or off, if this macOS has it.
    func setPrivate(_ key: String, _ on: Bool) {
        if responds(to: NSSelectorFromString("_set" + key.prefix(1).uppercased() + key.dropFirst() + ":")) { setValue(on, forKey: key) }
    }
}

extension String {
    /// A site's name without the "www." nobody says.
    var withoutWWW: String { hasPrefix("www.") ? String(dropFirst(4)) : self }

    /// The site a host belongs to: "accounts.google.com" and "mail.google.com" are both google.com, one place with one
    /// account. Two people's pages at github.io are two sites, and so are two addresses like 192.168.0.1.
    var site: String {
        let host = lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]."))
        guard !host.contains(":"), host.contains("."), !host.allSatisfy({ $0.isNumber || $0 == "." }) else { return host }
        // macOS knows which endings are open to anyone ("com", "co.uk", "github.io"); WebKit keeps cookies apart by it.
        guard let isShared = Self.isSharedEnding, !isShared(host as CFString) else { return host }
        var site = host[...]
        while let dot = site.firstIndex(of: ".") {
            let rest = site[site.index(after: dot)...]
            if !rest.contains(".") || isShared(String(rest) as CFString) { break }
            site = rest
        }
        return String(site)
    }

    private static let isSharedEnding = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_CFHostIsDomainTopLevel")
        .map { unsafeBitCast($0, to: (@convention(c) (CFString) -> Bool).self) }
}

/// Holds Claude's web views in a hidden window so they keep a real size and keep working
/// while you look at something else. Your own background tabs are simply detached, which lets
/// WebKit throttle them the way Safari does.
@MainActor
enum Offscreen {
    private static var claudeViews = Set<ObjectIdentifier>()

    #if DEBUG
    /// A copy tested behind your windows runs its pages as if on screen; with SHANNON_PAGES_SLEEP they sleep as they really do.
    static let testsStayAwake = ProcessInfo.processInfo.environment["SHANNON_BACKGROUND"] != nil
        && ProcessInfo.processInfo.environment["SHANNON_PAGES_SLEEP"] == nil
    #endif

    static func adopt(_ webView: WKWebView) {
        claudeViews.insert(ObjectIdentifier(webView))
        setAwake(webView, true)
        park(webView)
    }

    /// No longer one of Claude's (you took it over, or it closed): it rests out of sight like your own tabs.
    static func release(_ webView: WKWebView) {
        claudeViews.remove(ObjectIdentifier(webView))
        rest(webView)
        resting[ObjectIdentifier(webView)] = nil
    }

    /// One of Claude's tabs while its chat is idle: it stops running as if on screen, as your own tabs do out of
    /// sight (no animation frames, timers slowed, then suspended), until Claude uses the browser again. Awake,
    /// a dashboard or video in a tab Claude was done with kept a whole CPU core busy for nothing.
    /// `suspended` false: slowed only, so an upload or a report it left going there still gets done.
    static func rest(_ webView: WKWebView, suspended: Bool = true) {
        resting[ObjectIdentifier(webView)] = suspended
        // Out of the window that keeps it going, as your own tabs leave the screen; unless you're looking at it.
        if isParked(webView) { webView.removeFromSuperview() }
        setAwake(webView, false)
        let preferences = webView.configuration.preferences
        preferences.inactiveSchedulingPolicy = suspended ? .suspend : .throttle
        for key in slowing { preferences.setPrivate(key, true) }
    }
    private static let slowing = ["hiddenPageDOMTimerThrottlingEnabled", "pageVisibilityBasedProcessSuppressionEnabled"]

    /// Back to work: Claude is using the browser again.
    static func wake(_ webView: WKWebView) {
        resting[ObjectIdentifier(webView)] = nil
        keepAwake(webView.configuration.preferences)
        setAwake(webView, true)
        if webView.superview == nil { park(webView) }
    }

    /// Those that rest, and whether they're suspended.
    private static var resting: [ObjectIdentifier: Bool] = [:]
    static func isResting(_ webView: WKWebView) -> Bool { resting[ObjectIdentifier(webView)] != nil }
    static func isSuspended(_ webView: WKWebView) -> Bool { resting[ObjectIdentifier(webView)] == true }

    /// Claude's tabs run as if on screen even when nobody is looking: the page sees itself as visible
    /// (document.visibilityState, requestAnimationFrame, full-speed timers), so sites that wait for a
    /// visible tab (QuickBooks reports, lazy dashboards) load in the background. Without this, a parked
    /// view counts as hidden: no animation frames and timers slowed to a few a second.
    /// WebKit has no public switch for the occlusion part.
    static func setAwake(_ webView: WKWebView, _ awake: Bool) { webView.setPrivate("windowOcclusionDetectionEnabled", !awake) }

    /// The same for a Claude tab's settings, before its web view is made.
    static func keepAwake(_ preferences: WKPreferences) {
        preferences.inactiveSchedulingPolicy = .none
        for key in slowing { preferences.setPrivate(key, false) }
    }

    /// Called when a web view leaves the screen.
    static func stash(_ webView: WKWebView) {
        let id = ObjectIdentifier(webView)
        if claudeViews.contains(id), resting[id] == nil { park(webView) } else { webView.removeFromSuperview() }
    }

    private static let window: NSWindow = {
        let window = NSWindow(contentRect: NSRect(x: -30000, y: -30000, width: 1280, height: 860),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true
        // Never a window you see or go to: Mission Control laid out this one, far off every screen, and showed
        // nothing at all; ⌘` and the Window menu skip it too.
        window.collectionBehavior = [.transient, .ignoresCycle, .fullScreenNone]
        window.isExcludedFromWindowsMenu = true
        window.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 1280, height: 860))
        window.orderBack(nil)
        // macOS can bring a window like this back on screen (after Mission Control, a display change): there
        // it sat over your own window, under the pointer, so the page beneath didn't scroll. Always back out.
        for name in [NSWindow.didMoveNotification, NSWindow.didChangeScreenNotification] {
            NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { _ in
                MainActor.assumeIsolated { keepOffScreen() }
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { keepOffScreen() }
        }
        return window
    }()

    private static let away = NSPoint(x: -30000, y: -30000)

    private static func keepOffScreen() {
        if window.frame.origin != away { window.setFrameOrigin(away) }
    }

    /// Kept going behind the scenes (one of Claude's tabs), not shown.
    static func isParked(_ webView: WKWebView) -> Bool { webView.superview === window.contentView }

    static func park(_ webView: WKWebView) {
        keepOffScreen()
        guard let content = window.contentView, webView.superview !== content else { return }
        webView.removeFromSuperview()
        webView.frame = content.bounds
        webView.autoresizingMask = [.width, .height]
        content.addSubview(webView)
    }
}

// MARK: History

struct Visit: Codable, Identifiable, Hashable, Sendable {
    var id: String { url + "\(date.timeIntervalSince1970)" }
    let url: String
    let title: String
    let date: Date
}

/// Each profile keeps its own history, in Profiles/<id>/history.json, loaded the first time it's needed.
@MainActor @Observable
final class HistoryStore {
    nonisolated static let limit = 20_000
    /// Bumped on every change so views showing history refresh.
    private(set) var revision = 0
    @ObservationIgnored private var visits: [String: [Visit]] = [:]
    @ObservationIgnored private var saveTasks: [String: Task<Void, Never>] = [:]

    func record(_ url: URL, title: String, profile: String) {
        guard let scheme = url.scheme, scheme.hasPrefix("http") else { return }
        let string = url.absoluteString
        var list = load(profile)
        if list.first?.url == string { return }
        list.insert(Visit(url: string, title: title, date: .now), at: 0)
        store(list, profile: profile)
    }

    /// A page's title often comes after the page.
    func retitle(_ url: URL, _ title: String, profile: String) {
        guard !title.isEmpty else { return }
        var list = load(profile)
        guard let i = list.prefix(20).firstIndex(where: { $0.url == url.absoluteString }), list[i].title != title else { return }
        list[i] = Visit(url: list[i].url, title: title, date: list[i].date)
        // Titles that tick ("(3) Inbox", a timer) changed it every few seconds: what you've visited is the same,
        // so the address bar's completions and the start page aren't worked out again.
        store(list, profile: profile, changed: false)
    }

    /// Adds imported visits, newest first, without duplicating ones already there. There can be twenty thousand, so
    /// they're sorted away from the window.
    func merge(_ imported: [Visit], profile: String) async {
        let existing = load(profile)
        let merged = await Task.detached { Self.merged(imported, into: existing) }.value
        // Pages visited in the meantime are newer than any of them.
        let known = Set(existing.prefix(1).map(\.id)), since = load(profile).prefix { !known.contains($0.id) }
        store(Self.merged(Array(since), into: merged), profile: profile)
    }

    nonisolated private static func merged(_ imported: [Visit], into existing: [Visit]) -> [Visit] {
        guard !imported.isEmpty else { return existing }
        let known = Set(existing.map(\.id))
        return (existing + imported.filter { !known.contains($0.id) }).sorted { $0.date > $1.date }
    }

    func search(_ text: String, profile: String) -> [Visit] {
        _ = revision
        let list = load(profile)
        guard !text.isEmpty else { return Array(list.prefix(300)) }
        let query = text.lowercased()
        // Most visits don't have it, and their bytes say so much faster than their letters: with a full history, every
        // key typed in ⌘K waited an eighth of a second. Not for what can be written in more than one way: accents,
        // and the two signs Greek has a twin of.
        let plain = query.utf8.allSatisfy { $0 < 0x80 && $0 != UInt8(ascii: ";") && $0 != UInt8(ascii: "`") }
        var bytes = query
        return bytes.withUTF8 { bytes in
            func says(_ text: String) -> Bool {
                var text = text.lowercased()
                if plain, text.withUTF8({ memmem($0.baseAddress, $0.count, bytes.baseAddress, bytes.count) }) == nil { return false }
                return text.contains(query)
            }
            return Array(list.lazy.filter { says($0.url) || says($0.title) }.prefix(300))
        }
    }

    /// What typing in the address bar completes to: the most visited site starting with what's typed
    /// ("yo" → "youtube.com"), or once there's a "/", the most visited address starting with it.
    func completion(for typed: String, profile: String) -> String? {
        var query = typed.lowercased()
        for prefix in ["https://", "http://"] where query.hasPrefix(prefix) { query.removeFirst(prefix.count) }
        query = query.withoutWWW
        guard !query.isEmpty, !query.contains(" ") else { return nil }
        guard let best = mostVisited(profile, whole: query.contains("/")).first(where: { $0.hasPrefix(query) && $0 != query }) else { return nil }
        // Keep what was typed as it was typed; add the rest.
        return typed + best.dropFirst(query.count)
    }

    /// Each address taken apart once: a page visited doesn't mean reading the twenty thousand before it again.
    @ObservationIgnored private var parts: [String: (site: String, address: String)?] = [:]
    @ObservationIgnored private var ranked: [String: (revision: Int, list: [String])] = [:]

    /// Sites, or whole addresses (both without scheme or "www."), most visited first.
    private func mostVisited(_ profile: String, whole: Bool) -> [String] {
        let kind = profile + (whole ? "/" : "")
        if let known = ranked[kind], known.revision == revision { return known.list }
        var table: [String: (count: Int, order: Int)] = [:]
        for (order, visit) in load(profile).enumerated() {
            guard let (site, address) = part(visit.url), !whole || address != site else { continue }
            table[whole ? address : site, default: (0, order)].count += 1
        }
        let list = table.sorted { $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.value.order < $1.value.order }.map(\.key)
        ranked[kind] = (revision, list)
        return list
    }

    private func part(_ url: String) -> (site: String, address: String)? {
        if let known = parts[url] { return known }
        var part: (site: String, address: String)?
        if let parsed = URL(string: url), let site = parsed.host()?.lowercased().withoutWWW {
            var address = site + parsed.path()
            if address.hasSuffix("/") { address.removeLast() }
            part = (site, address)
        }
        parts[url] = .some(part)
        return part
    }

    /// The sites you go to most in a profile, most first.
    func topSites(profile: String, limit: Int) -> [String] {
        _ = revision
        return Array(mostVisited(profile, whole: false).prefix(limit))
    }

    func remove(_ visit: Visit, profile: String) {
        store(load(profile).filter { $0.id != visit.id }, profile: profile)
    }

    /// Clears history from a date on (distantPast clears it all).
    func clear(since date: Date, profile: String) {
        store(load(profile).filter { $0.date < date }, profile: profile)
    }

    func forget(profile: String) {
        visits[profile] = nil
        saveTasks.removeValue(forKey: profile)?.cancel()
    }

    private func load(_ profile: String) -> [Visit] {
        if let list = visits[profile] { return list }
        var file = Atlast.directory(for: profile).appending(path: "history.json")
        // History from before profiles had their own goes to Personal.
        let shared = Atlast.support.appending(path: "history.json")
        if profile == "personal", !FileManager.default.fileExists(atPath: file.path),
           FileManager.default.fileExists(atPath: shared.path) {
            file = shared
        }
        let list: [Visit] = Atlast.read(file) ?? []
        visits[profile] = list
        return list
    }

    private func store(_ list: [Visit], profile: String, changed: Bool = true) {
        visits[profile] = Array(list.prefix(Self.limit))
        if changed { revision += 1 }
        // One already on its way takes this along: a page whose title ticks would put it off for ever.
        guard saveTasks[profile] == nil else { return }
        saveTasks[profile] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, !Task.isCancelled, let list = self.visits[profile] else { return }
            self.saveTasks[profile] = nil
            await Task.detached { Self.write(list, profile: profile) }.value
        }
    }

    private nonisolated static func write(_ list: [Visit], profile: String) {
        guard Atlast.write(list, to: Atlast.directory(for: profile).appending(path: "history.json")), profile == "personal" else { return }
        try? FileManager.default.removeItem(at: Atlast.support.appending(path: "history.json"))
    }

    /// The app is quitting: what hasn't been written yet is, now.
    func flush() {
        for (profile, task) in saveTasks {
            task.cancel()
            if let list = visits[profile] { Self.write(list, profile: profile) }
        }
        saveTasks = [:]
    }
}

// MARK: Find in page

struct FindBar: View {
    @Environment(Browser.self) private var browser
    @State private var query = ""
    @State private var found = true
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(.look(Look.muted)).padding(.trailing, 7)
            TextField("", text: $query)
                .textFieldStyle(.plain)
                .focused($focused)
                .lookPrompt("Find on this page", query)
                .font(Look.body)
                .frame(width: 200)
                .onChange(of: query) { find(backwards: false, asTyped: true) }
                .onSubmit { find(backwards: NSEvent.modifierFlags.contains(.shift)) }
            if !found && !query.isEmpty { Text("Not found").font(Look.label).foregroundStyle(.look(Look.muted)).padding(.trailing, 6) }
            LookIcon("chevron.up", "Previous match", keys: "⇧⌘G", size: 12) { find(backwards: true) }
            LookIcon("chevron.down", "Next match", keys: "⌘G", size: 12) { find(backwards: false) }
            LookIcon("xmark", "Close", keys: "esc", size: 12) { browser.findVisible = false }
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .frame(height: 40)
        .pageCard()
        .background(EscapeKey { browser.findVisible = false })
        .background {
            // While you type here the menu's ⌘G goes to the field, which has nothing to find in.
            if focused {
                Group {
                    Button("") { find(backwards: false) }.keyboardShortcut("g", modifiers: .command)
                    Button("") { find(backwards: true) }.keyboardShortcut("g", modifiers: [.command, .shift])
                }
                .opacity(0).accessibilityHidden(true)
            }
        }
        .onAppear { focused = true }
        .onChange(of: browser.findStep) { find(backwards: browser.findStep.backwards) }
    }

    private func find(backwards: Bool, asTyped: Bool = false) {
        guard !query.isEmpty, let webView = browser.currentTab?.webView else { return }
        let config = WKFindConfiguration()
        config.backwards = backwards
        config.wraps = true
        Task {
            // Typing on stays at the match you're on, while it still is one.
            if asTyped { _ = try? await webView.evaluateJavaScript("getSelection().rangeCount && getSelection().collapseToStart(), 0") }
            let result = try? await webView.find(query, configuration: config)
            found = result?.matchFound ?? false
        }
    }
}

// MARK: Address field (AppKit, so it always takes the keyboard)

struct AddressField: NSViewRepresentable {
    @Binding var text: String
    var focusTick: Int
    /// The tab whose address it shows; switching tabs ends any editing.
    var tabID: UUID?
    var fullURL: () -> String
    /// What the typed text completes to, from history ("yo" → "youtube.com").
    var complete: (String) -> String? = { _ in nil }
    /// Where what's typed would go, as it's typed: the page can start loading ahead (LoadingAhead).
    var onPreview: (String) -> Void = { _ in }
    var onCommit: (String) -> Void
    var onEditingChanged: (Bool) -> Void
    var alignment: NSTextAlignment = .center
    var placeholder = "Search or enter website"
    var size: CGFloat = 13
    /// Takes the keyboard as it appears (the new tab's field).
    var startsFocused = false
    /// ⇧Return, with what was typed and not what it completed to.
    var onShiftCommit: ((String) -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> FocusingTextField {
        let field = FocusingTextField()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: size)
        let place = NSMutableParagraphStyle()
        place.alignment = alignment
        place.lineBreakMode = .byTruncatingTail
        field.placeholderAttributedString = NSAttributedString(string: placeholder, attributes: [
            .font: NSFont.systemFont(ofSize: size), .foregroundColor: Look.faint, .paragraphStyle: place])
        field.alignment = alignment
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.cell?.lineBreakMode = .byTruncatingTail
        field.delegate = context.coordinator
        // AppKit gives the first text field the keyboard when the window opens; hand it back to the page.
        let coordinator = context.coordinator
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak field, weak coordinator] in
            if let field, coordinator?.asked != true, field.currentEditor() != nil { field.window?.makeFirstResponder(nil) }
        }
        field.willFocus = { [weak field] in
            guard let field, field.currentEditor() == nil else { return }
            field.alignment = .left
            field.stringValue = context.coordinator.parent.fullURL()
            context.coordinator.typed = ""
        }
        if startsFocused { context.coordinator.focus(field) }
        field.onFocus = { context.coordinator.parent.onEditingChanged(true) }
        field.onBlur = { context.coordinator.parent.onEditingChanged(false) }
        return field
    }

    func updateNSView(_ field: FocusingTextField, context: Context) {
        context.coordinator.parent = self
        if field.currentEditor() == nil {
            if field.stringValue != text { field.stringValue = text }
            field.alignment = alignment
        }
        let tabChanged = tabID != context.coordinator.lastTabID
        context.coordinator.lastTabID = tabID
        if focusTick != context.coordinator.lastTick {
            context.coordinator.lastTick = focusTick
            context.coordinator.focus(field)
        } else if tabChanged, field.currentEditor() != nil {
            context.coordinator.stopGuarding()
            field.window?.makeFirstResponder(nil)
            field.stringValue = text
            field.alignment = alignment
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: AddressField
        var lastTick: Int
        var lastTabID: UUID?

        init(_ parent: AddressField) {
            self.parent = parent
            self.lastTick = parent.focusTick
            self.lastTabID = parent.tabID
        }

        private var guarding: Task<Void, Never>?
        /// It was asked to take the keyboard, so it isn't handed back.
        private(set) var asked = false
        private var clickMonitor: Any?

        /// Asked for the keyboard (⌘T, ⌘L). Taken at once, then held for a moment: putting the new tab's
        /// page in place, or SwiftUI handing focus to a button (with keyboard navigation turned on in
        /// System Settings), can otherwise take it away before the first key is typed. A click anywhere,
        /// Return or Escape lets go.
        func focus(_ field: FocusingTextField) {
            stopGuarding()
            asked = true
            clickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
                MainActor.assumeIsolated { self?.stopGuarding() }
                return event
            }
            guarding = Task { @MainActor [weak self, weak field] in
                for _ in 0..<30 {
                    guard let field else { break }
                    // A new tab's field isn't in the window yet at first.
                    if let window = field.window, field.currentEditor() == nil {
                        if !window.isKeyWindow { window.makeKeyAndOrderFront(nil) }
                        window.makeFirstResponder(field)
                    }
                    try? await Task.sleep(for: .milliseconds(40))
                    if Task.isCancelled { return }
                }
                self?.stopGuarding()
            }
        }

        func stopGuarding() {
            guarding?.cancel()
            guarding = nil
            if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
            clickMonitor = nil
        }

        /// What was typed, without the completion shown after it.
        var typed = ""

        /// Typing at the end completes from history, the added part selected so typing on replaces it and
        /// Return goes there. Deleting doesn't complete again.
        func controlTextDidChange(_ note: Notification) {
            guard let field = note.object as? NSTextField else { return }
            defer { parent.text = field.stringValue }
            guard let editor = field.currentEditor() as? NSTextView else { return }
            let text = editor.string
            let length = (text as NSString).length
            let deleting = length <= (typed as NSString).length
            typed = text
            let selection = editor.selectedRange()
            guard !deleting, selection.location == length, selection.length == 0, !editor.hasMarkedText(),
                  let full = parent.complete(text), full.count > text.count else {
                if !deleting, !editor.hasMarkedText() { parent.onPreview(text) }
                return
            }
            parent.onPreview(full)
            editor.string = full
            editor.setSelectedRange(NSRange(location: length, length: (full as NSString).length - length))
        }

        func controlTextDidEndEditing(_ note: Notification) {
            parent.onEditingChanged(false)
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            let returns = [#selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertLineBreak(_:)), #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:))]
            if let ask = parent.onShiftCommit, returns.contains(selector), NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                stopGuarding()
                let task = typed.isEmpty ? control.stringValue : typed
                control.window?.makeFirstResponder(nil) // first: the new chat's message field takes it next
                typed = ""
                ask(task)
                return true
            }
            if selector == #selector(NSResponder.insertNewline(_:)) {
                stopGuarding()
                parent.onCommit(control.stringValue)
                control.window?.makeFirstResponder(nil)
                return true
            }
            if selector == #selector(NSResponder.cancelOperation(_:)) {
                // Escape first takes back a completion, then leaves the field.
                if textView.string != typed, textView.selectedRange().length > 0, textView.string.hasPrefix(typed) {
                    textView.string = typed
                    parent.text = typed
                    return true
                }
                stopGuarding()
                control.window?.makeFirstResponder(nil)
                return true
            }
            return false
        }
    }
}

final class FocusingTextField: NSTextField {
    var onFocus: (() -> Void)?
    var onBlur: (() -> Void)?

    /// Called whenever the field editor goes away, even if nothing was typed (AppKit only sends
    /// controlTextDidEndEditing after a change, which left the bar thinking it was still being edited).
    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        onBlur?()
    }

    /// Puts the full address in before editing starts: changing the text once the field editor is up
    /// cancels the editing (a click starts it again, which is why clicking worked and ⌘T didn't).
    var willFocus: (() -> Void)?

    override func becomeFirstResponder() -> Bool {
        willFocus?()
        let accepted = super.becomeFirstResponder()
        if accepted {
            onFocus?()
            DispatchQueue.main.async { [weak self] in self?.currentEditor()?.selectAll(nil) }
        }
        return accepted
    }
}
