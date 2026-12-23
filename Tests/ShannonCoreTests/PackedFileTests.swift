import Foundation
import Testing
@testable import ShannonCore

@Suite struct PackedFileTests {
    /// 201 lines in two parts and a table of them, as ChatGPT packs a chat.
    private let packed = Data(base64Encoded: """
KLUv/QRYTQ8Alts+GYBL0gE0hdTGBZ6aoFdISplSSsn3QAIdUxhHAC8ANAAkSZLbtm3btm3bJiIiIiIiIiIiUkU089stuYkIFAkFBEBE4cAwsJ
BwaGA4KEgQGDgkChQSI0GQcIBQCBQODwQORcAQKBIKiERERERERERERDQzMzMzMzMzMzPz/////////7Zt27Zt27bdtm3btm3btiRJkiQZbdu2
bUuSJEmSJEmS27Zt27Zt2yYiIiIiIiIiIjLGGGOMMcYYY4wxxpCqqqqqqqqqqqoqClVVVVVVVVVVVVVEREREREREREREMzMzMzMzMzMzM/////
////9v27Zt27Zt223btgGBjqgh+Pb/DpFnlFgeEfwJTyTCiKB4PgbUubv31t269e7cXXf3br1bd++eu3P33q279e7duXfu7t11t+6+O3fn3r1b
99bdu+vuLInP6QckRVUhRfXxH8cTjf8znlr8X/FU4v+Ipw7/NzxV+D/CU4P/C54K/B/w1N//fqe2vv8J4Hs5kp6kJtKT5KRykp3ETqKT6ol0Ij
2VjqRT0pl0VDqSnlRNUpPsSXKSPMlOoifRSXWKdke63twR13872PpqR7Te2VHWHzvA+r6OXL2tI6v/WR0AVW/qhMpdgAW4AAuwAC7AAixAvmzQ
ALQKWt6OIii1L/0EWBkBAHsibiI6MjAwLCJ0ZXh0IjoidGhlIHNlY29uZCBwYXJ0In0KpxLP0V4qTRgJAAAAc2Vla3RhYmxl
""", options: .ignoreUnknownCharacters)!

    private func file(_ data: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).jsonl.zst")
        try data.write(to: url)
        return url
    }

    @Test func everyPartIsRead() throws {
        let url = try file(packed)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(PackedFile.isPacked(url) && !PackedFile.isPacked(url.deletingPathExtension()))
        var out = Data()
        try PackedFile.read(url) { out.append($0) }
        let lines = String(decoding: out, as: UTF8.self).split(separator: "\n")
        #expect(lines.count == 201)
        #expect(lines.first == #"{"n":0,"text":"line 0 of the first part"}"# && lines.last == #"{"n":200,"text":"the second part"}"#)
    }

    @Test func aBrokenOneSaysSo() throws {
        for data in [packed.prefix(120), Data("not packed at all".utf8)] {
            let url = try file(Data(data))
            defer { try? FileManager.default.removeItem(at: url) }
            #expect(throws: PackedFile.Broken.self) { try PackedFile.read(url) { _ in } }
        }
    }
}
