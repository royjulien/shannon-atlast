// swift-tools-version: 6.2
import PackageDescription

let terminal = Package.Dependency.package(url: "https://github.com/migueldeicaza/SwiftTerm.git", from: "1.20.0")
/// Updates for the downloaded app (Developer ID builds only; see Updater.swift).
let updates = Package.Dependency.package(url: "https://github.com/sparkle-project/Sparkle", from: "2.11.0")
/// ChatGPT packs the chats you haven't opened for a week with it, and macOS can't unpack them.
let unpacking = Package.Dependency.package(url: "https://github.com/facebook/zstd.git", from: "1.5.7")

/// Each part that has tests, and what it needs.
let parts: [(name: String, needs: [Target.Dependency])] = [
    // The chats on an iPhone: what the Mac and the phone say to each other, sealed, and the two roads it goes by
    // (the same Wi-Fi, your iCloud). The iPhone app (Phone/) is built from the same files.
    ("PhoneLink", []),
    // Atlast, the browser: tabs, profiles, what an AI can do in a page.
    ("AtlastKit", []),
    // What Shannon knows and decides, without a window: chats and groups, what the AIs' files say, commands.
    ("ShannonCore", ["PhoneLink", .product(name: "libzstd", package: "zstd")]),
]

let package = Package(
    name: "Shannon", platforms: [.macOS(.v26)], dependencies: [terminal, updates, unpacking],
    targets: parts.flatMap { part -> [Target] in
        [.target(name: part.name, dependencies: part.needs), .testTarget(name: part.name + "Tests", dependencies: [.byName(name: part.name)])]
    } + [
        // The app: its windows, its terminals.
        .executableTarget(name: "Shannon", dependencies: ["ShannonCore", "AtlastKit", "PhoneLink", "SwiftTerm", .product(name: "Sparkle", package: "Sparkle")]),
        // The small program an AI's app starts to reach the browser.
        .executableTarget(name: "atlast-mcp"),
    ]
)
