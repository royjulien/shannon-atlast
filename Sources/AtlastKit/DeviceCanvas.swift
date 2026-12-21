import SwiftUI
import WebKit
import Observation

// MARK: Model

/// How the canvas is saved between visits.
private struct CanvasRecord: Codable {
    struct Item: Codable {
        var name: String
        var kind: DevicePreset.Kind
        var browser: BrowserStyle?
        var width: Double
        var height: Double
        var x: Double
        var y: Double
    }
    var items: [Item]
    var zoom: Double
}

/// One screen on the canvas. Sizes and positions are in CSS pixels; the canvas zoom scales them.
@MainActor @Observable
final class Device: Identifiable {
    let id = UUID()
    var name: String
    var kind: DevicePreset.Kind
    var browser: BrowserStyle
    var width: Double
    var height: Double
    var x: Double
    var y: Double
    /// Stacking order on the canvas; the device you last moved is on top.
    var z = 0.0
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
        x = item.x
        y = item.y
        self.tab = tab
    }

    fileprivate var item: CanvasRecord.Item {
        CanvasRecord.Item(name: name, kind: kind, browser: browser, width: width, height: height, x: x, y: y)
    }

    var look: DeviceLook { DeviceLook.of(kind, browser) }
    /// The page's own area, in CSS pixels.
    var viewport: CGSize { CGSize(width: width, height: max(100, height - look.top - look.bottom)) }
    /// The whole device with its frame, in CSS pixels.
    var outer: CGSize { CGSize(width: width + look.bezel * 2, height: height + look.bezel * 2) }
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

/// The current page on up to five screens at once. Whatever you do on one device (scroll, click,
/// type, follow a link) happens on the others.
@MainActor @Observable
final class DeviceCanvas {
    static let limit = 5
    static let zoomSteps: [Double] = [0.1, 0.15, 0.2, 0.25, 0.33, 0.4, 0.5, 0.6, 0.75, 0.9, 1, 1.25, 1.5]
    private static let saved = "devices.v1"

    let profile: Profile
    private(set) var devices: [Device] = []
    var zoom: Double = 0.5 {
        didSet { if zoom != oldValue { devices.forEach { $0.tab.webView.pageZoom = zoom } } }
    }
    /// Mirror scrolling, clicks, typing and navigation across devices.
    var mirror = true
    /// The device you're using; the others follow it.
    private(set) var leaderID: Device.ID?
    /// Set when the layout is new, so the view zooms to fit it once it knows its size.
    var needsFit = false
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
            zoom = record.zoom
            record.items.prefix(Self.limit).forEach { devices.append(makeDevice($0)) }
        } else {
            needsFit = true
            let desktop = DevicePreset.all[0], phone = DevicePreset.named("iPhone 16 Pro Max")!, pad = DevicePreset.named("iPad Air 11″")!
            for (preset, x, y) in [(desktop, 0.0, 0.0), (phone, desktop.width + 160, 0), (pad, 0, desktop.height + 220)] {
                devices.append(makeDevice(.init(name: preset.name, kind: preset.kind, browser: nil, width: preset.width,
                                                height: preset.height, x: x, y: y)))
            }
        }
        leaderID = devices.first?.id
        if let url { load(url) }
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
        device.z = Double(devices.count)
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
        if let currentURL { webView.load(URLRequest(url: currentURL)) }
        return device
    }

    // MARK: Navigation, for every device at once

    func load(_ url: URL) {
        currentURL = url
        lastLoad = .now
        devices.forEach { $0.tab.webView.load(URLRequest(url: url)) }
    }

    func goBack() { lastLoad = .now; devices.forEach { $0.tab.webView.goBack() } }
    func goForward() { lastLoad = .now; devices.forEach { $0.tab.webView.goForward() } }
    func reload() { lastLoad = .now; devices.forEach { $0.tab.webView.reload() } }
    func hardReload() { lastLoad = .now; devices.forEach { $0.tab.webView.reloadFromOrigin() } }
    func stop() { devices.forEach { $0.tab.webView.stopLoading() } }

    // MARK: Devices

    func add(_ preset: DevicePreset) {
        guard devices.count < Self.limit else { return }
        // To the right of whatever is on the top row.
        let top = devices.filter { $0.y < 200 }
        let x = (top.map { $0.x + $0.outer.width }.max() ?? -160) + 160
        currentURL = leader?.tab.url ?? currentURL
        let device = makeDevice(.init(name: preset.name, kind: preset.kind, browser: nil, width: preset.width, height: preset.height, x: x, y: 0))
        device.z = (devices.map(\.z).max() ?? 0) + 1
        devices.append(device)
        save()
    }

    func remove(_ device: Device) {
        teardown(device)
        devices.removeAll { $0.id == device.id }
        if leaderID == device.id { leaderID = devices.first?.id }
        save()
    }

    func apply(_ preset: DevicePreset, to device: Device) {
        device.name = preset.name
        device.kind = preset.kind
        device.width = preset.width
        device.height = preset.height
        if !preset.kind.browsers.contains(device.browser) { device.browser = preset.kind.defaultBrowser }
        updateAgent(device)
        save()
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
    }

    /// Raises a device without reordering the list, which would detach and reattach its page.
    func bringToFront(_ device: Device) {
        let top = devices.map(\.z).max() ?? 0
        if device.z < top { device.z = top + 1 }
    }

    func zoomIn() { zoom = Self.zoomSteps.first { $0 > zoom + 0.001 } ?? zoom; save() }
    func zoomOut() { zoom = Self.zoomSteps.last { $0 < zoom - 0.001 } ?? zoom; save() }

    /// Zooms so every device fits in a view of this size, and moves them back to the top left.
    func fit(in size: CGSize) {
        guard !devices.isEmpty, size.width > 0 else { return }
        let minX = devices.map(\.x).min()!, minY = devices.map(\.y).min()!
        for device in devices { device.x -= minX; device.y -= minY }
        let width = devices.map { $0.x + $0.outer.width }.max()!
        let height = devices.map { $0.y + $0.outer.height }.max()!
        let rows = Set(devices.map { Int($0.y / 200) }).count
        let across = (size.width - DeviceCanvasView.pad * 2) / width
        let down = (size.height - DeviceCanvasView.pad * 2 - DeviceCanvasView.barRoom - Double(rows) * DeviceCanvasView.header) / height
        zoom = max(0.1, min(1, across, down))
        needsFit = false
        save()
    }

    func save() {
        let record = CanvasRecord(items: devices.map(\.item), zoom: zoom)
        Atlast.defaults.set(try? JSONEncoder().encode(record), forKey: Self.saved)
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
            if leaderID != device.id { leaderID = device.id }
            return
        }
        guard mirror, device.id == leaderID, devices.count > 1 else { return }
        if type != "scroll" { lastInput = .now }
        for other in devices where other.id != device.id {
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
        for other in devices where other.id != device.id && other.tab.webView.url != url {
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
