import SwiftUI
import WebKit

struct DeviceCanvasView: View {
    @Bindable var canvas: DeviceCanvas
    @State private var pinchStart: Double?

    static let pad: CGFloat = 40
    static let header: CGFloat = 34
    static let barRoom: CGFloat = 72

    var body: some View {
        GeometryReader { geo in
            let zoom = canvas.zoom
            let width = canvas.devices.map { $0.x + $0.outer.width }.max() ?? 0
            let height = canvas.devices.map { $0.y + $0.outer.height }.max() ?? 0
            ScrollView([.horizontal, .vertical]) {
                ZStack(alignment: .topLeading) {
                    CanvasGrid()
                        .frame(width: max(geo.size.width, width * zoom + Self.pad * 2 + 40),
                               height: max(geo.size.height, height * zoom + Self.pad * 2 + Self.header + Self.barRoom))
                        .gesture(MagnifyGesture()
                            .onChanged { value in
                                if pinchStart == nil { pinchStart = canvas.zoom }
                                canvas.zoom = min(1.5, max(0.1, (pinchStart ?? 1) * value.magnification))
                            }
                            .onEnded { _ in pinchStart = nil; canvas.save() })
                    ForEach(canvas.devices) { device in
                        DeviceFrame(device: device, canvas: canvas)
                            .offset(x: Self.pad + device.x * zoom, y: Self.pad + device.y * zoom)
                            .zIndex(device.z)
                    }
                }
            }
            .overlay(alignment: .bottom) {
                CanvasBar(canvas: canvas) { canvas.fit(in: geo.size) }
                    .padding(.bottom, 16)
            }
            .onAppear { if canvas.needsFit { canvas.fit(in: geo.size) } }
        }
    }
}

/// One device with its name above it. While you drag it, only this view moves; the model is
/// updated once, when you let go.
private struct DeviceFrame: View {
    let device: Device
    let canvas: DeviceCanvas
    @State private var hovering = false
    @State private var drag: CGSize = .zero
    @State private var moving = false
    @State private var sizeStart: CGSize?

    var body: some View {
        let zoom = canvas.zoom
        let leading = canvas.mirror && canvas.devices.count > 1 && canvas.leaderID == device.id
        VStack(alignment: .leading, spacing: 0) {
            header
                .frame(width: max(device.outer.width * zoom + 30, 150), height: DeviceCanvasView.header, alignment: .leading)
            DeviceBody(device: device, zoom: zoom)
                .overlay {
                    RoundedRectangle(cornerRadius: device.look.outerRadius * zoom + 4, style: .continuous)
                        .strokeBorder(Color.look(Look.done).opacity(leading ? 0.7 : 0), lineWidth: 2)
                        .padding(-4)
                        .allowsHitTesting(false)
                }
                .overlay(alignment: .bottomTrailing) { resizeGrip.offset(x: 16, y: 16) }
        }
        .offset(drag)
        .onHover { hovering = $0 }
    }

    private var header: some View {
        HStack(spacing: 8) {
            // Names drop the size, then the browser, when the device is too narrow for all three.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { deviceMenu; browserMenu; sizeLabel }
                HStack(spacing: 8) { deviceMenu; browserMenu }
                deviceMenu
            }
            if device.tab.isLoading { ProgressView().controlSize(.mini) }
            Spacer(minLength: 4)
            if hovering {
                HeaderIcon("rotate.right", help: "Rotate") { canvas.rotate(device) }
                HeaderIcon("arrow.clockwise", help: "Reload this device") { device.tab.webView.reload() }
                if canvas.devices.count > 1 {
                    HeaderIcon("xmark", help: "Remove device") { canvas.remove(device) }
                }
            }
        }
        .padding(.trailing, 2)
        .contentShape(.rect)
        .pointerStyle(moving ? .grabActive : .grabIdle)
        // Measured in window coordinates: measuring in the moving view's own space makes it fight the pointer.
        .gesture(moveGesture)
    }

    private var deviceMenu: some View {
            Menu {
                ForEach(DevicePreset.Kind.allCases, id: \.self) { kind in
                    Section(kind.title) {
                        ForEach(DevicePreset.all.filter { $0.kind == kind }) { preset in
                            Button("\(preset.name)  \(Int(preset.width)) × \(Int(preset.height))") { canvas.apply(preset, to: device) }
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: device.kind.symbol).font(.system(size: 11))
                    Text(device.name).font(.system(size: 12, weight: .semibold))
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary)
                }
                .fixedSize()
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Change device")
    }

    private var browserMenu: some View {
            Menu {
                ForEach(device.kind.browsers, id: \.self) { browser in
                    Button(browser.title) { canvas.apply(browser, to: device) }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(device.browser.title).font(.system(size: 12, weight: .medium))
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
                .frame(height: 20)
                .background(Capsule().fill(Color.primary.opacity(0.07)))
                .fixedSize()
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Browser")
    }

    private var sizeLabel: some View {
        Text("\(Int(device.width)) × \(Int(device.height))")
            .font(.system(size: 12).monospacedDigit())
            .foregroundStyle(.secondary)
            .fixedSize()
            .help("Page area \(Int(device.viewport.width)) × \(Int(device.viewport.height))")
    }

    private var moveGesture: some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { value in
                if !moving { moving = true; canvas.bringToFront(device) }
                drag = CGSize(width: max(-device.x * canvas.zoom, value.translation.width),
                              height: max(-device.y * canvas.zoom, value.translation.height))
            }
            .onEnded { _ in
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    device.x = max(0, (device.x + drag.width / canvas.zoom).rounded())
                    device.y = max(0, (device.y + drag.height / canvas.zoom).rounded())
                    drag = .zero
                }
                moving = false
                canvas.save()
            }
    }

    /// Drag the corner to change the device's size; its size in CSS pixels shows in the header.
    private var resizeGrip: some View {
        Image(systemName: "arrow.up.left.and.arrow.down.right")
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(.secondary)
            .frame(width: 22, height: 22)
            .background(Circle().fill(.regularMaterial))
            .overlay(Circle().strokeBorder(Color.primary.opacity(0.1)))
            .opacity(hovering || sizeStart != nil ? 1 : 0)
            .contentShape(.rect)
            .pointerStyle(.frameResize(position: .bottomTrailing))
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    if sizeStart == nil { sizeStart = CGSize(width: device.width, height: device.height) }
                    guard let start = sizeStart else { return }
                    let width = min(3840, max(240, (start.width + value.translation.width / canvas.zoom).rounded()))
                    let height = min(3840, max(320, (start.height + value.translation.height / canvas.zoom).rounded()))
                    if width != device.width { device.width = width }
                    if height != device.height { device.height = height }
                }
                .onEnded { _ in sizeStart = nil; canvas.save() })
            .help("Drag to resize")
    }
}

private struct HeaderIcon: View {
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
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 20, height: 20)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help(help)
    }
}

/// Add a device, zoom, mirror on or off, done.
private struct CanvasBar: View {
    @Bindable var canvas: DeviceCanvas
    let fit: () -> Void
    @Environment(Browser.self) private var browser

    var body: some View {
        HStack(spacing: 2) {
            Menu {
                ForEach(DevicePreset.Kind.allCases, id: \.self) { kind in
                    Section(kind.title) {
                        ForEach(DevicePreset.all.filter { $0.kind == kind }) { preset in
                            Button("\(preset.name)  \(Int(preset.width)) × \(Int(preset.height))") { canvas.add(preset) }
                        }
                    }
                }
            } label: {
                Label("Add Device", systemImage: "plus").font(.system(size: 13, weight: .medium))
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .padding(.horizontal, 10)
            .disabled(canvas.devices.count >= DeviceCanvas.limit)
            .help(canvas.devices.count >= DeviceCanvas.limit ? "Up to \(DeviceCanvas.limit) devices" : "Add a device")

            divider
            BarIcon("minus", help: "Zoom out (⌘−)") { canvas.zoomOut() }
            Menu {
                ForEach([0.25, 0.33, 0.5, 0.75, 1], id: \.self) { step in
                    Button("\(Int((step * 100).rounded()))%") { canvas.zoom = step; canvas.save() }
                }
                Divider()
                Button("Zoom to Fit", action: fit)
            } label: {
                Text("\(Int((canvas.zoom * 100).rounded()))%")
                    .font(.system(size: 13, weight: .medium).monospacedDigit())
                    .frame(minWidth: 42)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Zoom").accessibilityLabel("Zoom, \(Int((canvas.zoom * 100).rounded())) percent")
            BarIcon("plus", help: "Zoom in (⌘+)") { canvas.zoomIn() }
            BarIcon("arrow.up.left.and.down.right.magnifyingglass", help: "Zoom to fit", action: fit)

            divider
            Button { canvas.mirror.toggle() } label: {
                Label(canvas.mirror ? "Mirroring" : "Mirror off", systemImage: canvas.mirror ? "link" : "link.badge.plus")
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(canvas.mirror ? Color.look(Look.done) : .secondary)
            .help(canvas.mirror ? "Scrolling, clicks and typing on one device happen on all of them" : "Each device on its own")

            divider
            Button("Done") { browser.toggleDevices() }
                .buttonStyle(.plain)
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 12)
                .help("Back to one page (⌥⌘R)")
        }
        .padding(.horizontal, 6)
        .frame(height: 40)
        .background(Capsule().fill(.look(Look.card)).shadow(color: .black.opacity(0.25), radius: 14, y: 6))
        .overlay(Capsule().strokeBorder(.look(Look.hairline)))
    }

    private var divider: some View {
        Rectangle().fill(Color.primary.opacity(0.12)).frame(width: 1, height: 18).padding(.horizontal, 4)
    }
}

private struct BarIcon: View {
    let symbol: String
    let help: String
    let action: () -> Void

    init(_ symbol: String, help: String, action: @escaping () -> Void) {
        self.symbol = symbol
        self.help = help
        self.action = action
    }

    var body: some View { LookIcon(symbol, help, size: 12, action: action) }
}

/// A dotted grid, tiled from one small image.
private struct CanvasGrid: View {
    private static let tile: NSImage = {
        NSImage(size: NSSize(width: 20, height: 20), flipped: false) { _ in
            NSColor.tertiaryLabelColor.withAlphaComponent(0.35).setFill()
            NSBezierPath(ovalIn: NSRect(x: 9, y: 9, width: 2, height: 2)).fill()
            return true
        }
    }()

    var body: some View {
        Image(nsImage: Self.tile)
            .resizable(resizingMode: .tile)
            .background(Color(nsColor: .windowBackgroundColor))
    }
}

/// Hosts a device's web view. Core Animation rounds the corners that touch the screen's edge.
struct DeviceScreen: NSViewRepresentable {
    let webView: WKWebView
    let radius: CGFloat
    /// Round the top corners (the page touches the top of the screen) and/or the bottom ones.
    var top = false
    var bottom = true

    func makeNSView(context: Context) -> NSView {
        let container = FlippedView()
        container.wantsLayer = true
        container.layer?.cornerCurve = .continuous
        container.layer?.masksToBounds = true
        return container
    }

    func updateNSView(_ container: NSView, context: Context) {
        container.layer?.cornerRadius = top || bottom ? radius : 0
        var corners: CACornerMask = []
        // The container is flipped, so the layer's min-Y corners are at the top.
        if top { corners.formUnion([.layerMinXMinYCorner, .layerMaxXMinYCorner]) }
        if bottom { corners.formUnion([.layerMinXMaxYCorner, .layerMaxXMaxYCorner]) }
        container.layer?.maskedCorners = corners
        guard webView.superview !== container else { return }
        webView.removeFromSuperview()
        webView.frame = container.bounds
        webView.autoresizingMask = [.width, .height]
        container.addSubview(webView)
    }

    private final class FlippedView: WebContainer {
        override var isFlipped: Bool { true }
    }
}
