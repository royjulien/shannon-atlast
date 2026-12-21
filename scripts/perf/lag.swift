// How long Shannon Dev's main thread goes without answering: asks it something over the debug channel every
// 50 ms for the given seconds and times each answer. Prints the longest wait and how many waits passed 100 ms.
//   swiftc -O -o lag scripts/perf/lag.swift && ./lag <seconds> <scratch folder>
import Foundation

let seconds = Double(CommandLine.arguments[1]) ?? 8
let folder = CommandLine.arguments[2]
let end = Date().addingTimeInterval(seconds)
var worst = 0.0, slow = 0, count = 0
while Date() < end {
    let file = "\(folder)/lag-\(count).txt"
    try? FileManager.default.removeItem(atPath: file)
    let asked = Date()
    DistributedNotificationCenter.default().postNotificationName(.init("com.julienroy.shannon.debug.dev"),
        object: ["mode?", file].joined(separator: "\u{1F}"), userInfo: nil, deliverImmediately: true)
    while !FileManager.default.fileExists(atPath: file), Date().timeIntervalSince(asked) < 30 { usleep(2_000) }
    let wait = Date().timeIntervalSince(asked)
    worst = max(worst, wait); if wait > 0.1 { slow += 1 }
    count += 1
    try? FileManager.default.removeItem(atPath: file)
    usleep(50_000)
}
print(String(format: "longest freeze %.0f ms, %d of %d answers over 100 ms", worst * 1000, slow, count))
