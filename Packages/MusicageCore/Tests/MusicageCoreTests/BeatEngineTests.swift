import Foundation
import XCTest
@testable import MusicageCore

// Mirrors src/beat/__tests__/beatEngine.test.ts + syntheticClicks.ts (Expo
// repo, commit 63e4e68): the same synthetic click tracks, the same checks.
final class BeatEngineTests: XCTestCase {
    /// Click track: rms = low = 0.9 on every beat, decaying (80 ms) to 0.05.
    private func clicks(bpm: Double, durationMs: Double, intervalMs: Double = 20) -> [BeatFeatures] {
        let periodMs = 60_000 / bpm
        var samples: [BeatFeatures] = []
        var t: Double = 0
        while t < durationMs {
            let sinceBeat = max(0, t - floor(t / periodMs + 1e-9) * periodMs)
            let value = 0.05 + (0.9 - 0.05) * exp(-sinceBeat / 80)
            samples.append(BeatFeatures(timestampMs: t, rms: value, low: value, mid: value, high: value))
            t += intervalMs
        }
        return samples
    }

    /// One accented beat per bar (full click), the others weaker (0.4).
    private func accentedClicks(bpm: Double, durationMs: Double, beatsPerBar: Int = 4, accentBeat: Int = 0, weakPeak: Double = 0.4) -> [BeatFeatures] {
        let periodMs = 60_000 / bpm
        var samples: [BeatFeatures] = []
        var t: Double = 0
        while t < durationMs {
            let beat = Int(floor(t / periodMs + 1e-9))
            let sinceBeat = max(0, t - Double(beat) * periodMs)
            let peak = beat % beatsPerBar == accentBeat ? 0.9 : weakPeak
            let value = 0.05 + (peak - 0.05) * exp(-sinceBeat / 80)
            samples.append(BeatFeatures(timestampMs: t, rms: value, low: value, mid: value, high: value))
            t += 20
        }
        return samples
    }

    func testLocksOnto120BpmWithin3After8Seconds() {
        let engine = BeatEngine()
        var state = BeatState()
        for frame in clicks(bpm: 120, durationMs: 20_000) { state = engine.push(frame) }
        XCTAssertNotNil(state.bpm)
        XCTAssertEqual(state.bpm ?? 0, 120, accuracy: 3)
        XCTAssertGreaterThan(state.confidence, 0.5)
    }

    func testLocksOnto90And150Bpm() {
        for bpm in [90.0, 150.0] {
            let engine = BeatEngine()
            var state = BeatState()
            for frame in clicks(bpm: bpm, durationMs: 20_000) { state = engine.push(frame) }
            XCTAssertEqual(state.bpm ?? 0, bpm, accuracy: 3, "bpm \(bpm)")
            XCTAssertGreaterThan(state.confidence, 0.5)
        }
    }

    func testLocksFrom60msSamples() {
        let engine = BeatEngine()
        var state = BeatState()
        for frame in clicks(bpm: 120, durationMs: 20_000, intervalMs: 60) { state = engine.push(frame) }
        XCTAssertEqual(state.bpm ?? 0, 120, accuracy: 3)
    }

    func testBpmNullBeforeWindowFills() {
        let engine = BeatEngine()
        var state = BeatState()
        for frame in clicks(bpm: 120, durationMs: 4_000) { state = engine.push(frame) }
        XCTAssertNil(state.bpm)
        XCTAssertEqual(state.confidence, 0)
    }

    func testSilenceSetsFlagDecaysConfidenceAndZeroesPulse() {
        let engine = BeatEngine()
        var state = BeatState()
        for frame in clicks(bpm: 120, durationMs: 12_000) { state = engine.push(frame) }
        XCTAssertGreaterThan(state.confidence, 0.5)
        let confidenceAtSound = state.confidence
        var t: Double = 12_000
        while t < 16_000 {
            state = engine.push(BeatFeatures(timestampMs: t, rms: 0.005, low: 0.005))
            t += 20
        }
        XCTAssertTrue(state.silence)
        XCTAssertEqual(state.pulse, 0)
        XCTAssertLessThan(state.confidence, confidenceAtSound)
    }

    func testLongGapRestartsEngine() {
        let engine = BeatEngine()
        var state = BeatState()
        for frame in clicks(bpm: 120, durationMs: 12_000) { state = engine.push(frame) }
        XCTAssertNotNil(state.bpm)
        state = engine.push(BeatFeatures(timestampMs: 12_000 + 3_600_000, rms: 0.5, low: 0.5))
        XCTAssertNil(state.bpm)
        XCTAssertEqual(state.confidence, 0)
    }

    func testResetForgetsTheLock() {
        let engine = BeatEngine()
        for frame in clicks(bpm: 120, durationMs: 12_000) { _ = engine.push(frame) }
        engine.reset()
        let state = engine.push(BeatFeatures(timestampMs: 20_000, rms: 0.5, low: 0.5))
        XCTAssertNil(state.bpm)
        XCTAssertEqual(state.bar, 0)
    }

    func testEqualBeatsGiveNoBarHead() {
        let engine = BeatEngine()
        var state = BeatState()
        for frame in clicks(bpm: 120, durationMs: 30_000) { state = engine.push(frame) }
        XCTAssertEqual(state.barConfidence, 0, accuracy: 1e-9)
        XCTAssertGreaterThan(state.bar, 0)
    }

    func testAccentedBeatsLockABarHead() {
        let engine = BeatEngine()
        var state = BeatState()
        for frame in accentedClicks(bpm: 120, durationMs: 40_000) { state = engine.push(frame) }
        XCTAssertGreaterThan(state.barConfidence, 0.4)
    }

    func testThreeFourAccentDoesNotLock() {
        let engine = BeatEngine()
        var state = BeatState()
        for frame in accentedClicks(bpm: 120, durationMs: 40_000, beatsPerBar: 3) { state = engine.push(frame) }
        XCTAssertEqual(state.barConfidence, 0, accuracy: 1e-9)
    }
}

final class EnergyProfileTests: XCTestCase {
    func testPureHelpers() {
        XCTAssertEqual(SurgeMath.levelOf(energy: 0.4, low: 0.6), 0.5, accuracy: 1e-12)
        XCTAssertEqual(SurgeMath.profileWindowMs(periodMs: 500), 16_000, accuracy: 1e-9)
        XCTAssertEqual(SurgeMath.profileWindowMs(periodMs: nil), 16_000, accuracy: 1e-9)
        XCTAssertEqual(SurgeMath.profileWindowMs(periodMs: 2_000), 32_000, accuracy: 1e-9)
        XCTAssertEqual(SurgeMath.profileWindowMs(periodMs: 100), 8_000, accuracy: 1e-9)
        XCTAssertEqual(SurgeMath.movingAverage(levels: [1, 2, 3, 4], windowSamples: 2), 3.5, accuracy: 1e-12)
        XCTAssertEqual(SurgeMath.binOf(value: 0), 0)
        XCTAssertEqual(SurgeMath.binOf(value: 1), 63)
        var histogram = Array(repeating: 0, count: 64)
        histogram[32] = 10
        XCTAssertEqual(SurgeMath.percentile(histogram: histogram, total: 10, q: 0.5), 33.0 / 64.0, accuracy: 1e-12)
        XCTAssertFalse(SurgeMath.surgeAllowed(confidence: 0.4, sinceSilenceMs: 60_000, historyMs: 60_000))
        XCTAssertFalse(SurgeMath.surgeAllowed(confidence: 0.9, sinceSilenceMs: 1_000, historyMs: 60_000))
        XCTAssertFalse(SurgeMath.surgeAllowed(confidence: 0.9, sinceSilenceMs: 60_000, historyMs: 1_000))
        XCTAssertTrue(SurgeMath.surgeAllowed(confidence: 0.9, sinceSilenceMs: 60_000, historyMs: 60_000))
    }

    func testSmoothSurgeAttackAndRelease() {
        let attacked = SurgeMath.smoothSurge(current: 0, target: 1, dtMs: 600)
        XCTAssertEqual(attacked, 1 - exp(-1), accuracy: 1e-9)
        let released = SurgeMath.smoothSurge(current: 1, target: 0, dtMs: 1_500)
        XCTAssertEqual(released, exp(-1), accuracy: 1e-9)
        XCTAssertEqual(SurgeMath.smoothSurge(current: 0.5, target: 1, dtMs: 0), 0.5)
    }

    func testNoSurgeWhileSilentOrShallow() {
        let profile = EnergyProfile()
        var surge = Surge.none
        // Loud from the start: history is too shallow and the silence
        // hold-off has not passed, so nothing may fire.
        var t: Double = 0
        while t < 10_000 {
            surge = profile.push(EnergySample(timestampMs: t, energy: 0.9, low: 0.9, confidence: 0.9, silence: false, periodMs: 500))
            t += 20
        }
        XCTAssertEqual(surge.strength, 0)
        // Silence returns NO_SURGE and holds the needle out of the profile.
        surge = profile.push(EnergySample(timestampMs: t, energy: 0, low: 0, confidence: 0.9, silence: true, periodMs: 500))
        XCTAssertEqual(surge, .none)
    }

    func testSurgeFiresOnLoudPassageAfterQuietVerses() {
        let profile = EnergyProfile()
        var surge = Surge.none
        var t: Double = 0
        // 40 s of quiet verses (level ~0.2), then a loud chorus (level ~0.9).
        while t < 40_000 {
            surge = profile.push(EnergySample(timestampMs: t, energy: 0.2, low: 0.2, confidence: 0.9, silence: false, periodMs: 500))
            t += 20
        }
        XCTAssertEqual(surge.strength, 0)
        var fired = false
        while t < 90_000 {
            surge = profile.push(EnergySample(timestampMs: t, energy: 0.9, low: 0.9, confidence: 0.9, silence: false, periodMs: 500))
            if surge.strength > 0 { fired = true }
            t += 20
        }
        XCTAssertTrue(fired, "the loud passage should read as a surge against the quiet verses")
    }
}
