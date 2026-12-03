import XCTest
@testable import MusicageCore

// Mirrors "the stroke twin on heavy lines" in
// src/typesetting/__tests__/GlyphLayer.test.tsx and the stroke width's
// worklet in GlyphLayer.tsx (Expo repo). The Expo test checks that a heavy
// layer draws a stroke twin under each fill and a regular one does not;
// the drawing is the app's, so here the rule (which lines are heavy) and
// the width are tested.
final class HeavyStrokeTests: XCTestCase {
    func testHeavyMeansBoldOrGothicHeavy() {
        XCTAssertTrue(isHeavyFace(font: .gothicHeavy, weight: .regular))
        XCTAssertTrue(isHeavyFace(font: .mincho, weight: .bold))
        XCTAssertTrue(isHeavyFace(font: .gothic, weight: .bold))
        XCTAssertFalse(isHeavyFace(font: .mincho, weight: .regular))
        XCTAssertFalse(isHeavyFace(font: .gothic, weight: .light))
        XCTAssertFalse(isHeavyFace(font: .brush, weight: .regular))
    }

    func testWidthRidesThePulseAndTheLowBand() {
        XCTAssertEqual(heavyStrokeRatio, 0.02)
        XCTAssertEqual(heavyStrokeWidth(sizePx: 100, pulse: 1, low: 1, confidence: 0.9), 2, accuracy: 1e-12)
        XCTAssertEqual(heavyStrokeWidth(sizePx: 100, pulse: 0.5, low: 0.5, confidence: 0.9), 0.5, accuracy: 1e-12)
        XCTAssertEqual(heavyStrokeWidth(sizePx: 100, pulse: 0, low: 1, confidence: 0.9), 0)
        XCTAssertEqual(heavyStrokeWidth(sizePx: 100, pulse: 1, low: 0, confidence: 0.9), 0)
    }

    func testADoubtfulBeatQuartersTheWidth() {
        XCTAssertEqual(heavyStrokeWidth(sizePx: 100, pulse: 1, low: 1, confidence: 0.3), 0.5, accuracy: 1e-12)
        XCTAssertEqual(heavyStrokeWidth(sizePx: 100, pulse: 1, low: 1, confidence: 0.5), 2, accuracy: 1e-12)
    }

    func testWidthFollowsTheBeatPulseDecay() {
        let onset = 1000.0
        let atHead = heavyStrokeWidth(
            sizePx: 50, pulse: Motion.derivePulse(timeMs: onset, lastOnsetAtMs: onset), low: 1, confidence: 1
        )
        let later = heavyStrokeWidth(
            sizePx: 50, pulse: Motion.derivePulse(timeMs: onset + 200, lastOnsetAtMs: onset), low: 1, confidence: 1
        )
        XCTAssertEqual(atHead, 1, accuracy: 1e-12)
        XCTAssertLessThan(later, atHead)
        XCTAssertGreaterThan(later, 0)
    }
}
