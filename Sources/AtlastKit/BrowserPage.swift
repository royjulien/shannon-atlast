import SwiftUI
import WebKit

/// The page itself, with what floats on it: Claude's pointer, find, passwords and downloads. What Claude
/// needs from you is never here: that's the line above the message field.
struct BrowserPage: View {
    @Environment(Browser.self) private var browser
    /// The page's corners: rounded on a card (Safari vibe), square when it meets the toolbar (Chrome vibe).
    @Environment(\.atlastPageRadius) private var radius
    /// How far the page runs on to the left, under Shannon's sidebar (Safari full browser).
    @Environment(\.atlastPageReach) private var reach

    var body: some View { content }

    /// Under the sidebar the card shows, so there it takes the website's own background color.
    private var cardColor: Color {
        guard reach > 0, browser.focusedClaudeTab != nil || browser.canvas == nil, let tab = browser.currentTab, tab.address != nil, tab.failure == nil else {
            return Color(nsColor: Look.card)
        }
        return Color(nsColor: tab.shownPageColor)
    }

    private var content: some View {
        ZStack {
            // A plain shadowed card behind the page; the web view itself is never masked or shadowed by
            // SwiftUI, so scrolling stays on WebKit's fast path.
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(cardColor)
                .shadow(color: .black.opacity(0.10), radius: 14, y: 6)
                .padding(.leading, -reach)
            if browser.focusedClaudeTab == nil, let canvas = browser.canvas {
                DeviceCanvasView(canvas: canvas)
                    .id(ObjectIdentifier(canvas))
                    .clipShape(.rect(cornerRadius: radius, style: .continuous))
            } else if let tab = browser.currentTab {
                WebViewHost(webView: tab.webView, radius: radius)
                if let failure = tab.failure, !tab.isLoading {
                    FailedPage(failure: failure) { browser.reload() }.clipShape(.rect(cornerRadius: radius, style: .continuous))
                } else if tab.address == nil && !tab.isLoading {
                    StartPage().id(tab.id).clipShape(.rect(cornerRadius: radius, style: .continuous))
                }
            } else {
                StartPage().clipShape(.rect(cornerRadius: radius, style: .continuous))
            }
            if let pointer = browser.pointer, pointer.tabID == browser.focusedClaudeTabID {
                ClaudePointerOverlay(pointer: pointer)
                    .clipShape(.rect(cornerRadius: radius, style: .continuous))
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .topTrailing) {
            VStack(alignment: .trailing, spacing: 8) {
                if browser.findVisible { FindBar() }
                if let tab = browser.currentTab, let ask = SiteAccess.shared.ask(on: tab.webView) { SiteAccessCard(page: tab.webView, ask: ask) }
                if let tab = browser.currentTab, PasskeyNotice.shared.asked(tab.webView) { PasskeyCard(page: tab.webView) }
                SavePasswordCards()
            }
            .padding(12)
        }
        .overlay(alignment: .bottomTrailing) {
            DownloadToasts().padding(20)
        }
        .animation(.easeInOut(duration: 0.25), value: browser.pointer == nil)
    }
}

/// Shows the selected tab's web view, clipped by Core Animation (no offscreen mask).
/// Tabs that leave the screen are detached, or parked if Claude is using them.
struct WebViewHost: NSViewRepresentable {
    let webView: WKWebView
    var radius: CGFloat = 16

    func makeNSView(context: Context) -> NSView {
        let container = WebContainer()
        container.wantsLayer = true
        container.layer?.cornerRadius = radius
        container.layer?.cornerCurve = .continuous
        container.layer?.masksToBounds = true
        attach(to: container)
        return container
    }

    func updateNSView(_ container: NSView, context: Context) {
        if container.layer?.cornerRadius != radius { container.layer?.cornerRadius = radius }
        attach(to: container)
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
        guard webView.superview !== container else { return }
        let window = container.window
        var typing = false
        // The page's Web Inspector, docked beside it, comes along (WebContainer.place).
        let docked = WebInspector.dockedView(of: webView)
        for view in container.subviews where view !== docked {
            if let other = view as? WKWebView, !WebInspector.isInspectorView(other) {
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

    func take(_ webView: WKWebView) { place(webView) }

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
        WebInspector.setRoom(trailing: max(0, bounds.width - page.frame.maxX), bottom: max(0, page.frame.minY), for: page)
    }

    override func keyDown(with event: NSEvent) {}
    override func keyUp(with event: NSEvent) {}
}

/// Behaves like a title bar: drag to move the window; double-click does what the Mac is set to do
/// (System Settings › Desktop & Dock › "Double-click a window's title bar"), zoom by default.
/// Zooming again puts the window back where it was.
struct TitleBarArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { TitleBarView() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class TitleBarView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            if event.clickCount == 2 {
                switch Atlast.defaults.string(forKey: "AppleActionOnDoubleClick") {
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
    /// How round the page's corners are.
    @Entry var atlastPageRadius: CGFloat = 16
    /// How far the page runs on to the left of its own frame, under a sidebar.
    @Entry var atlastPageReach: CGFloat = 0
}

/// In place of a page that didn't open.
private struct FailedPage: View {
    let failure: PageFailure
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "wifi.exclamationmark").font(.system(size: 26)).foregroundStyle(.look(Look.muted)).accessibilityHidden(true)
            Text("\(failure.url.host() ?? "This page") didn’t open").font(Look.dialog).foregroundStyle(.look(Look.text))
            Text(failure.reason).font(Look.body).foregroundStyle(.look(Look.muted)).multilineTextAlignment(.center)
            Button("Try again", action: retry).buttonStyle(.look(.main)).padding(.top, 4)
        }
        .frame(maxWidth: 420)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.look(Look.card))
    }
}
