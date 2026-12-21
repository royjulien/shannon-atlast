import SwiftUI

/// A whole device as drawn on the canvas: its frame, the system's status bar, the browser's bars
/// and the page. Everything is laid out in CSS pixels and scaled by the canvas zoom `s`.
struct DeviceBody: View {
    let device: Device
    let zoom: Double

    var body: some View {
        let look = device.look, s = zoom
        let radius = look.screenRadius * s
        ZStack(alignment: .topLeading) {
            if look.bezel > 0 {
                RoundedRectangle(cornerRadius: look.outerRadius * s, style: .continuous)
                    .fill(LinearGradient(colors: [Color(white: 0.24), Color(white: 0.07)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(
                        RoundedRectangle(cornerRadius: look.outerRadius * s, style: .continuous)
                            .strokeBorder(Color(white: 0.55).opacity(0.7), lineWidth: max(0.5, 1.5 * s))
                    )
                    .shadow(color: .black.opacity(0.22), radius: 14, y: 6)
            } else {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color.white)
                    .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
                    .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.black.opacity(0.12), lineWidth: 0.5))
            }
            screen(look: look, s: s, radius: radius)
                .frame(width: device.width * s, height: device.height * s)
                .offset(x: look.bezel * s, y: look.bezel * s)
        }
        .frame(width: device.outer.width * s, height: device.outer.height * s, alignment: .topLeading)
        .environment(\.colorScheme, .light)
    }

    private func screen(look: DeviceLook, s: Double, radius: Double) -> some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.white)
            VStack(spacing: 0) {
                TopBars(device: device, s: s)
                    .frame(height: look.top * s)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: radius, topTrailingRadius: radius, style: .continuous))
                DeviceScreen(webView: device.tab.webView, radius: radius, top: look.top == 0, bottom: look.bottom == 0)
                    .frame(height: device.viewport.height * s)
                BottomBars(device: device, s: s)
                    .frame(height: look.bottom * s)
                    .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius, style: .continuous))
            }
            overlays(s: s)
        }
    }

    @ViewBuilder
    private func overlays(s: Double) -> some View {
        switch device.kind {
        case .phone:
            Capsule().fill(Color.black)
                .frame(width: 126 * s, height: 37 * s)
                .padding(.top, 11 * s)
            if device.browser == .safari {
                VStack {
                    Spacer()
                    SafariPhoneBar(device: device, s: s)
                    HomeIndicator(s: s, width: 150, dark: true).padding(.bottom, 8 * s).padding(.top, 6 * s)
                }
            }
        case .android:
            Circle().fill(Color.black).frame(width: 14 * s, height: 14 * s).padding(.top, 9 * s)
        case .tablet:
            VStack {
                Spacer()
                HomeIndicator(s: s, width: 200, dark: true).padding(.bottom, 7 * s)
            }
            .allowsHitTesting(false)
        case .desktop:
            EmptyView()
        }
    }
}

// MARK: Shared pieces

private let ink = Color(white: 0.12)
private let mutedInk = Color(white: 0.42)
private let fieldFill = Color(white: 0.925)

private struct Glyph: View {
    let symbol: String
    let size: Double
    let s: Double
    var color: Color = ink
    var weight: Font.Weight = .regular

    init(_ symbol: String, _ size: Double, _ s: Double, color: Color = ink, weight: Font.Weight = .regular) {
        self.symbol = symbol
        self.size = size
        self.s = s
        self.color = color
        self.weight = weight
    }

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * s, weight: weight))
            .foregroundStyle(color)
    }
}

/// The square with the number of open tabs.
private struct TabCount: View {
    let s: Double
    var size = 20.0
    var radius = 4.0

    var body: some View {
        RoundedRectangle(cornerRadius: radius * s)
            .strokeBorder(ink, lineWidth: max(0.5, 1.8 * s))
            .frame(width: size * s, height: size * s)
            .overlay(Text("1").font(.system(size: size * 0.55 * s, weight: .bold)).foregroundStyle(ink))
    }
}

private struct HomeIndicator: View {
    let s: Double
    var width = 140.0
    var dark = true

    var body: some View {
        Capsule().fill(dark ? Color.black.opacity(0.85) : Color.white)
            .frame(width: width * s, height: 5 * s)
    }
}

private struct TrafficLights: View {
    let s: Double
    var body: some View {
        HStack(spacing: 8 * s) {
            ForEach([Color(red: 1, green: 0.37, blue: 0.34), Color(red: 1, green: 0.74, blue: 0.18), Color(red: 0.16, green: 0.78, blue: 0.25)], id: \.self) {
                Circle().fill($0).frame(width: 12 * s, height: 12 * s)
            }
        }
    }
}

/// A page's title for a tab: the page's own, or its address.
@MainActor private func tabTitle(_ device: Device) -> String {
    let title = device.tab.title
    return title.isEmpty ? (device.host.isEmpty ? "New Tab" : device.host) : title
}

// MARK: Status bars

private struct IOSStatusBar: View {
    let s: Double
    var background: Color = .white
    var darkText = true

    var body: some View {
        let color = darkText ? Color.black : Color.white
        HStack(spacing: 0) {
            Text("9:41")
                .font(.system(size: 17 * s, weight: .semibold))
                .foregroundStyle(color)
                .frame(maxWidth: .infinity)
            Color.clear.frame(width: 126 * s)
            HStack(spacing: 6 * s) {
                Glyph("cellularbars", 14, s, color: color, weight: .semibold)
                Glyph("wifi", 14, s, color: color, weight: .semibold)
                Glyph("battery.100percent", 17, s, color: color)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.top, 6 * s)
        .frame(height: 62 * s)
        .frame(maxWidth: .infinity)
        .background(background)
    }
}

private struct AndroidStatusBar: View {
    let s: Double

    var body: some View {
        HStack(spacing: 5 * s) {
            Text("9:41").font(.system(size: 13 * s, weight: .medium)).foregroundStyle(ink)
            Spacer()
            Glyph("wifi", 12, s)
            Glyph("cellularbars", 12, s)
            Glyph("battery.75percent", 14, s)
        }
        .padding(.horizontal, 22 * s)
        .frame(height: 32 * s)
        .background(Color.white)
    }
}

private struct IPadStatusBar: View {
    let s: Double

    var body: some View {
        HStack(spacing: 6 * s) {
            Text("9:41  Mon Jun 9").font(.system(size: 12 * s, weight: .semibold)).foregroundStyle(ink)
            Spacer()
            Glyph("wifi", 12, s, weight: .semibold)
            Text("100%").font(.system(size: 12 * s, weight: .semibold)).foregroundStyle(ink)
            Glyph("battery.100percent", 15, s)
        }
        .padding(.horizontal, 22 * s)
        .frame(height: 24 * s)
        .background(Color.white)
    }
}

// MARK: Above the page

private struct TopBars: View {
    let device: Device
    let s: Double

    var body: some View {
        VStack(spacing: 0) {
            switch (device.kind, device.browser) {
            case (.phone, .safari):
                IOSStatusBar(s: s, background: device.tint.color, darkText: !device.tint.isDark)
            case (.phone, .chrome):
                IOSStatusBar(s: s)
                PhoneAddressBar(device: device, s: s, height: 52, radius: 20, centered: true)
            case (.phone, _):
                IOSStatusBar(s: s)
                PhoneAddressBar(device: device, s: s, height: 56, radius: 10, centered: false, leadingSymbol: "lock.fill")
            case (.android, .firefox):
                AndroidStatusBar(s: s)
                AndroidAddressBar(device: device, s: s, leading: nil, fieldSymbol: "lock.fill", radius: 10)
            case (.android, .edge):
                AndroidStatusBar(s: s)
                AndroidAddressBar(device: device, s: s, leading: nil, fieldSymbol: "lock.fill", radius: 22, height: 52, trailing: false)
            case (.android, _):
                AndroidStatusBar(s: s)
                AndroidAddressBar(device: device, s: s, leading: "house", fieldSymbol: "slider.horizontal.3", radius: 22)
            case (.tablet, .safari):
                IPadStatusBar(s: s)
                IPadSafariBar(device: device, s: s)
            case (.tablet, _):
                IPadStatusBar(s: s)
                TabStripBar(device: device, s: s, style: device.browser, mac: false)
                DesktopToolbar(device: device, s: s, style: device.browser, height: 46)
            case (.desktop, .safari):
                MacSafariBar(device: device, s: s)
            case (.desktop, _):
                TabStripBar(device: device, s: s, style: device.browser, mac: device.browser != .edge)
                DesktopToolbar(device: device, s: s, style: device.browser, height: 44)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.white)
    }
}

/// Chrome's and Firefox's address bar on iPhone.
private struct PhoneAddressBar: View {
    let device: Device
    let s: Double
    let height: Double
    let radius: Double
    let centered: Bool
    var leadingSymbol: String?

    var body: some View {
        HStack(spacing: 6 * s) {
            if let leadingSymbol { Glyph(leadingSymbol, 11, s, color: mutedInk) }
            Text(device.host).font(.system(size: 15 * s)).foregroundStyle(ink).lineLimit(1)
            if !centered { Spacer(minLength: 0) }
        }
        .padding(.horizontal, 14 * s)
        .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
        .frame(height: 40 * s)
        .background(RoundedRectangle(cornerRadius: radius * s, style: .continuous).fill(fieldFill))
        .padding(.horizontal, 12 * s)
        .frame(height: height * s)
        .background(Color.white)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.black.opacity(0.08)).frame(height: max(0.5, 1 * s)) }
    }
}

private struct AndroidAddressBar: View {
    let device: Device
    let s: Double
    let leading: String?
    let fieldSymbol: String
    let radius: Double
    var height = 56.0
    var trailing = true

    var body: some View {
        HStack(spacing: 14 * s) {
            if let leading { Glyph(leading, 18, s) }
            HStack(spacing: 8 * s) {
                Glyph(fieldSymbol, 13, s, color: mutedInk)
                Text(device.host).font(.system(size: 15 * s)).foregroundStyle(ink).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14 * s)
            .frame(height: 42 * s)
            .background(RoundedRectangle(cornerRadius: radius * s, style: .continuous).fill(fieldFill))
            if trailing {
                TabCount(s: s, size: 18, radius: 3)
                Glyph("ellipsis", 16, s, weight: .bold).rotationEffect(.degrees(90))
            }
        }
        .padding(.horizontal, 14 * s)
        .frame(height: height * s)
        .background(Color.white)
    }
}

private struct IPadSafariBar: View {
    let device: Device
    let s: Double

    var body: some View {
        HStack(spacing: 18 * s) {
            Glyph("sidebar.left", 17, s, color: Color.accentColor)
            Glyph("chevron.left", 17, s, color: Color.accentColor, weight: .medium)
            Glyph("chevron.right", 17, s, color: mutedInk.opacity(0.5), weight: .medium)
            Spacer(minLength: 0)
            HStack(spacing: 6 * s) {
                Glyph("lock.fill", 10, s, color: mutedInk)
                Text(device.host).font(.system(size: 14 * s)).foregroundStyle(ink).lineLimit(1)
            }
            .frame(width: device.width * 0.42 * s, height: 34 * s)
            .background(Capsule().fill(fieldFill))
            Spacer(minLength: 0)
            Glyph("square.and.arrow.up", 16, s, color: Color.accentColor)
            Glyph("plus", 17, s, color: Color.accentColor)
            Glyph("square.on.square", 16, s, color: Color.accentColor)
        }
        .padding(.horizontal, 20 * s)
        .frame(height: 50 * s)
        .background(Color.white)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.black.opacity(0.08)).frame(height: max(0.5, 1 * s)) }
    }
}

private struct MacSafariBar: View {
    let device: Device
    let s: Double

    var body: some View {
        HStack(spacing: 16 * s) {
            TrafficLights(s: s)
            Glyph("sidebar.left", 14, s, color: mutedInk)
            HStack(spacing: 14 * s) {
                Glyph("chevron.left", 14, s, color: mutedInk, weight: .medium)
                Glyph("chevron.right", 14, s, color: mutedInk.opacity(0.45), weight: .medium)
            }
            Spacer(minLength: 0)
            HStack(spacing: 6 * s) {
                Glyph("lock.fill", 10, s, color: mutedInk)
                Text(device.host).font(.system(size: 13 * s)).foregroundStyle(ink).lineLimit(1)
            }
            .frame(width: min(560, device.width * 0.4) * s, height: 30 * s)
            .background(RoundedRectangle(cornerRadius: 9 * s, style: .continuous).fill(fieldFill))
            Spacer(minLength: 0)
            Glyph("square.and.arrow.up", 14, s, color: mutedInk)
            Glyph("plus", 15, s, color: mutedInk)
            Glyph("square.on.square", 14, s, color: mutedInk)
        }
        .padding(.horizontal, 18 * s)
        .frame(height: 52 * s)
        .background(Color(white: 0.965))
        .overlay(alignment: .bottom) { Rectangle().fill(Color.black.opacity(0.1)).frame(height: max(0.5, 1 * s)) }
    }
}

/// The row of tabs in Chrome, Firefox and Edge (and their iPad versions), with one tab open.
private struct TabStripBar: View {
    let device: Device
    let s: Double
    let style: BrowserStyle
    let mac: Bool

    var body: some View {
        let tabRadius = style == .firefox ? 7.0 : 10.0
        HStack(spacing: 10 * s) {
            if mac { TrafficLights(s: s).padding(.trailing, 6 * s) }
            HStack(spacing: 8 * s) {
                Favicon(url: device.tab.url, title: tabTitle(device)).scaleEffect(14 * s / 16).frame(width: 14 * s, height: 14 * s)
                Text(tabTitle(device)).font(.system(size: 12 * s)).foregroundStyle(ink).lineLimit(1)
                Spacer(minLength: 0)
                Glyph("xmark", 9, s, color: mutedInk, weight: .semibold)
            }
            .padding(.horizontal, 10 * s)
            .frame(width: 236 * s, height: (style == .firefox ? 30 : 34) * s)
            .background {
                if style == .firefox {
                    RoundedRectangle(cornerRadius: tabRadius * s).fill(Color.white).shadow(color: .black.opacity(0.12), radius: 2 * s, y: 1 * s)
                } else {
                    UnevenRoundedRectangle(topLeadingRadius: tabRadius * s, topTrailingRadius: tabRadius * s).fill(Color.white)
                }
            }
            .frame(maxHeight: .infinity, alignment: style == .firefox ? .center : .bottom)
            Glyph("plus", 13, s, color: mutedInk)
            Spacer(minLength: 0)
            if style == .edge {
                HStack(spacing: 0) {
                    ForEach(["minus", "square", "xmark"], id: \.self) { symbol in
                        Glyph(symbol, 11, s, color: ink, weight: .light).frame(width: 46 * s)
                    }
                }
            } else if style == .firefox {
                Glyph("chevron.down", 11, s, color: mutedInk)
            }
        }
        .padding(.leading, (mac ? 14 : 10) * s)
        .frame(height: 40 * s)
        .background(style == .firefox ? Color(white: 0.9) : style == .edge ? Color(white: 0.93) : Color(red: 0.87, green: 0.89, blue: 0.92))
    }
}

private struct DesktopToolbar: View {
    let device: Device
    let s: Double
    let style: BrowserStyle
    let height: Double

    var body: some View {
        HStack(spacing: 16 * s) {
            Glyph("arrow.left", 14, s, color: mutedInk)
            Glyph("arrow.right", 14, s, color: mutedInk.opacity(0.45))
            Glyph("arrow.clockwise", 14, s, color: mutedInk)
            HStack(spacing: 8 * s) {
                Glyph(style == .chrome ? "slider.horizontal.3" : "lock", 11, s, color: mutedInk)
                Text(device.host).font(.system(size: 13 * s)).foregroundStyle(ink).lineLimit(1)
                Spacer(minLength: 0)
                Glyph("star", 12, s, color: mutedInk)
            }
            .padding(.horizontal, 14 * s)
            .frame(height: 32 * s)
            .background(RoundedRectangle(cornerRadius: (style == .firefox ? 6 : 16) * s, style: .continuous).fill(fieldFill))
            switch style {
            case .firefox:
                Glyph("line.3.horizontal", 15, s, color: mutedInk)
            case .edge:
                Glyph("ellipsis", 14, s, color: mutedInk, weight: .bold)
                Circle().fill(Color(white: 0.78)).frame(width: 22 * s, height: 22 * s)
            default:
                Circle().fill(Color(white: 0.78)).frame(width: 22 * s, height: 22 * s)
                Glyph("ellipsis", 14, s, color: mutedInk, weight: .bold).rotationEffect(.degrees(90))
            }
        }
        .padding(.horizontal, 14 * s)
        .frame(height: height * s)
        .background(Color.white)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.black.opacity(0.1)).frame(height: max(0.5, 1 * s)) }
    }
}

// MARK: Below the page

private struct BottomBars: View {
    let device: Device
    let s: Double

    var body: some View {
        VStack(spacing: 0) {
            switch (device.kind, device.browser) {
            case (.phone, .chrome):
                PhoneToolbar(s: s, symbols: ["chevron.left", "chevron.right", "plus", "tabs", "ellipsis"], height: 50)
                homeArea
            case (.phone, .firefox):
                PhoneToolbar(s: s, symbols: ["chevron.left", "chevron.right", "magnifyingglass", "tabs", "line.3.horizontal"], height: 48)
                homeArea
            case (.android, .edge):
                PhoneToolbar(s: s, symbols: ["arrow.left", "arrow.right", "line.3.horizontal", "tabs", "person.crop.circle"], height: 48)
                androidNav
            case (.android, _):
                androidNav
            default:
                EmptyView()
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.white)
    }

    private var homeArea: some View {
        HomeIndicator(s: s, width: 150).frame(maxWidth: .infinity).frame(height: 34 * s)
    }

    private var androidNav: some View {
        Capsule().fill(Color(white: 0.2)).frame(width: 108 * s, height: 4 * s)
            .frame(maxWidth: .infinity).frame(height: 24 * s)
    }
}

private struct PhoneToolbar: View {
    let s: Double
    let symbols: [String]
    let height: Double

    var body: some View {
        HStack(spacing: 0) {
            ForEach(symbols, id: \.self) { symbol in
                Group {
                    if symbol == "tabs" { TabCount(s: s) } else { Glyph(symbol, 19, s) }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: height * s)
        .overlay(alignment: .top) { Rectangle().fill(Color.black.opacity(0.08)).frame(height: max(0.5, 1 * s)) }
    }
}

/// Safari on iPhone: a floating bar over the page that shrinks to the site's name while you scroll down.
private struct SafariPhoneBar: View {
    let device: Device
    let s: Double

    var body: some View {
        Group {
            if device.barCollapsed {
                Text(device.host)
                    .font(.system(size: 14 * s, weight: .medium))
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .padding(.horizontal, 18 * s)
                    .frame(height: 32 * s)
                    .background(glass(Capsule()))
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            } else {
                HStack(spacing: 10 * s) {
                    Glyph("chevron.left", 19, s, weight: .medium)
                        .frame(width: 48 * s, height: 48 * s)
                        .background(glass(Circle()))
                    HStack(spacing: 0) {
                        Glyph("line.3.horizontal", 17, s)
                        Spacer(minLength: 4 * s)
                        Text(device.host).font(.system(size: 16 * s, weight: .medium)).foregroundStyle(ink).lineLimit(1)
                        Spacer(minLength: 4 * s)
                        Glyph("arrow.clockwise", 16, s, weight: .medium)
                    }
                    .padding(.horizontal, 16 * s)
                    .frame(height: 48 * s)
                    .frame(maxWidth: .infinity)
                    .background(glass(Capsule()))
                    Glyph("square.on.square", 17, s)
                        .frame(width: 48 * s, height: 48 * s)
                        .background(glass(Circle()))
                }
                .padding(.horizontal, 33 * s)
                .transition(.opacity)
            }
        }
    }

    private func glass<S: Shape>(_ shape: S) -> some View {
        shape.fill(Color.white.opacity(0.88))
            .overlay(shape.stroke(Color.black.opacity(0.06), lineWidth: max(0.5, 1 * s)))
            .shadow(color: .black.opacity(0.16), radius: 8 * s, y: 2 * s)
    }
}
