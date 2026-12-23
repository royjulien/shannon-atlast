import Foundation

/// A device you can see the page on. Sizes are the screen (or, for computers, the
/// browser window) in CSS pixels; the browser's own bars come out of that, as on the real thing.
struct DevicePreset: Identifiable, Hashable {
    enum Kind: String, Codable, CaseIterable { case desktop, tablet, phone, android }

    let name: String
    let width: Double
    let height: Double
    let kind: Kind
    var id: String { name }

    static let all: [DevicePreset] = [
        DevicePreset(name: "Desktop", width: 1440, height: 900, kind: .desktop),
        DevicePreset(name: "Desktop HD", width: 1920, height: 1080, kind: .desktop),
        DevicePreset(name: "MacBook Pro 14″", width: 1512, height: 982, kind: .desktop),
        DevicePreset(name: "MacBook Air 13″", width: 1470, height: 956, kind: .desktop),
        DevicePreset(name: "Laptop", width: 1280, height: 800, kind: .desktop),
        DevicePreset(name: "iPhone 16 Pro Max", width: 440, height: 956, kind: .phone),
        DevicePreset(name: "iPhone 16 Pro", width: 402, height: 874, kind: .phone),
        DevicePreset(name: "iPhone 16", width: 393, height: 852, kind: .phone),
        DevicePreset(name: "Pixel 9 Pro XL", width: 448, height: 998, kind: .android),
        DevicePreset(name: "Pixel 9", width: 412, height: 923, kind: .android),
        DevicePreset(name: "Galaxy S25 Ultra", width: 412, height: 891, kind: .android),
        DevicePreset(name: "Galaxy S25", width: 360, height: 780, kind: .android),
        DevicePreset(name: "iPad Pro 13″", width: 1032, height: 1376, kind: .tablet),
        DevicePreset(name: "iPad Air 11″", width: 820, height: 1180, kind: .tablet),
        DevicePreset(name: "iPad mini", width: 744, height: 1133, kind: .tablet),
    ]

    /// The phone and the tablet to begin with.
    static func standard(_ kind: Kind) -> DevicePreset {
        let name = kind == .tablet ? "iPad Air 11″" : "iPhone 16 Pro Max"
        return all.first { $0.name == name }!
    }
}

/// The browser a device shows the page in: its bars, and the user agent it sends.
enum BrowserStyle: String, Codable, CaseIterable {
    case safari, chrome, firefox, edge

    var title: String {
        switch self {
        case .safari: "Safari"
        case .chrome: "Chrome"
        case .firefox: "Firefox"
        case .edge: "Edge"
        }
    }
}

extension DevicePreset.Kind {
    var title: String {
        switch self {
        case .desktop: "Computer"
        case .phone: "iPhone"
        case .android: "Android"
        case .tablet: "iPad"
        }
    }

    var symbol: String {
        switch self {
        case .desktop: "macbook"
        case .phone: "iphone"
        case .android: "smartphone"
        case .tablet: "ipad"
        }
    }

    var isPhone: Bool { self == .phone || self == .android }

    var browsers: [BrowserStyle] {
        switch self {
        case .desktop: [.safari, .chrome, .firefox, .edge]
        case .phone, .tablet: [.safari, .chrome, .firefox]
        case .android: [.chrome, .firefox, .edge]
        }
    }

    var defaultBrowser: BrowserStyle { browsers[0] }

    /// What the real browser on this device sends, so sites serve the same page they would there.
    func userAgent(_ browser: BrowserStyle) -> String {
        let iOS = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko)"
        let mac = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)"
        let android = "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko)"
        switch (self, browser) {
        case (.phone, .chrome): return "\(iOS) CriOS/143.0.7499.92 Mobile/15E148 Safari/604.1"
        case (.phone, .firefox): return "\(iOS) FxiOS/146.0 Mobile/15E148 Safari/605.1.15"
        case (.phone, _): return "\(iOS) Version/26.0 Mobile/15E148 Safari/604.1"
        // iPads ask for the desktop site by default, whichever browser.
        case (.tablet, .chrome): return "\(mac) AppleWebKit/605.1.15 (KHTML, like Gecko) CriOS/143.0.7499.92 Version/26.0 Safari/605.1.15"
        case (.tablet, .firefox): return "\(mac) AppleWebKit/605.1.15 (KHTML, like Gecko) FxiOS/146.0 Version/26.0 Safari/605.1.15"
        case (.tablet, _): return Atlast.userAgent
        case (.android, .firefox): return "Mozilla/5.0 (Android 15; Mobile; rv:146.0) Gecko/146.0 Firefox/146.0"
        case (.android, .edge): return "\(android) Chrome/143.0.0.0 Mobile Safari/537.36 EdgA/143.0.0.0"
        case (.android, _): return "\(android) Chrome/143.0.0.0 Mobile Safari/537.36"
        case (.desktop, .chrome): return "\(mac) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36"
        case (.desktop, .firefox): return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10.15; rv:146.0) Gecko/20100101 Firefox/146.0"
        case (.desktop, .edge): return "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36 Edg/143.0.0.0"
        case (.desktop, _): return Atlast.userAgent
        }
    }
}

/// How a device is drawn, in CSS pixels: its frame, and how much of the screen the system and
/// browser bars take above and below the page.
struct DeviceLook {
    /// Frame around the screen.
    var bezel: Double
    var screenRadius: Double
    /// Status bar plus the browser's bars above the page.
    var top: Double
    /// The browser's bars and the home area below the page.
    var bottom: Double
    /// The page runs to the bottom of the screen, under a floating bar (Safari on iPhone).
    var floatingBar = false

    var outerRadius: Double { screenRadius + bezel }

    static func of(_ kind: DevicePreset.Kind, _ browser: BrowserStyle) -> DeviceLook {
        switch kind {
        case .phone:
            let status = 62.0, home = 34.0
            switch browser {
            case .chrome: return DeviceLook(bezel: 14, screenRadius: 56, top: status + 52, bottom: 50 + home)
            case .firefox: return DeviceLook(bezel: 14, screenRadius: 56, top: status + 56, bottom: 48 + home)
            default: return DeviceLook(bezel: 14, screenRadius: 56, top: status, bottom: 0, floatingBar: true)
            }
        case .android:
            let status = 32.0, nav = 24.0
            switch browser {
            case .edge: return DeviceLook(bezel: 10, screenRadius: 36, top: status + 52, bottom: 48 + nav)
            default: return DeviceLook(bezel: 10, screenRadius: 36, top: status + 56, bottom: nav)
            }
        case .tablet:
            let status = 24.0
            switch browser {
            case .safari: return DeviceLook(bezel: 20, screenRadius: 18, top: status + 50, bottom: 0)
            default: return DeviceLook(bezel: 20, screenRadius: 18, top: status + 40 + 46, bottom: 0)
            }
        case .desktop:
            switch browser {
            case .safari: return DeviceLook(bezel: 14, screenRadius: 12, top: 52, bottom: 0)
            case .edge: return DeviceLook(bezel: 14, screenRadius: 8, top: 40 + 44, bottom: 0)
            default: return DeviceLook(bezel: 14, screenRadius: 12, top: 40 + 44, bottom: 0)
            }
        }
    }
}
