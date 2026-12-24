import Foundation
import Testing
import WebKit
@testable import AtlastKit

/// What sites kept in Chrome: read from its files, and written where it's found here.
@MainActor @Suite struct ChromeStorageTests {
    @Test func newestValueWinsAcrossFilesAndTakenAwayOnesAreGone() throws {
        let profile = try Files()
        defer { profile.remove() }
        // An older table, as it is and compressed; a newer log over it.
        try profile.write("000005.ldb", Files.table([
            [Files.put("_https://a.com\0\u{1}name", "\u{1}old", 5), Files.put("_https://a.com\0\u{1}note", "\u{1}kept", 6)],
            [Files.put("_https://b.com\0\u{1}gone", "\u{1}x", 7), Files.put("_http://c.com\0\u{1}long", "\u{1}" + String(repeating: "abcabc", count: 300), 8)],
        ], compressed: [1]))
        try profile.write("000007.log", Files.log([
            Files.put("_https://a.com\0\u{1}name", "\u{1}new", 20),
            Files.take("_https://b.com\0\u{1}gone", 21),
            Files.put("_https://big.com\0\u{1}big", "\u{1}" + String(repeating: "z", count: 70_000), 22), // over three blocks of the log
        ]))
        // Not a site's own: what a site kept inside another, and Chrome's own notes.
        try profile.write("000009.log", Files.log([
            Files.put("_https://a.com/^0https://b.com\0\u{1}inside", "\u{1}x", 30),
            Files.put("META:https://a.com", "\u{1}x", 31),
            Files.put("_chrome://settings\0\u{1}x", "\u{1}x", 32),
        ]))

        let read = ChromeLocalStorage.read(profile: profile.folder)
        #expect(Set(read.keys) == ["https://a.com", "http://c.com", "https://big.com"])
        #expect(read["https://a.com"] == ["name": "new", "note": "kept"])
        #expect(read["http://c.com"]?["long"] == String(repeating: "abcabc", count: 300))
        #expect(read["https://big.com"]?["big"]?.count == 70_000)
    }

    @Test func aDamagedFileIsReadAsFarAsItGoes() throws {
        let profile = try Files()
        defer { profile.remove() }
        let whole = Files.table([[Files.put("_https://a.com\0\u{1}name", "\u{1}value", 5)]], compressed: [0])
        // Cut short, and with each of its bytes wrong in turn: whatever comes out, it comes back.
        try profile.write("000001.ldb", whole.prefix(whole.count / 2))
        for i in whole.indices {
            var broken = whole
            broken[i] ^= 0xFF
            try profile.write("000002.ldb", broken)
            _ = ChromeLocalStorage.read(profile: profile.folder)
        }
        try profile.write("000002.ldb", whole)
        #expect(ChromeLocalStorage.read(profile: profile.folder) == ["https://a.com": ["name": "value"]])
    }

    @Test(.timeLimit(.minutes(1))) func eachSiteFindsItsOwnAndKeepsWhatItHad() async throws {
        let store = WKWebsiteDataStore.nonPersistent()
        let sites = Dictionary(uniqueKeysWithValues: (0..<40).map { ("https://site\($0).example", ["who": "site \($0)", "✓": "é\u{1F600}"]) })
        #expect(await SiteStorage.write(sites, into: store) == 40)
        #expect(await SiteStorage.write(["https://site3.example": ["who": "someone else", "more": "1"]], into: store) == 1)

        // As a page of the site sees it, in a browser tab.
        let config = WKWebViewConfiguration()
        config.websiteDataStore = store
        let page = WKWebView(frame: .zero, configuration: config)
        for i in [0, 3, 17, 39] {
            page.loadHTMLString("<title>there</title>", baseURL: URL(string: "https://site\(i).example/")!)
            while page.isLoading || page.title != "there" || page.url?.host() != "site\(i).example" { try await Task.sleep(for: .milliseconds(10)) }
            let found = try await page.callAsyncJavaScript("return JSON.stringify([localStorage.getItem('who'), localStorage.getItem('✓'), localStorage.length])", contentWorld: .page) as? String
            #expect(found == "[\"site \(i)\",\"é\u{1F600}\",\(i == 3 ? 3 : 2)]")
        }
    }
}

/// A Chrome profile's folder with a LevelDB in it, written the way LevelDB does.
private struct Files {
    let folder = FileManager.default.temporaryDirectory.appending(path: "chrome-storage-\(UUID().uuidString)")
    private var leveldb: URL { folder.appending(path: "Local Storage/leveldb") }

    init() throws { try FileManager.default.createDirectory(at: leveldb, withIntermediateDirectories: true) }
    func remove() { try? FileManager.default.removeItem(at: folder) }
    func write(_ name: String, _ data: Data) throws { try data.write(to: leveldb.appending(path: name)) }

    struct Entry { let key: Data; let value: Data?; let sequence: UInt64 }
    /// Text as Chrome keeps it: one byte a letter.
    static func put(_ key: String, _ value: String, _ sequence: UInt64) -> Entry { Entry(key: Data(key.utf8), value: Data(value.utf8), sequence: sequence) }
    static func take(_ key: String, _ sequence: UInt64) -> Entry { Entry(key: Data(key.utf8), value: nil, sequence: sequence) }

    private static func varint(_ value: Int) -> Data {
        var left = value, out = Data()
        while left >= 0x80 { out.append(UInt8(left & 0x7F) | 0x80); left >>= 7 }
        out.append(UInt8(left))
        return out
    }
    private static func number<T: FixedWidthInteger>(_ value: T) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }

    static func table(_ blocks: [[Entry]], compressed: Set<Int>) -> Data {
        var file = Data(), index: [(Data, Data)] = []
        func add(_ block: Data, compress: Bool) -> Data {
            let body = compress ? snappy(block) : block
            let handle = varint(file.count) + varint(body.count)
            file += body + [compress ? 1 : 0] + number(UInt32(0)) // the checksum isn't looked at
            return handle
        }
        for (i, entries) in blocks.enumerated() {
            let rows = entries.map { ($0.key + number($0.sequence << 8 | ($0.value == nil ? 0 : 1)), $0.value ?? Data()) }
            index.append((rows.last!.0, add(block(rows), compress: compressed.contains(i))))
        }
        let end = add(block(index), compress: false)
        let footer = varint(0) + varint(0) + end
        return file + footer + Data(count: 40 - footer.count) + number(UInt64(0xdb4775248b80fb57))
    }

    /// Keys share their beginning with the one before.
    private static func block(_ rows: [(Data, Data)]) -> Data {
        var out = Data(), before = Data()
        for (key, value) in rows {
            let shared = zip(before, key).prefix { $0 == $1 }.count
            out += varint(shared) + varint(key.count - shared) + varint(value.count) + key.dropFirst(shared) + value
            before = Data(key)
        }
        return out + number(UInt32(0)) + number(UInt32(1))
    }

    /// Letters as they are, and "the last six again" where they repeat.
    private static func snappy(_ data: Data) -> Data {
        let bytes = [UInt8](data)
        var out = varint(bytes.count), i = 0, plain = [UInt8]()
        func flush() {
            for start in stride(from: 0, to: plain.count, by: 60) {
                let part = plain[start..<min(start + 60, plain.count)]
                out.append(UInt8(part.count - 1) << 2); out += part
            }
            plain = []
        }
        while i < bytes.count {
            var same = 0
            while i >= 6, same < 64, i + same < bytes.count, bytes[i + same] == bytes[i + same - 6] { same += 1 }
            if same >= 4 { flush(); out += [UInt8(same - 1) << 2 | 2, 6, 0]; i += same } else { plain.append(bytes[i]); i += 1 }
        }
        flush()
        return out
    }

    static func log(_ entries: [Entry]) -> Data {
        var file = Data()
        for entry in entries {
            var batch = number(entry.sequence) + number(UInt32(1)) + [entry.value == nil ? 0 : 1] + varint(entry.key.count) + entry.key
            if let value = entry.value { batch += varint(value.count) + value }
            var left = batch[...], first = true
            repeat {
                var room = 32768 - file.count % 32768
                if room < 7 { file += Data(count: room); room = 32768 }
                let part = left.prefix(room - 7)
                left = left.dropFirst(part.count)
                let type: UInt8 = first ? (left.isEmpty ? 1 : 2) : (left.isEmpty ? 4 : 3)
                file += number(UInt32(0)) + number(UInt16(part.count)) + [type] + part
                first = false
            } while !left.isEmpty
        }
        return file
    }
}
