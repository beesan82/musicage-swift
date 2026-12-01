import Foundation
import XCTest
@testable import MusicageCore

// Ported from src/textures/__tests__/surfaceModel.test.ts (Expo repo):
// the structural assertions and the spec's numeric targets, evaluated with
// the spike's own palette (the glyph tab's ground and lamp colours in
// PaperTexture.swift) instead of the Expo palette families. The TS mean
// target (18..22/255) is tuned to those families' grounds and is not
// ported; the centre / corner ceilings and the beat-lift cap are.
final class SurfaceModelTests: XCTestCase {
    private let aspect = 844.0 / 390.0
    private let focus = SurfaceModel.idleFocus
    private let background = Rgb01(r: 0.05, g: 0.045, b: 0.04)
    private let light = Rgb01(r: 0.92, g: 0.80, b: 0.58)
    private let corners = [
        UvPoint(x: 0, y: 0), UvPoint(x: 1, y: 0), UvPoint(x: 0, y: 1), UvPoint(x: 1, y: 1),
    ]

    private func level(_ rgb: Rgb01) -> Double { (rgb.r + rgb.g + rgb.b) / 3 * 255 }
    private func lit(_ uv: UvPoint, lamp: Double, pulse: Double = 0, confidence: Double = 0, kind: SurfaceModel.LitKind = .surface) -> Rgb01 {
        SurfaceModel.litColor(uv: uv, focus: focus, aspect: aspect, background: background, light: light, lamp: lamp, pulse: pulse, confidence: confidence, kind: kind)
    }

    func testIdleFocusIsALittleAboveCentre() {
        XCTAssertEqual(focus, UvPoint(x: 0.5, y: 0.42))
    }

    func testPoolIsRoundAndGoneAtLampRadius() {
        XCTAssertEqual(SurfaceModel.lampPool(uv: focus, focus: focus, aspect: aspect), 1)
        let across = UvPoint(x: focus.x + 0.3, y: focus.y)
        let down = UvPoint(x: focus.x, y: focus.y + 0.3 / aspect)
        XCTAssertEqual(
            SurfaceModel.lampPool(uv: across, focus: focus, aspect: aspect),
            SurfaceModel.lampPool(uv: down, focus: focus, aspect: aspect),
            accuracy: 1e-10
        )
        XCTAssertEqual(
            SurfaceModel.lampPool(uv: UvPoint(x: focus.x, y: focus.y + SurfaceModel.lampRadius / aspect), focus: focus, aspect: aspect),
            0, accuracy: 1e-10
        )
    }

    func testFrameIsOneInTheMiddleAndSinksCorners() {
        XCTAssertEqual(SurfaceModel.frame(uv: UvPoint(x: 0.5, y: 0.5)), 1)
        for corner in corners {
            let f = SurfaceModel.frame(uv: corner)
            XCTAssertLessThan(f, 1)
            XCTAssertGreaterThanOrEqual(f, 1 - SurfaceModel.frameDark)
        }
    }

    func testLampCentreStaysAtOrUnder42() {
        XCTAssertLessThanOrEqual(level(lit(focus, lamp: 1)), 42)
    }

    func testCornersStayAtOrUnder12() {
        for corner in corners {
            XCTAssertLessThanOrEqual(level(lit(corner, lamp: 1)), 12)
        }
    }

    func testSilenceCentreIsGroundPlusLampBase() {
        let centre = SurfaceModel.surface(uv: focus, focus: focus, aspect: aspect, background: background, light: light, lamp: 0)
        XCTAssertEqual(centre.r, background.r + light.r * SurfaceModel.lampBase, accuracy: 1e-10)
        XCTAssertEqual(centre.g, background.g + light.g * SurfaceModel.lampBase, accuracy: 1e-10)
        XCTAssertEqual(centre.b, background.b + light.b * SurfaceModel.lampBase, accuracy: 1e-10)
    }

    func testBeatLiftIsCappedAndLivesInThePool() {
        for uv in [focus] + corners {
            let lift = SurfaceModel.beatLift(uv: uv, focus: focus, aspect: aspect, light: light, pulse: 1, confidence: 1)
            XCTAssertLessThanOrEqual(max(lift.r, lift.g, lift.b) * 255, 5)
        }
        for corner in corners {
            let lift = SurfaceModel.beatLift(uv: corner, focus: focus, aspect: aspect, light: light, pulse: 1, confidence: 1)
            XCTAssertEqual(lift, Rgb01(r: 0, g: 0, b: 0))
        }
        // Gated by the confidence.
        XCTAssertEqual(
            SurfaceModel.beatLift(uv: focus, focus: focus, aspect: aspect, light: light, pulse: 1, confidence: 0),
            Rgb01(r: 0, g: 0, b: 0)
        )
        let half = SurfaceModel.beatLift(uv: focus, focus: focus, aspect: aspect, light: light, pulse: 1, confidence: 0.5)
        let full = SurfaceModel.beatLift(uv: focus, focus: focus, aspect: aspect, light: light, pulse: 1, confidence: 1)
        XCTAssertEqual(half.r, full.r / 2, accuracy: 1e-10)
    }

    func testVoidCentreIsBrighterThanSharedSurface() {
        let sharp = SurfaceModel.voidSurface(uv: focus, focus: focus, aspect: aspect, background: background, light: light, lamp: 0.65)
        let shared = SurfaceModel.surface(uv: focus, focus: focus, aspect: aspect, background: background, light: light, lamp: 0.65)
        XCTAssertGreaterThan(level(sharp), level(shared))
    }

    func testLampTarget() {
        XCTAssertEqual(SurfaceModel.lampTarget(silence: 1, energy: 0), 0)
        XCTAssertEqual(SurfaceModel.lampTarget(silence: 1, energy: 1), 0)
        XCTAssertEqual(SurfaceModel.lampTarget(silence: 0, energy: 0), 0.3, accuracy: 1e-10)
        XCTAssertEqual(SurfaceModel.lampTarget(silence: 0, energy: 0.5), 0.65, accuracy: 1e-10)
        XCTAssertEqual(SurfaceModel.lampTarget(silence: 0, energy: 1), 1, accuracy: 1e-10)
        XCTAssertEqual(SurfaceModel.lampTarget(silence: 0, energy: 5), 1, accuracy: 1e-10)
        XCTAssertEqual(SurfaceModel.lampTarget(silence: 0, energy: -1), 0.3, accuracy: 1e-10)
    }

    func testFollowTowardIsFirstOrder() {
        XCTAssertEqual(SurfaceModel.followToward(current: 0.2, target: 0.9, dtMs: 0, tauMs: 800), 0.2)
        // 63% of the way after one time constant.
        let stepped = SurfaceModel.followToward(current: 0, target: 1, dtMs: 800, tauMs: 800)
        XCTAssertEqual(stepped, 1 - exp(-1), accuracy: 1e-10)
    }
}
