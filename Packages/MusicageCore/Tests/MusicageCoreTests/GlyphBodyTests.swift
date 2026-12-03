import XCTest
@testable import MusicageCore

// Mirrors "the ink's body" in src/typesetting/__tests__/surgeColors.test.ts
// and the gradient geometry in __tests__/GlyphLayer.test.tsx (Expo repo).
// Literal values are interpolateColor (gamma 2.2) worked out by hand on
// 0 / 255 channels; see SurgeColorTests.
final class GlyphBodyTests: XCTestCase {
    func testConstantsAreTheExpoOnes() {
        XCTAssertEqual(inkBodyLight, 0.12)
        XCTAssertEqual(inkBodyShade, 0.1)
        XCTAssertEqual(accentBodyHigh, 0.3)
        XCTAssertEqual(bodyTop, -0.88)
        XCTAssertEqual(bodyFoot, 0.12)
    }

    func testInkGlyphIsLit12PercentOnTopAndShaded10PercentAtItsFoot() {
        let body = inkBody(ink: "#FFFFFF", light: "#FFFF00", background: "#000000")
        XCTAssertEqual(body, [
            interpolateColorGamma(0.12, from: "#FFFFFF", to: "#FFFF00"),
            interpolateColorGamma(0.1, from: "#FFFFFF", to: "#000000"),
        ])
        // Top B: 255 * 0.88^(1/2.2) = 240.60 -> F1.
        // Foot: 255 * 0.9^(1/2.2) = 243.08 -> F3.
        XCTAssertEqual(body, ["#FFFFF1", "#F3F3F3"])
    }

    func testAccentGlyphLeans30PercentToTheHighAccentOnTopAndIsTheAccentAtItsFoot() {
        let body = accentBody(accent: "#FF0000", accentHigh: "#FFFF00")
        // Top G: 255 * 0.3^(1/2.2) = 147.53 -> 94.
        XCTAssertEqual(body, ["#FF9400", "#FF0000"])
        XCTAssertEqual(body[0], interpolateColorGamma(0.3, from: "#FF0000", to: "#FFFF00"))
    }

    func testStageInksDeriveTheBodiesFromTheSurgeColours() {
        let palette = Palette(
            background: "#000000", ink: "#FFFFFF", accent: "#FF0000",
            accentHigh: "#FFFF00", light: "#FFFF00"
        )
        let calm = StageInks(palette: palette, surge: 0)
        XCTAssertEqual(calm.ink, "#FFFFFF")
        XCTAssertEqual(calm.accent, "#FF0000")
        XCTAssertEqual(calm.inkBody, ["#FFFFF1", "#F3F3F3"])
        XCTAssertEqual(calm.accentBody, ["#FF9400", "#FF0000"])

        let full = StageInks(palette: palette, surge: 1)
        XCTAssertEqual(full.ink, "#FFFFED")
        XCTAssertEqual(full.accent, "#FFFF00")
        XCTAssertEqual(full.inkBody, inkBody(ink: "#FFFFED", light: "#FFFF00", background: "#000000"))
        // At full surge the accent is the high accent: its body is flat.
        XCTAssertEqual(full.accentBody, ["#FFFF00", "#FFFF00"])
    }
}
