import Foundation
import XCTest
@testable import MusicageCore

// The stage's display rules (StageDisplay.swift): burn-in drift, the
// textures' wrapped time, and what reduced motion switches off.
final class StageDisplayTests: XCTestCase {
    func testDriftConstantsAreTheExpoValues() {
        XCTAssertEqual(driftRadiusPx, 8)
        XCTAssertEqual(driftPeriodXSeconds, 73)
        XCTAssertEqual(driftPeriodYSeconds, 113)
    }

    func testDriftStartsAtRest() {
        XCTAssertEqual(burnInDrift(timeSeconds: 0, reducedMotion: false), .zero)
    }

    func testDriftReachesItsRadiusAtAQuarterCycle() {
        let x = burnInDrift(timeSeconds: 73.0 / 4, reducedMotion: false).x
        let y = burnInDrift(timeSeconds: 113.0 / 4, reducedMotion: false).y
        XCTAssertEqual(x, 8, accuracy: 1e-9)
        XCTAssertEqual(y, 8, accuracy: 1e-9)
    }

    func testDriftNeverLeavesItsRadius() {
        var t = 0.0
        while t < 20_000 {
            let drift = burnInDrift(timeSeconds: t, reducedMotion: false)
            XCTAssertLessThanOrEqual(abs(drift.x), 8 + 1e-9)
            XCTAssertLessThanOrEqual(abs(drift.y), 8 + 1e-9)
            t += 7.3
        }
    }

    func testDriftIsAFunctionOfTheTimeAlone() {
        XCTAssertEqual(
            burnInDrift(timeSeconds: 1_234.5, reducedMotion: false),
            burnInDrift(timeSeconds: 1_234.5, reducedMotion: false)
        )
    }

    func testDriftRestsUnderReducedMotion() {
        XCTAssertEqual(burnInDrift(timeSeconds: 18.25, reducedMotion: true), .zero)
        XCTAssertEqual(burnInDrift(timeSeconds: 9_999, reducedMotion: true), .zero)
    }

    func testTextureTimeIsSeconds() {
        XCTAssertEqual(textureTimeSeconds(nowMs: 12_500, reducedMotion: false), 12.5, accuracy: 1e-9)
    }

    func testTextureTimeWrapsEveryHour() {
        XCTAssertEqual(textureTimeWrapSeconds, 3_600)
        XCTAssertEqual(textureTimeSeconds(nowMs: 3_600_000, reducedMotion: false), 0, accuracy: 1e-9)
        XCTAssertEqual(textureTimeSeconds(nowMs: 3_601_250, reducedMotion: false), 1.25, accuracy: 1e-9)
        // Days of uptime stay inside the hour.
        let late = textureTimeSeconds(nowMs: 400_000_000_123, reducedMotion: false)
        XCTAssertGreaterThanOrEqual(late, 0)
        XCTAssertLessThan(late, 3_600)
    }

    func testTextureTimeIsHeldUnderReducedMotion() {
        XCTAssertEqual(textureTimeSeconds(nowMs: 12_500, reducedMotion: true), 0)
        XCTAssertEqual(textureTimeSeconds(nowMs: 9_000_000, reducedMotion: true), 0)
    }

    func testReducedMotionLampIsTheLampsOpenFloor() {
        XCTAssertEqual(reducedMotionLamp, 0.3)
        // The same opening the lamp heads for with sound at zero energy.
        XCTAssertEqual(SurfaceModel.lampTarget(silence: 0, energy: 0), reducedMotionLamp, accuracy: 1e-10)
    }

    func testLineShadowConstants() {
        XCTAssertEqual(lineShadowAlpha, 0.6)
        XCTAssertEqual(lineShadowDy, 2)
        XCTAssertEqual(lineShadowBlur, 3)
    }

    func testDropDipIsDroppedUnderReducedMotion() {
        XCTAssertEqual(textureDropAmount(dip: 0.8, reducedMotion: false), 0.8)
        XCTAssertEqual(textureDropAmount(dip: 0.8, reducedMotion: true), 0)
    }

    func testGlowIsOffUnderReducedMotion() {
        XCTAssertTrue(glowEnabled(reducedMotion: false))
        XCTAssertFalse(glowEnabled(reducedMotion: true))
    }
}

// The caption row's strength and the idle caption's accent rule
// (CAPTION_OPACITY, CAPTION_RULE_* in LyricStage.tsx). The context lines'
// placement is in OrnamentContextTests (the port of the Expo contextLine).
final class CaptionConstantsTests: XCTestCase {
    func testCaptionConstantsAreTheExpoValues() {
        XCTAssertEqual(captionOpacity, 0.6)
        XCTAssertEqual(captionRuleWidth, 12)
        XCTAssertEqual(captionRuleHeight, 2)
        XCTAssertEqual(captionRuleGap, 6)
    }
}

// validateSongDirection on a song without lines (an instrumental's
// direction): nothing to check line by line, and nothing to crash on.
final class ValidateDirectionEmptyTests: XCTestCase {
    func testADirectionWithoutLinesIsValid() {
        let direction = directSongByRules(lines: [], seed: "かりのひと/かりのきょく")
        XCTAssertEqual(direction.lines.count, 0)
        XCTAssertNotNil(validateSongDirection(direction, lineTexts: []))
    }

    func testASingleLineIsValid() {
        let lines = ["いちぎょうめ"]
        let direction = directSongByRules(lines: lines, seed: "かりのひと/かりのきょく")
        XCTAssertNotNil(validateSongDirection(direction, lineTexts: lines))
    }
}
