import Foundation
import XCTest
@testable import MusicageCore

// Ported from src/typesetting/__tests__/motion.test.ts (Expo repo, commit 63e4e68):
// the print / fade / pulse cases only, with the same expected values.
// `base` there is entrance cut, hold still, glyphCount 5, feel 1, confidence 1.
final class MotionTests: XCTestCase {
    private func at(_ configure: (inout MotionInput) -> Void) -> GlyphTransform {
        var input = MotionInput()
        configure(&input)
        return Motion.glyphTransform(input)
    }

    /// withPhase(phase, timeMs) in the TS test: phase on a 1000 ms grid.
    private func withPhase(_ phase: Double, timeMs: Double = 10_000) -> (inout MotionInput) -> Void {
        { input in
            input.timeMs = timeMs
            input.periodMs = 1000
            input.nextBeatAtMs = timeMs + (1 - phase) * 1000
        }
    }

    /// withOnset(timeMs) in the TS test: a fresh onset exactly at `timeMs`.
    private func withOnset(_ timeMs: Double = 10_000) -> (inout MotionInput) -> Void {
        { input in
            input.timeMs = timeMs
            input.lastOnsetAtMs = timeMs
        }
    }

    func testCutIsIdentity() {
        XCTAssertEqual(Motion.glyphTransform(MotionInput()), .identity)
    }

    func testPrintPressesGlyphsOnOneAfterAnother() {
        func p(_ glyphIndex: Int, _ elapsedMs: Double) -> GlyphTransform {
            at { $0.entrance = .print; $0.glyphIndex = glyphIndex; $0.glyphCount = 5; $0.elapsedMs = elapsedMs }
        }
        XCTAssertEqual(p(0, 0).opacity, 0)
        XCTAssertEqual(p(0, 0).scale, 1.12, accuracy: 1e-10)
        XCTAssertEqual(p(2, 139).opacity, 0)
        XCTAssertEqual(p(2, 220).opacity, 0.5, accuracy: 1e-10)
        XCTAssertGreaterThan(p(2, 220).scale, 1)
        XCTAssertLessThan(p(2, 220).scale, 1.12)
        XCTAssertEqual(p(2, 300), .identity)
        for ms in stride(from: 0.0, through: 600.0, by: 10.0) {
            let t = p(3, ms)
            XCTAssertGreaterThanOrEqual(t.scale, 1)
            XCTAssertEqual(t.dx, 0)
            XCTAssertEqual(t.dy, 0)
            XCTAssertEqual(t.rotateDeg, 0)
        }
    }

    func testPrintSpreadsLongLineOverAtMost900ms() {
        for glyphCount in [5, 13, 30, 60] {
            XCTAssertLessThanOrEqual(Motion.entranceDurationMs(.print, glyphCount: glyphCount) - 160, 900 + 1e-9)
            let last = at { $0.entrance = .print; $0.glyphIndex = glyphCount - 1; $0.glyphCount = glyphCount; $0.elapsedMs = 900 + 160 + 1 }
            XCTAssertEqual(last, .identity)
        }
        XCTAssertEqual(Motion.entranceDurationMs(.print, glyphCount: 5), 4 * 70 + 160)
    }

    func testFadeEndsOnIdentity() {
        XCTAssertEqual(at { $0.entrance = .fade; $0.elapsedMs = 300 }, .identity)
    }

    func testPulseScalesAtOnset() {
        XCTAssertEqual(at { $0.hold = .pulse; withOnset()(&$0) }.scale, 1.06, accuracy: 1e-10)
        XCTAssertEqual(at { $0.hold = .pulse; withOnset()(&$0); $0.low = 1 }.scale, 1.12, accuracy: 1e-10)
        XCTAssertEqual(at { $0.hold = .pulse; withOnset()(&$0); $0.feel = 1.6 }.scale, 1.096, accuracy: 1e-10)
    }

    func testPulseDecays() {
        let t = at { $0.hold = .pulse; $0.timeMs = 10_120; $0.lastOnsetAtMs = 10_000 }
        XCTAssertEqual(t.scale, 1 + 0.06 * exp(-1), accuracy: 1e-10)
    }

    func testEmphasizedGets1_6x() {
        XCTAssertEqual(at { $0.hold = .pulse; withOnset()(&$0); $0.emphasized = true }.scale, 1 + 0.06 * 1.6, accuracy: 1e-10)
    }

    func testFeelCoefficient() {
        XCTAssertEqual(Motion.tempoFeelFactor, ["still": 0.5, "sway": 1.0, "march": 1.3, "drive": 1.6])
        func lift(_ feel: Double) -> Double { at { $0.hold = .pulse; withOnset()(&$0); $0.feel = feel }.scale - 1 }
        XCTAssertEqual(lift(0.5), 0.03, accuracy: 1e-10)
        XCTAssertEqual(lift(1.6), 0.096, accuracy: 1e-10)
    }

    func testAnticipation() {
        XCTAssertEqual(at { $0.hold = .pulse; withPhase(0.925)(&$0) }.scale, 0.98, accuracy: 1e-10)
        XCTAssertEqual(at { $0.hold = .pulse; withPhase(0.5)(&$0) }.scale, 1)
        XCTAssertEqual(at { $0.hold = .pulse; withPhase(0.85)(&$0) }.scale, 1)
    }

    func testSilentRoomStandsStill() {
        XCTAssertEqual(at { $0.hold = .pulse; withPhase(0.925)(&$0); $0.silent = true }, .identity)
        XCTAssertEqual(at { $0.hold = .pulse; withOnset()(&$0); $0.silent = true }, .identity)
        for phase in stride(from: 0.0, to: 1.0, by: 0.05) {
            XCTAssertEqual(at { $0.hold = .pulse; withPhase(phase)(&$0); $0.silent = true }.scale, 1)
        }
    }

    func testHoldWaitsForEntrance() {
        XCTAssertEqual(at { $0.entrance = .fade; $0.elapsedMs = 100; $0.hold = .pulse; withOnset(100)(&$0) }.scale, 1)
        XCTAssertEqual(at { $0.entrance = .fade; $0.elapsedMs = 300; $0.hold = .pulse; withOnset(300)(&$0) }.scale, 1.06, accuracy: 1e-10)
    }

    // MARK: - drop / rise / slide entrances and exits (ported with the same values)

    func testDropStartsAboveAndSettles() {
        let t0 = at { $0.entrance = .drop; $0.elapsedMs = 0 }
        XCTAssertEqual(t0.dy, -40)
        XCTAssertEqual(t0.opacity, 0)
        XCTAssertEqual(at { $0.entrance = .drop; $0.elapsedMs = 420 }, .identity)
        XCTAssertEqual(at { $0.entrance = .drop; $0.elapsedMs = 5000 }, .identity)
    }

    func testRiseStartsBelow() {
        let t0 = at { $0.entrance = .rise; $0.elapsedMs = 0 }
        XCTAssertEqual(t0.dy, 24)
        XCTAssertEqual(t0.opacity, 0)
        XCTAssertEqual(at { $0.entrance = .rise; $0.elapsedMs = 420 }, .identity)
    }

    func testSlideComesFromTheLeft() {
        func s(_ glyphIndex: Int, _ elapsedMs: Double, glyphCount: Int = 5) -> GlyphTransform {
            at { $0.entrance = .slide; $0.glyphIndex = glyphIndex; $0.glyphCount = glyphCount; $0.elapsedMs = elapsedMs }
        }
        XCTAssertEqual(s(0, 0), GlyphTransform(dx: -56, dy: 0, scale: 1, opacity: 0, rotateDeg: 0))
        XCTAssertEqual(s(2, 59).dx, -56)
        var previous = -Double.infinity
        for ms in stride(from: 0.0, through: 500.0, by: 10.0) {
            let dx = s(1, ms).dx
            XCTAssertLessThanOrEqual(dx, 0)
            XCTAssertGreaterThanOrEqual(dx, previous)
            previous = dx
        }
        XCTAssertEqual(s(4, 4 * 30 + 360), .identity)
        XCTAssertLessThanOrEqual(Motion.entranceDurationMs(.slide, glyphCount: 60) - 360, 600 + 1e-9)
    }

    func testExitKindIsDerivedFromEntrance() {
        XCTAssertEqual(Motion.exitForEntrance(.drop), .fall)
        XCTAssertEqual(Motion.exitForEntrance(.rise), .rise)
        XCTAssertEqual(Motion.exitForEntrance(.print), .trace)
        XCTAssertEqual(Motion.exitForEntrance(.fade), .fade)
        XCTAssertEqual(Motion.exitForEntrance(.cut), .cut)
        XCTAssertEqual(Motion.exitForEntrance(.slide), .slide)
    }

    func testCutExitsInstantly() {
        XCTAssertEqual(Motion.exitDurationMs(.cut, glyphCount: 5, periodMs: 1000), 0)
        XCTAssertEqual(at { $0.entrance = .cut; $0.exiting = true; $0.elapsedMs = 0 }.opacity, 0)
    }

    func testDropLineFallsAndSlideLineSlidesOff() {
        let fall = at { $0.entrance = .drop; $0.exiting = true; $0.elapsedMs = 160; $0.periodMs = 1000 }
        XCTAssertEqual(fall.dy, 15, accuracy: 1e-10)
        XCTAssertEqual(fall.opacity, 0.5, accuracy: 1e-10)
        XCTAssertEqual(at { $0.entrance = .drop; $0.exiting = true; $0.elapsedMs = 320; $0.periodMs = 1000 }.opacity, 0)

        let slide = at { $0.entrance = .slide; $0.exiting = true; $0.elapsedMs = 160; $0.periodMs = 1000 }
        XCTAssertEqual(slide.dx, 12, accuracy: 1e-10)
        XCTAssertEqual(slide.dy, 0)
        XCTAssertEqual(slide.opacity, 0.5, accuracy: 1e-10)
        XCTAssertEqual(at { $0.entrance = .slide; $0.exiting = true; $0.elapsedMs = 320; $0.periodMs = 1000 }.opacity, 0)
    }

    func testPrintLineErasesFromTheTail() {
        func o(_ glyphIndex: Int, _ elapsedMs: Double) -> Double {
            at { $0.entrance = .print; $0.exiting = true; $0.elapsedMs = elapsedMs; $0.glyphIndex = glyphIndex; $0.glyphCount = 5 }.opacity
        }
        XCTAssertLessThan(o(4, 100), 1)
        XCTAssertEqual(o(0, 100), 1)
        let total = Motion.exitDurationMs(.print, glyphCount: 5, periodMs: 0)
        XCTAssertEqual(total, 110 + 45 * 4)
        XCTAssertEqual(o(0, total), 0)
    }

    func testExitWaitsForNegativeElapsed() {
        XCTAssertEqual(at { $0.entrance = .fade; $0.exiting = true; $0.elapsedMs = -50 }, .identity)
    }

    func testLowConfidenceQuartersTheBeat() {
        XCTAssertEqual(at { $0.hold = .pulse; withOnset()(&$0); $0.confidence = 0.4 }.scale, 1.015, accuracy: 1e-10)
        XCTAssertEqual(at { $0.hold = .pulse; withOnset()(&$0); $0.confidence = 0.5 }.scale, 1.06, accuracy: 1e-10)
        XCTAssertEqual(at { $0.hold = .pulse; withPhase(0.925)(&$0); $0.confidence = 0.4 }.scale, 0.995, accuracy: 1e-10)
    }
}
