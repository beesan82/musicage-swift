// swift-tools-version: 6.0

import PackageDescription

// Core Text side of typesetting: font loading, measurement and glyph outlines.
// Apple-only (CoreText / CoreGraphics), so it is kept out of MusicageCore.
let package = Package(
    name: "MusicageTypeset",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "MusicageTypeset", targets: ["MusicageTypeset"])
    ],
    dependencies: [
        .package(path: "../MusicageCore")
    ],
    targets: [
        .target(name: "MusicageTypeset", dependencies: ["MusicageCore"]),
        .testTarget(name: "MusicageTypesetTests", dependencies: ["MusicageTypeset", "MusicageCore"])
    ],
    swiftLanguageModes: [.v5]
)
