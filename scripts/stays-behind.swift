// Watches that a copy under test never gets in your way: none of its windows above another app's, and it
// never the active app.   swift scripts/stays-behind.swift <app name in path> <seconds>
import AppKit
let name = CommandLine.arguments[1], seconds = Double(CommandLine.arguments[2]) ?? 10
func pids() -> Set<pid_t> { Set(NSWorkspace.shared.runningApplications.filter { $0.bundleURL?.path.contains(name) == true }.map(\.processIdentifier)) }
var looked = 0, seen = 0, problems: [String: Int] = [:]
let end = Date().addingTimeInterval(seconds)
while Date() < end {
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    let mine = pids(); looked += 1
    guard !mine.isEmpty else { continue }
    if let front = NSWorkspace.shared.frontmostApplication, mine.contains(front.processIdentifier) { problems["was the active app", default: 0] += 1 }
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    let shown = list.map { (pid: $0[kCGWindowOwnerPID as String] as? pid_t ?? 0, layer: $0[kCGWindowLayer as String] as? Int ?? 0) }
    if shown.contains(where: { mine.contains($0.pid) }) { seen += 1 }
    // The list goes from front to back.
    if let first = shown.firstIndex(where: { mine.contains($0.pid) }), shown[first...].contains(where: { !mine.contains($0.pid) && $0.layer == 0 }) {
        problems["had a window above another app's", default: 0] += 1
    }
    for w in shown where mine.contains(w.pid) && w.layer >= 0 { problems["had a window on layer \(w.layer)", default: 0] += 1 }
}
if seen == 0 { problems["never seen on screen, so nothing was checked"] = 1 }
print("looked \(looked) times, on screen \(seen) times; " + (problems.isEmpty ? "always behind, never active" : "PROBLEMS: \(problems)"))
