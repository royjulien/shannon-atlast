import SwiftUI

/// Enough of SVG's path language for the wordmark: M, L, H, V, Q, C and Z, absolute, with the repeats a
/// command's numbers can carry.
enum SVGPath {
    /// "M… Z M… Z" → each "M… Z" on its own.
    static func subpaths(_ d: String) -> [String] {
        var out: [String] = [], current = ""
        for ch in d {
            if ch == "M", !current.trimmingCharacters(in: .whitespaces).isEmpty { out.append(current); current = "" }
            current.append(ch)
        }
        if !current.trimmingCharacters(in: .whitespaces).isEmpty { out.append(current) }
        return out
    }

    static func parse(_ d: String) -> Path {
        var path = Path()
        var command: Character = "M"
        var numbers: [Double] = []
        var point = CGPoint.zero
        func flush() {
            var i = 0
            func take(_ n: Int) -> [Double]? {
                guard i + n <= numbers.count else { return nil }
                defer { i += n }
                return Array(numbers[i..<(i + n)])
            }
            switch command {
            case "M":
                guard let p = take(2) else { break }
                point = CGPoint(x: p[0], y: p[1]); path.move(to: point)
                while let p = take(2) { point = CGPoint(x: p[0], y: p[1]); path.addLine(to: point) }
            case "L":
                while let p = take(2) { point = CGPoint(x: p[0], y: p[1]); path.addLine(to: point) }
            case "H":
                while let p = take(1) { point = CGPoint(x: p[0], y: point.y); path.addLine(to: point) }
            case "V":
                while let p = take(1) { point = CGPoint(x: point.x, y: p[0]); path.addLine(to: point) }
            case "Q":
                while let p = take(4) {
                    point = CGPoint(x: p[2], y: p[3])
                    path.addQuadCurve(to: point, control: CGPoint(x: p[0], y: p[1]))
                }
            case "C":
                while let p = take(6) {
                    point = CGPoint(x: p[4], y: p[5])
                    path.addCurve(to: point, control1: CGPoint(x: p[0], y: p[1]), control2: CGPoint(x: p[2], y: p[3]))
                }
            case "Z":
                path.closeSubpath()
            default: break
            }
            numbers.removeAll(keepingCapacity: true)
        }
        var token = ""
        func endNumber() { if let v = Double(token) { numbers.append(v) }; token = "" }
        for ch in d {
            if ch.isLetter, ch != "e" {
                endNumber(); flush(); command = ch
                if ch == "Z" { flush() }
            } else if ch == " " || ch == "," {
                endNumber()
            } else if ch == "-", !token.isEmpty, token.last != "e" {
                endNumber(); token = "-"
            } else {
                token.append(ch)
            }
        }
        endNumber(); flush()
        return path
    }
}
