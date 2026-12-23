import SwiftUI

/// What acts on the page you see, in the bar over it: back, forward and reload, the address, what's playing, and
/// what you downloaded.
struct AddressBar: View {
    let look: TabLook
    @Environment(Browser.self) private var browser
    @State private var width: CGFloat = 600

    private var tab: BrowserTab? { browser.navTab }

    var body: some View {
        let narrow = width <= 460
        HStack(spacing: 4) {
            LookIcon("chevron.left", "Back", keys: "⌘[") { browser.goBack() }.disabled(!(tab?.canGoBack ?? false))
            if !narrow { LookIcon("chevron.right", "Forward", keys: "⌘]") { browser.goForward() }.disabled(!(tab?.canGoForward ?? false)) }
            let loading = tab?.isLoading == true
            LookIcon(loading ? "xmark" : "arrow.clockwise", loading ? "Stop loading" : "Reload", keys: loading ? nil : "⌘R", size: 13) {
                if loading { browser.stopLoading() } else { browser.reload() }
            }
            .disabled(tab?.url == nil && !loading)
            // Safari-like: in the middle of the window, no wider than it reads well.
            if look == .safari { Spacer(minLength: 0) }
            AddressRow(look: look, narrow: narrow).frame(maxWidth: look == .safari ? 600 : .infinity).layoutPriority(1).padding(.horizontal, 4)
            if look == .safari { Spacer(minLength: 0) }
            MediaButton()
            DownloadsButton()
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

/// The address, where you type a website or a search, with what you do with the page in it: let its ads through,
/// keep it, and the rest behind the three dots.
struct AddressRow: View {
    let look: TabLook
    let narrow: Bool
    @Environment(Browser.self) private var browser
    @State private var editing = false
    @State private var text = ""
    @State private var more = false

    private var tab: BrowserTab? { browser.navTab }

    var body: some View {
        let address = tab?.address
        let shape = RoundedRectangle(cornerRadius: look == .chrome ? Look.large : Look.small, style: .continuous)
        HStack(spacing: 8) {
            Image(systemName: editing ? "magnifyingglass" : address?.scheme == "https" ? "lock.fill" : address?.isFileURL == true ? "doc" : "magnifyingglass")
                .font(.system(size: 12))
                .foregroundStyle(.look(Look.muted))
                .accessibilityHidden(true)
            AddressField(
                text: $text,
                focusTick: browser.addressFocusTick,
                tabID: tab?.id,
                fullURL: { tab?.address?.absoluteString ?? "" },
                complete: { browser.history.completion(for: $0, profile: browser.shownProfile.id) },
                onPreview: { browser.preview($0) },
                onCommit: { browser.go($0) },
                onEditingChanged: { editing = $0; if !$0 { text = shown(address) } },
                alignment: look == .safari ? .center : .left,
                placeholder: "Search or type a site"
            )
            .frame(height: 20)
            .frame(minWidth: 40)
            if let address, !editing {
                HStack(spacing: 0) {
                    if address.scheme?.hasPrefix("http") == true {
                        if let tab { AdShield(tab: tab) }
                        if !narrow {
                            let profile = browser.shownProfile, kept = profile.hasBookmark(address.absoluteString)
                            LookIcon(kept ? "star.fill" : "star", kept ? "Remove the bookmark" : "Bookmark this page", size: 13, tint: kept ? Look.text : nil) {
                                profile.toggleBookmark(address.absoluteString, title: tab?.displayTitle ?? "")
                            }
                        }
                    }
                    LookIcon("ellipsis", "More for this page", lit: more) { more.toggle() }
                        .pops($more, width: 270, align: .trailing) { PageMenu(narrow: narrow) { more = false } }
                }
            }
        }
        .padding(.leading, 11)
        .padding(.trailing, 4)
        .frame(height: Look.button)
        .background(shape.fill(.look(look == .chrome ? Look.well : Look.on)))
        .environment(\.iconBox, look == .chrome ? Look.on : Look.fieldEdge)
        .overlay(alignment: .bottomLeading) {
            if let tab, tab.isLoading {
                GeometryReader { proxy in
                    Capsule().fill(.look(Look.text)).frame(width: max(12, proxy.size.width * tab.progress), height: 2)
                        .animation(.easeOut(duration: 0.2), value: tab.progress)
                }
                .frame(height: 2)
                .padding(.horizontal, look == .chrome ? 14 : 8)
            }
        }
        .overlay { if editing { shape.strokeBorder(.look(Look.text), lineWidth: 1.5) } }
        .onAppear { text = shown(address) }
        .onChange(of: address) { if !editing { text = shown(address) } }
        .onChange(of: tab?.id) {
            // Another tab: whatever was being typed is dropped and the bar shows that tab's address.
            editing = false
            text = shown(address)
        }
    }

    private func shown(_ address: URL?) -> String { address.map(Self.shown) ?? "" }

    /// Where you are, without "https://www.": a site's host (with its port, for a local server) and path, a
    /// file on this Mac by its path from your home folder, anything else as it is.
    static func shown(_ url: URL) -> String {
        if url.isFileURL {
            let path = url.path(percentEncoded: false), home = NSHomeDirectory()
            return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
        }
        guard let host = url.host(), !host.isEmpty else { return url.absoluteString }
        let path = url.path()
        let site = (host.hasPrefix("www.") ? String(host.dropFirst(4)) : host) + (url.port.map { ":\($0)" } ?? "")
        return site + (path == "/" ? "" : path)
    }
}

/// What else you can do with the page on show.
private struct PageMenu: View {
    /// The bar has no room for these: they're here.
    let narrow: Bool
    let close: () -> Void
    @Environment(Browser.self) private var browser

    var body: some View {
        let devices = browser.canvas != nil && browser.focusedClaudeTab == nil
        if narrow, let tab = browser.navTab {
            if tab.canGoForward { LookMenuRow("Forward", symbol: "chevron.right") { LookKey("⌘]") } action: { close(); browser.goForward() } }
            if let address = tab.address, address.scheme?.hasPrefix("http") == true {
                let profile = browser.shownProfile, kept = profile.hasBookmark(address.absoluteString)
                LookMenuRow(kept ? "Remove the bookmark" : "Bookmark this page", symbol: kept ? "star.fill" : "star") {
                    close()
                    profile.toggleBookmark(address.absoluteString, title: tab.displayTitle)
                }
            }
        }
        if let claudes = browser.focusedClaudeTab {
            LookMenuRow("Watch in a new window", symbol: "macwindow.badge.plus") { close(); browser.openInNewWindow(claudeTab: claudes) }
        } else {
            LookMenuRow(devices ? "Back to the page" : "See it on other screens", symbol: "macbook.and.iphone") { LookKey("⌥⌘R") } action: { close(); browser.toggleDevices() }
        }
        LookMenuRow("Find on this page", symbol: "magnifyingglass") { LookKey("⌘F") } action: { close(); browser.findVisible = true }
        LookMenuRow("Print", symbol: "printer") { LookKey("⌘P") } action: { close(); browser.printPage() }
        LookMenuRow("Look inside the page", symbol: "chevron.left.forwardslash.chevron.right") { LookKey("⌥⌘I") } action: {
            close()
            if let page = browser.currentTab?.webView { WebInspector.show(.toggle, for: page) }
        }
    }
}

extension Browser {
    /// The page on show, on paper or as a PDF, with the Mac's own print window.
    func printPage() {
        guard let page = currentTab?.webView, page.url != nil, let window else { return NSSound.beep() }
        let info = NSPrintInfo.shared.copy() as? NSPrintInfo ?? NSPrintInfo()
        info.horizontalPagination = .fit
        info.isHorizontallyCentered = false
        let job = page.printOperation(with: info)
        job.showsPrintPanel = true
        job.showsProgressPanel = true
        // Without a frame of its own the page prints blank.
        job.view?.frame = page.bounds
        job.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }
}

/// A profile's picture and name, with the arrows of a menu.
struct ProfileLabel: View {
    let profile: Profile

    var body: some View {
        HStack(spacing: 8) {
            profile.badge(20)
            Text(profile.name).font(Look.bodyOn).foregroundStyle(.look(Look.text)).lineLimit(1).frame(maxWidth: 170).fixedSize()
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(.look(Look.muted))
        }
        .padding(.leading, 7)
        .padding(.trailing, 12)
        .frame(height: Look.button)
        .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.raised)))
        .contentShape(.rect)
    }
}
