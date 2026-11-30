// swift-tools-version: 6.0

import PackageDescription

// Foundation-only on purpose (swift-migration-study §3.2): the pure logic must
// stay testable without Xcode and reusable from a future watchOS target.
let package = Package(
    name: "MusicageCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "MusicageCore", targets: ["MusicageCore"])
    ],
    targets: [
        .target(name: "MusicageCore"),
        .testTarget(name: "MusicageCoreTests", dependencies: ["MusicageCore"])
    ],
    // Spike: Swift 5 language mode to keep strict-concurrency errors out of the
    // first cloud builds. Tighten to .v6 when the real port starts.
    swiftLanguageModes: [.v5]
)
