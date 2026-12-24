import SwiftUI
import WebKit

/// The page itself, with what floats on it: Claude's pointer, find, passwords. What Claude needs from you is never
/// here: that's the line above the message field.
struct BrowserPage: View {
    @Environment(Browser.self) private var browser
    /// Each of the page's corners: rounded where the card it's on ends.
    @Environment(\.atlastPageCorners) private var corners
    /// How far the page runs on past its frame, under Shannon's sidebar and right panel (Safari-like).
    @Environment(\.atlastPageReach) private var reach

    /// Under the sidebar the card shows, so there it takes the website's own background color.
    private var cardColor: Color {
        guard reach.leading > 0 || reach.trailing > 0, browser.canvas == nil, let tab = browser.currentTab, tab.address != nil, tab.failure == nil else { return .look(Look.card) }
        return Color(nsColor: tab.shownPageColor)
    }

    var body: some View {
        let shape = UnevenRoundedRectangle(cornerRadii: corners, style: .continuous)
        ZStack {
            // A plain card behind the page; the web view itself is never masked or shadowed by SwiftUI, so
            // scrolling stays on WebKit's fast path.
            shape.fill(cardColor).padding(.leading, -reach.leading).padding(.trailing, -reach.trailing)
            if let id = browser.seen, let session = browser.sessions.first(where: { $0.id == id }) {
                ClaudeWall(session: session).id(id).clipShape(shape)
            } else if let canvas = browser.canvas {
                DeviceCanvasView(canvas: canvas)
                    .id(ObjectIdentifier(canvas))
                    .clipShape(shape)
            } else if let tab = browser.currentTab {
                WebViewHost(webView: tab.webView, corners: corners)
                if let failure = tab.failure, !tab.isLoading {
                    FailedPage(failure: failure) { browser.reload() }.clipShape(shape)
                } else if tab.address == nil && !tab.isLoading {
                    StartPage().id(tab.id).clipShape(shape)
                }
            } else {
                StartPage().clipShape(shape)
            }
            if let pointer = browser.pointer, pointer.tabID == browser.focusedClaudeTabID {
                ClaudePointerOverlay(pointer: pointer).clipShape(shape).transition(.opacity)
            }
        }
        .overlay(alignment: .topTrailing) {
            VStack(alignment: .trailing, spacing: 8) {
                if browser.findVisible { FindBar() }
                if let tab = browser.currentTab, let ask = SiteAccess.shared.ask(on: tab.webView) { SiteAccessCard(page: tab.webView, ask: ask) }
                if let tab = browser.currentTab, PasskeyNotice.shared.asked(tab.webView) { PasskeyCard(page: tab.webView) }
                KeepQuestions()
            }
            .padding(12)
            .animation(.spring(duration: 0.35), value: browser.currentTab.map { [SiteAccess.shared.ask(on: $0.webView) != nil, PasskeyNotice.shared.asked($0.webView)] })
        }
        .animation(.easeInOut(duration: 0.25), value: browser.pointer == nil)
    }
}

/// Shows the selected tab's web view, clipped by Core Animation (no offscreen mask).
/// Tabs that leave the screen are detached, or parked if Claude is using them.
struct WebViewHost: NSViewRepresentable {
    let webView: WKWebView
    var corners = RectangleCornerRadii()

    func makeNSView(context: Context) -> NSView {
        let container = WebContainer()
        container.wantsLayer = true
        container.layer?.cornerCurve = .continuous
        container.layer?.masksToBounds = true
        round(container)
        attach(to: container)
        return container
    }

    func updateNSView(_ container: NSView, context: Context) {
        round(container)
        attach(to: container)
    }

    /// Core Animation has one radius for all the corners it rounds, and says which: a card's are all the same.
    private func round(_ container: NSView) {
        guard let layer = container.layer else { return }
        let radius = max(corners.topLeading, corners.topTrailing, corners.bottomLeading, corners.bottomTrailing)
        var which: CACornerMask = []
        if corners.topLeading > 0 { which.insert(.layerMinXMaxYCorner) }
        if corners.topTrailing > 0 { which.insert(.layerMaxXMaxYCorner) }
        if corners.bottomLeading > 0 { which.insert(.layerMinXMinYCorner) }
        if corners.bottomTrailing > 0 { which.insert(.layerMaxXMinYCorner) }
        if layer.cornerRadius != radius { layer.cornerRadius = radius }
        if layer.maskedCorners != which { layer.maskedCorners = which }
    }

    /// Going (another layout of the window shows the page now): the page goes to whoever shows it next, which
    /// this one may have taken it from in the same moment.
    static func dismantleNSView(_ container: NSView, coordinator: ()) {
        guard let container = container as? WebContainer, let webView = container.wants else { return }
        container.wants = nil
        guard webView.superview === container || webView.superview == nil else { return }
        if let next = WebContainer.all.allObjects.first(where: { $0 !== container && $0.wants === webView }) { next.take(webView) }
    }

    private func attach(to container: NSView) {
        (container as? WebContainer)?.wants = webView
        guard webView.superview !== container, !webView.fillsScreen else { return }
        let window = container.window
        var typing = false
        // The page's Web Inspector, docked beside it, comes along (WebContainer.place).
        let docked = WebInspector.dockedView(of: webView)
        for view in container.subviews where view !== docked {
            if let other = view as? WKWebView, !WebInspector.isInspectorView(other) {
                if other.fillsScreen { continue } // its video has the screen: it's put away once that's over
                // Leaving a page you were typing in: it gets the keyboard back when you come back to it.
                let had = Self.holdsKeyboard(other, in: window)
                Self.hadKeyboard.setObject(had as NSNumber, forKey: other)
                typing = typing || had
                Offscreen.stash(other)
            } else {
                // Anything else, another page's docked inspector too: it's back beside its page when that is.
                view.removeFromSuperview()
            }
        }
        (container as? WebContainer)?.place(webView)
        // As Chrome and Safari do: back on a tab whose page had the keyboard, it has it again, in the field
        // you were in (a code to paste from another tab goes straight in). A page seen for the first time
        // takes it if the page you left had it; the address bar keeps it if it had it.
        // Only ever the keyboard the page you left had: typing in the chat beside it while Claude moves from
        // tab to tab, it stays in the chat.
        let wanted = typing && (Self.hadKeyboard.object(forKey: webView)?.boolValue ?? true)
        if wanted, webView.url != nil, let window {
            DispatchQueue.main.async { [weak webView, weak window] in
                guard let webView, let window, webView.window === window else { return }
                // Nowhere now (the page that had it went), or already in this page: anything else, you put it there.
                let now = window.firstResponder
                guard now == nil || now === window || (now as? NSView).map({ $0.window !== window || $0 === webView || $0.isDescendant(of: webView) }) == true
                else { return }
                window.makeFirstResponder(webView)
            }
        }
    }

    /// Whether the keyboard was in this page when you left it, by page.
    @MainActor private static let hadKeyboard = NSMapTable<WKWebView, NSNumber>.weakToStrongObjects()

    private static func holdsKeyboard(_ page: WKWebView, in window: NSWindow?) -> Bool {
        guard let responder = window?.firstResponder as? NSView else { return false }
        return responder === page || responder.isDescendant(of: page)
    }
}

/// Holds a web view. Keys the page lets through (WebKit hands them up to here, the web view's next
/// responder) stop here: nothing above wants them, and AppKit would beep for each one, as it did on
/// YouTube's arrow keys.
class WebContainer: NSView {
    /// Every one there is, and the page each is for.
    static let all = NSHashTable<WebContainer>.weakObjects()
    weak var wants: WKWebView?

    override init(frame: NSRect) { super.init(frame: frame); Self.all.add(self); Self.watchKeyWindows() }
    required init?(coder: NSCoder) { super.init(coder: coder); Self.all.add(self); Self.watchKeyWindows() }

    /// The window you go to shows its page, wherever it was.
    private static var watching = false
    private static func watchKeyWindows() {
        guard !watching else { return }
        watching = true
        NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { note in
            let window = note.object as? NSWindow
            MainActor.assumeIsolated {
                for container in all.allObjects where container.window === window {
                    if let page = container.wants, page.superview !== container { container.take(page) }
                }
            }
        }
    }

    func take(_ webView: WKWebView) {
        guard !webView.fillsScreen else { return }
        place(webView)
    }

    /// Puts the page here, filling it; with its Web Inspector beside it when it's docked, as wide as it was.
    func place(_ webView: WKWebView) {
        let docked = WebInspector.dockedView(of: webView)
        webView.removeFromSuperview()
        webView.frame = bounds
        webView.autoresizingMask = [.width, .height]
        addSubview(webView)
        if let docked {
            if docked.superview !== self { docked.removeFromSuperview(); addSubview(docked) }
            WebInspector.layOut(page: webView, inspector: docked, in: bounds)
        }
        watch(webView)
        (webView.navigationDelegate as? TabDelegate)?.shown(webView)
    }

    /// The room a docked inspector takes from the page, for what floats over the page to stay clear of it.
    private func watch(_ webView: WKWebView) {
        frameWatch.map(NotificationCenter.default.removeObserver)
        webView.postsFrameChangedNotifications = true
        frameWatch = NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: webView, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.measure() }
        }
        measure()
    }
    private var frameWatch: NSObjectProtocol?

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        super.resizeSubviews(withOldSize: oldSize)
        measure()
    }

    private func measure() {
        guard let page = wants, page.superview === self else { return }
        WebInspector.setRoom(.init(top: 0, leading: max(0, page.frame.minX), bottom: max(0, page.frame.minY), trailing: max(0, bounds.width - page.frame.maxX)), for: page)
    }

    override func keyDown(with event: NSEvent) {}
    override func keyUp(with event: NSEvent) {}

    /// ⌘F, ⌘G and ⇧⌘G with the keyboard in the page: the Edit menu's, as in any other window.
    @objc func performFindPanelAction(_ sender: Any?) {
        guard let browser = AppState.shared.openBrowsers.first(where: { $0.window === window }) else { return }
        switch NSFindPanelAction(rawValue: UInt((sender as? NSMenuItem)?.tag ?? 1)) {
        case .next where browser.findVisible: browser.findStep.toggle(backwards: false)
        case .previous where browser.findVisible: browser.findStep.toggle(backwards: true)
        default: browser.findVisible = true
        }
    }
}

extension WKWebView {
    /// A video or a part of the page has the whole screen: WebKit has the page in a window of its own, and taking it
    /// out of there breaks its player.
    var fillsScreen: Bool { fullscreenState != .notInFullscreen }
}

/// Asked for the next match, or the one before, from the menu.
struct FindStep: Equatable {
    private(set) var count = 0
    private(set) var backwards = false
    mutating func toggle(backwards: Bool) { count += 1; self.backwards = backwards }
}

/// Behaves like a title bar: drag to move the window; double-click does what the Mac is set to do
/// (System Settings › Desktop & Dock › "Double-click a window's title bar"), zoom by default.
/// Zooming again puts the window back where it was.
public struct TitleBarArea: NSViewRepresentable {
    public init() {}
    public func makeNSView(context: Context) -> NSView { TitleBarView() }
    public func updateNSView(_ view: NSView, context: Context) {}

    private final class TitleBarView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            if event.clickCount == 2 {
                switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
                case "Minimize": window.miniaturize(nil)
                case "None", "Do Nothing": break
                default: window.zoom(nil)
                }
            } else {
                window.performDrag(with: event)
            }
        }
    }
}

extension EnvironmentValues {
    /// How round each of the page's corners is.
    @Entry var atlastPageCorners = RectangleCornerRadii()
    /// How far the page runs on past its own frame, under a sidebar and a panel.
    @Entry var atlastPageReach = EdgeInsets()
    /// Something floats over the bottom of the page (the message field): what ends there leaves room for it.
    @Entry var atlastPageFoot: CGFloat = 0
}

/// In place of a page that didn't open.
private struct FailedPage: View {
    let failure: PageFailure
    let retry: () -> Void

    var body: some View {
        LookEmpty("\(failure.url.host() ?? "This page") didn’t open", failure.reason, symbol: "wifi.exclamationmark") {
            Button("Try again", action: retry).buttonStyle(.look(.main))
        }
        .background(.look(Look.card))
    }
}
