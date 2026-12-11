import Foundation
import XCTest
@testable import MusicageCore

// The watch's listening meter (BRIEF16): ear frames → band envelopes →
// followers → a row of rules with peak ticks and a level line. Unverified:
// this VM has no Swift toolchain; these run first on Codemagic.
final class WatchMeterTests: XCTestCase {
    private let earFrameMs = 20.0
    private let drawMs = 1000.0 / 30.0

    /// Feeds `durationMs` of identical ear frames starting at `startMs`,
    /// drawing every `drawMs` on the same clock, and returns the last
    /// reading. Frames are stamped and received at the same time.
    @discardableResult
    private func play(
        _ meter: inout WatchListenMeter,
        rms: Double, low: Double, mid: Double, high: Double,
        fromMs startMs: Double, durationMs: Double
    ) -> WatchMeterReading {
        var t = startMs
        var nextDraw = startMs
        var last = meter.step(nowMs: startMs)
        let end = startMs + durationMs
        while t < end {
            t += earFrameMs
            meter.push(WatchMeterFrame(timestampMs: t, rms: rms, low: low, mid: mid, high: high), receivedAtMs: t)
            while nextDraw + drawMs <= t {
                nextDraw += drawMs
                last = meter.step(nowMs: nextDraw)
            }
        }
        return last
    }

    /// Draws only (no frames) from `startMs` for `durationMs`.
    @discardableResult
    private func drawOnly(_ meter: inout WatchListenMeter, fromMs startMs: Double, durationMs: Double) -> WatchMeterReading {
        var t = startMs
        var last = meter.step(nowMs: t)
        while t < startMs + durationMs {
            t += drawMs
            last = meter.step(nowMs: t)
        }
        return last
    }

    // MARK: - The envelope

    func testTheEnvelopeRisesFastAndFallsSlowly() {
        let up = watchEnvelopeFollow(0, toward: 1, dtMs: 20)
        XCTAssertEqual(up, 1 - exp(-1), accuracy: 1e-9)
        let down = watchEnvelopeFollow(1, toward: 0, dtMs: 20)
        XCTAssertEqual(down, exp(-20.0 / 150.0), accuracy: 1e-9)
        XCTAssertGreaterThan(up, 1 - down, "attack is quicker than release")
    }

    func testTheEnvelopeIgnoresBrokenSteps() {
        XCTAssertEqual(watchEnvelopeFollow(0.4, toward: 1, dtMs: 0), 0.4)
        XCTAssertEqual(watchEnvelopeFollow(0.4, toward: 1, dtMs: -5), 0.4)
        XCTAssertEqual(watchEnvelopeFollow(0.4, toward: 1, dtMs: .nan), 0.4)
        // A broken reading is no sound.
        XCTAssertLessThan(watchEnvelopeFollow(0.4, toward: .nan, dtMs: 20), 0.4)
        // A broken current restarts from 0.
        XCTAssertEqual(watchEnvelopeFollow(.nan, toward: 0, dtMs: 20), 0)
    }

    func testALongGapIsOneCappedStep() {
        let capped = watchEnvelopeFollow(1, toward: 0, dtMs: 10_000)
        let atCap = watchEnvelopeFollow(1, toward: 0, dtMs: WatchMeterConstants.maxEnvelopeDtMs)
        XCTAssertEqual(capped, atCap, accuracy: 1e-12)
        XCTAssertGreaterThan(capped, 0)
    }

    // MARK: - At rest

    func testNothingHeardIsTheRowAtRest() {
        var meter = WatchListenMeter()
        let reading = meter.step(nowMs: 1_000)
        XCTAssertEqual(reading, .rest())
        XCTAssertEqual(reading.rules.count, WatchMeterConstants.ruleCount)
        let later = drawOnly(&meter, fromMs: 1_000, durationMs: 1_000)
        XCTAssertEqual(later, .rest())
    }

    func testTheFirstDrawMovesNothing() {
        var meter = WatchListenMeter()
        meter.push(WatchMeterFrame(timestampMs: 0, rms: 0.7, low: 0.7, mid: 0.7, high: 0.7), receivedAtMs: 0)
        let reading = meter.step(nowMs: 0)
        XCTAssertEqual(reading.rules, [Double](repeating: 0, count: meter.ruleCount))
        XCTAssertFalse(reading.silent)
    }

    // MARK: - Sound

    func testSoundRaisesTheRowAndTheLevel() {
        var meter = WatchListenMeter()
        let reading = play(&meter, rms: 0.7, low: 0.7, mid: 0.7, high: 0.7, fromMs: 0, durationMs: 1_000)
        XCTAssertFalse(reading.silent)
        XCTAssertTrue(reading.rules.allSatisfy { $0 > 0.4 }, "every rule stands: \(reading.rules)")
        XCTAssertGreaterThan(reading.level, 0.4)
        // The fixed shape keeps the row uneven, never over 1.
        XCTAssertGreaterThan(Set(reading.rules.map { ($0 * 1000).rounded() }).count, 1)
        XCTAssertTrue(reading.rules.allSatisfy { $0 <= 1 })
    }

    func testTheLowBandStandsAtTheLeftAndTheHighBandAtTheRight() {
        var bass = WatchListenMeter()
        let b = play(&bass, rms: 0.7, low: 0.7, mid: 0.4, high: 0.2, fromMs: 0, durationMs: 1_000)
        XCTAssertGreaterThan(b.rules.first!, b.rules.last!)

        var hiss = WatchListenMeter()
        let h = play(&hiss, rms: 0.7, low: 0.2, mid: 0.4, high: 0.7, fromMs: 0, durationMs: 1_000)
        XCTAssertGreaterThan(h.rules.last!, h.rules.first!)
    }

    func testTheRowFollowsInsteadOfJumping() {
        var meter = WatchListenMeter()
        _ = meter.step(nowMs: 0)
        meter.push(WatchMeterFrame(timestampMs: 20, rms: 0.9, low: 0.9, mid: 0.9, high: 0.9), receivedAtMs: 20)
        let first = meter.step(nowMs: drawMs)
        XCTAssertTrue(first.rules.allSatisfy { $0 < 0.5 }, "one frame does not reach the top: \(first.rules)")
    }

    func testBrokenLevelsNeverLeaveTheReach() {
        var meter = WatchListenMeter()
        let reading = play(&meter, rms: .infinity, low: .infinity, mid: .nan, high: 5, fromMs: 0, durationMs: 500)
        for v in reading.rules + reading.peaks + [reading.level] {
            XCTAssertTrue(v.isFinite)
            XCTAssertGreaterThanOrEqual(v, 0)
            XCTAssertLessThanOrEqual(v, 1)
        }
    }

    // MARK: - Peaks

    func testPeaksHoldOverTheRuleAfterTheSoundDrops() {
        var meter = WatchListenMeter()
        play(&meter, rms: 0.7, low: 0.75, mid: 0.75, high: 0.75, fromMs: 0, durationMs: 800)
        let after = play(&meter, rms: 0.4, low: 0.4, mid: 0.4, high: 0.4, fromMs: 800, durationMs: 200)
        for i in 0..<meter.ruleCount {
            XCTAssertGreaterThanOrEqual(after.peaks[i], after.rules[i])
        }
        XCTAssertTrue(zip(after.peaks, after.rules).contains { $0 - $1 > 0.05 }, "a tick stands clear of its rule")
    }

    // MARK: - Silence

    func testARoomThatGoesQuietSettlesTheRow() {
        var meter = WatchListenMeter()
        play(&meter, rms: 0.7, low: 0.7, mid: 0.7, high: 0.7, fromMs: 0, durationMs: 1_000)
        // Under the silence line for less than the hold: not silent yet.
        let early = play(&meter, rms: 0, low: 0, mid: 0, high: 0, fromMs: 1_000, durationMs: 300)
        XCTAssertFalse(early.silent)
        let late = play(&meter, rms: 0, low: 0, mid: 0, high: 0, fromMs: 1_300, durationMs: 1_700)
        XCTAssertTrue(late.silent)
        XCTAssertTrue(late.rules.allSatisfy { $0 < 0.01 }, "\(late.rules)")
        XCTAssertLessThan(late.level, 0.01)
    }

    func testAQuietStartIsSilentAtOnce() {
        var meter = WatchListenMeter()
        let reading = play(&meter, rms: 0.005, low: 0.005, mid: 0.005, high: 0.005, fromMs: 0, durationMs: 200)
        XCTAssertTrue(reading.silent)
    }

    func testFramesThatStopCountAsSilence() {
        var meter = WatchListenMeter()
        play(&meter, rms: 0.7, low: 0.7, mid: 0.7, high: 0.7, fromMs: 0, durationMs: 1_000)
        XCTAssertFalse(meter.silent(nowMs: 1_000 + WatchMeterConstants.staleAfterMs))
        XCTAssertTrue(meter.silent(nowMs: 1_001 + WatchMeterConstants.staleAfterMs))
        let reading = drawOnly(&meter, fromMs: 1_000, durationMs: 2_000)
        XCTAssertTrue(reading.silent)
        XCTAssertTrue(reading.rules.allSatisfy { $0 < 0.01 })
    }

    func testResetStartsFromNothing() {
        var meter = WatchListenMeter()
        play(&meter, rms: 0.7, low: 0.7, mid: 0.7, high: 0.7, fromMs: 0, durationMs: 1_000)
        meter.reset()
        XCTAssertEqual(meter, WatchListenMeter())
        XCTAssertEqual(meter.step(nowMs: 5_000), .rest())
    }
}
