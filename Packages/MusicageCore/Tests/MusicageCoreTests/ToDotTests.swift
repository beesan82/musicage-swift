import Foundation
import XCTest
@testable import MusicageCore

// BRIEF23: the `to-dot` exit. Mirrors the Expo cases in
// src/typesetting/__tests__/motion.test.ts ("second-wave exits"),
// lineParts.test.ts ("to-dot ink peaks at 0.6 …"), fitGuard.test.ts and
// motionParts.test.ts (the notan handover). Test lines are invented text.
// Unverified: this VM has no Swift toolchain; these run first on Codemagic.
final class ToDotTests: XCTestCase {
    private func leaving(_ elapsedMs: Double, dotDx: Double = 0, dotDy: Double = 0) -> GlyphTransform {
        Motion.glyphTransform(MotionInput(
            entrance: .cut, elapsedMs: elapsedMs, seed: 1, exiting: true, exit: .toDot,
            dotDx: dotDx, dotDy: dotDy
        ))
    }

    func testTheRawKeyIsExpos() {
        XCTAssertEqual(LineExit.toDot.rawValue, "to-dot")
        XCTAssertEqual(
            LineExit.allCases.map(\.rawValue),
            ["auto", "proof-delete", "condense", "under-sink", "key-last", "to-dot"]
        )
        XCTAssertEqual(toDotMaxLength, 6)
    }

    func testCompletesWithinOneBeatEvenAfterCut() {
        XCTAssertEqual(Motion.exitDurationMs(.cut, glyphCount: 6, periodMs: 0, exit: .toDot), 480)
        XCTAssertEqual(Motion.exitDurationMs(.cut, glyphCount: 6, periodMs: 280, exit: .toDot), 280)
        XCTAssertEqual(Motion.exitDurationMs(.trace, glyphCount: 60, periodMs: 1000, exit: .toDot), 480)
    }

    func testShrinksAndFadesTheGlyphByTheLastQuarter() {
        XCTAssertEqual(leaving(0), .identity)
        XCTAssertEqual(leaving(180).scale, 0.5, accuracy: 1e-12)
        XCTAssertEqual(leaving(180).opacity, 0.5, accuracy: 1e-12)
        XCTAssertEqual(leaving(360).scale, 0, accuracy: 1e-12)
        XCTAssertEqual(leaving(360).opacity, 0, accuracy: 1e-12)
        // Past three quarters the glyph stays gone; only the ink is left.
        XCTAssertEqual(leaving(420).scale, 0)
        XCTAssertEqual(leaving(420).opacity, 0)
        XCTAssertEqual(leaving(600).opacity, 0)
        // A negative elapsed holds the glyph in place.
        XCTAssertEqual(leaving(-50, dotDx: 14, dotDy: -30), .identity)
    }

    func testTheGlyphIsCarriedToItsDotInStepWithTheShrink() {
        let half = leaving(180, dotDx: 14, dotDy: -30)
        XCTAssertEqual(half.dx, 7, accuracy: 1e-12)
        XCTAssertEqual(half.dy, -15, accuracy: 1e-12)
        let arrived = leaving(360, dotDx: 14, dotDy: -30)
        XCTAssertEqual(arrived.dx, 14, accuracy: 1e-12)
        XCTAssertEqual(arrived.dy, -30, accuracy: 1e-12)
        // Every step: the offset is the same share as the scale lost.
        for elapsed in stride(from: 0.0, through: 480, by: 30) {
            let t = leaving(elapsed, dotDx: 20, dotDy: 8)
            XCTAssertEqual(t.dx, 20 * (1 - t.scale), accuracy: 1e-12)
            XCTAssertEqual(t.dy, 8 * (1 - t.scale), accuracy: 1e-12)
            XCTAssertEqual(t.opacity, t.scale, accuracy: 1e-12)
            XCTAssertEqual(t.rotateDeg, 0)
            XCTAssertEqual(t.scaleX, 1)
        }
    }

    func testTheHandoverLengthIsKeptAgainstANewTempo() {
        let fixed = Motion.glyphTransform(MotionInput(
            entrance: .fade, elapsedMs: 150, periodMs: 200, exiting: true, exit: .toDot, leavingMs: 400
        ))
        // 150 / 400 over the first three quarters, not 150 / 200.
        XCTAssertEqual(fixed.scale, 0.5, accuracy: 1e-12)
    }

    func testStartsFromTheNotanInkAtHandover() {
        for elapsed in [0.0, 120, 360] {
            let plain = Motion.glyphTransform(MotionInput(
                elapsedMs: elapsed, glyphIndex: 3, seed: 1, exiting: true, exit: .toDot, leavingMs: 480, dotDx: 15
            ))
            let dim = Motion.glyphTransform(MotionInput(
                hold: .notan, elapsedMs: elapsed, glyphIndex: 3, seed: 1, exiting: true, exit: .toDot,
                leavingMs: 480, notanAtExitMs: 1500, dotDx: 15
            ))
            XCTAssertLessThanOrEqual(dim.opacity, plain.opacity)
            XCTAssertEqual(dim.dx, plain.dx)
            XCTAssertEqual(dim.scale, plain.scale)
        }
    }

    func testInkPeaksAtSixTenthsAndFadesThroughTheLastQuarter() {
        XCTAssertEqual(LineParts.toDotOpacity(elapsedMs: 0, durationMs: 480), 0)
        XCTAssertEqual(LineParts.toDotOpacity(elapsedMs: 312, durationMs: 480), 0, accuracy: 1e-12)
        XCTAssertEqual(LineParts.toDotOpacity(elapsedMs: 336, durationMs: 480), 0.3, accuracy: 1e-9)
        XCTAssertEqual(LineParts.toDotOpacity(elapsedMs: 360, durationMs: 480), 0.6, accuracy: 1e-12)
        XCTAssertEqual(LineParts.toDotOpacity(elapsedMs: 420, durationMs: 480), 0.3, accuracy: 1e-9)
        XCTAssertEqual(LineParts.toDotOpacity(elapsedMs: 480, durationMs: 480), 0)
        XCTAssertEqual(LineParts.toDotOpacity(elapsedMs: 100, durationMs: 0), 0)
        XCTAssertEqual(LineParts.toDotWidth, 2)
        // The ink is never there while the letter is still large, and is at
        // full strength the moment the letter is gone.
        for elapsed in stride(from: 0.0, through: 480, by: 12) {
            let glyph = leaving(elapsed).opacity
            let ink = LineParts.toDotOpacity(elapsedMs: elapsed, durationMs: 480)
            XCTAssertLessThanOrEqual(ink, 0.6 + 1e-12)
            if glyph > 0.2 { XCTAssertEqual(ink, 0) }
        }
    }

    func testEachGlyphEndsAtTheCentreOfItsCell() {
        let metrics = GlyphMetrics(advance: 20, ascent: -16, descent: 4)
        let measure: GlyphMeasure = { _, _ in metrics }
        func placed(_ index: Int, x: Double, y: Double) -> PlacedGlyph {
            PlacedGlyph(scalar: "か", index: index, x: x, y: y, rotateDeg: 0, sizePx: 20, metrics: metrics)
        }
        let glyphs = [placed(0, x: 100, y: 200), placed(2, x: 130, y: 200)]
        let centers = LineParts.toDotCenters(glyphs, vertical: false, measure: measure)
        XCTAssertEqual(centers.count, 2)
        for (glyph, centre) in zip(glyphs, centers) {
            let cell = LineParts.glyphCell(glyph, vertical: false, measure: measure)
            XCTAssertEqual(centre.x, cell.x + cell.width / 2, accuracy: 1e-12)
            XCTAssertEqual(centre.y, cell.y + cell.height / 2, accuracy: 1e-12)
        }
        // Horizontal: half the advance across, half way between ascent and descent.
        XCTAssertEqual(centers[0].x, 110, accuracy: 1e-12)
        XCTAssertEqual(centers[0].y, 194, accuracy: 1e-12)
        let column = LineParts.toDotCenters(glyphs, vertical: true, measure: measure)
        for (glyph, centre) in zip(glyphs, column) {
            let cell = LineParts.glyphCell(glyph, vertical: true, measure: measure)
            XCTAssertEqual(centre.x, cell.x + cell.width / 2, accuracy: 1e-12)
            XCTAssertEqual(centre.y, cell.y + cell.height / 2, accuracy: 1e-12)
        }
        XCTAssertEqual(LineParts.toDotCenters([], vertical: false, measure: measure), [])
    }

    // MARK: the director and the fit guard

    private let shortLines = [
        "かりのうた", "そらのいろ", "みずのおと", "つきのふね",
        "ほしのみち", "かぜのこえ", "ゆきのはな", "もりのかげ",
    ]
    private let mixedLines = [
        "かりのうた", "ながいながいかりのぎょうをならべる", "そらのいろ", "いろのかけらよ",
        "いろのかけら", "ためしの合図！", "みずのおと", "かりの行をもうひとつ置いておく",
    ]

    func testTheDirectorGivesToDotToShortOrdinaryLinesOnly() {
        var seen = 0
        for seed in 0..<64 {
            for lines in [shortLines, mixedLines] {
                let song = directSongByRules(lines: lines, seed: String(seed))
                let traits = lineTraitsOf(lines, mode: song.repeatMode)
                for (i, line) in song.lines.enumerated() where line.exit == .toDot {
                    seen += 1
                    let length = lines[i].trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count
                    XCTAssertLessThanOrEqual(length, 6, "seed \(seed) line \(i)")
                    XCTAssertEqual(traits[i]?.kime, false, "seed \(seed) line \(i)")
                }
                XCTAssertNotNil(validateSongDirection(song, lineTexts: lines))
            }
        }
        XCTAssertGreaterThan(seen, 0)
    }

    func testTheDirectorIsStillDeterministicWithTheSixthExit() {
        let a = directSongByRules(lines: shortLines, seed: "架空の人/架空の歌")
        let b = directSongByRules(lines: shortLines, seed: "架空の人/架空の歌")
        XCTAssertEqual(a, b)
        // No section pairs more than two exits, `auto` included.
        for seed in 0..<64 {
            let song = directSongByRules(lines: shortLines, seed: String(seed))
            XCTAssertLessThanOrEqual(Set(song.lines.map(\.exit)).count, 2, "seed \(seed)")
        }
    }

    func testTheFitGuardKeepsToDotToSixCodePoints() {
        var line = directSongByRules(lines: ["いろのかけら"], seed: "23").lines[0]
        line.entrance = .fade
        line.ornament = .none
        line.exit = .toDot
        func fit(_ text: String, displayMs: Double? = 4000, periodMs: Double = 500) -> LineDirection {
            let chars = text.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars
            return Motion.fittedDirection(
                line, glyphCount: chars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }.count,
                periodMs: periodMs, displayMs: displayMs, charCount: chars.count
            )
        }
        XCTAssertEqual(fit("いろのかけら"), line)
        XCTAssertEqual(fit("いろのかけらよ").exit, .auto)
        // Internal spaces count, as in fitGuard's `chars`.
        XCTAssertEqual(fit("いろ かけら").exit, .toDot)
        XCTAssertEqual(fit("いろの かけら").exit, .auto)
        XCTAssertEqual(fit("いろのかけら", displayMs: nil).exit, .toDot)
        XCTAssertEqual(fit("いろのかけらよ", displayMs: nil).exit, .auto)
        // Without the count the check is skipped (older callers).
        XCTAssertEqual(Motion.fittedDirection(line, glyphCount: 9, periodMs: 500, displayMs: 4000).exit, .toDot)
    }

    func testTheExitsLengthCountsAgainstThe92PercentBudget() {
        var line = directSongByRules(lines: ["いろのかけら"], seed: "23").lines[0]
        line.entrance = .fade
        line.ornament = .none
        line.exit = .toDot
        func fit(_ displayMs: Double, periodMs: Double = 0) -> LineDirection {
            Motion.fittedDirection(line, glyphCount: 6, periodMs: periodMs, displayMs: displayMs, charCount: 6)
        }
        // fade 300 ms + to-dot 480 ms = 780 ms: 92% of 848 ms holds it, of 847 ms does not.
        XCTAssertEqual(fit(848).exit, .toDot)
        XCTAssertEqual(fit(847).exit, .auto)
        XCTAssertEqual(fit(847).entrance, .fade)
        // On a 280 ms beat the exit is one beat: 300 + 280 = 580 ms.
        XCTAssertEqual(fit(631, periodMs: 280).exit, .toDot)
        XCTAssertEqual(fit(630, periodMs: 280).exit, .auto)
    }
}
