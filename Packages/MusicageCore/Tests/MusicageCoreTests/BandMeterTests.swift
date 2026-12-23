import Foundation
import XCTest
@testable import MusicageCore

// Port of src/typesetting/__tests__/bandMeter.test.ts (Expo repo), the
// formula layer only. Unverified: this VM has no Swift toolchain; these run
// first on Codemagic.

final class BandMeterTests: XCTestCase {
    private let frameMs: Double = 1000.0 / 60.0
    private var travel: Double { MeterConstants.maxHeight - MeterConstants.baseHeight }

    /// Runs the follower over `targets`, one per frame of `dtMs`, from `start`.
    private func run(_ targets: [Double], dtMs: Double? = nil, start: Double = 0) -> [Double] {
        var out: [Double] = []
        var value = start
        for target in targets {
            value = meterFollow(current: value, target: target, dtMs: dtMs ?? frameMs)
            out.append(value)
        }
        return out
    }

    /// The largest frame-to-frame change of a full-shape rule, px.
    private func largestStepPx(_ readings: [Double], from: Double = 0) -> Double {
        var largest = 0.0
        var previous = meterRuleHeight(value: from, shape: 1)
        for r in readings {
            let h = meterRuleHeight(value: r, shape: 1)
            largest = max(largest, abs(h - previous))
            previous = h
        }
        return largest
    }

    func testConstants() {
        XCTAssertEqual(MeterConstants.ruleCount, 24)
        XCTAssertEqual(MeterConstants.ruleWidth, 2)
        XCTAssertEqual(MeterConstants.baseHeight, 3)
        XCTAssertEqual(MeterConstants.maxHeight, 36)
        XCTAssertEqual(MeterConstants.opacity, 0.7)
        XCTAssertEqual(MeterConstants.tauMs, 120)
        XCTAssertEqual(MeterConstants.boldRuleCount, 48)
        XCTAssertEqual(MeterConstants.peakHeight, 2)
    }

    func testBandAt() {
        XCTAssertEqual(meterBandAt(0, low: 0.2, mid: 0.5, high: 0.9), 0.2, accuracy: 1e-9)
        XCTAssertEqual(meterBandAt(0.5, low: 0.2, mid: 0.5, high: 0.9), 0.5, accuracy: 1e-9)
        XCTAssertEqual(meterBandAt(1, low: 0.2, mid: 0.5, high: 0.9), 0.9, accuracy: 1e-9)
        XCTAssertEqual(meterBandAt(0.25, low: 0.2, mid: 0.5, high: 0.9), 0.35, accuracy: 1e-9)
        XCTAssertEqual(meterBandAt(0.75, low: 0.2, mid: 0.5, high: 0.9), 0.7, accuracy: 1e-9)
        // A position outside the row reads as its nearest edge.
        XCTAssertEqual(meterBandAt(-1, low: 0.2, mid: 0.5, high: 0.9), 0.2, accuracy: 1e-9)
        XCTAssertEqual(meterBandAt(2, low: 0.2, mid: 0.5, high: 0.9), 0.9, accuracy: 1e-9)
    }

    func testShape() {
        let shapes = (0..<MeterConstants.ruleCount).map { meterShape(index: $0, count: MeterConstants.ruleCount) }
        for shape in shapes {
            XCTAssertGreaterThanOrEqual(shape, MeterConstants.shapeMin)
            XCTAssertLessThanOrEqual(shape, 1)
            XCTAssertTrue(shape.isFinite)
        }
        XCTAssertGreaterThan(Set(shapes.map { ($0 * 1e6).rounded() }).count, MeterConstants.ruleCount / 2)
        XCTAssertEqual(
            meterShape(index: 3, count: MeterConstants.ruleCount),
            meterShape(index: 3, count: MeterConstants.ruleCount)
        )
    }

    func testRuleHeight() {
        XCTAssertEqual(meterRuleHeight(value: 0, shape: 1), MeterConstants.baseHeight)
        XCTAssertEqual(meterRuleHeight(value: 0, shape: MeterConstants.shapeMin), MeterConstants.baseHeight)
        XCTAssertEqual(meterRuleHeight(value: 1, shape: 1), MeterConstants.maxHeight)
        XCTAssertEqual(
            meterRuleHeight(value: 1, shape: 0.5),
            MeterConstants.baseHeight + travel * 0.5,
            accuracy: 1e-9
        )
        XCTAssertEqual(meterRuleHeight(value: 2, shape: 1), MeterConstants.maxHeight)
        XCTAssertEqual(meterRuleHeight(value: -1, shape: 1), MeterConstants.baseHeight)
        for value in [1e9, Double.infinity, -Double.infinity, Double.nan, -1e9] as [Double] {
            let h = meterRuleHeight(value: value, shape: 1)
            XCTAssertTrue(h.isFinite)
            XCTAssertGreaterThanOrEqual(h, MeterConstants.baseHeight)
            XCTAssertLessThanOrEqual(h, MeterConstants.maxHeight)
        }
    }

    func testTarget() {
        XCTAssertEqual(
            meterTarget(band: earLevelFromDb(VizDiscipline.floorDb + VizDiscipline.spanDb / 2), silence: 0),
            0.5, accuracy: 1e-9
        )
        XCTAssertEqual(
            meterTarget(band: earLevelFromDb(-50), silence: 0),
            vizReading(band: earLevelFromDb(-50)),
            accuracy: 1e-9
        )
        XCTAssertEqual(meterTarget(band: 0.6, silence: 0, gain: VizDiscipline.gain), meterTarget(band: 0.6, silence: 0))
        XCTAssertEqual(
            meterTarget(band: earLevelFromDb(VizDiscipline.floorDb + VizDiscipline.spanDb + 1), silence: 0), 1
        )
        XCTAssertEqual(meterTarget(band: 7, silence: 0), 1)
        XCTAssertEqual(meterTarget(band: -3, silence: 0), 0)
        XCTAssertEqual(meterTarget(band: .nan, silence: 0), 0)
        XCTAssertEqual(meterTarget(band: .infinity, silence: 0), 1)
        // Silence wins over any band reading.
        XCTAssertEqual(meterTarget(band: 0.6, silence: 1), 0)
        XCTAssertEqual(meterTarget(band: 1, silence: 1), 0)
    }

    func testFollowFrameStep() {
        XCTAssertEqual(
            MeterConstants.frameStepPx,
            travel * (1 - exp(-frameMs / MeterConstants.tauMs)),
            accuracy: 1e-9
        )
        XCTAssertLessThan(MeterConstants.frameStepPx, travel * 0.15)
        let rise = run([Double](repeating: 1, count: 60))
        XCTAssertEqual(largestStepPx(rise), MeterConstants.frameStepPx, accuracy: 1e-6)
        let fall = run([Double](repeating: 0, count: 60), start: 1)
        XCTAssertEqual(largestStepPx(fall, from: 1), MeterConstants.frameStepPx, accuracy: 1e-6)
    }

    func testFollowStrobeShimmers() {
        let strobe = run((0..<240).map { $0 % 2 == 0 ? 1.0 : 0.0 })
        let settled = Array(strobe.dropFirst(120))
        XCTAssertLessThan(largestStepPx(Array(settled.dropFirst()), from: settled[0]), 3)
        for r in settled {
            XCTAssertGreaterThan(r, 0.4)
            XCTAssertLessThan(r, 0.6)
        }
    }

    func testFollowLateFrameAndBrokenValues() {
        let late = meterFollow(current: 0, target: 1, dtMs: 1000)
        XCTAssertEqual(late, 1 - exp(-MeterConstants.maxDtMs / MeterConstants.tauMs), accuracy: 1e-9)
        XCTAssertLessThan(meterRuleHeight(value: late, shape: 1) - MeterConstants.baseHeight, travel * 0.35)
        XCTAssertGreaterThan(meterFollow(current: .nan, target: 0.5, dtMs: frameMs), 0)
        XCTAssertTrue(meterFollow(current: .infinity, target: 0, dtMs: frameMs).isFinite)
        XCTAssertTrue(meterFollow(current: 0.2, target: .nan, dtMs: frameMs).isFinite)
        XCTAssertEqual(meterFollow(current: 0.3, target: 1, dtMs: 0), 0.3)
        XCTAssertEqual(meterFollow(current: 0.3, target: 1, dtMs: -5), 0.3)
    }

    func testFollowFallsToBaseInSilence() {
        let quiet = [Double](repeating: meterTarget(band: 1, silence: 1), count: 36) // 600 ms
        let fall = run(quiet, start: 1)
        XCTAssertLessThan(meterRuleHeight(value: fall.last!, shape: 1) - MeterConstants.baseHeight, 0.5)
        let after = run([Double](repeating: meterTarget(band: 0.8, silence: 1), count: 60), start: fall.last!)
        XCTAssertLessThan(largestStepPx(after, from: fall.last!), 0.5)
    }

    func testRuleX() {
        XCTAssertEqual(meterRuleX(index: 0, count: 24, x: 24, width: 342), 24)
        XCTAssertEqual(
            meterRuleX(index: 23, count: 24, x: 24, width: 342),
            24 + 342 - MeterConstants.ruleWidth,
            accuracy: 1e-9
        )
        let pitch = meterRuleX(index: 1, count: 24, x: 24, width: 342) - meterRuleX(index: 0, count: 24, x: 24, width: 342)
        XCTAssertEqual(
            meterRuleX(index: 2, count: 24, x: 24, width: 342) - meterRuleX(index: 1, count: 24, x: 24, width: 342),
            pitch, accuracy: 1e-9
        )
        XCTAssertEqual(meterRuleX(index: 0, count: 1, x: 24, width: 342), 24)
    }

    func testRuleCount() {
        XCTAssertEqual(meterRuleCount(.bars), MeterConstants.ruleCount)
        XCTAssertEqual(meterRuleCount(.barsBold), MeterConstants.boldRuleCount)
    }

    func testPeakFollow() {
        XCTAssertEqual(meterPeakFollow(peak: 0.2, value: 0.8, dtMs: frameMs), 0.8)
        var peak = 1.0
        var elapsed = 0.0
        while peak > 0 && elapsed < 2000 {
            peak = meterPeakFollow(peak: peak, value: 0, dtMs: frameMs)
            elapsed += frameMs
        }
        XCTAssertEqual(elapsed, MeterConstants.peakFallMs, accuracy: 50)
        // Never below the rule it marks.
        XCTAssertEqual(meterPeakFollow(peak: 0.9, value: 0.85, dtMs: 500), 0.85)
        // A late frame counts as METER_MAX_DT_MS for the peak too.
        XCTAssertEqual(
            meterPeakFollow(peak: 1, value: 0, dtMs: 1000),
            1 - MeterConstants.maxDtMs / MeterConstants.peakFallMs,
            accuracy: 1e-9
        )
        for v in [Double.nan, Double.infinity, -Double.infinity, 7, -3] as [Double] {
            let p = meterPeakFollow(peak: v, value: v, dtMs: frameMs)
            XCTAssertGreaterThanOrEqual(p, -1.0 / 30.0)
            XCTAssertLessThanOrEqual(p, 1)
        }
    }

    func testPeakTop() {
        let baseline = 700.0
        XCTAssertEqual(
            meterPeakTop(peak: 0, baseline: baseline),
            baseline - MeterConstants.baseHeight - 1 - MeterConstants.peakHeight
        )
        for peak in [0.9, 1.0, 5.0, Double.infinity] {
            XCTAssertGreaterThanOrEqual(meterPeakTop(peak: peak, baseline: baseline), baseline - MeterConstants.maxHeight)
        }
    }

    func testKick() {
        let lit = (0..<MeterConstants.boldRuleCount).map { meterKickSide(index: $0, count: MeterConstants.boldRuleCount) }
        XCTAssertTrue(lit[0])
        XCTAssertFalse(lit[lit.count - 1])
        XCTAssertLessThanOrEqual(
            Double(lit.filter { $0 }.count) / Double(MeterConstants.boldRuleCount),
            MeterConstants.kickSide + 0.02
        )
        XCTAssertEqual(meterKickFlash(pulse: 1, low: 1, silence: 0), 1)
        XCTAssertEqual(meterKickFlash(pulse: 1, low: 0.25, silence: 0), 0.5, accuracy: 1e-9)
        XCTAssertEqual(meterKickFlash(pulse: 0, low: 1, silence: 0), 0)
        XCTAssertEqual(meterKickFlash(pulse: 1, low: 1, silence: 1), 0)
        XCTAssertEqual(meterKickFlash(pulse: .nan, low: .nan, silence: 0), 0)
    }
}

final class PatternReadingTests: XCTestCase {
    private func plainSummary() -> AcousticSummary {
        AcousticSummary(
            bpm: 110, bpmSpread: 0.05, tempoCoverage: 1, confidence: 0.45,
            energy: earLevelFromDb(-52), low: earLevelFromDb(-55),
            mid: earLevelFromDb(-55), high: earLevelFromDb(-67)
        )
    }

    func testNoReadingYet() {
        XCTAssertEqual(patternReadingLines(nil), ["曲の確定後、音を 8 秒聴くと表示します"])
    }

    func testRecalledReading() {
        let lines = patternReadingLines(PatternReading(key: .ring, version: PatternRules.version, summary: nil))
        XCTAssertEqual(lines, [
            "ring · 規則 v\(PatternRules.version) · 記憶から",
            "記憶から出したキーなので、観測値はありません",
        ])
    }

    func testObservedReading() {
        let lines = patternReadingLines(PatternReading(key: .ring, version: PatternRules.version, summary: plainSummary()))
        XCTAssertEqual(lines, [
            "ring · 規則 v\(PatternRules.version) · 観測",
            "テンポ 110 BPM（ばらつき 0.050、拍あり 100%）→ 中",
            "エネルギー 0.58（-52 dBFS）→ 中",
            "帯域 低 -55 / 中 -55 / 高 -67 dBFS（低−中 +0、高−中 −12 dB）→ 均等",
            "拍の安定度 0.45 → 中",
        ])
    }

    func testStaleVersionIsMarked() {
        let lines = patternReadingLines(PatternReading(key: .wave, version: 1, summary: nil))
        XCTAssertEqual(lines.first, "wave · 規則 v1（現在 v\(PatternRules.version)） · 記憶から")
    }
}
