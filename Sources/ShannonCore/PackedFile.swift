import Foundation
import libzstd

/// A file packed with zstd: ChatGPT packs the chats you haven't opened for a week (`rollout-….jsonl.zst`), and
/// unpacks one only once you write in it again. Until then Chat reads it packed.
public enum PackedFile {
    public static let suffix = ".zst"

    public struct Broken: Error { public let why: String }

    public static func isPacked(_ url: URL) -> Bool { url.lastPathComponent.hasSuffix(suffix) }

    /// Reads it from its start, handing over what it holds a piece at a time: unpacked, one can be hundreds of MB.
    public static func read(_ url: URL, each: (Data) throws -> Void) throws {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let stream = ZSTD_createDStream() else { throw Broken(why: "no memory") }
        defer { ZSTD_freeDStream(stream) }
        var out = [UInt8](repeating: 0, count: 1 << 20)
        /// Nothing left to say about the part read last: 0 once it's whole.
        var left = 0
        while let packed = try handle.read(upToCount: 1 << 18), !packed.isEmpty {
            try packed.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
                var from = ZSTD_inBuffer(src: bytes.baseAddress, size: bytes.count, pos: 0)
                var full = false
                while from.pos < from.size || full {
                    let written = try out.withUnsafeMutableBytes { room -> Int in
                        var to = ZSTD_outBuffer(dst: room.baseAddress, size: room.count, pos: 0)
                        left = ZSTD_decompressStream(stream, &to, &from)
                        if ZSTD_isError(left) != 0 { throw Broken(why: String(cString: ZSTD_getErrorName(left))) }
                        return to.pos
                    }
                    if written > 0 { try each(Data(out[..<written])) }
                    // More may wait inside, with nothing left to feed it.
                    full = written == out.count
                }
            }
        }
        if left != 0 { throw Broken(why: "cut short") }
    }
}
