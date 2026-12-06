import Foundation
import XCTest
@testable import MusicageCore

// Port of src/typesetting/__tests__/bandMeter.test.ts (Expo repo), the
// "bars-bold, finished: the tick leaves its rule (build 15b step 2)" cases
// (Expo 35e31dd / 2b9a2cb, design spec §9.1 "罫バー強化版の仕上げ") not yet in
// BandMeterTests / NameplateMeterTests: the hold, the held time, the row's
// peak table, the cap's position, and `bars-bold` told from `bars` in
// numbers. The nameplate clearance case is in NameplateMeterTests.
// Unverified: this VM has no Swift toolchain; these run first on Codemagic.

final class BarsBoldTests: XCTestCase {
    private let frameMs: Double = 1000.0 / 60.0
    private var travel: Double { MeterConstants.maxHeight - MeterConstants.baseHeight }

    /// One peak's table [peak, heldMs] run over `reaches`, one per frame.
    private func runPeak(_ reaches: [Double], start: [Double] = [0, 0], dtMs: Double? = nil) -> [[Double]] {
        var out: [[Double]] = []
        var table = start
        for reach in reaches {
            table = meterPeaksFrame(
                table, count: 1, low: reach, mid: reach, high: reach, shapes: [1], dtMs: dtMs ?? frameMs
            ) ?? table
            out.append(table)
        }
        return out
    }

    /// Frames in `ms` at 60 fps, rounded.
    private func frames(_ ms: Double) -> Int {
        Int((ms / frameMs).rounded())
    }

    func testTheNumbersA300msHoldACap1pxPastTheRuleOnEachSide() {
        XCTAssertEqual(MeterConstants.peakHoldMs, 300)
        XCTAssertEqual(MeterConstants.peakOverhang, 1)
        XCTAssertEqual(meterPeakWidth(), MeterConstants.ruleWidth + 2)
        XCTAssertEqual(meterPeakWidth(4), 6)
    }

    func testAPeakPushedUpHoldsThenFallsAtTheOldRateNeverUnderItsRule() {
        // The rule drops from 0.8 to 0.2 at once.
        let run = runPeak([Double](repeating: 0.2, count: frames(1200)), start: [0.8, 0])
        // Held: still at 0.8 just before the hold is over.
        XCTAssertEqual(run[frames(280) - 1][0], 0.8)
        // Falling after it: the full reach per METER_PEAK_FALL_MS.
        let a = run[frames(400)][0]
        let b = run[frames(500)][0]
        XCTAssertLessThan(a, 0.8)
        XCTAssertEqual(
            (a - b) / Double(frames(500) - frames(400)),
            frameMs / MeterConstants.peakFallMs,
            accuracy: 0.5e-9
        )
        // It lands on the rule (0.6 of the reach falls in 360 ms after the hold) and stays.
        XCTAssertEqual(run[frames(300 + 360 + 60)][0], 0.2)
        XCTAssertEqual(run[run.count - 1][0], 0.2)
        for entry in run { XCTAssertGreaterThanOrEqual(entry[0], 0.2) }
    }

    func testARuleThatComesBackUpTakesItsPeakAtOnceAndTheHoldStartsOver() throws {
        let down = try XCTUnwrap(runPeak([Double](repeating: 0.2, count: frames(200)), start: [0.8, 0]).last)
        XCTAssertEqual(down[0], 0.8)
        XCTAssertGreaterThan(down[1], 150)
        let up = try XCTUnwrap(
            meterPeaksFrame(down, count: 1, low: 0.9, mid: 0.9, high: 0.9, shapes: [1], dtMs: frameMs)
        )
        XCTAssertEqual(up, [0.9, 0])
        // Dropped again: held a full 300 ms from here.
        let again = try XCTUnwrap(runPeak([Double](repeating: 0.1, count: frames(280)), start: up).last)
        XCTAssertEqual(again[0], 0.9)
    }

    func testTheHeldTimeAndTheFallIsTheTimePastTheHold() {
        XCTAssertEqual(meterPeakHeld(heldMs: 120, peak: 0.5, value: 0.5, dtMs: frameMs), 0)
        XCTAssertEqual(meterPeakHeld(heldMs: 120, peak: 0.5, value: 0.7, dtMs: frameMs), 0)
        XCTAssertEqual(meterPeakHeld(heldMs: 120, peak: 0.5, value: 0.2, dtMs: 10), 130)
        XCTAssertEqual(meterPeakHeld(heldMs: 120, peak: 0.5, value: 0.2, dtMs: 5000), 120 + MeterConstants.maxDtMs)
        XCTAssertEqual(
            meterPeakHeld(heldMs: 10_000, peak: 0.5, value: 0.2, dtMs: frameMs),
            MeterConstants.peakHoldMs + MeterConstants.maxDtMs
        )
        // Spelled out: `-.infinity` beside integer literals is ambiguous to
        // the type checker (BRIEF13's compile failure at this line).
        let brokenValues: [Double] = [Double.nan, -5, -Double.infinity]
        for broken in brokenValues {
            XCTAssertEqual(meterPeakHeld(heldMs: broken, peak: 0.5, value: 0.2, dtMs: 10), 10)
        }
        XCTAssertEqual(meterPeakHeld(heldMs: 120, peak: 0.5, value: 0.2, dtMs: .nan), 120)
        XCTAssertEqual(meterPeakFallDt(heldMs: 200, dtMs: frameMs), 0)
        XCTAssertEqual(meterPeakFallDt(heldMs: 300, dtMs: frameMs), 0)
        XCTAssertEqual(meterPeakFallDt(heldMs: 310, dtMs: frameMs), 10, accuracy: 0.5e-9)
        XCTAssertEqual(meterPeakFallDt(heldMs: 340, dtMs: frameMs), frameMs, accuracy: 0.5e-9)
        XCTAssertEqual(meterPeakFallDt(heldMs: 350, dtMs: 5000), MeterConstants.maxDtMs)
        XCTAssertEqual(meterPeakFallDt(heldMs: .nan, dtMs: frameMs), 0)
    }

    func testTheRowsTablePeaksThenHeldTimesNilWhenNothingChanged() throws {
        let count = 4
        let shapes: [Double] = [1, 0.8, 0.9, 1]
        let zeros = [Double](repeating: 0, count: count * 2)
        // Nothing sounds, nothing was up: no change.
        XCTAssertNil(meterPeaksFrame(zeros, count: count, low: 0, mid: 0, high: 0, shapes: shapes, dtMs: frameMs))
        // A reading lifts every peak to its rule's reach (band × shape).
        let up = try XCTUnwrap(
            meterPeaksFrame(zeros, count: count, low: 0.5, mid: 0.5, high: 0.5, shapes: shapes, dtMs: frameMs)
        )
        XCTAssertEqual(up.count, count * 2)
        XCTAssertEqual(Array(up[0..<count]), [0.5, 0.4, 0.45, 0.5])
        XCTAssertEqual(Array(up[count...]), [0, 0, 0, 0])
        // The same reading again: on its rule, nothing to write.
        XCTAssertNil(meterPeaksFrame(up, count: count, low: 0.5, mid: 0.5, high: 0.5, shapes: shapes, dtMs: frameMs))
        // Silence: the peaks hold (the held times count: a change), fall, land, and then nothing is written.
        var table = up
        var writes = 0
        var lastWriteAt = -1
        for i in 0..<frames(2000) {
            if let next = meterPeaksFrame(table, count: count, low: 0, mid: 0, high: 0, shapes: shapes, dtMs: frameMs) {
                table = next
                writes += 1
                lastWriteAt = i
            }
        }
        XCTAssertGreaterThan(writes, 0)
        XCTAssertEqual(Array(table[0..<count]), [0, 0, 0, 0])
        XCTAssertEqual(Array(table[count...]), [0, 0, 0, 0])
        // Hold 300 + fall 0.5 × 600 = 600 ms, and a frame to clear the held time.
        XCTAssertLessThan(lastWriteAt, frames(700))
        // A table of another length (the row's count changed) is rebuilt.
        XCTAssertEqual(
            meterPeaksFrame([0, 0], count: count, low: 0, mid: 0, high: 0, shapes: shapes, dtMs: frameMs)?.count,
            count * 2
        )
    }

    func testNoTimeNoChangeALateFrameIsOneCappedFrameBrokenEntriesComeOutClean() throws {
        let held: [Double] = [0.8, 100]
        XCTAssertNil(meterPeaksFrame(held, count: 1, low: 0.2, mid: 0.2, high: 0.2, shapes: [1], dtMs: 0))
        XCTAssertNil(meterPeaksFrame(held, count: 1, low: 0.2, mid: 0.2, high: 0.2, shapes: [1], dtMs: .nan))
        XCTAssertEqual(
            meterPeaksFrame(held, count: 1, low: 0.2, mid: 0.2, high: 0.2, shapes: [1], dtMs: 5000),
            meterPeaksFrame(held, count: 1, low: 0.2, mid: 0.2, high: 0.2, shapes: [1], dtMs: MeterConstants.maxDtMs)
        )
        let clean = try XCTUnwrap(
            meterPeaksFrame([.nan, .nan], count: 1, low: 0.3, mid: 0.3, high: 0.3, shapes: [1], dtMs: frameMs)
        )
        XCTAssertEqual(clean, [0.3, 0])
        let extremes: [Double] = [Double.infinity, -Double.infinity, 7, -3]
        for v in extremes {
            let out = try XCTUnwrap(
                meterPeaksFrame([v, v], count: 1, low: 0.3, mid: 0.3, high: 0.3, shapes: [1], dtMs: frameMs)
            )
            XCTAssertGreaterThanOrEqual(out[0], 0.3)
            XCTAssertLessThanOrEqual(out[0], 1)
            XCTAssertGreaterThanOrEqual(out[1], 0)
            XCTAssertLessThanOrEqual(out[1], MeterConstants.peakHoldMs + MeterConstants.maxDtMs)
        }
    }

    func testTheCapIsCentredOnItsRuleAndStaysInTheRowAtBothEnds() {
        let x = 24.0
        let width = 342.0
        let count = MeterConstants.boldRuleCount
        for i in 0..<count {
            let ruleX = meterRuleX(index: i, count: count, x: x, width: width)
            let tickX = meterPeakX(ruleX: ruleX, x: x, width: width)
            XCTAssertGreaterThanOrEqual(tickX, x)
            XCTAssertLessThanOrEqual(tickX + meterPeakWidth(), x + width + 1e-9)
            if i > 0 && i < count - 1 {
                XCTAssertEqual(tickX, ruleX - MeterConstants.peakOverhang, accuracy: 0.5e-9)
            }
        }
        XCTAssertEqual(meterPeakX(ruleX: meterRuleX(index: 0, count: count, x: x, width: width), x: x, width: width), x)
        XCTAssertEqual(
            meterPeakX(ruleX: meterRuleX(index: count - 1, count: count, x: x, width: width), x: x, width: width),
            x + width - meterPeakWidth(),
            accuracy: 0.5e-9
        )
        // Neighbouring caps do not touch: the pitch (about 7 px) is wider than a cap (4 px).
        let pitch = meterRuleX(index: 1, count: count, x: x, width: width)
            - meterRuleX(index: 0, count: count, x: x, width: width)
        XCTAssertGreaterThan(pitch, meterPeakWidth() + 2)
        // A row too narrow for a cap keeps it at the row's left edge.
        XCTAssertEqual(meterPeakX(ruleX: 5, x: 5, width: 3), 5)
    }

    // MARK: - Told from `bars`, in numbers
    // A band falling by 9 dB (0.3 of the 30 dB travel) and by 6 dB (0.2):
    // ordinary music between two hits.

    func testAsFirstBuiltNoHoldTheTickRodeOnItsRule() {
        let nine = meterPeakClearance(from: 0.6, to: 0.3, holdMs: 0)
        XCTAssertLessThan(nine.maxGapPx, 1)
        XCTAssertEqual(nine.visibleMs, 0)
        let six = meterPeakClearance(from: 0.5, to: 0.3, holdMs: 0)
        XCTAssertLessThan(six.maxGapPx, 0.05)
        XCTAssertEqual(six.visibleMs, 0)
    }

    func testNowAbout9pxClearForOverAThirdOfASecondAfterA9dBDrop6pxAfter6dB() {
        let nine = meterPeakClearance(from: 0.6, to: 0.3)
        XCTAssertGreaterThan(nine.maxGapPx, 8)
        XCTAssertLessThan(nine.maxGapPx, 0.3 * travel + 1e-9)
        XCTAssertGreaterThan(nine.visibleMs, 330)
        XCTAssertLessThan(nine.visibleMs, 450)
        let six = meterPeakClearance(from: 0.5, to: 0.3)
        XCTAssertGreaterThan(six.maxGapPx, 5.5)
        XCTAssertGreaterThan(six.visibleMs, 250)
        // At least ten times the gap the first build gave.
        XCTAssertGreaterThan(nine.maxGapPx, 10 * meterPeakClearance(from: 0.6, to: 0.3, holdMs: 0).maxGapPx)
    }

    func testTheStillPictureDiffersTwiceTheRulesAtHalfThePitchEachWithACapTwiceItsWidth() {
        let x = 24.0
        let width = 342.0
        let barsPitch = meterRuleX(index: 1, count: MeterConstants.ruleCount, x: x, width: width) - x
        let boldPitch = meterRuleX(index: 1, count: MeterConstants.boldRuleCount, x: x, width: width) - x
        XCTAssertEqual(MeterConstants.boldRuleCount, MeterConstants.ruleCount * 2)
        XCTAssertGreaterThan(barsPitch / boldPitch, 2)
        XCTAssertEqual(meterPeakWidth() / MeterConstants.ruleWidth, 2)
        // `bars` has nothing over its rules: the ticks are ink it does not have.
        let ticks = meterBudget(.barsBold).steadyInk - 2 * meterBudget(.bars).steadyInk
        XCTAssertEqual(
            ticks,
            Double(MeterConstants.boldRuleCount) * meterPeakWidth() * MeterConstants.peakHeight * MeterConstants.opacity,
            accuracy: 0.5e-6
        )
    }
}
