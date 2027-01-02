import Foundation

/// Reads a LevelDB folder (Chrome keeps each profile's localStorage in one): the table files and
/// the log of recent writes, newest write winning. Read only; works on what's on disk.
///
/// A Chrome used for years has tens of megabytes here, so it's read where it lies: nothing is copied but what's
/// kept, and the files are read side by side.
struct LevelDB {
    private typealias Latest = [Data: (sequence: UInt64, value: Data?)]

    /// Every live key and value, of the keys that are `wanted`.
    static func read(_ folder: URL, wanted: @Sendable (UnsafeRawBufferPointer) -> Bool = { _ in true }) -> [Data: Data] {
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { ["ldb", "sst", "log"].contains($0.pathExtension) }
        guard !files.isEmpty else { return [:] }
        var found = [Latest](repeating: [:], count: files.count)
        found.withUnsafeMutableBufferPointer { found in
            // Each file has a place of its own to put what it has.
            nonisolated(unsafe) let found = found
            DispatchQueue.concurrentPerform(iterations: files.count) { i in found[i] = read(files[i], wanted) }
        }
        var latest: Latest = [:]
        for file in found { latest.merge(file) { $0.sequence > $1.sequence ? $0 : $1 } }
        return latest.compactMapValues(\.value)
    }

    private static func read(_ file: URL, _ wanted: (UnsafeRawBufferPointer) -> Bool) -> Latest {
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return [:] }
        var latest: Latest = [:]
        func put(_ key: UnsafeRawBufferPointer, _ sequence: UInt64, _ value: UnsafeRawBufferPointer?) {
            guard wanted(key) else { return }
            let key = Data(key)
            if let current = latest[key], current.sequence > sequence { return }
            latest[key] = (sequence, value.map { Data($0) })
        }
        data.withUnsafeBytes { bytes in
            if file.pathExtension == "log" { readLog(bytes, put) } else { readTable(bytes, put) }
        }
        return latest
    }

    private typealias Put = (UnsafeRawBufferPointer, UInt64, UnsafeRawBufferPointer?) -> Void

    // MARK: Logs

    /// 32 KiB blocks of records; records join into write batches.
    private static func readLog(_ bytes: UnsafeRawBufferPointer, _ put: Put) {
        var position = 0, pending = [UInt8]()
        while position + 7 <= bytes.count {
            let blockLeft = 32768 - position % 32768
            if blockLeft < 7 { position += blockLeft; continue }
            let length = Int(bytes[position + 4]) | Int(bytes[position + 5]) << 8
            let type = bytes[position + 6]
            let start = position + 7
            guard length > 0 || type != 0, start + length <= bytes.count else { break }
            let chunk = UnsafeRawBufferPointer(rebasing: bytes[start..<start + length])
            position = start + length
            switch type {
            case 1: readBatch(chunk, put)
            case 2: pending = Array(chunk)
            case 3: pending += chunk
            case 4: pending += chunk; pending.withUnsafeBytes { readBatch($0, put) }; pending = []
            default: continue
            }
        }
    }

    private static func readBatch(_ bytes: UnsafeRawBufferPointer, _ put: Put) {
        guard bytes.count >= 12 else { return }
        var sequence = bytes.loadUnaligned(fromByteOffset: 0, as: UInt64.self).littleEndian
        var reader = Reader(bytes: bytes, position: 12)
        while let type = reader.byte(), let key = reader.slice() {
            if type == 1 {
                guard let value = reader.slice() else { return }
                put(key, sequence, value)
            } else {
                put(key, sequence, nil)
            }
            sequence &+= 1
        }
    }

    // MARK: Tables

    private static func readTable(_ bytes: UnsafeRawBufferPointer, _ put: Put) {
        guard bytes.count >= 48 else { return }
        var footer = Reader(bytes: bytes, position: bytes.count - 48)
        guard footer.varint() != nil, footer.varint() != nil, let offset = footer.varint(), let size = footer.varint() else { return }
        block(bytes, offset: offset, size: size) { index in
            entries(index) { _, handle in
                var reader = Reader(bytes: handle)
                guard let offset = reader.varint(), let size = reader.varint() else { return }
                block(bytes, offset: offset, size: size) { contents in
                    entries(contents) { key, value in
                        // The key, then when it was written and whether that was to take it away.
                        guard key.count >= 8 else { return }
                        let tail = key.loadUnaligned(fromByteOffset: key.count - 8, as: UInt64.self).littleEndian
                        put(UnsafeRawBufferPointer(rebasing: key.dropLast(8)), tail >> 8, tail & 0xFF == 1 ? value : nil)
                    }
                }
            }
        }
    }

    /// A block's contents, uncompressed if it was stored with Snappy.
    private static func block(_ bytes: UnsafeRawBufferPointer, offset: Int, size: Int, _ use: (UnsafeRawBufferPointer) -> Void) {
        guard offset <= bytes.count, size < bytes.count - offset else { return }
        let raw = UnsafeRawBufferPointer(rebasing: bytes[offset..<offset + size])
        switch bytes[offset + size] {
        case 0: use(raw)
        case 1: Snappy.decompress(raw)?.withUnsafeBytes(use)
        default: return
        }
    }

    /// A block's key/value entries; keys are stored as a shared prefix plus the rest.
    private static func entries(_ block: UnsafeRawBufferPointer, _ each: (UnsafeRawBufferPointer, UnsafeRawBufferPointer) -> Void) {
        guard block.count >= 4 else { return }
        let restarts = Int(block.loadUnaligned(fromByteOffset: block.count - 4, as: UInt32.self).littleEndian)
        let end = block.count - 4 - restarts * 4
        guard end >= 0 else { return }
        var reader = Reader(bytes: UnsafeRawBufferPointer(rebasing: block[..<end]))
        var key = [UInt8]()
        while let shared = reader.varint(), let unshared = reader.varint(), let length = reader.varint(),
              shared <= key.count, let rest = reader.take(unshared), let value = reader.take(length) {
            key.removeLast(key.count - shared)
            key.append(contentsOf: rest)
            key.withUnsafeBytes { each($0, value) }
        }
    }

    private struct Reader {
        let bytes: UnsafeRawBufferPointer
        var position = 0

        mutating func byte() -> UInt8? {
            guard position < bytes.count else { return nil }
            defer { position += 1 }
            return bytes[position]
        }

        /// A number, lowest seven bits first; nil past the end, or for one too big to be a place in a file.
        mutating func varint() -> Int? {
            var result: UInt64 = 0, shift: UInt64 = 0
            while let byte = byte() {
                result |= UInt64(byte & 0x7F) << shift
                if byte & 0x80 == 0 { return Int(exactly: result) }
                shift += 7
                if shift > 63 { return nil }
            }
            return nil
        }

        mutating func take(_ count: Int) -> UnsafeRawBufferPointer? {
            guard count <= bytes.count - position else { return nil }
            defer { position += count }
            return UnsafeRawBufferPointer(rebasing: bytes[position..<position + count])
        }

        mutating func slice() -> UnsafeRawBufferPointer? { varint().flatMap { take($0) } }
    }
}

/// Snappy, the compression LevelDB uses for its blocks.
enum Snappy {
    static func decompress(_ input: UnsafeRawBufferPointer) -> [UInt8]? {
        var at = 0, length = 0, shift = 0
        while at < input.count {
            let byte = input[at]; at += 1
            length |= Int(byte & 0x7F) << shift
            if byte & 0x80 == 0 { break }
            shift += 7
            if shift > 28 { return nil }
        }
        // Three bytes say at most sixty-four: more than that is no size, but a damaged file.
        guard length <= input.count * 64 else { return nil }
        var whole = false
        let output = [UInt8](unsafeUninitializedCapacity: length) { output, filled in
            guard let out = output.baseAddress, let from = input.baseAddress else { whole = length == 0; return }
            while at < input.count {
                let tag = input[at]; at += 1
                var count = Int(tag >> 2) + 1, back = 0
                /// The next `n` bytes as a number, lowest first.
                func number(_ n: Int) -> Int? {
                    guard n <= input.count - at else { return nil }
                    var value = 0
                    for i in 0..<n { value |= Int(input[at + i]) << (8 * i) }
                    at += n
                    return value
                }
                switch tag & 3 {
                case 0:
                    if count > 60 {
                        guard let long = number(count - 60) else { return }
                        count = long + 1
                    }
                    guard count <= input.count - at, count <= length - filled else { return }
                    memcpy(out + filled, from + at, count)
                    at += count
                    filled += count
                    continue
                case 1:
                    count = 4 + Int((tag >> 2) & 7)
                    guard let low = number(1) else { return }
                    back = Int(tag >> 5) << 8 | low
                case 2:
                    guard let far = number(2) else { return }
                    back = far
                default:
                    guard let far = number(4) else { return }
                    back = far
                }
                // What came `back` bytes ago, again; it may run into what it's writing, to repeat it.
                guard back > 0, back <= filled, count <= length - filled else { return }
                if back >= count {
                    memcpy(out + filled, out + filled - back, count)
                } else {
                    for i in 0..<count { out[filled + i] = out[filled + i - back] }
                }
                filled += count
            }
            whole = filled == length
        }
        return whole ? output : nil
    }
}

/// Chrome's localStorage, by origin: keys look like "_https://site.com\0" + encoded key, and keys and
/// values start with 0 (UTF-16) or 1 (Latin-1).
enum ChromeLocalStorage {
    static func read(profile directory: URL) -> [String: [String: String]] {
        var result: [String: [String: String]] = [:]
        for (key, value) in LevelDB.read(directory.appending(path: "Local Storage/leveldb"), wanted: isSites) {
            guard let split = key.firstIndex(of: 0),
                  let origin = String(data: key[key.index(after: key.startIndex)..<split], encoding: .utf8),
                  let name = decode(key[key.index(after: split)...]), let text = decode(value) else { continue }
            result[origin, default: [:]][name] = text
        }
        return result
    }

    /// Whether a key is something a site kept for itself. What it kept inside another site ("_https://a.com/^0https://b.com")
    /// can't be put back here, and is most of what a Chrome used for years has.
    @Sendable private static func isSites(_ key: UnsafeRawBufferPointer) -> Bool {
        guard let start = key.baseAddress, key.count > 9, memcmp(start, "_http", 5) == 0, let end = memchr(start, 0, key.count) else { return false }
        let length = end - UnsafeMutableRawPointer(mutating: start)
        return (memcmp(start + 5, "s://", 4) == 0 || memcmp(start + 5, "://", 3) == 0) && memchr(start, 0x5E /* ^ */, length) == nil
    }

    private static func decode(_ data: Data) -> String? {
        guard let first = data.first else { return nil }
        let rest = data.dropFirst()
        switch first {
        case 0: return String(data: rest, encoding: .utf16LittleEndian)
        case 1: return String(data: rest, encoding: .isoLatin1)
        default: return nil
        }
    }
}
