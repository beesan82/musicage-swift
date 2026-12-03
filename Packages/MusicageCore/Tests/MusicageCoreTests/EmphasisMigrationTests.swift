import XCTest
@testable import MusicageCore

// Mirrors "the emphasis colour migration", "the surge-interpolated ink and
// accent", the body cases of "the ink's body gradient" and "idle glyph
// marks" in src/typesetting/__tests__/GlyphLayer.test.tsx (Expo repo).
// The Expo layer test renders 夜の底 with emphasis [0, 2]; here the same
// three glyphs are given as their emphasized flags.
final class EmphasisMigrationTests: XCTestCase {
    private let inks = StageInks(
        ink: "#FFFFFF", accent: "#FF0000",
        inkBody: ["#F0F0F0", "#D0D0D0"], accentBody: ["#FF8080", "#FF0000"]
    )

    private func colors(timeMs: Double, lineEndsAtMs: Double?, emphasized: [Bool] = [true, false, true]) -> [String] {
        let ranks = emphasisOrders(emphasized)
        return ranks.orders.map { order in
            glyphFill(
                inks: inks, withBody: false, glyphAccent: false, lineAccent: true,
                emphasisOrder: order, emphasisCount: ranks.count,
                timeMs: timeMs, lineStartedAtMs: 0, lineEndsAtMs: lineEndsAtMs
            ).color
        }
    }

    func testEmphasisOrdersCountOnlyEmphasizedGlyphs() {
        let ranks = emphasisOrders([true, false, true, false])
        XCTAssertEqual(ranks.orders, [0, -1, 1, -1])
        XCTAssertEqual(ranks.count, 2)
    }

    func testMigrationSlicesTheLineAmongTheEmphasizedGlyphs() {
        // Two emphasized: the first ramps over progress 0..0.5, the second over 0.5..1.
        XCTAssertEqual(emphasisMigration(timeMs: 0, lineStartedAtMs: 0, lineEndsAtMs: 4000, emphasisOrder: 0, emphasisCount: 2), 0)
        XCTAssertEqual(emphasisMigration(timeMs: 1000, lineStartedAtMs: 0, lineEndsAtMs: 4000, emphasisOrder: 0, emphasisCount: 2), 0.5)
        XCTAssertEqual(emphasisMigration(timeMs: 2000, lineStartedAtMs: 0, lineEndsAtMs: 4000, emphasisOrder: 0, emphasisCount: 2), 1)
        XCTAssertEqual(emphasisMigration(timeMs: 2000, lineStartedAtMs: 0, lineEndsAtMs: 4000, emphasisOrder: 1, emphasisCount: 2), 0)
        XCTAssertEqual(emphasisMigration(timeMs: 3000, lineStartedAtMs: 0, lineEndsAtMs: 4000, emphasisOrder: 1, emphasisCount: 2), 0.5)
        XCTAssertEqual(emphasisMigration(timeMs: 9000, lineStartedAtMs: 0, lineEndsAtMs: 4000, emphasisOrder: 1, emphasisCount: 2), 1)
        XCTAssertEqual(emphasisMigration(timeMs: -500, lineStartedAtMs: 0, lineEndsAtMs: 4000, emphasisOrder: 0, emphasisCount: 2), 0)
    }

    func testEmphasizedGlyphsTakeTheAccentOneAfterAnother() {
        let start = colors(timeMs: 0, lineEndsAtMs: 4000)
        XCTAssertNotEqual(start[0], inks.accent)
        XCTAssertNotEqual(start[2], inks.accent)
        let mid = colors(timeMs: 2000, lineEndsAtMs: 4000)
        XCTAssertEqual(mid[0], "#FF0000")
        XCTAssertNotEqual(mid[2], "#FF0000")
        let end = colors(timeMs: 4000, lineEndsAtMs: 4000)
        XCTAssertEqual(end[0], "#FF0000")
        XCTAssertEqual(end[2], "#FF0000")
        // The unemphasized middle glyph stays ink throughout.
        XCTAssertEqual(start[1], inks.ink)
        XCTAssertEqual(end[1], inks.ink)
    }

    func testMigrationMixesInGamma() {
        // Halfway along its slice: G and B 255 -> 0 at 0.5, 255 * 0.5^(1/2.2) = 186.08.
        XCTAssertEqual(colors(timeMs: 1000, lineEndsAtMs: 4000)[0], "#FFBABA")
        // A quarter: 255 * 0.75^(1/2.2) = 223.74.
        XCTAssertEqual(colors(timeMs: 500, lineEndsAtMs: 4000)[0], "#FFE0E0")
    }

    func testWithoutALineEndTheAccentIsStatic() {
        XCTAssertEqual(colors(timeMs: 100, lineEndsAtMs: nil), ["#FF0000", "#FFFFFF", "#FF0000"])
        // A line end that is not after the start counts as none.
        XCTAssertEqual(colors(timeMs: 100, lineEndsAtMs: 0), ["#FF0000", "#FFFFFF", "#FF0000"])
    }

    func testALayerThatIsNotAnAccentLineIsInk() {
        let fill = glyphFill(
            inks: inks, withBody: false, glyphAccent: false, lineAccent: false,
            emphasisOrder: 0, emphasisCount: 1, timeMs: 100, lineStartedAtMs: 0, lineEndsAtMs: 1000
        )
        XCTAssertEqual(fill, GlyphFill(color: "#FFFFFF", body: nil))
    }

    func testInkGlyphsShareTheInkBodyAndAStaticAccentGlyphTheAccentBody() {
        let ranks = emphasisOrders([true, false, false])
        let bodies = ranks.orders.map { order in
            glyphFill(
                inks: inks, withBody: true, glyphAccent: false, lineAccent: true,
                emphasisOrder: order, emphasisCount: ranks.count,
                timeMs: 100, lineStartedAtMs: 0, lineEndsAtMs: nil
            ).body
        }
        XCTAssertEqual(bodies, [inks.accentBody, inks.inkBody, inks.inkBody])
    }

    func testAMigratingGlyphMovesEachStopFromTheInkBodyToTheAccentBody() {
        let fill = glyphFill(
            inks: inks, withBody: true, glyphAccent: false, lineAccent: true,
            emphasisOrder: 0, emphasisCount: 1, timeMs: 500, lineStartedAtMs: 0, lineEndsAtMs: 1000
        )
        XCTAssertEqual(fill.body, [
            interpolateColorGamma(0.5, from: "#F0F0F0", to: "#FF8080"),
            interpolateColorGamma(0.5, from: "#D0D0D0", to: "#FF0000"),
        ])
    }

    func testAGlyphMarkedAccentTakesTheAccentAndItsBodyOnAnyLayer() {
        let marked = glyphFill(
            inks: inks, withBody: true, glyphAccent: true, lineAccent: false,
            emphasisOrder: -1, emphasisCount: 0, timeMs: 10_000, lineStartedAtMs: 0, lineEndsAtMs: nil
        )
        XCTAssertEqual(marked, GlyphFill(color: "#FF0000", body: inks.accentBody))
        let plain = glyphFill(
            inks: inks, withBody: true, glyphAccent: false, lineAccent: false,
            emphasisOrder: -1, emphasisCount: 0, timeMs: 10_000, lineStartedAtMs: 0, lineEndsAtMs: nil
        )
        XCTAssertEqual(plain, GlyphFill(color: "#FFFFFF", body: inks.inkBody))
    }

    func testWithoutABodyTheGlyphIsFlat() {
        let fill = glyphFill(
            inks: inks, withBody: false, glyphAccent: true, lineAccent: false,
            emphasisOrder: -1, emphasisCount: 0, timeMs: 0, lineStartedAtMs: 0, lineEndsAtMs: nil
        )
        XCTAssertNil(fill.body)
    }
}
