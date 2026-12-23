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
    let started: Date
    /// From a private tab: never written down.
    let secret: Bool
    @ObservationIgnored var download: WKDownload?

    init(name: String, secret: Bool, started: Date = .now) {
        self.name = name
        self.secret = secret
        self.started = started
    }

    var fraction: Double? { expected > 0 ? min(1, Double(received) / Double(expected)) : nil }
    var exists: Bool { destination.map { FileManager.default.fileExists(atPath: $0.path) } ?? false }

    /// "2.1 of 4.2 MB, 8 s left", "4.2 MB, just now", "Failed: …".
    var status: String {
        let bytes = ByteCountFormatter()
        bytes.countStyle = .file
        switch state {
        case .running:
            guard received > 0 else { return "Starting…" }
            guard expected > 0 else { return bytes.string(fromByteCount: received) }
            // "2.1 of 4.2 MB": the unit once, when it's the same.
            let whole = bytes.string(fromByteCount: expected).components(separatedBy: " "), part = bytes.string(fromByteCount: received).components(separatedBy: " ")
            var line = whole.count == 2 && part.count == 2 && whole[1] == part[1] ? "\(part[0]) of \(whole[0]) \(whole[1])"
                : "\(part.joined(separator: " ")) of \(whole.joined(separator: " "))"
            let elapsed = Date().timeIntervalSince(started)
            if elapsed > 1.5, received > 0 {
                let left = Double(expected - received) / (Double(received) / elapsed)
                let time = DateComponentsFormatter()
                time.unitsStyle = .abbreviated
                time.maximumUnitCount = 1
                if left >= 1, let text = time.string(from: left) { line += ", \(text) left" }
            }
            return line
        case .finished:
            guard exists else { return "Moved or deleted" }
            return "\(bytes.string(fromByteCount: max(received, expected))), \(when)"
        case .failed(let reason): return "Failed: \(reason)"
        case .cancelled: return "Stopped"
        }
    }

    private var when: String {
        let calendar = Calendar.current
        if Date.now.timeIntervalSince(started) < 90 { return "just now" }
        if calendar.isDateInToday(started) { return "today" }
        if calendar.isDateInYesterday(started) { return "yesterday" }
        return started.formatted(.dateTime.month(.wide).day())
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
/// its progress for the button by the address, and says when it's done.
@MainActor @Observable
final class DownloadCenter: NSObject, WKDownloadDelegate {
    static let shared = DownloadCenter()

    /// A file that came in since you last looked: the button says so with a dot.
    var unseen = false

    private static let kept = "downloads.recent"
    private struct Record: Codable { let name: String, path: String, bytes: Int64, date: Date }

    override init() {
        super.init()
        let records = Atlast.defaults.data(forKey: Self.kept).flatMap { try? JSONDecoder().decode([Record].self, from: $0) } ?? []
        items = records.map { record in
            let item = DownloadItem(name: record.name, secret: false, started: record.date)
            item.destination = URL(fileURLWithPath: record.path)
            item.received = record.bytes
            item.expected = record.bytes
            item.state = .finished
            return item
        }
    }

    /// The last ones are still listed after a relaunch; a private tab's aren't.
    private func keep() {
        let records = items.filter { $0.state == .finished && !$0.secret }.prefix(20).compactMap { item in
            item.destination.map { Record(name: item.name, path: $0.path, bytes: max(item.received, item.expected), date: item.started) }
        }
        Atlast.defaults.set(try? JSONEncoder().encode(Array(records)), forKey: Self.kept)
    }

    /// Private browsing is over: what it brought in isn't listed any more (the files stay).
    func forgetPrivate() { items.removeAll { $0.secret && $0.state != .running } }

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

    func track(_ download: WKDownload, from tab: BrowserTab?, in browser: Browser?) {
        download.delegate = self
        let item = DownloadItem(name: download.originalRequest?.url?.lastPathComponent ?? "Download", secret: tab?.delegate?.profile?.isPrivate == true)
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

    func clear() {
        items.removeAll { $0.state != .running }
        keep()
    }

    fileprivate func settle(_ item: DownloadItem) {
        item.download = nil
        // Begun in private, done after private browsing was over: its name goes with the rest (forgetPrivate).
        if item.secret, AppState.shared.privateProfile == nil { items.removeAll { $0 === item } }
        else if item.state != .cancelled { unseen = true }
        guard item.state == .finished, let path = item.destination?.path else { return }
        keep()
        // The Dock's Downloads stack bounces, as with Safari.
        DistributedNotificationCenter.default().post(name: .init("com.apple.DownloadFileFinished"), object: path)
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

// MARK: - By the address

/// What you downloaded: a ring fills round the arrow while a file comes in, and a dot stays once it's here, until
/// you look.
struct DownloadsButton: View {
    /// Only while something comes in, or came in and you haven't looked: in a window without a page.
    var onlyWhenBusy = false
    @State private var center = DownloadCenter.shared
    @State private var open = false
    @State private var hovering = false

    var body: some View {
        let busy = !center.running.isEmpty
        if !onlyWhenBusy || busy || center.unseen || open {
            let name = busy ? "Downloads, a file is coming in" : center.unseen ? "Downloads, a new file" : "Downloads"
            Button { open.toggle(); center.unseen = false } label: {
                Group {
                    if busy {
                        Circle().stroke(.look(Look.fieldEdge), lineWidth: 1.8)
                            .overlay { Circle().trim(from: 0, to: center.fraction ?? 0.15).stroke(.look(Look.text), style: StrokeStyle(lineWidth: 1.8, lineCap: .round)).rotationEffect(.degrees(-90)) }
                            .overlay { Image(systemName: "arrow.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(.look(Look.text)) }
                            .frame(width: 17, height: 17)
                            .animation(.easeOut(duration: 0.25), value: center.fraction)
                    } else {
                        Image(systemName: "arrow.down.to.line").font(.system(size: 14, weight: .medium)).foregroundStyle(.look(hovering || open ? Look.text : Look.muted))
                    }
                }
                .frame(width: Look.target, height: Look.target)
                .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.on)).opacity(hovering || open ? 1 : 0))
                .overlay(alignment: .topTrailing) { if center.unseen && !busy { LookDot(Look.done).offset(x: -1, y: 1) } }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .onHover { hovering = $0 }
            .help(name)
            .accessibilityLabel(name)
            .pops($open, width: 330, align: .trailing) { DownloadList { open = false } }
        }
    }
}

private struct DownloadList: View {
    let close: () -> Void
    @State private var center = DownloadCenter.shared

    var body: some View {
        if center.items.isEmpty {
            Text("Files you download show up here.").font(Look.body).foregroundStyle(.look(Look.muted)).padding(.horizontal, 12).padding(.vertical, 10)
        } else {
            ScrollView { VStack(spacing: 0) { ForEach(center.items) { DownloadRow(item: $0, opened: close) } } }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: 320)
                .fixedSize(horizontal: false, vertical: true)
        }
        LookRule()
        LookMenuRow("Open the Downloads folder", symbol: "folder") { close(); OtherApp.open(DownloadCenter.folder) }
            .onChange(of: center.unseen) { center.unseen = false } // seen as it lands
    }
}

/// A file: how far along it is, or when it came; a click opens it.
struct DownloadRow: View {
    let item: DownloadItem
    var opened: () -> Void = {}
    @State private var hovering = false

    var body: some View {
        let running = item.state == .running, here = item.state == .finished && item.exists
        HStack(spacing: 12) {
            Image(systemName: "doc").font(.system(size: 14, weight: .medium)).foregroundStyle(.look(Look.muted))
                .frame(width: 32, height: 36)
                .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.on)))
            VStack(alignment: .leading, spacing: running ? 5 : 1) {
                Text(item.name).font(Look.body).foregroundStyle(.look(running || here ? Look.text : Look.muted)).lineLimit(1).truncationMode(.middle)
                if running { LookBar(item.fraction ?? 0.08) }
                Text(item.status).font(Look.label.monospacedDigit()).foregroundStyle(.look(failed ? Look.danger : Look.faint)).lineLimit(1)
            }
            Spacer(minLength: 0)
            if running { LookIcon("xmark", "Stop", size: 12) { item.cancel() } }
            else if here { LookIcon("folder", "Show \(item.name) in Finder", size: 13) { opened(); item.reveal() } }
        }
        .padding(.leading, 8).padding(.trailing, 6).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.raised)).opacity(hovering ? 1 : 0))
        .contentShape(.rect)
        .onHover { hovering = $0 }
        .onTapGesture { if here { opened(); item.open() } }
        .help(here ? "Open \(item.name)" : "")
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Open") { if here { opened(); item.open() } }
    }

    private var failed: Bool { if case .failed = item.state { true } else { false } }
}
