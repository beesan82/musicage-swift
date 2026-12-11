// swift-tools-version: 6.0

import PackageDescription

// The "ear", taken from the Expo app's modules/expo-musicage-ear/ios/
// (commit 63e4e68) with the ExpoModulesCore parts removed: microphone tap ->
// 20 ms RMS + 3 bands, plus ShazamKit catalog matching (SHSession fed from
// the same tap, as in the Expo module).
// watchOS 10 since BRIEF16 (2026-12-11): the watch's standalone ear uses the
// same listener and analyzer as the phone (one tap feeding SHSession and the
// meter), so its listening bars come from the phone's DSP. Accelerate (vDSP)
// and AVAudioEngine input are both available on watchOS.
let package = Package(
    name: "MusicageEar",
    platforms: [.iOS(.v17), .macOS(.v14), .watchOS(.v10)],
    products: [
        .library(name: "MusicageEar", targets: ["MusicageEar"])
    ],
    dependencies: [
        .package(path: "../MusicageCore")
    ],
    targets: [
        .target(name: "MusicageEar", dependencies: ["MusicageCore"]),
        .testTarget(name: "MusicageEarTests", dependencies: ["MusicageEar"])
    ],
    swiftLanguageModes: [.v5]
)
