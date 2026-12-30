// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Shannon",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", from: "1.20.0"),
        // Updates for the downloaded app (Developer ID builds only; see Updater.swift).
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.11.0"),
        // ChatGPT packs the chats you haven't opened for a week with it, and macOS can't unpack them.
        .package(url: "https://github.com/facebook/zstd.git", from: "1.5.7"),
    ],
    targets: [
        // Pure tab/group model + persistence. No UI, fully unit-tested.
        .target(name: "ShannonCore", dependencies: ["PhoneLink", .product(name: "libzstd", package: "zstd")]),

        // Atlast, the browser: tabs, profiles, Claude's browser tools. A library Shannon hosts.
        .target(name: "AtlastKit"),

        // The chats on an iPhone: what the Mac and the phone say to each other, sealed, and the two roads it goes by
        // (the same Wi-Fi, your iCloud). The iPhone app (Phone/) is built from the same files.
        .target(name: "PhoneLink"),

        // The stdio shim Claude desktop can use to reach Atlast's tools (opt-in).
        .executableTarget(name: "atlast-mcp"),

        // AppKit/SwiftUI app.
        .executableTarget(
            name: "Shannon",
            dependencies: ["ShannonCore", "SwiftTerm", "AtlastKit", "PhoneLink", .product(name: "Sparkle", package: "Sparkle")]
        ),

        .testTarget(
            name: "ShannonCoreTests",
            dependencies: ["ShannonCore"]
        ),
        .testTarget(
            name: "AtlastKitTests",
            dependencies: ["AtlastKit"]
        ),
        .testTarget(
            name: "PhoneLinkTests",
            dependencies: ["PhoneLink"]
        ),
    ]
)
