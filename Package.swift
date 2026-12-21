// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Shannon",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", from: "1.20.0"),
        // Updates for the downloaded app (Developer ID builds only; see Updater.swift).
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.11.0"),
    ],
    targets: [
        // Pure tab/group model + persistence. No UI, fully unit-tested.
        .target(name: "ShannonCore"),

        // Atlast, the browser: tabs, profiles, Claude's browser tools. A library Shannon hosts.
        .target(name: "AtlastKit"),

        // The stdio shim Claude desktop can use to reach Atlast's tools (opt-in).
        .executableTarget(name: "atlast-mcp"),

        // AppKit/SwiftUI app.
        .executableTarget(
            name: "Shannon",
            dependencies: ["ShannonCore", "SwiftTerm", "AtlastKit", .product(name: "Sparkle", package: "Sparkle")]
        ),

        .testTarget(
            name: "ShannonCoreTests",
            dependencies: ["ShannonCore"]
        ),
        .testTarget(
            name: "AtlastKitTests",
            dependencies: ["AtlastKit"]
        ),
    ]
)
