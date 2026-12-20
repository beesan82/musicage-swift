import Foundation
import XCTest
@testable import MusicageCore

final class LanternTests: XCTestCase {
    func testSongSeedAndLightMatchExpo() {
        let seed = lanternSeed(artist: "fixture-artist", title: "fixture-title")
        XCTAssertEqual(seed, 3_686_990_340)
        let light = lanternLight(seed: seed, timeMs: 2_000, envelope: 0.5)
        XCTAssertEqual(light, 0.5537604129424144, accuracy: 1e-12)
        XCTAssertEqual(lanternLight(seed: seed, timeMs: 2_000, envelope: 0.5), light)
        XCTAssertNotEqual(lanternLight(seed: seed, timeMs: 3_000, envelope: 0.5), light)
        XCTAssertNotEqual(lanternLight(seed: seed &+ 1, timeMs: 2_000, envelope: 0.5), light)
        XCTAssertEqual(lanternLight(seed: .max, timeMs: 2_000, envelope: 0.5), 0.5397834638030268, accuracy: 1e-12)
    }

    func testLouderEnvelopeBrightensAndWidensTheBoundedHalo() {
        for timeMs in stride(from: 0.0, through: 15_000, by: 100) {
            let quiet = lanternLight(seed: 17, timeMs: timeMs, envelope: 0.1)
            let loud = lanternLight(seed: 17, timeMs: timeMs, envelope: 1)
            XCTAssertGreaterThan(quiet, LanternConstants.restLight)
            XCTAssertGreaterThan(loud, quiet)
            XCTAssertLessThanOrEqual(loud, 1)
            for presence in VisualizerPresence.allCases {
                let soft = lanternLook(light: quiet, presence: presence)
                let strong = lanternLook(light: loud, presence: presence)
                let maxRadius = presence == .plate ? 65.0 : 60.0
                let maxOpacity = presence == .plate ? 0.52 : 0.4
                XCTAssertGreaterThan(strong.radius, soft.radius)
                XCTAssertGreaterThan(strong.opacity, soft.opacity)
                XCTAssertLessThanOrEqual(strong.radius, maxRadius)
                XCTAssertLessThanOrEqual(strong.opacity, maxOpacity)
            }
        }
    }

    func testEnvelopeFollowsLouderInputAndBeatThroughAn850msLag() {
        let quiet = lanternEnvelope(0, energy: 0.4, silence: 0, dtMs: 16)
        let loud = lanternEnvelope(0, energy: 0.6, silence: 0, dtMs: 16)
        let beat = lanternEnvelope(0, energy: 0.6, pulse: 1, confidence: 1, silence: 0, dtMs: 16)
        XCTAssertGreaterThan(quiet, 0)
        XCTAssertGreaterThan(loud, quiet)
        XCTAssertGreaterThan(beat, loud)
        XCTAssertLessThan(beat, 0.05)

        var envelope = 0.0
        for _ in 0..<17 {
            let next = lanternEnvelope(envelope, energy: 1, silence: 0, dtMs: 50)
            XCTAssertGreaterThan(next, envelope)
            envelope = next
        }
        XCTAssertEqual(envelope, 1 - exp(-1.0), accuracy: 1e-12)
        XCTAssertEqual(
            lanternEnvelope(0, energy: 1, silence: 0, dtMs: 1_000),
            lanternEnvelope(0, energy: 1, silence: 0, dtMs: 50)
        )
    }

    func testSilenceSettlesToTheSameWeakLightForEverySeed() {
        var envelope = 1.0
        for _ in 0..<200 {
            let next = lanternEnvelope(envelope, energy: 1, pulse: 1, confidence: 1, silence: 1, dtMs: 50)
            XCTAssertLessThanOrEqual(next, envelope)
            envelope = next
        }
        XCTAssertEqual(envelope, 0)
        XCTAssertEqual(lanternLight(seed: 17, timeMs: 0, envelope: envelope), 0.26)
        XCTAssertEqual(lanternLight(seed: 18, timeMs: 13_000, envelope: envelope), 0.26)
    }
}
