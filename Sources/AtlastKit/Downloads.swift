import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// One file being downloaded, or downloaded this session.
@MainActor @Observable
final class DownloadItem: Identifiable {
    enum State: Equatable { case running, finished, failed(String), cancelled }

    let id = UUID()
    var name: String
    var destination: URL?
    var state = State.running
    var received: Int64 = 0
    var expected: Int64 = 0
    let started = Date()
    /// Shown as a card in its window until closed, or a few seconds after it's done.
    var toast = true
    /// The window it started in: its card shows there.
    @ObservationIgnored weak var browser: Browser?
    @ObservationIgnored var download: WKDownload?
    @ObservationIgnored var hideTask: Task<Void, Never>?

    init(name: String, browser: Browser?) {
        self.name = name
        self.browser = browser
    }

    var fraction: Double? { expected > 0 ? min(1, Double(received) / Double(expected)) : nil }
    var exists: Bool { destination.map { FileManager.default.fileExists(atPath: $0.path) } ?? false }

    /// "12.4 MB of 40 MB · 8 s left", "Downloaded · 40 MB", "Failed: …".
    var status: String {
        let bytes = ByteCountFormatter()
        bytes.countStyle = .file
        switch state {
        case .running:
            guard received > 0 else { return "Starting…" }
            guard expected > 0 else { return bytes.string(fromByteCount: received) }
            var line = "\(bytes.string(fromByteCount: received)) of \(bytes.string(fromByteCount: expected))"
            let elapsed = Date().timeIntervalSince(started)
            if elapsed > 1.5, received > 0 {
                let left = Double(expected - received) / (Double(received) / elapsed)
                let time = DateComponentsFormatter()
                time.unitsStyle = .abbreviated
                time.maximumUnitCount = 1
                if left >= 1, let text = time.string(from: left) { line += " · \(text) left" }
            }
            return line
        case .finished:
            return exists ? "Downloaded · \(bytes.string(fromByteCount: max(received, expected)))" : "Moved or deleted"
        case .failed(let reason): return "Failed: \(reason)"
        case .cancelled: return "Cancelled"
        }
    }

    func open() {
        guard let destination, exists else { return }
        OtherApp.open(destination)
    }

    func reveal() {
        guard let destination else { return }
        if exists {
            NSWorkspace.shared.activateFileViewerSelecting([destination])
        } else {
            OtherApp.open(destination.deletingLastPathComponent())
        }
    }

    func cancel() {
        download?.cancel { _ in }
        download = nil
        state = .cancelled
        if let destination { try? FileManager.default.removeItem(at: destination) }
        DownloadCenter.shared.settle(self)
    }
}

/// Every download goes through here: it picks where the file goes (~/Downloads, without asking), follows
/// its progress for the toolbar button and the card in the window, and says when it's done.
@MainActor @Observable
final class DownloadCenter: NSObject, WKDownloadDelegate {
    static let shared = DownloadCenter()

    /// Where files go: ~/Downloads unless changed in Settings.
    static var folder: URL {
        if let path = Atlast.defaults.string(forKey: "downloads.folder"),
           FileManager.default.fileExists(atPath: path) { return URL(fileURLWithPath: path, isDirectory: true) }
        return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    }

    /// Newest first.
    private(set) var items: [DownloadItem] = []
    @ObservationIgnored private var timer: Timer?

    var running: [DownloadItem] { items.filter { $0.state == .running } }
    /// All running downloads together, for the ring on the toolbar button.
    var fraction: Double? {
        let active = running.filter { $0.expected > 0 }
        guard !active.isEmpty else { return nil }
        let expected = active.reduce(Int64(0)) { $0 + $1.expected }
        return Double(active.reduce(Int64(0)) { $0 + $1.received }) / Double(max(expected, 1))
    }

    func toasts(in browser: Browser) -> [DownloadItem] {
        Array(items.filter { $0.toast && $0.browser === browser }.prefix(3))
    }

    func track(_ download: WKDownload, from tab: BrowserTab?, in browser: Browser?) {
        download.delegate = self
        let item = DownloadItem(name: download.originalRequest?.url?.lastPathComponent ?? "Download", browser: browser)
        item.download = download
        items.insert(item, at: 0)
        if items.count > 50 { items.removeLast(items.count - 50) }
        startTimer()
        // A link that opened a new tab (or pop-up) only to download leaves nothing to look at: close it
        // and go back to the page the link was on, as Chrome does.
        if let tab, let browser, tab.webView.backForwardList.currentItem == nil, browser.session(owning: tab) == nil {
            Task {
                try? await Task.sleep(for: .milliseconds(300))
                if !PopupWindow.close(tab.webView) { browser.close(tab, keep: false) }
            }
        }
    }

    func hide(_ item: DownloadItem) {
        item.hideTask?.cancel()
        withAnimation(.spring(duration: 0.3)) { item.toast = false }
    }

    /// The card stays while the pointer is over it, then goes a few seconds after.
    func hover(_ item: DownloadItem, _ inside: Bool) {
        item.hideTask?.cancel()
        if !inside, item.state != .running { scheduleHide(item) }
    }

    func clear() {
        items.removeAll { $0.state != .running }
    }

    fileprivate func settle(_ item: DownloadItem) {
        item.download = nil
        if item.state == .finished, let path = item.destination?.path {
            // The Dock's Downloads stack bounces, as with Safari.
            DistributedNotificationCenter.default().post(name: .init("com.apple.DownloadFileFinished"), object: path)
        }
        scheduleHide(item)
    }

    private func scheduleHide(_ item: DownloadItem) {
        item.hideTask?.cancel()
        let seconds: Double = if case .failed = item.state { 10 } else { 6 }
        item.hideTask = Task { [weak self, weak item] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let item else { return }
            self?.hide(item)
        }
    }

    private func item(for download: WKDownload) -> DownloadItem? {
        items.first { $0.download === download }
    }

    /// WebKit's progress isn't observed directly: a light tick while anything downloads is enough.
    private func startTimer() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
            MainActor.assumeIsolated { DownloadCenter.shared.tick() }
        }
    }

    private func tick() {
        for item in running {
            guard let progress = item.download?.progress else { continue }
            item.received = progress.completedUnitCount
            item.expected = max(progress.totalUnitCount, 0)
        }
        if running.isEmpty {
            timer?.invalidate()
            timer = nil
        }
    }

    // MARK: WKDownloadDelegate

    /// Straight to ~/Downloads; a file already there with that name gets a number.
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String) async -> URL? {
        let folder = DownloadCenter.folder
        let base = (suggestedFilename as NSString).deletingPathExtension
        let ext = (suggestedFilename as NSString).pathExtension
        var destination = folder.appending(path: suggestedFilename)
        var counter = 1
        while FileManager.default.fileExists(atPath: destination.path) {
            destination = folder.appending(path: ext.isEmpty ? "\(base) \(counter)" : "\(base) \(counter).\(ext)")
            counter += 1
        }
        if let item = item(for: download) {
            item.name = destination.lastPathComponent
            item.destination = destination
            item.expected = max(response.expectedContentLength, 0)
        }
        return destination
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let item = item(for: download) else { return }
        if let size = (try? item.destination?.resourceValues(forKeys: [.fileSizeKey]))?.fileSize {
            item.received = Int64(size)
            item.expected = Int64(size)
        }
        item.state = .finished
        settle(item)
    }

    func download(_ download: WKDownload, didFailWithError error: any Error, resumeData: Data?) {
        guard let item = item(for: download), item.state == .running else { return }
        item.state = .failed(error.localizedDescription)
        settle(item)
    }
}

// MARK: - Toolbar button

/// Shown in the toolbar once something has been downloaded; a ring fills while files come in.
struct DownloadsButton: View {
    @State private var center = DownloadCenter.shared
    @Environment(Browser.self) private var browser

    var body: some View {
        let busy = !center.running.isEmpty
        LookIcon("arrow.down.to.line", busy ? "Downloading \(center.running.count == 1 ? center.running[0].name : "\(center.running.count) files")" : "Downloads",
                 tint: busy ? Look.done : nil) { browser.library = .downloads }
            .overlay(alignment: .bottom) {
                if busy {
                    Capsule().fill(.look(Look.pill)).frame(width: 18, height: 2)
                        .overlay(alignment: .leading) { Capsule().fill(.look(Look.done)).frame(width: 18 * (center.fraction ?? 0.15), height: 2) }
                        .offset(y: -1).allowsHitTesting(false)
                }
            }
    }
}

struct DownloadRow: View {
    let item: DownloadItem
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            FileIcon(item: item).frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                if item.state == .running { DownloadBar(item: item) }
                Text(item.status).font(.system(size: 12)).foregroundStyle(statusStyle).lineLimit(1)
            }
            Spacer(minLength: 4)
            if item.state == .running {
                RowIcon("xmark.circle.fill", help: "Cancel") { item.cancel() }
            } else if item.exists {
                RowIcon("magnifyingglass", help: "Show in Finder") { item.reveal() }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(hovering && item.exists ? 0.06 : 0)))
        .contentShape(.rect)
        .onHover { hovering = $0 }
        .onTapGesture(count: 1) { if item.state == .finished { item.open() } }
        .help(item.state == .finished && item.exists ? "Open \(item.name)" : "")
    }

    private var statusStyle: AnyShapeStyle {
        if case .failed = item.state { return AnyShapeStyle(Color.look(Look.danger)) }
        return AnyShapeStyle(.secondary)
    }
}

// MARK: - Card in the window

/// A download's card at the bottom right of the page: progress while it comes in, then Open and Show in
/// Finder. It goes by itself a few seconds after it's done (not while the pointer is on it).
struct DownloadToast: View {
    let item: DownloadItem
    @State private var center = DownloadCenter.shared

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            FileIcon(item: item).frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(item.name)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                    LookIcon("xmark", item.state == .running ? "Hide, and keep downloading" : "Close", size: 11) { center.hide(item) }
                }
                if item.state == .running { DownloadBar(item: item) }
                Text(item.status)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                HStack(spacing: 8) {
                    switch item.state {
                    case .running:
                        Button("Cancel") { item.cancel() }.buttonStyle(.look(.plain, height: 28))
                    case .finished where item.exists:
                        Button("Show in Finder") { item.reveal(); center.hide(item) }.buttonStyle(.look(.plain, height: 28))
                        Button("Open") { item.open(); center.hide(item) }.buttonStyle(.look(.main, height: 28))
                    default:
                        EmptyView()
                    }
                }
                .focusEffectDisabled()
            }
        }
        .padding(14)
        .frame(width: 320)
        .pageCard()
        .onHover { center.hover(item, $0) }
    }
}

/// The cards of the downloads started in this window, newest at the bottom.
struct DownloadToasts: View {
    @Environment(Browser.self) private var browser
    @State private var center = DownloadCenter.shared

    var body: some View {
        let toasts = center.toasts(in: browser)
        VStack(alignment: .trailing, spacing: 8) {
            ForEach(toasts.reversed()) { item in
                DownloadToast(item: item)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.35), value: toasts.map(\.id))
    }
}

// MARK: - Pieces

private struct DownloadBar: View {
    let item: DownloadItem
    var body: some View {
        if let fraction = item.fraction {
            ProgressView(value: fraction).progressViewStyle(.linear).controlSize(.small).tint(.look(Look.done))
        } else {
            ProgressView().progressViewStyle(.linear).controlSize(.small)
        }
    }
}

/// The file's own icon once it's on disk, its type's icon before.
private struct FileIcon: View {
    let item: DownloadItem
    var body: some View {
        Image(nsImage: icon).resizable().interpolation(.high)
            .opacity(item.state == .cancelled || !(item.state == .running || item.exists) ? 0.5 : 1)
    }

    private var icon: NSImage {
        if item.state == .finished, let path = item.destination?.path, item.exists {
            return NSWorkspace.shared.icon(forFile: path)
        }
        let type = UTType(filenameExtension: (item.name as NSString).pathExtension) ?? .data
        return NSWorkspace.shared.icon(for: type)
    }
}

private struct RowIcon: View {
    let symbol: String
    let help: String
    let action: () -> Void
    init(_ symbol: String, help: String, action: @escaping () -> Void) {
        self.symbol = symbol
        self.help = help
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(width: 26, height: 26)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help(help)
    }
}
