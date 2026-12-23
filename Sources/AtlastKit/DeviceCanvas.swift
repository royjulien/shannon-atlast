import SwiftUI
import WebKit
import Observation

// MARK: Model

/// The screens you picked, saved between visits.
private struct CanvasRecord: Codable {
    struct Item: Codable {
        var name: String
        var kind: DevicePreset.Kind
        var browser: BrowserStyle?
        var width: Double
        var height: Double
    }
    var items: [Item]
}

private extension CanvasRecord.Item {
    init(_ preset: DevicePreset) { self.init(name: preset.name, kind: preset.kind, browser: nil, width: preset.width, height: preset.height) }
}

/// One screen. Its size is in CSS pixels; the zoom they all share scales it.
@MainActor @Observable
final class Device: Identifiable {
    let id = UUID()
    var name: String
    var kind: DevicePreset.Kind
    var browser: BrowserStyle
    var width: Double
    var height: Double
    /// The colour at the top of the page, which Safari on iPhone carries into the status bar.
    var tint: CSSColor = .white
    /// Safari on iPhone shrinks its bar while you scroll down.
    var barCollapsed = false
    let tab: BrowserTab
    @ObservationIgnored fileprivate var delegate: DeviceDelegate?
    @ObservationIgnored fileprivate var observation: NSKeyValueObservation?

    fileprivate init(_ item: CanvasRecord.Item, tab: BrowserTab) {
        name = item.name
        kind = item.kind
        browser = item.browser.flatMap { item.kind.browsers.contains($0) ? $0 : nil } ?? item.kind.defaultBrowser
        width = item.width
        height = item.height
        self.tab = tab
    }

    fileprivate var item: CanvasRecord.Item {
        CanvasRecord.Item(name: name, kind: kind, browser: browser, width: width, height: height)
    }

    var look: DeviceLook { DeviceLook.of(kind, browser) }
    /// The page's own area, in CSS pixels.
    var viewport: CGSize { CGSize(width: width, height: max(100, height - look.top - look.bottom)) }
    /// The whole device with its frame, in CSS pixels.
    var outer: CGSize { CGSize(width: width + look.bezel * 2, height: height + look.bezel * 2) }
    /// What it is, in a word; its own name (iPhone 16) is in its menu.
    var word: String { kind.isPhone ? "Phone" : kind == .tablet ? "Tablet" : width >= 1800 ? "Big screen" : "Laptop" }
    var host: String {
        guard let host = tab.url?.host() else { return "" }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

/// A CSS colour as the page reports it.
struct CSSColor: Equatable {
    var red: Double, green: Double, blue: Double

    static let white = CSSColor(red: 1, green: 1, blue: 1)

    /// Reads "rgb(…)", "rgba(…)", "#rgb" and "#rrggbb".
    init?(css: String) {
        let text = css.trimmingCharacters(in: .whitespaces).lowercased()
        if text.hasPrefix("#") {
            var hex = String(text.dropFirst())
            if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
            guard hex.count >= 6, let value = UInt32(hex.prefix(6), radix: 16) else { return nil }
            self.init(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
            return
        }
        let numbers = text.split(whereSeparator: { !"0123456789.".contains($0) }).compactMap { Double($0) }
        guard text.hasPrefix("rgb"), numbers.count >= 3 else { return nil }
        if numbers.count >= 4, numbers[3] < 0.5 { return nil }
        self.init(red: numbers[0] / 255, green: numbers[1] / 255, blue: numbers[2] / 255)
    }

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    var color: Color { Color(red: red, green: green, blue: blue) }
    var isDark: Bool { 0.299 * red + 0.587 * green + 0.114 * blue < 0.6 }
}

/// The page on other screens: a phone, a tablet, or up to five side by side. Whatever you do on one
/// (scroll, click, type, follow a link) happens on the others.
@MainActor @Observable
final class DeviceCanvas {
    enum Show: String, CaseIterable { case phone, tablet, all }

    static let limit = 5
    static let zoomSteps: [Double] = [0.1, 0.15, 0.2, 0.25, 0.33, 0.4, 0.5, 0.6, 0.75, 0.9, 1, 1.25, 1.5]
    private static let saved = "devices.v1"
    private static let savedShow = "devices.show"
    /// Between two screens, and what their names take under them.
    static let gap: CGFloat = 28
    static let caption: CGFloat = 32

    let profile: Profile
    /// Those you picked. `shown` are the ones on the page now.
    private(set) var devices: [Device] = []
    private(set) var show = Show.phone
    /// How big they're drawn: what fits, until you zoom yourself.
    var zoom: Double = 0.5 {
        didSet { if zoom != oldValue { devices.forEach { $0.tab.webView.pageZoom = zoom } } }
    }
    @ObservationIgnored private var zoomed = false
    @ObservationIgnored private var room = CGSize.zero
    /// Mirror scrolling, clicks, typing and navigation across devices.
    var mirror = true
    /// The device you're using; the others follow it.
    private(set) var leaderID: Device.ID?
    /// Called when the page on the device you're using changes.
    @ObservationIgnored var onNavigate: (() -> Void)?
    @ObservationIgnored private var handler: SyncHandler?
    @ObservationIgnored private var lastInput = Date.distantPast
    @ObservationIgnored private var lastLoad = Date.distantPast
    @ObservationIgnored private var currentURL: URL?

    init(profile: Profile, url: URL?) {
        self.profile = profile
        let handler = SyncHandler()
        self.handler = handler
        handler.canvas = self
        let record = (Atlast.defaults.data(forKey: Self.saved))
            .flatMap { try? JSONDecoder().decode(CanvasRecord.self, from: $0) }
        if let record, !record.items.isEmpty {
            record.items.prefix(Self.limit).forEach { devices.append(makeDevice($0)) }
        } else {
            for preset in [DevicePreset.all[0], .standard(.tablet), .standard(.phone)] { devices.append(makeDevice(.init(preset))) }
        }
        currentURL = url
        show(Atlast.defaults.string(forKey: Self.savedShow).flatMap(Show.init) ?? .phone)
    }

    /// The screens on the page now: the phone, the tablet, or all of them, the widest kind first.
    var shown: [Device] {
        switch show {
        case .phone: devices.first { $0.kind.isPhone }.map { [$0] } ?? []
        case .tablet: devices.first { $0.kind == .tablet }.map { [$0] } ?? []
        case .all: DevicePreset.Kind.allCases.flatMap { kind in devices.filter { $0.kind == kind } }
        }
    }

    /// Another look: one phone, one tablet, or everything. A phone or a tablet you had taken away comes back.
    func show(_ next: Show) {
        if next == .phone, !devices.contains(where: { $0.kind.isPhone }) { devices.append(makeDevice(.init(.standard(.phone)))) }
        if next == .tablet, !devices.contains(where: { $0.kind == .tablet }) { devices.append(makeDevice(.init(.standard(.tablet)))) }
        let page = leader?.tab.url ?? currentURL, before = shown
        currentURL = page
        lastLoad = .now
        show = next
        // One you put away doesn't play on, with nothing left to stop it.
        for device in before where !shown.contains(where: { $0.id == device.id }) { device.tab.webView.pauseAllMediaPlayback() }
        Atlast.defaults.set(next.rawValue, forKey: Self.savedShow)
        if !shown.contains(where: { $0.id == leaderID }) { leaderID = shown.first?.id }
        // Those that weren't on show go where you are now.
        if let page { for device in shown where device.tab.url != page { device.tab.webView.load(URLRequest(url: page)) } }
        fit()
    }

    var leader: Device? { devices.first { $0.id == leaderID } ?? devices.first }

    private func makeDevice(_ item: CanvasRecord.Item) -> Device {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = profile.dataStore
        config.preferences.isElementFullscreenEnabled = true
        let content = config.userContentController
        Atlast.addPageFixes(to: content)
        content.addUserScript(WKUserScript(source: Self.syncScript, injectionTime: .atDocumentStart,
                                           forMainFrameOnly: true, in: .defaultClient))
        if let handler { content.add(handler, contentWorld: .defaultClient, name: "atlastSync") }
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: item.width * zoom, height: item.height * zoom),
                                configuration: config)
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = false
        webView.isInspectable = true
        webView.pageZoom = zoom
        let device = Device(item, tab: BrowserTab(webView: webView))
        webView.customUserAgent = device.kind.userAgent(device.browser)
        let delegate = DeviceDelegate()
        device.delegate = delegate
        webView.navigationDelegate = delegate
        webView.uiDelegate = delegate
        device.observation = webView.observe(\.url, options: [.new]) { [weak self, weak device] _, _ in
            MainActor.assumeIsolated {
                guard let self, let device else { return }
                self.urlChanged(device)
            }
        }
        return device
    }

    // MARK: Navigation, for every device at once

    func load(_ url: URL) {
        currentURL = url
        lastLoad = .now
        shown.forEach { $0.tab.webView.load(URLRequest(url: url)) }
    }

    func goBack() { lastLoad = .now; shown.forEach { $0.tab.webView.goBack() } }
    func goForward() { lastLoad = .now; shown.forEach { $0.tab.webView.goForward() } }
    func reload() { lastLoad = .now; shown.forEach { $0.tab.webView.reload() } }
    func hardReload() { lastLoad = .now; shown.forEach { $0.tab.webView.reloadFromOrigin() } }
    func stop() { shown.forEach { $0.tab.webView.stopLoading() } }

    // MARK: Devices

    func add(_ preset: DevicePreset) {
        guard devices.count < Self.limit else { return }
        devices.append(makeDevice(.init(preset)))
        save()
        show(.all)
    }

    func remove(_ device: Device) {
        teardown(device)
        devices.removeAll { $0.id == device.id }
        if leaderID == device.id { leaderID = shown.first?.id }
        save()
        fit()
    }

    func apply(_ preset: DevicePreset, to device: Device) {
        device.name = preset.name
        device.kind = preset.kind
        device.width = preset.width
        device.height = preset.height
        if !preset.kind.browsers.contains(device.browser) { device.browser = preset.kind.defaultBrowser }
        updateAgent(device)
        save()
        fit()
    }

    func apply(_ browser: BrowserStyle, to device: Device) {
        device.browser = browser
        updateAgent(device)
        save()
    }

    /// A new user agent only matters to the next load, so the device reloads when it changes.
    private func updateAgent(_ device: Device) {
        let agent = device.kind.userAgent(device.browser)
        guard device.tab.webView.customUserAgent != agent else { return }
        device.tab.webView.customUserAgent = agent
        device.tab.webView.reload()
    }

    func rotate(_ device: Device) {
        (device.width, device.height) = (device.height, device.width)
        save()
        fit()
    }

    func resize(_ device: Device, to size: CGSize) {
        let width = min(3840, max(240, size.width.rounded())), height = min(3840, max(320, size.height.rounded()))
        if width != device.width { device.width = width }
        if height != device.height { device.height = height }
    }

    func zoomIn() { zoomed = true; zoom = Self.zoomSteps.first { $0 > zoom + 0.001 } ?? zoom }
    func zoomOut() { zoomed = true; zoom = Self.zoomSteps.last { $0 < zoom - 0.001 } ?? zoom }
    func zoom(to value: Double) { zoomed = true; zoom = min(1.5, max(0.1, value)) }

    /// As big as they fit, never bigger than life.
    func fit() {
        zoomed = false
        let shown = shown
        guard !shown.isEmpty, room.width > 0, room.height > 0 else { return }
        let width = shown.reduce(0) { $0 + $1.outer.width }, height = shown.map(\.outer.height).max()!
        let across = (room.width - Self.gap * Double(shown.count + 1)) / width
        let down = (room.height - 8 - (show == .all ? Self.caption : 0)) / height
        zoom = max(0.1, min(1, across, down))
    }

    /// The room there is for them has changed.
    func fit(in size: CGSize) {
        room = size
        if !zoomed { fit() }
    }

    func save() {
        Atlast.defaults.set(try? JSONEncoder().encode(CanvasRecord(items: devices.map(\.item))), forKey: Self.saved)
    }

    func close() {
        devices.forEach(teardown)
        devices = []
    }

    private func teardown(_ device: Device) {
        let webView = device.tab.webView
        webView.configuration.userContentController.removeAllScriptMessageHandlers()
        webView.shutDown()
        device.observation = nil
    }

    // MARK: Mirroring

    fileprivate func received(_ body: Any, from webView: WKWebView?) {
        guard let message = body as? [String: Any], let type = message["type"] as? String,
              let device = devices.first(where: { $0.tab.webView === webView }) else { return }
        if type == "chrome" {
            if let css = message["tint"] as? String, let tint = CSSColor(css: css), tint != device.tint { device.tint = tint }
            if let collapsed = message["collapsed"] as? Bool, collapsed != device.barCollapsed {
                withAnimation(.smooth(duration: 0.25)) { device.barCollapsed = collapsed }
            }
            return
        }
        if type == "lead" {
            lastInput = .now
            if leaderID != device.id, shown.contains(where: { $0.id == device.id }) { leaderID = device.id }
            return
        }
        guard mirror, device.id == leaderID, shown.count > 1 else { return }
        if type != "scroll" { lastInput = .now }
        for other in shown where other.id != device.id {
            other.tab.webView.callAsyncJavaScript("window.__atlastSync && window.__atlastSync.apply(m)",
                                                  arguments: ["m": message], in: nil, in: .defaultClient,
                                                  completionHandler: nil)
        }
    }

    /// When you follow a link on one device, the others go to the same page. Pages each device
    /// is redirected to on its own (a mobile site, say) stay where they are.
    private func urlChanged(_ device: Device) {
        guard device.id == leaderID, let url = device.tab.webView.url else { return }
        currentURL = url
        onNavigate?()
        guard mirror, Date.now.timeIntervalSince(lastInput) < 10, Date.now.timeIntervalSince(lastLoad) > 2 else { return }
        for other in shown where other.id != device.id && other.tab.webView.url != url {
            other.tab.webView.load(URLRequest(url: url))
        }
    }

    /// Runs in each device's page, in Atlast's own script world. Reports what you do on the device
    /// you're using, and replays what you did elsewhere. Elements are matched by their place in the
    /// page, then by their text; scrolling keeps the same part of the page in view.
    private static let syncScript = #"""
    (() => {
      if (window.__atlastSync) return;
      const post = m => { try { webkit.messageHandlers.atlastSync.postMessage(m); } catch (e) {} };
      let quietUntil = 0, lastLead = 0;
      const lead = e => {
        if (!e.isTrusted) return;
        const now = Date.now();
        if (now - lastLead > 250) { lastLead = now; post({ type: 'lead' }); }
      };
      for (const name of ['wheel', 'pointerdown', 'keydown', 'touchstart'])
        addEventListener(name, lead, { capture: true, passive: true });

      const stableID = id => id && !/\d/.test(id) && document.querySelectorAll('#' + CSS.escape(id)).length === 1;
      const path = el => {
        const parts = [];
        while (el && el.nodeType === 1 && el !== document.documentElement) {
          if (stableID(el.id)) { parts.unshift('#' + CSS.escape(el.id)); break; }
          let i = 1, s = el;
          while ((s = s.previousElementSibling)) i++;
          parts.unshift(el.tagName.toLowerCase() + ':nth-child(' + i + ')');
          el = el.parentElement;
        }
        return parts.join('>');
      };
      const find = p => { try { return p ? document.querySelector(p) : null; } catch (e) { return null; } };
      const shown = el => { const r = el.getBoundingClientRect(); return r.width > 0 && r.height > 0; };
      const label = el => (el.innerText || el.value || el.getAttribute('aria-label') || '').trim().slice(0, 80);
      const byText = (tag, text) => {
        if (!text) return null;
        for (const el of document.getElementsByTagName(tag)) if (label(el) === text && shown(el)) return el;
        return null;
      };
      const pinned = el => {
        for (; el && el !== document.body; el = el.parentElement) {
          const p = getComputedStyle(el).position;
          if (p === 'fixed' || p === 'sticky') return true;
        }
        return false;
      };
      const page = () => document.scrollingElement || document.documentElement;
      const pageTarget = t => t === document || t === document.documentElement || t === document.body || t === page();

      // Scrolling
      let frame = 0, scroller = null;
      addEventListener('scroll', e => {
        if (Date.now() < quietUntil) return;
        scroller = pageTarget(e.target) ? null : e.target;
        if (frame) return;
        frame = requestAnimationFrame(() => {
          frame = 0;
          const el = scroller;
          if (el) {
            const ry = el.scrollTop / Math.max(1, el.scrollHeight - el.clientHeight);
            const rx = el.scrollLeft / Math.max(1, el.scrollWidth - el.clientWidth);
            post({ type: 'scroll', path: path(el), ry, rx });
            return;
          }
          const max = page().scrollHeight - innerHeight;
          const ry = max > 0 ? scrollY / max : 0;
          const m = { type: 'scroll', ry };
          // The element a third of the way down, skipping fixed headers.
          const vy = 0.33, y = innerHeight * vy;
          for (const x of [innerWidth / 2, innerWidth / 4, innerWidth * 0.75]) {
            const a = document.elementFromPoint(x, y);
            if (!a || pinned(a) || a === document.body || a === document.documentElement) continue;
            const r = a.getBoundingClientRect();
            if (r.height <= 0) continue;
            m.anchor = path(a); m.frac = (y - r.top) / r.height; m.vy = vy;
            break;
          }
          post(m);
        });
      }, { capture: true, passive: true });

      // Clicks. Links are left alone: the page they open is loaded on every device instead.
      addEventListener('click', e => {
        if (!e.isTrusted) return;
        const t = e.target.nodeType === 1 ? e.target : e.target.parentElement;
        if (!t) return;
        const link = t.closest('a[href]');
        if (link) {
          const href = link.getAttribute('href') || '';
          if (!href.startsWith('#') && !/^javascript:/i.test(href)) return;
        }
        const r = t.getBoundingClientRect();
        post({ type: 'click', path: path(t), tag: t.tagName.toLowerCase(), text: label(t),
               fx: r.width ? (e.clientX - r.left) / r.width : 0.5, fy: r.height ? (e.clientY - r.top) / r.height : 0.5 });
      }, true);

      // Typing
      addEventListener('input', e => {
        const t = e.target;
        if (!e.isTrusted || !t || !('value' in t) || t.type === 'checkbox' || t.type === 'radio') return;
        post({ type: 'input', path: path(t), name: t.name || '', value: t.value });
      }, true);

      // What the device's bars need: the colour at the top of the page, and whether you're
      // scrolling down (Safari on iPhone then shrinks its bar).
      let sentTint = '', sentCollapsed = null, lastY = 0, collapsed = false, chromeTimer = 0;
      const opaque = c => c && c !== 'transparent' && !/rgba\([^)]*,\s*0(\.0*)?\)$/.test(c);
      const topColor = () => {
        for (let el = document.elementFromPoint(innerWidth / 2, 1); el; el = el.parentElement) {
          const c = getComputedStyle(el).backgroundColor;
          if (opaque(c)) return c;
        }
        const meta = document.querySelector('meta[name="theme-color"]');
        if (meta && meta.content) return meta.content;
        for (const el of [document.body, document.documentElement]) {
          if (!el) continue;
          const c = getComputedStyle(el).backgroundColor;
          if (opaque(c)) return c;
        }
        return 'rgb(255, 255, 255)';
      };
      const reportChrome = () => {
        chromeTimer = 0;
        if (!document.body) return;
        const y = scrollY;
        if (y < 40) collapsed = false;
        else if (y > lastY + 6) collapsed = true;
        else if (y < lastY - 6) collapsed = false;
        lastY = y;
        const tint = topColor();
        if (tint !== sentTint || collapsed !== sentCollapsed) {
          sentTint = tint; sentCollapsed = collapsed;
          post({ type: 'chrome', tint, collapsed });
        }
      };
      const soon = () => { if (!chromeTimer) chromeTimer = setTimeout(reportChrome, 120); };
      addEventListener('scroll', soon, { capture: true, passive: true });
      addEventListener('DOMContentLoaded', () => { reportChrome(); setTimeout(reportChrome, 600); });
      addEventListener('load', () => { reportChrome(); setTimeout(reportChrome, 1500); });

      const apply = {
        scroll(m) {
          if (m.path) {
            const el = find(m.path);
            if (!el) return;
            el.scrollTop = m.ry * (el.scrollHeight - el.clientHeight);
            el.scrollLeft = m.rx * (el.scrollWidth - el.clientWidth);
            return;
          }
          let top = m.ry * (page().scrollHeight - innerHeight);
          if (m.anchor && m.ry > 0.002 && m.ry < 0.998) {
            const el = find(m.anchor);
            if (el && shown(el) && !pinned(el)) {
              const r = el.getBoundingClientRect();
              top = scrollY + r.top + m.frac * r.height - innerHeight * m.vy;
            }
          }
          scrollTo({ top, left: scrollX, behavior: 'instant' });
        },
        click(m) {
          let el = find(m.path);
          if (!el || !shown(el)) el = byText(m.tag, m.text) || el;
          if (!el) return;
          const r = el.getBoundingClientRect();
          const o = { bubbles: true, cancelable: true, composed: true, view: window, button: 0,
                      clientX: r.left + r.width * m.fx, clientY: r.top + r.height * m.fy };
          const p = { ...o, pointerId: 1, isPrimary: true, pointerType: 'mouse' };
          el.dispatchEvent(new PointerEvent('pointerdown', p));
          el.dispatchEvent(new MouseEvent('mousedown', o));
          if (el.focus) el.focus({ preventScroll: true });
          el.dispatchEvent(new PointerEvent('pointerup', p));
          el.dispatchEvent(new MouseEvent('mouseup', o));
          el.dispatchEvent(new MouseEvent('click', { ...o, detail: 1 }));
        },
        input(m) {
          let el = find(m.path);
          if (!el && m.name) el = document.querySelector('[name="' + CSS.escape(m.name) + '"]');
          if (!el || !('value' in el)) return;
          const setter = Object.getOwnPropertyDescriptor(Object.getPrototypeOf(el), 'value')?.set;
          setter ? setter.call(el, m.value) : (el.value = m.value);
          el.dispatchEvent(new Event('input', { bubbles: true }));
          el.dispatchEvent(new Event('change', { bubbles: true }));
        },
      };
      window.__atlastSync = {
        apply(m) {
          quietUntil = Date.now() + 300;
          try { apply[m.type] && apply[m.type](m); } catch (e) {}
        },
      };
    })();
    """#
}

/// Receives what each device's page reports.
@MainActor
private final class SyncHandler: NSObject, WKScriptMessageHandler {
    weak var canvas: DeviceCanvas?

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        canvas?.received(message.body, from: message.webView)
    }
}

/// Devices open pop-ups in place and don't download.
@MainActor
private final class DeviceDelegate: NSObject, WKNavigationDelegate, WKUIDelegate {
    /// Its process ended: the device goes on showing the page.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        navigationAction.shouldPerformDownload ? .cancel : .allow
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        webView.load(navigationAction.request)
        return nil
    }
}
