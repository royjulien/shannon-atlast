import AppKit
import SwiftUI
import QuickLookThumbnailing
import AtlastKit

enum SidebarPane: String { case pullRequests, clipboard, commands }

/// The right panel: the project's pull requests (shown first), what you copied, and your commands.
struct SidebarView: View {
    let windowID: UUID
    let model: AppModel
    @AppStorage("sidebarPane") private var pane: SidebarPane = .pullRequests

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                LookSwitch([.init(SidebarPane.pullRequests, "PRs", symbol: "arrow.triangle.pull"),
                            .init(.clipboard, "Clipboard", symbol: "doc.on.clipboard"), .init(.commands, "Commands", symbol: "bolt")],
                           on: pane) { pane = $0 }
                Spacer(minLength: 4)
                if pane == .clipboard, !model.clipboard.entries.isEmpty {
                    LookIcon("trash", "Clear the clipboard’s history", size: 12) { withAnimation(.snappy) { model.clipboard.clear() } }
                }
                LookIcon("xmark", "Close panel", keys: "⌃⌘S", size: 12) { withAnimation(.snappy(duration: 0.25)) { model.setSidebar(windowID, open: false) } }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            switch pane {
            case .pullRequests: PullRequestsPanel(windowID: windowID, model: model)
            case .clipboard: ClipboardPanel(windowID: windowID, model: model, history: model.clipboard)
            case .commands: CommandsPanel(windowID: windowID, model: model, commands: model.commands)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            // Pull requests came first: shown once to everyone, whatever was picked before; then as you leave it.
            guard !UserDefaults.standard.bool(forKey: "sidebarPane.pullRequestsShown") else { return }
            UserDefaults.standard.set(true, forKey: "sidebarPane.pullRequestsShown")
            pane = .pullRequests
        }
    }
}

/// The panel as a column at the window's right edge, its left edge dragged to resize it.
struct SidebarPanel: View {
    let windowID: UUID
    let model: AppModel
    let radius: CGFloat

    static let minWidth: CGFloat = 290
    static let maxWidth: CGFloat = 460
    @AppStorage("sidebarWidth") private var width: Double = 340
    static func width(_ wanted: Double) -> CGFloat { min(maxWidth, max(minWidth, wanted)) }
    @State private var dragStart: Double?

    var body: some View {
        SidebarView(windowID: windowID, model: model)
            .frame(width: Self.width(width))
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(.look(Look.card)))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(.look(Look.hairline)))
            .clipShape(.rect(cornerRadius: radius, style: .continuous))
            .overlay(alignment: .leading) {
                EdgeResizer(drag: resize, ended: { dragStart = nil },
                            toggle: { model.setSidebar(windowID, open: false) })
                    .offset(x: -(EdgeResizer.grab + WindowContentView.gap) / 2)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Right panel")
    }

    private func resize(_ dx: CGFloat) {
        let start = dragStart ?? width
        dragStart = start
        let wanted = start - dx
        if wanted < 150 { dragStart = nil; model.setSidebar(windowID, open: false); return }
        width = min(Self.maxWidth, max(Self.minWidth, wanted))
    }
}

struct PanelEmpty: View {
    let symbol: String
    let title: String
    let text: String
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 20)).foregroundStyle(.look(Look.muted))
            Text(title).font(Look.bodyStrong).foregroundStyle(.look(Look.text))
            Text(text).font(Look.body).foregroundStyle(.look(Look.muted)).multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Clipboard

struct ClipboardPanel: View {
    let windowID: UUID
    let model: AppModel
    let history: ClipboardHistory

    /// The row showing the "Copied" confirmation, and the one flashing as new.
    @State private var confirmedID: UUID?
    @State private var flashingID: UUID?
    private static let top = "top"

    var body: some View {
        VStack(spacing: 0) {
            if history.entries.isEmpty {
                PanelEmpty(symbol: "doc.on.clipboard", title: "Nothing copied yet", text: "Text, images and files you copy show up here. Click one to copy it again.")
            } else {
                list
            }
        }
        .onChange(of: history.flashCount) { _, _ in flash(history.lastAddedID) }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 6) {
                    Color.clear.frame(height: 0).id(Self.top)
                    ForEach(history.entries) { entry in
                        ClipRow(entry: entry,
                                isConfirmed: confirmedID == entry.id,
                                isFlashing: flashingID == entry.id,
                                copy: { copy(entry) },
                                paste: { paste(entry) },
                                delete: { withAnimation(.snappy) { history.remove(entry) } })
                            .id(entry.id)
                            .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity),
                                                    removal: .opacity))
                    }
                }
                .padding(10)
            }
            .onChange(of: history.flashCount) { _, _ in
                withAnimation { proxy.scrollTo(Self.top, anchor: .top) }
            }
        }
    }

    private func flash(_ id: UUID?) {
        withAnimation(.easeOut(duration: 0.15)) { flashingID = id }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            guard flashingID == id else { return }
            withAnimation(.easeOut(duration: 0.8)) { flashingID = nil }
        }
    }

    private func copy(_ entry: ClipEntry) {
        history.restore(entry)
        withAnimation(.snappy(duration: 0.2)) { confirmedID = entry.id }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) {
            guard confirmedID == entry.id else { return }
            withAnimation(.easeOut(duration: 0.3)) { confirmedID = nil }
        }
    }

    private func paste(_ entry: ClipEntry) {
        if let text = history.pasteText(for: entry) { model.paste(text, inWindow: windowID) }
    }
}

struct ClipRow: View {
    let entry: ClipEntry
    let isConfirmed: Bool
    let isFlashing: Bool
    let copy: () -> Void
    let paste: () -> Void
    let delete: () -> Void

    @State private var hovering = false

    private var lineCount: Int {
        guard case .text(let s) = entry.content else { return 0 }
        return s.split(separator: "\n", omittingEmptySubsequences: false).count
    }

    private var pasteLabel: String {
        switch entry.content {
        case .text: "Paste in This Session"
        case .files(let urls): urls.count == 1 ? "Paste Path in This Session" : "Paste Paths in This Session"
        case .image: "Paste as File in This Session"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            preview
            HStack(spacing: 5) {
                if isConfirmed {
                    // Confirm in place, like the Passwords app, instead of covering the text.
                    Label("Copied", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Color.look(Look.done))
                        .fontWeight(.semibold)
                        .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .leading)))
                } else {
                    metadata
                }
                Spacer(minLength: 4)
                if let detail { Text(detail).monospacedDigit().lineLimit(1) }
            }
            .font(Look.label)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background {
            RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                .fill(isFlashing ? AnyShapeStyle(Color.look(Look.done).opacity(0.22))
                                 : AnyShapeStyle(hovering ? .quaternary : .quinary))
        }
        .overlay {
            RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                .strokeBorder(Color.look(Look.done).opacity(isFlashing || isConfirmed ? 0.6 : 0), lineWidth: 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .onHover { hovering = $0 }
        .onTapGesture(perform: copy)
        .handCursor()
        .help("Click to copy")
        .contextMenu {
            Button("Copy", action: copy)
            Button(pasteLabel, action: paste)
            if case .files(let urls) = entry.content {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(urls) }
            }
            Divider()
            Button("Delete", role: .destructive, action: delete)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "Copy", copy)
        .accessibilityAction(named: pasteLabel, paste)
    }

    @ViewBuilder private var preview: some View {
        switch entry.content {
        case .text(let s):
            Text(s.trimmingCharacters(in: .whitespacesAndNewlines))
                .font(.system(size: 12, design: .monospaced))
                .lineLimit(4)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(.primary)
        case .image:
            if let img = entry.thumbnail {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: 140)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(.separator))
                    .frame(maxWidth: .infinity)
            }
        case .files(let urls):
            FilesPreview(urls: urls)
        }
    }

    /// Right side of the metadata line.
    private var detail: String? {
        switch entry.content {
        case .text: return lineCount > 4 ? "\(lineCount) lines" : nil
        case .image(let d, let type, let px):
            let kind = type == .png ? "PNG" : type == .tiff ? "TIFF" : (type.rawValue.split(separator: ".").last?.uppercased() ?? "")
            return "\(kind) · \(Int(px.width))×\(Int(px.height)) · \(d.count.formatted(.byteCount(style: .file)))"
        case .files(let urls):
            return urls.count > 1 ? "\(urls.count) items" : nil
        }
    }

    @ViewBuilder private var metadata: some View {
        sourceIcon
        if let source = entry.source {
            Text(source).lineLimit(1).truncationMode(.middle)
            Text("·")
        }
        // A 10 s tick keeps every label within 10 s of true, focused or not. Cheap:
        // one short Text per row, and SwiftUI only redraws when the string changes.
        TimelineView(.periodic(from: .now, by: 10)) { context in
            Text(Self.age(of: entry.date, now: context.date))
        }
    }

    /// "now" under a minute, then "5 min ago", "3 hr ago", then the date.
    /// No seconds: a seconds count is stale one second after it's drawn.
    static func age(of date: Date, now: Date) -> String {
        let minutes = Int(now.timeIntervalSince(date) / 60)
        switch minutes {
        case ..<1: return "now"
        case ..<60: return "\(minutes) min ago"
        case ..<(24 * 60): return "\(minutes / 60) hr ago"
        default: return date.formatted(date: .abbreviated, time: .shortened)
        }
    }

    @ViewBuilder private var sourceIcon: some View {
        if let url = entry.appURL {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable().frame(width: 14, height: 14)
        } else {
            Image(systemName: "terminal").font(.system(size: 10))
        }
    }
}

/// Finder copies: a QuickLook thumbnail for one file, a stack of names for several.
private struct FilesPreview: View {
    let urls: [URL]

    var body: some View {
        if urls.count == 1, let url = urls.first {
            VStack(alignment: .leading, spacing: 6) {
                FileThumbnail(url: url, maxSize: CGSize(width: 240, height: 140))
                    .frame(maxWidth: .infinity)
                FileName(url: url)
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(urls.prefix(4), id: \.self) { url in
                    HStack(spacing: 6) {
                        FileThumbnail(url: url, maxSize: CGSize(width: 18, height: 18)).frame(width: 18, height: 18)
                        FileName(url: url)
                    }
                }
                if urls.count > 4 {
                    Text("and \(urls.count - 4) more").font(Look.label).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct FileName: View {
    let url: URL
    var body: some View {
        Text(url.lastPathComponent)
            .font(.system(size: 12, weight: .medium))
            .lineLimit(1).truncationMode(.middle)
            .help(url.path)
    }
}

/// QuickLook thumbnail (image, PDF, video frame…), falling back to the Finder icon.
struct FileThumbnail: View {
    let url: URL
    let maxSize: CGSize
    @State private var image: NSImage?
    @Environment(\.displayScale) private var scale

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
            } else {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().aspectRatio(contentMode: .fit)
            }
        }
        .frame(maxWidth: maxSize.width, maxHeight: maxSize.height)
        .task(id: url) {
            let request = QLThumbnailGenerator.Request(fileAt: url, size: maxSize, scale: scale,
                                                       representationTypes: .thumbnail)
            if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
                image = rep.nsImage
            }
        }
    }
}
