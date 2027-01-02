import Foundation

/// An object read from JSON whose shape is another program's business, and changes with its versions: what isn't
/// there, or isn't what it was, is just missing.
struct Fields {
    let all: [String: Any]

    init(_ value: Any?) { all = value as? [String: Any] ?? [:] }

    func has(_ key: String) -> Bool { all[key] is [String: Any] }
    func text(_ key: String) -> String? { all[key] as? String }
    /// Text with something in it.
    func words(_ key: String) -> String? { text(key).flatMap { $0.isEmpty ? nil : $0 } }
    func whole(_ key: String) -> Int? { all[key] as? Int }
    func number(_ key: String) -> Double? { all[key] as? Double }
    func isOn(_ key: String) -> Bool { all[key] as? Bool == true }
    subscript(key: String) -> Fields { Fields(all[key]) }
    func list(_ key: String) -> [Fields] { Self.list(all[key]) }
    static func list(_ value: Any?) -> [Fields] { (value as? [[String: Any]] ?? []).map(Fields.init) }

    /// A message's content, a string or blocks of which some have text.
    static func text(in content: Any?, between: String = "\n") -> String? {
        content as? String ?? (content as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined(separator: between)
    }

    /// When a line of a chat's file was written.
    var time: Date? { text("timestamp").flatMap { try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse($0) } }
}

/// Kept for the next line of a file, and no part of what the lines said: two readings that differ in it are the same.
@propertyWrapper struct Notes<Value: Sendable>: Equatable, Sendable {
    var wrappedValue: Value
    static func == (a: Self, b: Self) -> Bool { true }
}
