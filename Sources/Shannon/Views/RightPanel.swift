import AppKit
import SwiftUI
import QuickLookThumbnailing
import AtlastKit
import ShannonCore

/// The right panel, as a card at the window's right edge: the project of the chat you're in, and nothing else.
/// Its left edge drags to resize it.
struct SidebarPanel: View {
    let windowID: UUID
    let model: AppModel
    let radius: CGFloat
    /// In a small window it takes the place of the rest, with a way back.
    var whole = false
    /// Over the rest, not beside it.
    var floats = false

    static let usual = 336.0
    static let minWidth: CGFloat = 290
    static let maxWidth: CGFloat = 460
    @AppStorage("sidebarWidth") private var width: Double = Self.usual
    static func width(_ wanted: Double) -> CGFloat { min(maxWidth, max(minWidth, wanted)) }
    @State private var dragStart: Double?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ProjectPanel(windowID: windowID, model: model, back: whole ? { withAnimation(.snappy(duration: 0.25)) { model.setSidebar(windowID, open: false) } } : nil)
            .frame(width: whole ? nil : Self.width(width))
            .frame(maxWidth: whole ? .infinity : nil)
            .overlay { if floats { shape.strokeBorder(.look(Look.hairline)).allowsHitTesting(false) } }
            .overlay(alignment: .leading) { if radius == 0 { Rectangle().fill(.look(Look.hairline)).frame(width: 1) } }
            .clipShape(shape)
            .background(shape.fill(.look(Look.card)).shadow(color: .black.opacity(floats ? 0.28 : 0), radius: 17, y: 10))
            .overlay(alignment: .leading) {
                if !whole {
                    EdgeResizer(drag: resize, ended: { dragStart = nil }, toggle: { model.setSidebar(windowID, open: false) })
                        .offset(x: -(EdgeResizer.grab + (radius == 0 ? 0 : WindowContentView.gap)) / 2)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("The project’s files and changes")
    }

    private func resize(_ dx: CGFloat) {
        let start = dragStart ?? width
        dragStart = start
        let wanted = start - dx
        if wanted < 150 { dragStart = nil; model.setSidebar(windowID, open: false); return }
        width = min(Self.maxWidth, max(Self.minWidth, wanted))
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
