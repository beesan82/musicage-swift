import XCTest
@testable import MusicageCore

// Mirrors src/typesetting/__tests__/surgeColors.test.ts (Expo repo) for the
// surge's ink and accent. The Expo test states its expectations as
// interpolateColor(...) calls; the literal values here are that function
// worked out by hand (gamma 2.2, Math.round), on colours whose channels are
// 0 or 255 so each one is a single power: 255 -> 0 at t gives
// round(255 * (1 - t)^(1/2.2)), 0 -> 255 gives round(255 * t^(1/2.2)).
// .work-notes/stages5/expected_colors.py repeats the same arithmetic.
final class SurgeColorTests: XCTestCase {
    private let palette = Palette(background: "#000000", ink: "#FFFFFF", accent: "#FF0000", accentHigh: "#FFFF00")
    private let single = Palette(background: "#000000", ink: "#FFFFFF", accent: "#FF0000")

    func testGammaMixIsNotTheSrgbMix() {
        // Halfway from black to white: 255 * 0.5^(1/2.2) = 186.08.
        XCTAssertEqual(interpolateColorGamma(0.5, from: "#000000", to: "#FFFFFF"), "#BABABA")
        XCTAssertEqual(mixHex("#000000", "#FFFFFF", 0.5), "#808080")
    }

    func testGammaMixEndsAndClamp() {
        XCTAssertEqual(interpolateColorGamma(0, from: "#123456", to: "#ABCDEF"), "#123456")
        XCTAssertEqual(interpolateColorGamma(1, from: "#123456", to: "#ABCDEF"), "#ABCDEF")
        XCTAssertEqual(interpolateColorGamma(-1, from: "#123456", to: "#ABCDEF"), "#123456")
        XCTAssertEqual(interpolateColorGamma(2, from: "#123456", to: "#ABCDEF"), "#ABCDEF")
        XCTAssertEqual(interpolateColorGamma(0.4, from: "#0E0D0C", to: "#0E0D0C"), "#0E0D0C")
    }

    func testHighColourIsTheSecondAccentOrTheAccent() {
        XCTAssertEqual(surgeHighHex(palette), "#FFFF00")
        XCTAssertEqual(surgeHighHex(single), "#FF0000")
    }

    func testOutsideASurgeThePaletteStringsAreUntouched() {
        let lower = Palette(background: "#000000", ink: "#eeeeee", accent: "#ff0000")
        XCTAssertEqual(surgeInk(lower, surge: 0), "#eeeeee")
        XCTAssertEqual(surgeAccent(lower, surge: 0), "#ff0000")
        XCTAssertEqual(surgeInk(lower, surge: -1), "#eeeeee")
    }

    func testAccentMovesToTheHighAccentInGamma() {
        // G: 255 * 0.5^(1/2.2) = 186.08 -> BA. The sRGB mix gave #FF8000.
        XCTAssertEqual(surgeAccent(palette, surge: 0.5), "#FFBA00")
        XCTAssertEqual(surgeAccent(palette, surge: 1), "#FFFF00")
        XCTAssertEqual(surgeAccent(palette, surge: 3), "#FFFF00")
    }

    func testInkTakesOnlyATraceOfTheHighAccent() {
        XCTAssertLessThanOrEqual(inkTintMax, 0.2)
        // B: 255 * 0.85^(1/2.2) = 236.84 -> ED (sRGB would give D9).
        XCTAssertEqual(surgeInk(palette, surge: 1), "#FFFFED")
        // t = 0.075: 255 * 0.925^(1/2.2) = 246.12 -> F6.
        XCTAssertEqual(surgeInk(palette, surge: 0.5), "#FFFFF6")
    }

    func testWithoutASecondAccentTheAccentIsFixedAndTheInkLeansToIt() {
        XCTAssertEqual(surgeAccent(single, surge: 1), "#FF0000")
        XCTAssertEqual(surgeInk(single, surge: 1), "#FFEDED")
    }

    func testContextInkLeans30PercentTowardTheLampInGamma() {
        // B: 255 * 0.7^(1/2.2) = 216.84 -> D9 (sRGB would give B3).
        XCTAssertEqual(contextInk(ink: "#FFFFFF", light: "#FFFF00"), "#FFFFD9")
        XCTAssertEqual(contextInk(ink: "#FFFFFF", light: "#FFFF00"), interpolateColorGamma(0.3, from: "#FFFFFF", to: "#FFFF00"))
    }
}
