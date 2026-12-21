import Foundation

/// Reads a LevelDB folder (Chrome keeps each profile's localStorage in one): the table files and
/// the log of recent writes, newest write winning. Read only; works on what's on disk.
struct LevelDB {
    /// Every live key and value.
    static func read(_ folder: URL) -> [Data: Data] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        var latest: [Data: (sequence: UInt64, value: Data?)] = [:]
        func put(_ key: Data, _ sequence: UInt64, _ value: Data?) {
            if let current = latest[key], current.sequence > sequence { return }
            latest[key] = (sequence, value)
        }
        for file in files {
            guard let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { continue }
            switch file.pathExtension {
            case "ldb", "sst": readTable(data, put)
            case "log": readLog(data, put)
            default: continue
            }
        }
        return latest.compactMapValues(\.value)
    }

    // MARK: Logs

    /// 32 KiB blocks of records; records join into write batches.
    private static func readLog(_ data: Data, _ put: (Data, UInt64, Data?) -> Void) {
        let bytes = [UInt8](data)
        var position = 0, pending = [UInt8]()
        while position + 7 <= bytes.count {
            let blockLeft = 32768 - position % 32768
            if blockLeft < 7 { position += blockLeft; continue }
            let length = Int(bytes[position + 4]) | Int(bytes[position + 5]) << 8
            let type = bytes[position + 6]
            let start = position + 7
            guard length > 0 || type != 0, start + length <= bytes.count else { break }
            let chunk = bytes[start..<start + length]
            position = start + length
            switch type {
            case 1: readBatch(Array(chunk), put)
            case 2: pending = Array(chunk)
            case 3: pending += chunk
            case 4: pending += chunk; readBatch(pending, put); pending = []
            default: continue
            }
        }
    }

    private static func readBatch(_ bytes: [UInt8], _ put: (Data, UInt64, Data?) -> Void) {
        guard bytes.count >= 12 else { return }
        var sequence = bytes[0..<8].enumerated().reduce(UInt64(0)) { $0 | UInt64($1.element) << (8 * UInt64($1.offset)) }
        var reader = Reader(bytes: bytes, position: 12)
        while reader.position < bytes.count {
            guard let type = reader.byte(), let key = reader.slice() else { return }
            if type == 1 {
                guard let value = reader.slice() else { return }
                put(Data(key), sequence, Data(value))
            } else {
                put(Data(key), sequence, nil)
            }
            sequence += 1
        }
    }

    // MARK: Tables

    private static func readTable(_ data: Data, _ put: (Data, UInt64, Data?) -> Void) {
        let bytes = [UInt8](data)
        guard bytes.count >= 48 else { return }
        var footer = Reader(bytes: bytes, position: bytes.count - 48)
        guard footer.varint() != nil, footer.varint() != nil,
              let indexOffset = footer.varint(), let indexSize = footer.varint(),
              let index = block(bytes, offset: Int(indexOffset), size: Int(indexSize)) else { return }
        for (_, handle) in entries(index) {
            var reader = Reader(bytes: handle, position: 0)
            guard let offset = reader.varint(), let size = reader.varint(),
                  let contents = block(bytes, offset: Int(offset), size: Int(size)) else { continue }
            for (internalKey, value) in entries(contents) where internalKey.count >= 8 {
                let tail = internalKey.suffix(8).enumerated().reduce(UInt64(0)) { $0 | UInt64($1.element) << (8 * UInt64($1.offset)) }
                let key = Data(internalKey.dropLast(8))
                put(key, tail >> 8, tail & 0xFF == 1 ? Data(value) : nil)
            }
        }
    }

    /// A block's contents, uncompressed if it was stored with Snappy.
    private static func block(_ bytes: [UInt8], offset: Int, size: Int) -> [UInt8]? {
        guard offset >= 0, size >= 0, offset + size + 5 <= bytes.count else { return nil }
        let raw = Array(bytes[offset..<offset + size])
        switch bytes[offset + size] {
        case 0: return raw
        case 1: return Snappy.decompress(raw)
        default: return nil
        }
    }

    /// A block's key/value entries; keys are stored as a shared prefix plus the rest.
    private static func entries(_ block: [UInt8]) -> [([UInt8], [UInt8])] {
        guard block.count >= 4 else { return [] }
        let restarts = Int(UInt32(block[block.count - 4]) | UInt32(block[block.count - 3]) << 8
                           | UInt32(block[block.count - 2]) << 16 | UInt32(block[block.count - 1]) << 24)
        let end = block.count - 4 - restarts * 4
        guard end >= 0 else { return [] }
        var reader = Reader(bytes: block, position: 0)
        var key = [UInt8](), result: [([UInt8], [UInt8])] = []
        while reader.position < end {
            guard let shared = reader.varint(), let unshared = reader.varint(), let valueLength = reader.varint(),
                  Int(shared) <= key.count, let rest = reader.take(Int(unshared)), let value = reader.take(Int(valueLength))
            else { break }
            key = Array(key.prefix(Int(shared))) + rest
            result.append((key, value))
        }
        return result
    }

    private struct Reader {
        let bytes: [UInt8]
        var position: Int

        mutating func byte() -> UInt8? {
            guard position < bytes.count else { return nil }
            defer { position += 1 }
            return bytes[position]
        }

        mutating func varint() -> UInt64? {
            var result: UInt64 = 0, shift: UInt64 = 0
            while let byte = byte() {
                result |= UInt64(byte & 0x7F) << shift
                if byte & 0x80 == 0 { return result }
                shift += 7
                if shift > 63 { return nil }
            }
            return nil
        }

        mutating func take(_ count: Int) -> [UInt8]? {
            guard count >= 0, position + count <= bytes.count else { return nil }
            defer { position += count }
            return Array(bytes[position..<position + count])
        }

        mutating func slice() -> [UInt8]? {
            guard let length = varint() else { return nil }
            return take(Int(length))
        }
    }
}

/// Snappy, the compression LevelDB uses for its blocks.
enum Snappy {
    static func decompress(_ input: [UInt8]) -> [UInt8]? {
        var position = 0
        var length = 0, shift = 0
        while position < input.count {
            let byte = input[position]; position += 1
            length |= Int(byte & 0x7F) << shift
            if byte & 0x80 == 0 { break }
            shift += 7
            if shift > 35 { return nil }
        }
        var output = [UInt8]()
        output.reserveCapacity(length)
        while position < input.count {
            let tag = input[position]; position += 1
            switch tag & 3 {
            case 0:
                var literal = Int(tag >> 2)
                if literal >= 60 {
                    let extra = literal - 59
                    guard position + extra <= input.count else { return nil }
                    literal = 0
                    for i in 0..<extra { literal |= Int(input[position + i]) << (8 * i) }
                    position += extra
                }
                literal += 1
                guard position + literal <= input.count else { return nil }
                output += input[position..<position + literal]
                position += literal
            case 1:
                guard position < input.count else { return nil }
                let count = 4 + Int((tag >> 2) & 7)
                let offset = Int(tag >> 5) << 8 | Int(input[position]); position += 1
                guard copy(&output, offset: offset, count: count) else { return nil }
            case 2:
                guard position + 2 <= input.count else { return nil }
                let offset = Int(input[position]) | Int(input[position + 1]) << 8; position += 2
                guard copy(&output, offset: offset, count: Int(tag >> 2) + 1) else { return nil }
            default:
                guard position + 4 <= input.count else { return nil }
                let offset = Int(input[position]) | Int(input[position + 1]) << 8
                    | Int(input[position + 2]) << 16 | Int(input[position + 3]) << 24
                position += 4
                guard copy(&output, offset: offset, count: Int(tag >> 2) + 1) else { return nil }
            }
        }
        return output.count == length ? output : nil
    }

    private static func copy(_ output: inout [UInt8], offset: Int, count: Int) -> Bool {
        guard offset > 0, offset <= output.count else { return false }
        let start = output.count - offset
        for i in 0..<count { output.append(output[start + i]) }
        return true
    }
}

/// Chrome's localStorage, by origin: keys look like "_https://site.com\0" + encoded key, and keys and
/// values start with 0 (UTF-16) or 1 (Latin-1).
enum ChromeLocalStorage {
    static func read(profile directory: URL) -> [String: [String: String]] {
        let folder = directory.appending(path: "Local Storage/leveldb")
        var result: [String: [String: String]] = [:]
        for (key, value) in LevelDB.read(folder) {
            guard key.first == UInt8(ascii: "_"), let split = key.firstIndex(of: 0) else { continue }
            guard let origin = String(data: key[key.index(after: key.startIndex)..<split], encoding: .utf8),
                  origin.hasPrefix("https://") || origin.hasPrefix("http://"),
                  let name = decode(key[key.index(after: split)...]), let text = decode(value) else { continue }
            result[origin, default: [:]][name] = text
        }
        return result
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
