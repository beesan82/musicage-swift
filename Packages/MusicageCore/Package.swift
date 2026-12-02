// swift-tools-version: 6.0

import PackageDescription

// Foundation-only on purpose (swift-migration-study §3.2): the pure logic must
// stay testable without Xcode and reusable from a future watchOS target.
// watchOS 10 is declared since the standalone watch spike (SPIKE.md §8.9):
// the watch target links this package for the LRCLIB client and lyric math.
// Every source imports Foundation only, so the watchOS build adds no new
// dependencies.
let package = Package(
    name: "MusicageCore",
    platforms: [.iOS(.v17), .macOS(.v14), .watchOS(.v10)],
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
