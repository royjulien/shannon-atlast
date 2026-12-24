#if DEBUG
import AppKit

/// A made-up Chrome for test copies: three profiles, the first as full as one used for ten years. With
/// ATLAST_CHROME=stand-in, bringing Chrome over reads these: no Touch ID, no keychain, nothing of yours.
enum ChromeStandIn {
    static let on = ProcessInfo.processInfo.environment["ATLAST_CHROME"] == "stand-in"

    static let profiles = [("Default", "Work", 0xFF2F63C9), ("Profile 1", "Home", 0xFF1F7A5F), ("Profile 2", "Shop", 0xFFB3541E)].map { id, name, color in
        ChromeProfile(id: id, name: name, email: "\(name.lowercased())@example.com", color: UInt32(color), directory: FileManager.default.temporaryDirectory.appending(path: "chrome-stand-in/\(id)"))
    }

    static func data(_ profile: ChromeProfile) -> ChromeData {
        let full = profile.id == "Default", sites = full ? 1400 : 50
        var data = ChromeData()
        let now = Date.now
        for i in 0..<sites {
            let host = "site\(i).example"
            for n in 0..<(full ? 3 : 4) {
                data.cookies.append(CookieRecord(domain: ".\(host)", name: "c\(n)", value: String(repeating: "v", count: 90), path: "/",
                                                 expires: now.addingTimeInterval(1e7), secure: true, httpOnly: n == 0, sameSite: 1))
            }
            data.storage["https://www.\(host)"] = Dictionary(uniqueKeysWithValues: (0..<8).map { ("key\($0)", String(repeating: "a✓", count: 200)) })
            data.favicons[host] = icon
            data.bookmarks.append(Bookmark(title: "Site \(i)", url: "https://\(host)/"))
        }
        data.passwords = (0..<sites).map { SavedPassword(site: "https://site\($0).example/", username: "ana", password: "p\($0)", lastUsed: now) }
        data.entries = (0..<sites).map { FormEntry(site: nil, field: "name", value: "Value \($0)", count: 1, lastUsed: now) }
        data.history = (0..<(full ? 14_000 : 400)).map { Visit(url: "https://site\($0 % sites).example/page/\($0)?q=\($0)", title: "Page \($0)", date: now.addingTimeInterval(-Double($0) * 600)) }
        data.tabs = (0..<14).map { ImportedTab(url: URL(string: "https://site\($0).example/")!, title: "Site \($0)") }
        return data
    }

    private static let icon: Data = {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 32, pixelsHigh: 32, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                   isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        return rep?.representation(using: .png, properties: [:]) ?? Data()
    }()
}
#endif
