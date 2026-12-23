import AppKit
import SwiftUI

/// Every question the app asks you, as one dialog, in the window it's about: the title asks, the text says
/// what happens and what doesn't, then Cancel and the action, always at the right. Red is only for what
/// can't be undone. Esc cancels, Return does the safe thing.
@MainActor @Observable
public final class Dialogs {
    public static let shared = Dialogs()

    public struct Choice: Identifiable {
        public let id: Int
        public let title: String
        public let kind: LookButtonStyle.Kind
    }

    struct Ask: Identifiable {
        let id = UUID()
        let window: ObjectIdentifier
        let title: String
        let text: String
        let detail: String?
        /// Left to right; the first one is what Esc picks.
        let choices: [Choice]
        /// What Return picks.
        let safe: Int
        /// A text to fill in (a page's prompt), with what's in it to begin with.
        let input: String?
        /// It came up by itself (a page you're not looking at asks): keys go on to what you're typing in, and
        /// only a click answers it.
        let quiet: Bool
        /// The choices after the first are rows, not buttons.
        let list: Bool
        let done: (Int, String) -> Void
    }

    private(set) var asks: [Ask] = []
    /// The windows that can show one.
    @ObservationIgnored private var hosts: [ObjectIdentifier: WeakWindow] = [:]
    @ObservationIgnored private var monitor: Any?
    struct WeakWindow { weak var window: NSWindow? }

    func host(_ window: NSWindow) { hosts[ObjectIdentifier(window)] = WeakWindow(window: window) }

    func current(in window: NSWindow?) -> Ask? {
        guard let window else { return nil }
        let id = ObjectIdentifier(window)
        return asks.first { $0.window == id }
    }

    /// Where to ask: the window it's about, else the one in use.
    private func place(_ window: NSWindow?) -> NSWindow? {
        hosts = hosts.filter { $0.value.window != nil }
        func hosting(_ w: NSWindow?) -> NSWindow? { w.flatMap { hosts[ObjectIdentifier($0)] == nil || !$0.isVisible ? nil : $0 } }
        return hosting(window) ?? hosting(window?.parent) ?? hosting(NSApp.keyWindow) ?? hosting(NSApp.mainWindow)
            ?? NSApp.orderedWindows.lazy.compactMap { hosting($0) }.first
    }

    // MARK: Asking

    /// "Delete “Work”?" with Cancel and the action. True: go on.
    public func confirm(_ title: String, _ text: String, action: String, danger: Bool = false, cancel: String = "Cancel", quiet: Bool = false,
                        in window: NSWindow? = nil) async -> Bool {
        await choose(title, text, [cancel, action], danger: danger, quiet: quiet, in: window) == 1
    }

    /// Something to know, with one button.
    public func tell(_ title: String, _ text: String, button: String = "OK", quiet: Bool = false, in window: NSWindow? = nil) async {
        _ = await show(title, text, detail: nil, choices: [Choice(id: 0, title: button, kind: .main)], safe: 0, input: nil, quiet: quiet, in: window)
    }

    /// Several ways to go on; the first is the way out. The last is the action.
    public func choose(_ title: String, _ text: String, _ choices: [String], danger: Bool = false, quiet: Bool = false, in window: NSWindow? = nil) async -> Int {
        let made = choices.enumerated().map { i, name in
            Choice(id: i, title: name, kind: i == choices.count - 1 && i > 0 ? (danger ? .danger : .main) : .plain)
        }
        return await show(title, text, detail: nil, choices: made, safe: danger ? 0 : made.count - 1, input: nil, quiet: quiet, in: window).0
    }

    /// One of a list; nil: none.
    public func pick(_ title: String, _ options: [String], in window: NSWindow? = nil) async -> Int? {
        let made = [Choice(id: 0, title: "Cancel", kind: .plain)] + options.enumerated().map { Choice(id: $0.offset + 1, title: $0.element, kind: .plain) }
        let answer = await show(title, "", detail: nil, choices: made, safe: 0, input: nil, list: true, in: window).0
        return answer == 0 ? nil : answer - 1
    }

    /// A line to fill in; nil: cancelled.
    public func prompt(_ title: String, _ text: String, initial: String, action: String = "OK", quiet: Bool = false, in window: NSWindow? = nil) async -> String? {
        let answer = await show(title, text, detail: nil,
                                choices: [Choice(id: 0, title: "Cancel", kind: .plain), Choice(id: 1, title: action, kind: .main)],
                                safe: 1, input: initial, quiet: quiet, in: window)
        return answer.0 == 1 ? answer.1 : nil
    }

    private func show(_ title: String, _ text: String, detail: String?, choices: [Choice], safe: Int, input: String?,
                      list: Bool = false, quiet: Bool = false, in window: NSWindow?) async -> (Int, String) {
        guard let window = place(window) else { return Self.alert(title, text, choices: choices, input: input) }
        if window.isMiniaturized { window.deminiaturize(nil) }
        watchKeys()
        return await withCheckedContinuation { continuation in
            asks.append(Ask(window: ObjectIdentifier(window), title: title, text: text, detail: detail, choices: choices, safe: safe, input: input, quiet: quiet, list: list) {
                continuation.resume(returning: ($0, $1))
            })
        }
    }

    func answer(_ ask: Ask, _ choice: Int, text: String = "") {
        guard asks.contains(where: { $0.id == ask.id }) else { return }
        asks.removeAll { $0.id == ask.id }
        if asks.isEmpty, let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        ask.done(choice, text)
    }

    /// The window went: whatever it asked is answered by its way out.
    public func closed(_ window: NSWindow) {
        hosts[ObjectIdentifier(window)] = nil
        for ask in asks where ask.window == ObjectIdentifier(window) { answer(ask, 0) }
    }

    /// Typed text, for the dialog that has a field.
    @ObservationIgnored var typed = ""

    /// While one is up its window's keys are its own: they never reach the terminal or the page behind it.
    private func watchKeys() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let window = event.windowNumber, code = event.keyCode, command = event.modifierFlags.contains(.command)
            return MainActor.assumeIsolated { self?.takes(code, command: command, in: NSApp.window(withWindowNumber: window)) ?? false } ? nil : event
        }
    }

    /// Whether the dialog in that window takes the key.
    private func takes(_ code: UInt16, command: Bool, in window: NSWindow?) -> Bool {
        guard let ask = current(in: window ?? NSApp.keyWindow), !ask.quiet else { return false }
        switch code {
        case 53: answer(ask, 0)
        case 36, 76: answer(ask, ask.safe, text: typed)
        // Into its own field, and the app's own shortcuts (⌘Q, ⌘C) still work.
        default: return ask.input == nil && !command
        }
        return true
    }

    /// No window of ours to show it in.
    private static func alert(_ title: String, _ text: String, choices: [Choice], input: String?) -> (Int, String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        for choice in choices.reversed() {
            let button = alert.addButton(withTitle: choice.title)
            button.hasDestructiveAction = choice.kind == .danger
        }
        var field: NSTextField?
        if let input {
            let made = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
            made.stringValue = input
            alert.accessoryView = made
            field = made
        }
        let picked = choices.count - 1 - (alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue)
        return (min(max(picked, 0), choices.count - 1), field?.stringValue ?? "")
    }
}

/// Puts a window's dialogs over everything in it. Once per window, outermost.
public struct DialogLayer: View {
    @State private var window: NSWindow?
    private let dialogs = Dialogs.shared
    public init() {}

    public var body: some View {
        ZStack {
            if let ask = dialogs.current(in: window) {
                Color.look(Look.dim).contentShape(.rect).onTapGesture {}.accessibilityHidden(true)
                DialogCard(ask: ask).id(ask.id).transition(.scale(scale: 0.97).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.18), value: dialogs.current(in: window)?.id)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(WindowFinder { window = $0; dialogs.host($0) }.allowsHitTesting(false))
        .allowsHitTesting(dialogs.current(in: window) != nil)
        .ignoresSafeArea()
    }
}

/// Tells which window a view is in.
public struct WindowFinder: NSViewRepresentable {
    let found: (NSWindow) -> Void
    public init(_ found: @escaping (NSWindow) -> Void) { self.found = found }
    public func makeNSView(context: Context) -> NSView { Finder(found) }
    public func updateNSView(_ view: NSView, context: Context) {}

    private final class Finder: NSView {
        let found: (NSWindow) -> Void
        init(_ found: @escaping (NSWindow) -> Void) { self.found = found; super.init(frame: .zero) }
        required init?(coder: NSCoder) { fatalError() }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            DispatchQueue.main.async { [found] in found(window) }
        }
    }
}

private struct DialogCard: View {
    let ask: Dialogs.Ask
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        DialogFrame(ask.title, width: 440, close: { Dialogs.shared.answer(ask, 0) }) {
            if !ask.text.isEmpty {
                ScrollView {
                    Text(ask.text).font(Look.reading).lineSpacing(3).foregroundStyle(.look(Look.text).opacity(0.86))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 280)
                .fixedSize(horizontal: false, vertical: true)
            }
            if ask.list {
                VStack(spacing: 6) {
                    ForEach(ask.choices.dropFirst()) { choice in
                        Button { Dialogs.shared.answer(ask, choice.id) } label: { Text(choice.title).frame(maxWidth: .infinity, alignment: .leading) }
                            .buttonStyle(.look(.plain, height: 36))
                    }
                }
            }
            if ask.input != nil {
                LookField("Answer", text: $text, focus: $focused)
                    .onAppear { text = ask.input ?? ""; Dialogs.shared.typed = text; focused = !ask.quiet }
                    .onChange(of: text) { _, new in Dialogs.shared.typed = new }
            }
        } buttons: {
            ForEach(ask.list ? Array(ask.choices.prefix(1)) : ask.choices) { choice in
                Button(choice.title) { Dialogs.shared.answer(ask, choice.id, text: text) }
                    .buttonStyle(.look(choice.kind, height: 34))
            }
        }
    }
}

/// What every dialog is drawn in, a question's or a form's: title and ×, what it's about, buttons at the right. In
/// a window too short for it, what it's about scrolls, and the title and the buttons stay.
public struct DialogFrame<Content: View, Leading: View, Buttons: View>: View {
    let title: String
    let width: CGFloat
    let close: () -> Void
    let content: Content
    let leading: Leading
    let buttons: Buttons
    /// How tall what it's about is.
    @State private var tall: CGFloat = 600

    public init(_ title: String, width: CGFloat = 520, close: @escaping () -> Void, @ViewBuilder content: () -> Content,
                @ViewBuilder leading: () -> Leading, @ViewBuilder buttons: () -> Buttons) {
        self.title = title; self.width = width; self.close = close
        self.content = content(); self.leading = leading(); self.buttons = buttons()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 8) {
                Text(title).title(Look.dialog).foregroundStyle(.look(Look.text))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 3)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                LookIcon("xmark", "Close", size: 13, action: close)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: tall)
            .padding(.top, tall == 0 ? -18 : 0)
            HStack(spacing: 8) {
                leading
                Spacer(minLength: 8)
                buttons
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 20)
        .frame(width: width)
        .background(RoundedRectangle(cornerRadius: Look.large, style: .continuous).fill(.look(Look.card)))
        .overlay(RoundedRectangle(cornerRadius: Look.large, style: .continuous).strokeBorder(.look(Look.hairline)))
        .shadow(color: .black.opacity(0.35), radius: 30, y: 14)
        .padding(20)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}

extension DialogFrame where Leading == EmptyView {
    public init(_ title: String, width: CGFloat = 520, close: @escaping () -> Void, @ViewBuilder content: () -> Content,
                @ViewBuilder buttons: () -> Buttons) {
        self.init(title, width: width, close: close, content: content, leading: { EmptyView() }, buttons: buttons)
    }
}
