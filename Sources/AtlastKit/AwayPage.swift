import AppKit
import PDFKit
import UniformTypeIdentifiers
import WebKit

/// A page opened for your phone, out of sight on the Mac: with a profile's sign-ins, at the phone's width, and made as
/// tall as what's in it, so that a picture of it is the whole page. What you touch on the phone is pressed here. It's in
/// no window of yours, in no history, and asks you nothing on the Mac.
@MainActor
public final class AwayPage: NSObject {
    public struct State: Equatable, Sendable {
        /// Another one with every page, also after Shannon was opened again.
        public var load: Int64
        public var title = "", address = ""
        public var isLoading = true, canGoBack = false, canGoForward = false
        public var problem: String?
        public var isInField = false
    }
    public struct Picture: Sendable {
        public struct Piece: Sendable { public let height: Double, data: Data }
        public let load: Int64, width: Double, pieces: [Piece]
        fileprivate let seen: [Int]
    }
    public enum Touch: Sendable { case tap(x: Double, y: Double), back, forward, reload }

    public private(set) var state = State(load: Int64(Date().timeIntervalSince1970 * 1000))
    /// The latest one, and how many there have been.
    public private(set) var picture: Picture?
    public private(set) var pictures = 0
    /// Where the last touch led: a part of the page, or something that came up.
    public private(set) var spot: Double?

    private let size: CGSize
    private let window: AwayWindow
    private var webView: WKWebView?
    private var file: (url: URL, folders: [String])?
    private var frames: [WKFrameInfo] = []
    private var work: Task<Void, Never>?
    /// When to look at it again.
    private var due: [Date] = []
    private var committedAt: Date?
    /// The size it has now, and what it was made taller for.
    private var height: Double
    private var settledFor: String?
    private var stubborn = false
    /// Longer between pictures: they go through iCloud.
    public var isFar = false

    /// As tall as a page gets: about fifteen phones.
    nonisolated private static let tallest = 10_000.0

    // MARK: Opening

    /// A page of the web, in the profile that's signed in to its site: `profile` if it is, else the first one that is.
    public static func open(_ url: URL, profile: String?, size: CGSize) async -> AwayPage {
        let all = AppState.shared.profiles, first = all.first { $0.id == profile } ?? all[0]
        let page = AwayPage(size: size), chosen = await EmbeddedPage.profile(signedInTo: url, first: first)
        page.make(chosen.dataStore, ads: true)
        page.webView?.load(URLRequest(url: url))
        return page
    }

    /// A site's cookies in the profile a page of it would open with, for the phone to open it signed in.
    public static func signIns(for url: URL, profile: String?, which: (HTTPCookie) -> Bool) async -> (profile: String, cookies: [HTTPCookie]) {
        let all = AppState.shared.profiles, first = all.first { $0.id == profile } ?? all[0], chosen = await EmbeddedPage.profile(signedInTo: url, first: first)
        return (chosen.id, await chosen.dataStore.cookies().filter { ($0.expiresDate ?? .distantFuture) > .now && which($0) })
    }

    /// A file on this Mac, if it's one of the chat's: in its folders, where programs keep what's temporary, or one the
    /// chat named to you (`isNamed`).
    public static func open(file path: String, folders: [String], isNamed: Bool, size: CGSize) -> AwayPage {
        let page = AwayPage(size: size), url = URL(fileURLWithPath: path)
        page.state.title = url.lastPathComponent
        page.state.address = url.absoluteString
        guard isNamed || isIn(folders, path) else {
            page.fail("This chat didn’t make or name this file, so it isn’t shown on your phone.")
            return page
        }
        page.file = (url, folders)
        page.show(file: url, folders: folders)
        return page
    }

    /// Whether a file is in one of these folders, or where programs keep what's temporary.
    nonisolated public static func isIn(_ folders: [String], _ path: String) -> Bool {
        let url = URL(fileURLWithPath: path)
        return AIFiles.allows(url, folder: nil) || folders.contains { AIFiles.allows(url, folder: $0) }
    }

    /// Nothing to open, and why.
    public static func none(_ problem: String) -> AwayPage {
        let page = AwayPage(size: CGSize(width: 390, height: 700))
        page.fail(problem)
        return page
    }

    private init(size: CGSize) {
        self.size = size
        height = size.height
        window = AwayWindow(size: size)
        super.init()
    }

    private func make(_ store: WKWebsiteDataStore, ads: Bool) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = store
        config.mediaTypesRequiringUserActionForPlayback = .all
        Offscreen.keepAwake(config.preferences)
        Atlast.addPageFixes(to: config.userContentController)
        Atlast.siteFixes(config.preferences)
        if ads, let rules = AdBlocking.shared.rules(inPrivate: false) { config.userContentController.add(rules) }
        config.userContentController.addUserScript(WKUserScript(source: "webkit.messageHandlers.away.postMessage(1);", injectionTime: .atDocumentEnd, forMainFrameOnly: false, in: Self.world))
        config.userContentController.add(FrameNews(self), contentWorld: Self.world, name: "away")
        let view = WKWebView(frame: NSRect(origin: .zero, size: size), configuration: config)
        view.customUserAgent = Atlast.userAgent
        view.navigationDelegate = self
        view.uiDelegate = self
        view.setAllMediaPlaybackSuspended(true)
        Offscreen.setAwake(view, true)
        window.contentView?.addSubview(view)
        webView = view
        work = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.lookIfDue()
                try? await Task.sleep(for: .milliseconds(80))
            }
        }
    }

    public func close() {
        work?.cancel()
        webView?.navigationDelegate = nil
        webView?.uiDelegate = nil
        webView?.configuration.userContentController.removeAllScriptMessageHandlers()
        webView?.shutDown()
        webView = nil
        window.orderOut(nil)
    }

    private func fail(_ words: String) {
        (state.problem, state.isLoading) = (words, false)
        due = []
    }

    // MARK: Files

    private func show(file url: URL, folders: [String]) {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), !isFolder.boolValue else { return fail("That file isn’t on your Mac anymore.") }
        let type = UTType(filenameExtension: url.pathExtension)
        func isA(_ types: UTType...) -> Bool { types.contains { type?.conforms(to: $0) == true } }
        if isA(.pdf) { return draw("This PDF couldn’t be opened. It may have a password.") { Self.pages(of: url, width: $0) } }
        if isA(.image), !isA(.svg) { return draw("This picture couldn’t be opened.") { Self.picture(url, width: $0) } }
        if isA(.html, .svg, .webArchive) || url.pathExtension.lowercased() == "xhtml" {
            make(.nonPersistent(), ads: false)
            let (file, folder) = AIFiles.reach(url, folders: folders)
            webView?.loadFileURL(file, allowingReadAccessTo: folder)
            return
        }
        // Anything written: its words, as they are.
        guard let handle = try? FileHandle(forReadingFrom: url), let data = try? handle.read(upToCount: 400_000), !data.contains(0), let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            return fail("This kind of file can’t be shown on your phone. Open it on your Mac.")
        }
        make(.nonPersistent(), ads: false)
        let safe = text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
        webView?.loadHTMLString("""
        <!doctype html><meta charset=utf-8><meta http-equiv=Content-Security-Policy content="default-src 'none'; style-src 'unsafe-inline'"><style>
        body{margin:16px;font:13px/1.5 ui-monospace,monospace;color:#1a1715;background:#fff;white-space:pre-wrap;overflow-wrap:anywhere}</style><body>\(safe)
        """, baseURL: nil)
        state.title = url.lastPathComponent
    }

    /// What's drawn here, without a page: a PDF, a picture.
    private func draw(_ problem: String, _ pieces: @escaping @Sendable (_ width: Double) -> [Picture.Piece]) {
        let width = size.width
        state.load += 1
        (state.problem, state.isLoading) = (nil, true)
        let load = state.load
        work?.cancel()
        work = Task { [weak self] in
            let pieces = await Task.detached(priority: .userInitiated) { pieces(width) }.value
            guard let self, !Task.isCancelled else { return }
            guard !pieces.isEmpty else { return fail(problem) }
            (picture, pictures) = (Picture(load: load, width: width, pieces: pieces, seen: []), pictures + 1)
            state.isLoading = false
        }
    }

    /// Its pages, one under the other.
    nonisolated private static func pages(of url: URL, width: Double) -> [Picture.Piece] {
        guard let book = PDFDocument(url: url) else { return [] }
        var pieces: [Picture.Piece] = [], total = 0.0
        for i in 0..<book.pageCount where total < tallest * 2 {
            guard let page = book.page(at: i) else { continue }
            let box = page.bounds(for: .cropBox), turned = page.rotation % 180 != 0
            let (w, h) = turned ? (box.height, box.width) : (box.width, box.height)
            guard w > 1, h > 1 else { continue }
            let height = (width * h / w).rounded(), image = page.thumbnail(of: CGSize(width: width * 2, height: height * 2), for: .cropBox)
            guard let drawn = image.cgImage(forProposedRect: nil, context: nil, hints: nil), let data = packed(drawn) else { continue }
            pieces.append(.init(height: height, data: data))
            total += height
        }
        return pieces
    }

    /// As wide as the phone, on white where nothing is drawn, sharp enough to look closer.
    nonisolated private static func picture(_ url: URL, width: Double) -> [Picture.Piece] {
        let most: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 4000]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, most as CFDictionary),
              let paper = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.displayP3)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return [] }
        let whole = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        paper.setFillColor(CGColor(gray: 1, alpha: 1))
        paper.fill(whole)
        paper.draw(image, in: whole)
        guard let drawn = paper.makeImage(), let data = packed(drawn) else { return [] }
        return [.init(height: max(1, (width * whole.height / whole.width).rounded()), data: data)]
    }

    // MARK: Touching it

    public func take(_ touch: Touch) {
        guard let webView else {
            if case .reload = touch, let file { show(file: file.url, folders: file.folders) }
            return
        }
        spot = nil
        switch touch {
        case .back: webView.goBack()
        case .forward: webView.goForward()
        case .reload:
            state.problem = nil
            if webView.url == nil, let url = URL(string: state.address) { webView.load(URLRequest(url: url)) } else { webView.reload() }
        case .tap(let x, let y):
            Task { [weak self] in
                guard let self else { return }
                let before = await around()
                press(CGPoint(x: x, y: y))
                try? await Task.sleep(for: .milliseconds(350))
                guard self.webView != nil else { return }
                // What's under a form can only be written in with the Mac's keyboard.
                var isInField = false
                for frame in [nil] + frames.map(Optional.some) where await ask(Self.inField, in: frame) as? Bool == true { isInField = true }
                state.isInField = isInField
                spot = await led(from: before)
                lookAgain(in: [0, 0.8, 2.5])
            }
        }
        lookAgain(in: [0.4])
    }

    /// What a touch can change, in the page and in each frame as wide as it: where it is, and what lies over it.
    private struct Around { let frame: WKFrameInfo?, address: String, up: [Double], width: Double }
    private func around() async -> [Around] {
        var all: [Around] = []
        for frame in [nil] + frames.map(Optional.some) {
            guard let its = await ask(Self.upNow, in: frame) as? [Any], its.count == 3, let address = its[0] as? String, let width = its[1] as? Double, let up = its[2] as? [Double] else { continue }
            if frame == nil || width >= size.width * 0.6 { all.append(Around(frame: frame, address: address, up: up, width: width)) }
        }
        return all
    }

    /// Where a touch led in it: to a part of it, or to what has come up. In a frame (a design on Claude's site is in one),
    /// as far down as the frame is.
    private func led(from before: [Around]) async -> Double? {
        let now = await around()
        guard let page = before.first, page.frame == nil, let same = now.first, same.address.split(separator: "#").first == page.address.split(separator: "#").first else { return nil }
        for new in now {
            // A frame that has just come is new altogether.
            guard let old = before.first(where: { $0.frame === new.frame }) else { continue }
            var y: Double?
            if new.address != old.address, let part = URL(string: new.address)?.fragment(), !part.isEmpty { y = await ask(Self.place(of: part), in: new.frame) as? Double }
            y = y ?? new.up.first { y in !old.up.contains { abs($0 - y) < 2 } }
            if let y { return y + (new.frame == nil ? 0 : await ask(Self.frameTop, in: nil) as? Double ?? 0) }
        }
        return nil
    }

    /// As a mouse on it would, without a pointer that moves or a window that comes forward.
    private func press(_ point: CGPoint) {
        guard let webView else { return }
        let at = NSPoint(x: min(max(point.x, 1), size.width - 1), y: height - min(max(point.y, 1), height - 1))
        func event(_ type: NSEvent.EventType, _ clicks: Int) -> NSEvent? {
            NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: type == .leftMouseDown ? 1 : 0)
        }
        if let move = event(.mouseMoved, 0) { webView.mouseMoved(with: move) }
        if let down = event(.leftMouseDown, 1) { webView.mouseDown(with: down) }
        if let up = event(.leftMouseUp, 1) { webView.mouseUp(with: up) }
    }

    // MARK: Looking at it

    private func lookAgain(in seconds: [Double]) { due.append(contentsOf: seconds.map { Date().addingTimeInterval($0) }) }

    private func lookIfDue() async {
        guard let webView, committedAt != nil, state.problem == nil, let first = due.min(), first <= Date() else { return }
        due.removeAll { $0 <= Date() }
        let load = state.load
        read(webView)
        // First what there is at once; then, when it's all there, the whole page.
        if !state.isLoading || Date().timeIntervalSince(committedAt ?? .now) > 2.5 { await settle(webView) }
        guard load == state.load, let new = await shoot(webView), load == state.load else { return }
        if new.seen != picture?.seen || new.load != picture?.load || new.width != picture?.width { (picture, pictures) = (new, pictures + 1) }
        // Pages go on by themselves.
        if due.isEmpty { lookAgain(in: [isFar ? 12 : 5]) }
    }

    private func read(_ webView: WKWebView) {
        if let title = webView.title, !title.isEmpty { state.title = title }
        if let url = webView.url, url.absoluteString != "about:blank" { state.address = url.absoluteString }
        (state.canGoBack, state.canGoForward) = (webView.canGoBack, webView.canGoForward)
    }

    private func ask(_ script: String, in frame: WKFrameInfo?) async -> Any? {
        guard let webView else { return nil }
        return try? await webView.evaluateJavaScript(script, in: frame, contentWorld: Self.world)
    }

    /// Makes it as tall as what's in it: the page itself, or the frame or list in it that scrolls.
    private func settle(_ webView: WKWebView) async {
        // Another page in the same one: it starts again from the phone's own height.
        let page = webView.url?.absoluteString.split(separator: "#").first.map(String.init)
        if page != settledFor { (settledFor, stubborn) = (page, false); if height != size.height { grow(to: size.height); try? await Task.sleep(for: .milliseconds(200)) } }
        for _ in 0..<4 {
            guard let main = await ask(Self.measure, in: nil) as? [Double], main.count == 3 else { return }
            var inside = main[2]
            for frame in frames {
                guard let its = await ask(Self.measure, in: frame) as? [Double], its.count == 3, its[0] >= size.width * 0.6 else { continue }
                inside = max(inside, its[1], its[2])
            }
            let isInside = main[1] <= 4
            let more = isInside ? (stubborn ? 0 : inside) : main[1]
            guard more > 4, height < Self.tallest else { return }
            _ = await askAll(Self.mark)
            let before = height
            grow(to: min(Self.tallest, height + more))
            try? await Task.sleep(for: .milliseconds(220))
            // What's as tall as the screen stays as tall as the phone's.
            _ = await askAll(Self.pin)
            try? await Task.sleep(for: .milliseconds(80))
            guard isInside else { continue }
            var left = (await ask(Self.measure, in: nil) as? [Double])?.last ?? 0
            for frame in frames { if let its = await ask(Self.measure, in: frame) as? [Double], its.count == 3, its[0] >= size.width * 0.6 { left = max(left, its[1], its[2]) } }
            // It doesn't grow with the page: it's seen as it is.
            if left > more * 0.8 { stubborn = true; grow(to: before); try? await Task.sleep(for: .milliseconds(120)); return }
        }
    }

    private func askAll(_ script: String) async { for frame in [nil] + frames.map(Optional.some) { _ = await ask(script, in: frame) } }

    private func grow(to new: Double) {
        height = new.rounded()
        window.setContentSize(NSSize(width: size.width, height: height))
        webView?.frame = NSRect(x: 0, y: 0, width: size.width, height: height)
    }

    private func shoot(_ webView: WKWebView) async -> Picture? {
        let width = size.width, height = height, load = state.load
        // Two dots to a point on a phone, whatever this Mac's screen has.
        let dots = width > 700 ? 1.6 : 2.0, scale = max(1, window.backingScaleFactor)
        var images: [(Double, CGImage)] = [], y = 0.0
        while y < height {
            let piece = min(1000, height - y), wanted = WKSnapshotConfiguration()
            wanted.rect = NSRect(x: 0, y: y, width: width, height: piece)
            wanted.snapshotWidth = NSNumber(value: width * dots / scale)
            wanted.afterScreenUpdates = false
            guard let image = try? await webView.takeSnapshot(configuration: wanted), let drawn = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
            images.append((piece, drawn))
            y += piece
        }
        let shot = images, old = picture
        return await Task.detached(priority: .userInitiated) {
            let seen = shot.map { image in
                var hash = Hasher()
                hash.combine(image.1.width)
                if let bytes = image.1.dataProvider?.data as Data? { hash.combine(bytes: UnsafeRawBufferPointer(start: (bytes as NSData).bytes, count: bytes.count)) }
                return hash.finalize()
            }
            if let old, old.seen == seen, old.load == load { return old }
            // Only what changed is packed again.
            let pieces = shot.enumerated().map { i, image in
                if let old, old.seen.indices.contains(i), old.seen[i] == seen[i], old.pieces[i].height == image.0 { return old.pieces[i] }
                return Picture.Piece(height: image.0, data: Self.packed(image.1) ?? Data())
            }
            return Picture(load: load, width: width, pieces: pieces, seen: seen)
        }.value
    }

    nonisolated private static func packed(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let to = CGImageDestinationCreateWithData(data, UTType.heic.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(to, image, [kCGImageDestinationLossyCompressionQuality: 0.72] as CFDictionary)
        return CGImageDestinationFinalize(to) ? data as Data : nil
    }

    // MARK: What's asked of the page, apart from its own scripts

    fileprivate static let world = WKContentWorld.world(name: "ShannonAway")

    fileprivate func met(_ frame: WKFrameInfo) {
        if frame.isMainFrame { return }
        frames.append(frame)
        if frames.count > 30 { frames.removeFirst() }
        lookAgain(in: [0.5, 2])
    }

    /// Everything on it, in what's drawn apart too.
    private static let all = """
    const all = (root, out = []) => { for (const e of root.querySelectorAll('*')) { if (out.length > 6000) break; out.push(e); if (e.shadowRoot) all(e.shadowRoot, out); } return out; };
    const page = document.scrollingElement || document.documentElement;
    const scrolls = (e) => e !== page && e.clientHeight >= innerHeight * .45 && e.clientWidth >= innerWidth * .6 && e.scrollHeight > e.clientHeight + 4 && /auto|scroll|overlay/.test(getComputedStyle(e).overflowY);
    """

    /// Its width, how much more there is under the page, and in what scrolls in it.
    private static let measure = """
    (() => { \(all)
      let inside = 0; for (const e of all(document)) if (scrolls(e)) inside = Math.max(inside, e.scrollHeight - e.clientHeight);
      const locked = /hidden|clip/.test(getComputedStyle(page).overflowY);
      return [innerWidth, locked ? 0 : Math.max(0, page.scrollHeight - innerHeight), inside]; })()
    """

    private static let mark = """
    (() => { \(all)
      const seen = new Map(); for (const e of all(document)) if (e.offsetHeight >= innerHeight * .4) seen.set(e, e.offsetHeight);
      globalThis.shannonAway = { height: innerHeight, seen }; return 1; })()
    """

    /// What's a share of the window's height would grow along with it, for ever: the outermost ones that did get the height
    /// they had, unless what scrolls is in them.
    private static let pin = """
    (() => { \(all)
      const was = globalThis.shannonAway; if (!was || innerHeight <= was.height + 4) return 0;
      const list = all(document), keep = new Set([document.documentElement, document.body]);
      const up = (e) => { for (; e; e = e.parentElement || (e.getRootNode() && e.getRootNode().host)) keep.add(e); };
      for (const e of list) if (scrolls(e) || (e.tagName === 'IFRAME' && e.offsetWidth >= innerWidth * .6)) up(e);
      const done = new Set(); let n = 0;
      for (const e of list) {
        const old = was.seen.get(e); if (!old || keep.has(e) || done.has(e.parentElement)) { if (e.parentElement && done.has(e.parentElement)) done.add(e); continue; }
        const now = e.offsetHeight, share = Math.abs(old / was.height - now / innerHeight) < .02, same = Math.abs((now - old) - (innerHeight - was.height)) < 3 && old <= was.height * 1.2;
        if (now > old + 4 && (share || same)) {
          // The shell a whole page is in may be as tall as the window; its end is where the page ends.
          if (e.offsetTop < 4 && e.scrollHeight > old + 4 && e.children.length > 1) continue;
          for (const [k, v] of [['box-sizing', 'border-box'], ['height', old + 'px'], ['min-height', old + 'px'], ['max-height', old + 'px']]) e.style.setProperty(k, v, 'important');
          done.add(e); n++;
        }
      }
      return n; })()
    """

    private static let inField = """
    (() => { let e = document.activeElement; while (e && e.shadowRoot && e.shadowRoot.activeElement) e = e.shadowRoot.activeElement;
      return !!e && (e.isContentEditable || e.tagName === 'TEXTAREA' || (e.tagName === 'INPUT' && !/^(button|submit|reset|checkbox|radio|range|color|file|image)$/.test(e.type))); })()
    """

    /// Its address, its width, and where each thing that lies over it is: a message, a menu.
    private static let upNow = """
    (() => { \(all)
      const out = []; for (let e of all(document)) {
        const s = getComputedStyle(e); if (!(s.position === 'fixed' || (e.tagName === 'DIALOG' && e.open)) || s.visibility === 'hidden' || +s.opacity === 0) continue;
        let r = e.getBoundingClientRect();
        while (r.height > innerHeight * .9) { const c = [...e.children].map((c) => [c, c.getBoundingClientRect()]).filter(([, q]) => q.height > 20 && q.width > 20 && q.height <= innerHeight * .9)[0]; if (!c) break; e = c[0]; r = c[1]; }
        if (r.height > 20 && r.width > 20 && r.height <= innerHeight * .9) out.push(r.top); }
      return [location.href, innerWidth, out]; })()
    """

    /// How far down the frame is that holds most of the page.
    private static let frameTop = """
    (() => { \(all)
      const area = (e) => e.offsetWidth * e.offsetHeight, wide = all(document).filter((e) => e.tagName === 'IFRAME').sort((a, b) => area(b) - area(a))[0];
      return wide ? wide.getBoundingClientRect().top : 0; })()
    """

    private static func place(of part: String) -> String {
        let name = (try? JSONEncoder().encode(part.removingPercentEncoding ?? part)).flatMap { String(data: $0, encoding: .utf8) } ?? "''"
        return "(() => { const e = document.getElementById(\(name)) || document.getElementsByName(\(name))[0]; return e ? e.getBoundingClientRect().top : null; })()"
    }
}

/// Says a frame is there, without keeping its page.
private final class FrameNews: NSObject, WKScriptMessageHandler {
    weak var page: AwayPage?
    init(_ page: AwayPage) { self.page = page }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) { page?.met(message.frameInfo) }
}

/// Far off every screen, as tall as its page, and never one you see or go to.
private final class AwayWindow: NSWindow {
    init(size: CGSize) {
        super.init(contentRect: NSRect(x: -40000, y: -30000, width: size.width, height: size.height), styleMask: [.borderless], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        ignoresMouseEvents = true
        collectionBehavior = [.transient, .ignoresCycle, .fullScreenNone]
        isExcludedFromWindowsMenu = true
        contentView = NSView(frame: NSRect(origin: .zero, size: size))
        orderBack(nil)
        for name in [NSWindow.didMoveNotification, NSWindow.didChangeScreenNotification] { NotificationCenter.default.addObserver(self, selector: #selector(stayAway), name: name, object: self) }
        NotificationCenter.default.addObserver(self, selector: #selector(stayAway), name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    /// macOS would make it fit a screen.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    @objc private func stayAway() { if frame.minX > -30000 { setFrameOrigin(NSPoint(x: -40000, y: -30000)) } }
}

// MARK: - What it does by itself

extension AwayPage: WKNavigationDelegate, WKUIDelegate {
    public func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { state.isLoading = true; state.problem = nil }

    public func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        state.load += 1
        (state.isInField, state.title) = (false, "")
        (frames, settledFor, stubborn, committedAt, due) = ([], nil, false, .now, [])
        if height != size.height { grow(to: size.height) }
        read(webView)
        lookAgain(in: [0.5, 1.5, 3])
    }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        state.isLoading = false
        read(webView)
        lookAgain(in: [0.2, 1.5, 4])
    }

    public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { state.isLoading = false; lookAgain(in: [0.2]) }

    public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        let error = error as NSError
        state.isLoading = false
        // Another page took its place, or it was a file to download.
        if error.code == NSURLErrorCancelled || (error.domain == "WebKitErrorDomain" && error.code == 102) { return }
        let url = (error.userInfo[NSURLErrorFailingURLErrorKey] as? URL) ?? webView.url
        if let url { state.address = url.absoluteString }
        state.load += 1
        let host = url.flatMap { url in url.host().map { host in url.port.map { "\(host):\($0)" } ?? host } }
        fail(error.code == NSURLErrorCannotConnectToHost ? "Nothing answers at \(host ?? "this address"). Is it running on your Mac?" : error.localizedDescription)
    }

    public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { fail("The page stopped working. Try again.") }

    public func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        if action.shouldPerformDownload { return .cancel }
        // Mail, phone calls and other apps would open on the Mac, where nobody is.
        guard ["http", "https", "about", "blob", "data"].contains(url.scheme?.lowercased() ?? "") || (url.isFileURL && webView.url?.isFileURL != false) else { return .cancel }
        return .allow
    }

    public func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        let isAttached = (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")?.lowercased().hasPrefix("attachment") == true
        if response.canShowMIMEType, !isAttached { return .allow }
        if response.isForMainFrame, picture == nil { fail("This is a file to download. Open it on your Mac.") }
        return .cancel
    }

    /// A window of its own has nowhere to go: it's the same one.
    public func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url, ["http", "https"].contains(url.scheme?.lowercased() ?? "") { webView.load(action.request) }
        return nil
    }

    // Nothing is asked on the Mac: nobody is there to answer.
    public func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async {}
    public func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool { false }
    public func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo) async -> String? { nil }
    public func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo) async -> [URL]? { nil }
    public func webView(_ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin, initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision { .deny }
}
