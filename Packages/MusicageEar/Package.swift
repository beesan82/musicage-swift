// swift-tools-version: 6.0

import PackageDescription

// The "ear", taken from the Expo app's modules/expo-musicage-ear/ios/
// (commit 63e4e68) with the ExpoModulesCore parts removed. Phase-1 scope:
// microphone tap -> 20 ms RMS + 3 bands. ShazamKit matching is not included yet.
let package = Package(
    name: "MusicageEar",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "MusicageEar", targets: ["MusicageEar"])
    ],
    targets: [
        .target(name: "MusicageEar"),
        .testTarget(name: "MusicageEarTests", dependencies: ["MusicageEar"])
    ],
    swiftLanguageModes: [.v5]
)
