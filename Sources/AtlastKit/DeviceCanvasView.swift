import SwiftUI
import WebKit

/// The page on other screens, in the page's place: one phone, one tablet, or several side by side.
struct DeviceCanvasView: View {
    let canvas: DeviceCanvas
    @Environment(\.atlastPageFoot) private var foot
    @State private var pinchStart: Double?

    var body: some View {
        VStack(spacing: 0) {
            ScreensBar(canvas: canvas).padding(.horizontal, 28).padding(.top, 22).padding(.bottom, 20)
            GeometryReader { room in
                ScrollView([.horizontal, .vertical]) {
                    HStack(alignment: .bottom, spacing: DeviceCanvas.gap) {
                        ForEach(canvas.shown) { DeviceFrame(device: $0, canvas: canvas) }
                    }
                    .padding(.horizontal, DeviceCanvas.gap)
                    .padding(.vertical, 4)
                    .frame(minWidth: room.size.width, minHeight: room.size.height)
                    .contentShape(.rect)
                    .gesture(MagnifyGesture()
                        .onChanged { value in
                            if pinchStart == nil { pinchStart = canvas.zoom }
                            canvas.zoom(to: (pinchStart ?? 1) * value.magnification)
                        }
                        .onEnded { _ in pinchStart = nil })
                }
                .scrollBounceBehavior(.basedOnSize, axes: [.horizontal, .vertical])
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { canvas.fit(in: $0) }
            .padding(.bottom, max(28, foot))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("The page on other screens")
    }
}

/// The title, which screens, what they can do, and the way back.
private struct ScreensBar: View {
    let canvas: DeviceCanvas
    @Environment(Browser.self) private var browser

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { title; Spacer(minLength: 20); controls }
            VStack(alignment: .leading, spacing: 12) { title; HStack(spacing: 10) { controls } }
            VStack(alignment: .leading, spacing: 12) { title; HStack(spacing: 10) { which; more }; back }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var title: some View { Text("On other screens").title().foregroundStyle(.look(Look.text)).lineLimit(1).fixedSize() }

    @ViewBuilder private var controls: some View { which; more; back }

    private var which: some View {
        LookSwitch([.init(.phone, "Phone"), .init(.tablet, "Tablet"), .init(DeviceCanvas.Show.all, "All at once")], on: canvas.show) { canvas.show($0) }
            .fixedSize()
    }

    private var more: some View {
        LookMenu("ellipsis", "More for these screens") {
            if canvas.show != .all, let device = canvas.shown.first {
                DeviceChoices(device: device, canvas: canvas)
                Divider()
            }
            Menu("Add a Screen") { PresetChoices(kinds: DevicePreset.Kind.allCases) { canvas.add($0) } }
                .disabled(canvas.devices.count >= DeviceCanvas.limit)
            if canvas.show == .all {
                Toggle("What You Do on One Happens on All", isOn: Binding { canvas.mirror } set: { canvas.mirror = $0 })
            }
            Divider()
            Button("Bigger") { canvas.zoomIn() }
            Button("Smaller") { canvas.zoomOut() }
            Button("Fit in the Window") { canvas.fit() }
        }
    }

    private var back: some View {
        Button("Back to the page") { browser.toggleDevices() }.buttonStyle(.look).fixedSize().help("Back to one page (⌥⌘R)")
    }
}

/// Every device there is, by kind.
private struct PresetChoices: View {
    let kinds: [DevicePreset.Kind]
    let pick: (DevicePreset) -> Void
    var body: some View {
        ForEach(kinds, id: \.self) { kind in
            Section(kind.title) {
                ForEach(DevicePreset.all.filter { $0.kind == kind }) { preset in
                    Button("\(preset.name), \(Int(preset.width)) × \(Int(preset.height))") { pick(preset) }
                }
            }
        }
    }
}

/// What can be changed about one screen.
private struct DeviceChoices: View {
    let device: Device
    let canvas: DeviceCanvas

    var body: some View {
        // Alone, a phone is changed for another phone: with a tablet in its place there'd be no phone to show.
        let kinds: [DevicePreset.Kind] = switch canvas.show { case .phone: [.phone, .android]; case .tablet: [.tablet]; case .all: DevicePreset.Kind.allCases }
        Section("\(device.name), \(Int(device.width)) × \(Int(device.height))") {
            Menu("Change It To") { PresetChoices(kinds: kinds) { canvas.apply($0, to: device) } }
            Picker("Browser", selection: Binding { device.browser } set: { canvas.apply($0, to: device) }) {
                ForEach(device.kind.browsers, id: \.self) { Text($0.title) }
            }
            Button(device.width > device.height && device.kind != .desktop ? "Turn It Upright" : "Turn It on Its Side") { canvas.rotate(device) }
            Button("Reload It") { device.tab.webView.reload() }
            if canvas.show == .all, canvas.devices.count > 1 { Button("Take It Away") { canvas.remove(device) } }
        }
    }
}

/// One screen, its name under it when there are several. Its corner changes its size.
private struct DeviceFrame: View {
    let device: Device
    let canvas: DeviceCanvas
    @State private var hovering = false
    @State private var overName = false
    @State private var sizeStart: CGSize?

    var body: some View {
        VStack(spacing: 0) {
            DeviceBody(device: device, zoom: canvas.zoom)
                .overlay(alignment: .bottomTrailing) { resizeGrip.offset(x: 14, y: 14) }
            if canvas.show == .all { name.frame(height: DeviceCanvas.caption, alignment: .bottom) }
        }
        .fixedSize()
        .onHover { hovering = $0 }
    }

    private var name: some View {
        // Two phones: each by its own name.
        let twins = canvas.shown.filter { $0.word == device.word }.count > 1
        return Menu { DeviceChoices(device: device, canvas: canvas) } label: {
            HStack(spacing: 5) {
                Text(twins ? device.name : device.word).font(Look.body)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).opacity(hovering ? 1 : 0)
            }
            .foregroundStyle(.look(overName ? Look.text : Look.muted))
            .padding(.leading, 14) // the chevron's: the word stays under the middle
            .frame(height: Look.target)
            .contentShape(.rect)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .onHover { overName = $0 }
        .help("\(device.name), \(Int(device.width)) × \(Int(device.height)), \(device.browser.title)")
        .accessibilityLabel(device.name)
    }

    private var resizeGrip: some View {
        Image(systemName: "arrow.up.left.and.arrow.down.right")
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.look(Look.text))
            .frame(width: 24, height: 24)
            .background(Circle().fill(.look(Look.on)))
            .overlay(Circle().strokeBorder(.look(Look.fieldEdge)))
            .opacity(hovering || sizeStart != nil ? 1 : 0)
            .contentShape(.circle)
            .pointerStyle(.frameResize(position: .bottomTrailing))
            // Measured in the window: in the view that changes size, it would fight the pointer.
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    if sizeStart == nil { sizeStart = CGSize(width: device.width, height: device.height) }
                    guard let start = sizeStart else { return }
                    canvas.resize(device, to: CGSize(width: start.width + value.translation.width / canvas.zoom, height: start.height + value.translation.height / canvas.zoom))
                }
                .onEnded { _ in sizeStart = nil; canvas.save(); canvas.fit() })
            .help("Drag to change its size")
            .accessibilityHidden(true)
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
