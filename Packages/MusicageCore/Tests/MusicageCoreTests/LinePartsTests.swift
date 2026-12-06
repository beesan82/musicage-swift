import Foundation
import XCTest
@testable import MusicageCore

// Port of the Expo test src/typesetting/__tests__/lineParts.test.ts (build
// 15c, design spec §9.2): withLineParts (track-in / track-out, the
// letter-spacing breath, condense), kakejiku, proof-delete, condense, furin,
// farCorner, the colophon, the seigaiha and beat-breath. Same fixture: a
// 390x844 viewport with insets 59 / 34 and the jest font (every glyph sizePx
// wide, ascent -0.88·size, descent 0.12·size). jest's toBeCloseTo(v, p) is
// ported as accuracy 0.5·10^-p.
// Unverified: this VM has no Swift toolchain; these run first on Codemagic.

private let partsViewport = StageViewport(width: 390, height: 844, insetTop: 59, insetBottom: 34)
private let partsMeasure: GlyphMeasure = { _, size in
    GlyphMetrics(advance: size, ascent: -size * 0.88, descent: size * 0.12)
}
private let partsArea = StageLayout.printArea(
    viewport: partsViewport, captionAscent: partsMeasure("字", partsViewport.width * 0.045).ascent
)
/// Size m on this viewport: one em of the lines below.
private let M: Double = partsViewport.width * 0.08

private func direction(
    entrance: Entrance = .fade, hold: Hold = .still, orientation: LineOrientationX = .horizontal,
    placement: Placement? = nil, exit: LineExit = .auto
) -> LineDirection {
    LineDirection(
        font: .mincho, weight: .regular, size: .m, orientation: orientation,
        entrance: entrance, hold: hold, emphasis: [], accent: false, ornament: .none,
        placement: placement, exit: exit
    )
}

private struct Laid {
    var direction: LineDirection
    var layout: StageLayout.LineLayout
    var parts: StageLayout.LineLayout
}

private func lay(_ text: String, _ d: LineDirection = direction()) -> Laid {
    let layout = StageLayout.layoutLine(
        text: text, direction: d, viewportWidth: partsViewport.width, measure: partsMeasure, area: partsArea
    )
    return Laid(direction: d, layout: layout, parts: LineParts.withLineParts(layout, direction: d, area: partsArea))
}

private func partOf(_ glyph: PlacedGlyph) -> GlyphPart { glyph.part! }

/// Whether a box lies inside the print area (to a rounding error).
private func insideArea(_ box: SpikeRect) -> Bool {
    box.x >= partsArea.left - 1e-6
        && box.y >= partsArea.top - 1e-6
        && box.x + box.width <= partsArea.right + 1e-6
        && box.y + box.height <= partsArea.bottom + 1e-6
}

/// A small block in each corner of the print area.
private let block: [Placement: SpikeRect] = [
    .topLeft: SpikeRect(x: partsArea.left, y: partsArea.top, width: 120, height: 60),
    .topRight: SpikeRect(x: partsArea.right - 120, y: partsArea.top, width: 120, height: 60),
    .bottomLeft: SpikeRect(x: partsArea.left, y: partsArea.bottom - 60, width: 120, height: 60),
    .bottomRight: SpikeRect(x: partsArea.right - 120, y: partsArea.bottom - 60, width: 120, height: 60),
]
private let wholeArea = SpikeRect(
    x: partsArea.left, y: partsArea.top,
    width: partsArea.right - partsArea.left, height: partsArea.bottom - partsArea.top
)
/// The band a foot visualizer keeps, as the stage passes it.
private let footRoom: Double = 44

final class LinePartsTests: XCTestCase {
    // MARK: - withLineParts

    func testLayoutLineNumbersTheRowsItsGlyphsAreIn() {
        XCTAssertEqual(lay("夜の底").layout.glyphs.map(\.line), [0, 0, 0])
        // 14 glyphs of size m do not fit one row of the print area: they wrap.
        let wrapped = lay("あいうえおかきくけこさしすせ").layout
        XCTAssertEqual(wrapped.columns, 2)
        XCTAssertEqual(Set(wrapped.glyphs.map(\.line)), Set([0, 1]))
        let lines = wrapped.glyphs.map(\.line)
        XCTAssertEqual(lines, lines.sorted())
    }

    func testADirectionThatUsesNoneOfThePartsGetsItsLayoutBackUntouched() {
        let r = lay("夜の底", direction(entrance: .fade, hold: .pulse))
        XCTAssertEqual(r.parts, r.layout)
        XCTAssertTrue(r.layout.glyphs.allSatisfy { $0.part == nil })
    }

    func testAnEmptyLineIsReturnedAsItIs() {
        let r = lay("", direction(entrance: .trackIn))
        XCTAssertEqual(r.parts, r.layout)
    }

    func testTheGlyphsTheBoundsAndTheSizeAreNotMoved() {
        let r = lay("夜の底", direction(entrance: .trackIn))
        XCTAssertEqual(r.parts.bounds, r.layout.bounds)
        XCTAssertEqual(r.parts.sizePx, r.layout.sizePx)
        let stripped = r.parts.glyphs.map { glyph -> PlacedGlyph in
            var g = glyph
            g.part = nil
            return g
        }
        XCTAssertEqual(stripped, r.layout.glyphs)
    }

    // MARK: track-in

    func testTrackInStartsOpenAlongAHorizontalRowEveryGapTheSame() {
        let parts = lay("夜の底", direction(entrance: .trackIn, placement: .center)).parts
        let open = parts.glyphs.map { $0.x + partOf($0).trackX }
        XCTAssertEqual(open[1] - open[0], M * (1 + LineParts.trackInStartEm), accuracy: 5e-9)
        XCTAssertEqual(open[2] - open[1], M * (1 + LineParts.trackInStartEm), accuracy: 5e-9)
        // A centred line opens about its centre.
        XCTAssertEqual(partOf(parts.glyphs[1]).trackX, 0, accuracy: 5e-9)
        XCTAssertEqual(partOf(parts.glyphs[0]).trackX, -partOf(parts.glyphs[2]).trackX, accuracy: 5e-9)
        XCTAssertTrue(parts.glyphs.allSatisfy { partOf($0).trackY == 0 })
    }

    func testTrackInAVerticalColumnOpensAlongY() {
        let parts = lay("夜の底", direction(entrance: .trackIn, orientation: .vertical, placement: .center)).parts
        let open = parts.glyphs.map { $0.y + partOf($0).trackY }
        XCTAssertEqual(open[1] - open[0], M * (1 + LineParts.trackInStartEm), accuracy: 5e-9)
        XCTAssertTrue(parts.glyphs.allSatisfy { partOf($0).trackX == 0 })
    }

    func testTrackInALineAtTheEdgeOpensInwardInsideThePrintArea() {
        let placements: [Placement?] = [nil, .topLeft, .bottomRight, .topRight, .bottomLeft]
        let orientations: [LineOrientationX] = [.horizontal, .vertical]
        for placement in placements {
            for orientation in orientations {
                let parts = lay(
                    "夜の底で灯を", direction(entrance: .trackIn, orientation: orientation, placement: placement)
                ).parts
                let vertical = orientation == .vertical
                let open = parts.glyphs.map { vertical ? $0.y + partOf($0).trackY : $0.x + partOf($0).trackX }
                // Still 0.6em open: there is room, only not on both sides.
                XCTAssertEqual(open[1] - open[0], M * (1 + LineParts.trackInStartEm), accuracy: 5e-9)
                let home = parts.glyphs.map { vertical ? $0.y : $0.x }
                let b = parts.bounds
                let start = vertical ? b.y : b.x
                let end = vertical ? b.y + b.height : b.x + b.width
                let areaStart = vertical ? partsArea.top : partsArea.left
                let areaEnd = vertical ? partsArea.bottom : partsArea.right
                // The first glyph moves by (open − home); the block's ends move with its end glyphs.
                let openStart = start + (open[0] - home[0])
                let openEnd = end + (open[open.count - 1] - home[home.count - 1])
                XCTAssertGreaterThanOrEqual(openStart, areaStart - 1e-6)
                XCTAssertLessThanOrEqual(openEnd, areaEnd + 1e-6)
            }
        }
    }

    func testTrackInTheStartingSpacingIsCutDownWhenTheOpenBlockWouldNotFit() {
        // Ten glyphs of size m fill 312 of the row's 342px: only 30px to open into.
        let parts = lay("あいうえおかきくけこ", direction(entrance: .trackIn)).parts
        XCTAssertEqual(parts.columns, 1)
        let open = parts.glyphs.map { $0.x + partOf($0).trackX }
        let gap = open[1] - open[0] - M
        XCTAssertGreaterThan(gap, 0)
        XCTAssertLessThan(gap, M * LineParts.trackInStartEm)
        XCTAssertGreaterThanOrEqual(open[0], partsArea.left - 1e-6)
        XCTAssertLessThanOrEqual(open[9] + M, partsArea.right + 1e-6)
    }

    func testTrackInAOneGlyphLineHasNothingToClose() {
        let parts = lay("朝", direction(entrance: .trackIn)).parts
        XCTAssertEqual(partOf(parts.glyphs[0]).trackX, 0)
        XCTAssertEqual(partOf(parts.glyphs[0]).trackY, 0)
    }

    func testTheFitGateOfTheDirectorIs14Glyphs() {
        XCTAssertEqual(LineParts.trackMaxGlyphs, 14)
    }

    // MARK: track-out

    func testTrackOutStartsClosedAboutTheRowCentreShortOfTheGlyphsTouching() {
        let parts = lay("夜の底", direction(entrance: .trackOut)).parts
        let closed = parts.glyphs.map { $0.x + partOf($0).trackX }
        XCTAssertEqual(closed[1] - closed[0], M * (1 + LineParts.trackOutStartEm), accuracy: 5e-9)
        XCTAssertGreaterThan(closed[1] - closed[0], 0)
        XCTAssertEqual(partOf(parts.glyphs[1]).trackX, 0, accuracy: 5e-9)
        XCTAssertGreaterThan(partOf(parts.glyphs[0]).trackX, 0)
        XCTAssertLessThan(partOf(parts.glyphs[2]).trackX, 0)
    }

    // MARK: the letter-spacing breath

    func testEachGlyphKnowsItsDistanceFromItsRowCentrePerEmOfSpacing() {
        let horizontal = lay("夜の底", direction(hold: .breathe)).parts
        let expected: [Double] = [-M, 0, M]
        XCTAssertEqual(horizontal.glyphs.count, 3)
        for (g, v) in zip(horizontal.glyphs, expected) {
            XCTAssertEqual(partOf(g).emX, v, accuracy: 5e-9)
        }
        XCTAssertTrue(horizontal.glyphs.allSatisfy { partOf($0).emY == 0 })
        let vertical = lay("夜の底", direction(hold: .breathe, orientation: .vertical)).parts
        XCTAssertEqual(vertical.glyphs.count, 3)
        for (g, v) in zip(vertical.glyphs, expected) {
            XCTAssertEqual(partOf(g).emY, v, accuracy: 5e-9)
        }
        // breathe alone starts no tracking entrance.
        XCTAssertTrue(horizontal.glyphs.allSatisfy { partOf($0).trackX == 0 && partOf($0).trackY == 0 })
    }

    func testEachRowBreathesAboutItsOwnCentre() {
        func glyph(_ index: Int, _ line: Int) -> PlacedGlyph {
            PlacedGlyph(
                scalar: "字", index: index, x: 0, y: 0, rotateDeg: 0, sizePx: 20,
                metrics: partsMeasure("字", 20), line: line
            )
        }
        let layout = StageLayout.LineLayout(
            glyphs: [glyph(0, 0), glyph(1, 0), glyph(2, 0), glyph(3, 1), glyph(4, 1)],
            emphasized: [],
            sizePx: 20,
            bounds: SpikeRect(x: 0, y: 0, width: 60, height: 46),
            columns: 2
        )
        let parts = LineParts.withLineParts(layout, direction: direction(hold: .breathe), area: partsArea)
        let expected: [Double] = [-20, 0, 20, -10, 10]
        XCTAssertEqual(parts.glyphs.map { partOf($0).emX }, expected)
    }

    func testTheBreathIsAtMost4PercentOfTheAdvance() {
        XCTAssertEqual(LineParts.breatheTrackingEm, 0.04)
    }

    func testCondenseEachGlyphKnowsHowFarItsOriginIsFromTheBlockCentreLine() {
        let parts = lay("夜の底", direction(orientation: .vertical, exit: .condense)).parts
        let centerX = parts.bounds.x + parts.bounds.width / 2
        for glyph in parts.glyphs {
            XCTAssertEqual(glyph.x + partOf(glyph).centerDx, centerX, accuracy: 5e-9)
        }
    }

    // MARK: - kakejiku

    private let scrollBounds = SpikeRect(x: 100, y: 200, width: 40, height: 300)

    func testKakejikuTheRodRollsFromTheTopOfTheBlockToItsFootDecelerating() {
        XCTAssertEqual(LineParts.kakejikuProgress(elapsedMs: 0, durationMs: 800), 0)
        XCTAssertEqual(LineParts.kakejikuProgress(elapsedMs: 800, durationMs: 800), 1)
        XCTAssertEqual(LineParts.kakejikuProgress(elapsedMs: 5000, durationMs: 800), 1)
        XCTAssertEqual(LineParts.kakejikuRodY(bounds: scrollBounds, elapsedMs: 0, durationMs: 800), 200)
        XCTAssertEqual(LineParts.kakejikuRodY(bounds: scrollBounds, elapsedMs: 800, durationMs: 800), 500)
        // Decelerating: more than half way down at half time, each step shorter than the last.
        XCTAssertGreaterThan(LineParts.kakejikuProgress(elapsedMs: 400, durationMs: 800), 0.5)
        var previous: Double = 0
        var previousStep = Double.infinity
        for ms in stride(from: 100.0, through: 800.0, by: 100.0) {
            let p = LineParts.kakejikuProgress(elapsedMs: ms, durationMs: 800)
            XCTAssertGreaterThan(p, previous)
            XCTAssertLessThan(p - previous, previousStep)
            previousStep = p - previous
            previous = p
        }
    }

    func testKakejikuTheRollHasAFixedSpeed() {
        XCTAssertEqual(
            LineParts.kakejikuProgress(elapsedMs: 300, durationMs: 800),
            LineParts.kakejikuProgress(elapsedMs: 300, durationMs: 800)
        )
        var tall = scrollBounds
        tall.height = 600
        XCTAssertEqual(
            LineParts.kakejikuRodY(bounds: tall, elapsedMs: 300, durationMs: 800) - 200,
            2 * (LineParts.kakejikuRodY(bounds: scrollBounds, elapsedMs: 300, durationMs: 800) - 200),
            accuracy: 5e-9
        )
    }

    func testKakejikuTheLineShowsOnlyAboveTheRod() {
        XCTAssertEqual(LineParts.kakejikuRevealY(bounds: scrollBounds, elapsedMs: -1, durationMs: 800), -LineParts.kakejikuFar)
        XCTAssertEqual(LineParts.kakejikuRevealY(bounds: scrollBounds, elapsedMs: 0, durationMs: 800), 200)
        XCTAssertEqual(
            LineParts.kakejikuRevealY(bounds: scrollBounds, elapsedMs: 400, durationMs: 800),
            LineParts.kakejikuRodY(bounds: scrollBounds, elapsedMs: 400, durationMs: 800)
        )
        XCTAssertEqual(LineParts.kakejikuRevealY(bounds: scrollBounds, elapsedMs: 800, durationMs: 800), LineParts.kakejikuFar)
        XCTAssertEqual(
            LineParts.kakejikuRevealY(bounds: scrollBounds, elapsedMs: Double.infinity, durationMs: 800),
            LineParts.kakejikuFar
        )
        // No length at all (never the case on stage): revealed at once.
        XCTAssertEqual(LineParts.kakejikuRevealY(bounds: scrollBounds, elapsedMs: 0, durationMs: 0), LineParts.kakejikuFar)
    }

    func testKakejikuTheRodIsThereFromTheStartAndFadesOver200msOnceItHasStopped() {
        XCTAssertEqual(LineParts.kakejikuRodFadeMs, 200)
        XCTAssertEqual(LineParts.kakejikuRodOpacity(elapsedMs: -1, durationMs: 800), 0)
        XCTAssertEqual(LineParts.kakejikuRodOpacity(elapsedMs: 0, durationMs: 800), 1)
        XCTAssertEqual(LineParts.kakejikuRodOpacity(elapsedMs: 800, durationMs: 800), 1)
        XCTAssertEqual(LineParts.kakejikuRodOpacity(elapsedMs: 900, durationMs: 800), 0.5, accuracy: 5e-11)
        XCTAssertEqual(LineParts.kakejikuRodOpacity(elapsedMs: 1000, durationMs: 800), 0)
        XCTAssertEqual(LineParts.kakejikuRodOpacity(elapsedMs: Double.infinity, durationMs: 800), 0)
    }

    // MARK: - proof-delete

    private let proofD: Double = 480

    func testProofTheSlashesFadeTogetherOverTheLast120ms() {
        let d = proofD
        XCTAssertEqual(LineParts.proofMarksFadeMs, 120)
        XCTAssertEqual(LineParts.proofStrikeEndMs(durationMs: 480), 360)
        XCTAssertEqual(LineParts.proofStrikeEndMs(durationMs: 300), 225)
        XCTAssertEqual(LineParts.proofMarksOpacity(elapsedMs: 0, durationMs: d), 1)
        XCTAssertEqual(LineParts.proofMarksOpacity(elapsedMs: 360, durationMs: d), 1)
        XCTAssertEqual(LineParts.proofMarksOpacity(elapsedMs: 420, durationMs: d), 0.5, accuracy: 5e-11)
        XCTAssertEqual(LineParts.proofMarksOpacity(elapsedMs: 480, durationMs: d), 0)
        XCTAssertEqual(LineParts.proofMarksOpacity(elapsedMs: 10_000, durationMs: d), 0)
    }

    func testProofGlyphsAreStruckFromTheHeadOfTheLineOneFixedShortStepApart() {
        let d = proofD
        XCTAssertEqual(LineParts.proofStepMs, 40)
        XCTAssertEqual(LineParts.proofGroupSize(glyphCount: 5, durationMs: d), 1)
        let starts = [0, 1, 2, 3, 4].map { LineParts.proofStartMs(order: $0, glyphCount: 5, durationMs: d) }
        XCTAssertEqual(starts, [0, 40, 80, 120, 160] as [Double])
        XCTAssertEqual(LineParts.proofStrokeProgress(elapsedMs: 0, order: 0, glyphCount: 5, durationMs: d), 0)
        XCTAssertEqual(
            LineParts.proofStrokeProgress(elapsedMs: LineParts.proofDrawMs / 2, order: 0, glyphCount: 5, durationMs: d),
            0.5, accuracy: 5e-11
        )
        XCTAssertEqual(
            LineParts.proofStrokeProgress(elapsedMs: LineParts.proofDrawMs, order: 0, glyphCount: 5, durationMs: d), 1
        )
        // Glyph 2 has not been reached at 79 ms.
        XCTAssertEqual(LineParts.proofStrokeProgress(elapsedMs: 79, order: 2, glyphCount: 5, durationMs: d), 0)
        XCTAssertEqual(
            LineParts.proofStrokeProgress(elapsedMs: 120, order: 2, glyphCount: 5, durationMs: d), 0.5, accuracy: 5e-11
        )
    }

    func testProofTheStepDoesNotFollowTheLineALongLineIsStruckAFewGlyphsAtATime() {
        let d = proofD
        // 480 ms holds eight strikes; thirty glyphs go four at a time.
        XCTAssertEqual(LineParts.proofGroupSize(glyphCount: 8, durationMs: d), 1)
        XCTAssertEqual(LineParts.proofGroupSize(glyphCount: 9, durationMs: d), 2)
        XCTAssertEqual(LineParts.proofGroupSize(glyphCount: 30, durationMs: d), 4)
        XCTAssertEqual(LineParts.proofStartMs(order: 3, glyphCount: 30, durationMs: d), 0)
        XCTAssertEqual(LineParts.proofStartMs(order: 4, glyphCount: 30, durationMs: d), LineParts.proofStepMs)
        // The same step whatever the length.
        XCTAssertEqual(
            LineParts.proofStartMs(order: 1, glyphCount: 5, durationMs: d)
                - LineParts.proofStartMs(order: 0, glyphCount: 5, durationMs: d),
            LineParts.proofStepMs
        )
        XCTAssertEqual(
            LineParts.proofStartMs(order: 8, glyphCount: 30, durationMs: d)
                - LineParts.proofStartMs(order: 4, glyphCount: 30, durationMs: d),
            LineParts.proofStepMs
        )
    }

    func testProofEverySlashIsDrawnBeforeTheSlashesStartToFade() {
        let durations: [Double] = [480, 400, 300, 250]
        for duration in durations {
            for count in [1, 3, 8, 14, 30, 60] {
                let end = LineParts.proofStrikeEndMs(durationMs: duration)
                for order in 0..<count {
                    XCTAssertEqual(
                        LineParts.proofStrokeProgress(elapsedMs: end, order: order, glyphCount: count, durationMs: duration), 1
                    )
                }
            }
        }
    }

    func testProofAStruckGlyphFadesUnderItsSlashAllAreGoneByTheEndOfTheExit() {
        let d = proofD
        // Glyph 0's slash is half drawn at 40 ms: the glyph starts to fade there.
        XCTAssertEqual(LineParts.proofGlyphOpacity(elapsedMs: 0, order: 0, glyphCount: 5, durationMs: d), 1)
        XCTAssertEqual(LineParts.proofGlyphOpacity(elapsedMs: 40, order: 0, glyphCount: 5, durationMs: d), 1)
        XCTAssertEqual(
            LineParts.proofGlyphOpacity(elapsedMs: 120, order: 0, glyphCount: 5, durationMs: d), 0.5, accuracy: 5e-11
        )
        XCTAssertEqual(LineParts.proofGlyphOpacity(elapsedMs: 200, order: 0, glyphCount: 5, durationMs: d), 0)
        // The head goes first.
        let at150 = [0, 1, 2, 3, 4].map {
            LineParts.proofGlyphOpacity(elapsedMs: 150, order: $0, glyphCount: 5, durationMs: d)
        }
        for i in 1..<at150.count { XCTAssertGreaterThanOrEqual(at150[i], at150[i - 1]) }
        XCTAssertLessThan(at150[0], at150[4])
        let durations: [Double] = [480, 300]
        for duration in durations {
            for count in [1, 5, 30] {
                for order in 0..<count {
                    XCTAssertEqual(
                        LineParts.proofGlyphOpacity(elapsedMs: duration, order: order, glyphCount: count, durationMs: duration), 0
                    )
                    let op = LineParts.proofGlyphOpacity(
                        elapsedMs: duration / 2, order: order, glyphCount: count, durationMs: duration
                    )
                    XCTAssertGreaterThanOrEqual(op, 0)
                    XCTAssertLessThanOrEqual(op, 1)
                }
            }
        }
    }

    func testProofTheSlashCrossesTheGlyphCellFromItsUpperRightToItsLowerLeft() {
        let layout = lay("夜の底").layout
        let slashes = LineParts.proofSlashes(layout.glyphs, vertical: false, measure: partsMeasure)
        XCTAssertEqual(slashes.map(\.order), [0, 1, 2])
        XCTAssertEqual(slashes.map(\.index), layout.glyphs.map(\.index))
        for (i, slash) in slashes.enumerated() {
            let cell = LineParts.glyphCell(layout.glyphs[i], vertical: false, measure: partsMeasure)
            XCTAssertGreaterThan(slash.from.x, slash.to.x)
            XCTAssertLessThan(slash.from.y, slash.to.y)
            for p in [slash.from, slash.to] {
                XCTAssertGreaterThanOrEqual(p.x, cell.x)
                XCTAssertLessThanOrEqual(p.x, cell.x + cell.width)
                XCTAssertGreaterThanOrEqual(p.y, cell.y)
                XCTAssertLessThanOrEqual(p.y, cell.y + cell.height)
            }
        }
    }

    func testGlyphCellIsTheAdvanceBoxOfAHorizontalGlyphAndTheSquareCellOfAVerticalOne() {
        let horizontal = lay("夜の底").layout
        for (i, g) in horizontal.glyphs.enumerated() {
            let cell = LineParts.glyphCell(g, vertical: false, measure: partsMeasure)
            XCTAssertEqual(cell.x, partsArea.left + Double(i) * M, accuracy: 5e-9)
            XCTAssertEqual(cell.width, M, accuracy: 5e-9)
            XCTAssertEqual(cell.height, M, accuracy: 5e-9)
        }
        // An upright kanji, a turned Latin letter and a shifted comma: the cells still stack.
        let vertical = lay("夜A、底", direction(orientation: .vertical)).layout
        XCTAssertEqual(vertical.glyphs.map(\.rotateDeg), [0, 90, 0, 0] as [Double])
        let centerX = (partsArea.left + partsArea.right) / 2
        for (i, g) in vertical.glyphs.enumerated() {
            let cell = LineParts.glyphCell(g, vertical: true, measure: partsMeasure)
            XCTAssertEqual(cell.x, centerX - M / 2, accuracy: 5e-9)
            XCTAssertEqual(cell.y, partsArea.top + Double(i) * M, accuracy: 5e-9)
            XCTAssertEqual(cell.width, M, accuracy: 5e-9)
            XCTAssertEqual(cell.height, M, accuracy: 5e-9)
        }
    }

    // MARK: - condense

    private let condenseBounds = SpikeRect(x: 100, y: 200, width: 40, height: 300)
    private let condenseD: Double = 480
    private var fold: Double { condenseD * LineParts.condenseFoldShare }

    func testCondenseTheBlockFoldsAcrossToItsCentreLineTheGlyphsThinningOut() {
        let d = condenseD
        let f = fold
        XCTAssertEqual(LineParts.condenseFold(elapsedMs: 0, durationMs: d), 0)
        XCTAssertEqual(LineParts.condenseFold(elapsedMs: f, durationMs: d), 1)
        XCTAssertEqual(LineParts.condenseScaleX(elapsedMs: 0, durationMs: d), 1)
        XCTAssertEqual(LineParts.condenseScaleX(elapsedMs: f / 2, durationMs: d), 0.75, accuracy: 5e-11)
        XCTAssertEqual(LineParts.condenseScaleX(elapsedMs: f, durationMs: d), 0)
        XCTAssertEqual(LineParts.condenseScaleX(elapsedMs: d, durationMs: d), 0)
        XCTAssertEqual(LineParts.condenseGlyphOpacity(elapsedMs: 0, durationMs: d), 1)
        XCTAssertEqual(LineParts.condenseGlyphOpacity(elapsedMs: f / 2, durationMs: d), 0.5, accuracy: 5e-11)
        XCTAssertEqual(LineParts.condenseGlyphOpacity(elapsedMs: f, durationMs: d), 0)
    }

    func testCondenseTheRuleIs2pxOfInkOnTheCentreLineTheHeightOfTheBlock() {
        let d = condenseD
        XCTAssertEqual(LineParts.condenseRuleWidth, 2)
        XCTAssertLessThanOrEqual(LineParts.condenseRuleOpacity, 0.7)
        let folded = LineParts.condenseRule(bounds: condenseBounds, elapsedMs: fold, durationMs: d)
        XCTAssertEqual(folded.x, 100 + 20 - 1)
        XCTAssertEqual(folded.width, 2)
        XCTAssertEqual(folded.y, 200, accuracy: 5e-9)
        XCTAssertEqual(folded.height, 300, accuracy: 5e-9)
        XCTAssertEqual(folded.opacity, LineParts.condenseRuleOpacity, accuracy: 5e-11)
        // It comes up as the glyphs thin out, never brighter than its fixed opacity.
        XCTAssertEqual(LineParts.condenseRule(bounds: condenseBounds, elapsedMs: 0, durationMs: d).opacity, 0)
        for ms in stride(from: 0.0, through: d, by: 20.0) {
            XCTAssertLessThanOrEqual(
                LineParts.condenseRule(bounds: condenseBounds, elapsedMs: ms, durationMs: d).opacity,
                LineParts.condenseRuleOpacity + 1e-12
            )
        }
    }

    func testCondenseTheRuleThenShrinksFromItsTopAndItsFootAndIsGoneByTheEnd() {
        let d = condenseD
        var previous = LineParts.condenseRule(bounds: condenseBounds, elapsedMs: fold, durationMs: d).height
        var ms = fold + 24
        while ms < d {
            let rule = LineParts.condenseRule(bounds: condenseBounds, elapsedMs: ms, durationMs: d)
            XCTAssertLessThan(rule.height, previous)
            // About its middle: the top comes down as much as the foot comes up.
            XCTAssertEqual(rule.y + rule.height / 2, 350, accuracy: 5e-9)
            previous = rule.height
            ms += 24
        }
        let times: [Double] = [d, d + 500, -10]
        for t in times {
            let rule = LineParts.condenseRule(bounds: condenseBounds, elapsedMs: t, durationMs: d)
            XCTAssertEqual(rule.height, 0)
            XCTAssertEqual(rule.opacity, 0)
        }
    }

    // MARK: - furin (the wind chime's paper strip)

    func testFurinTheBlockSwaysWithin1_2DegreesOnA2_4sPeriodFromRest() {
        XCTAssertEqual(LineParts.furinMaxDeg, 1.2)
        XCTAssertEqual(LineParts.furinPeriodMs, 2400)
        XCTAssertEqual(LineParts.furinAngleDeg(elapsedMs: 0), 0)
        XCTAssertEqual(LineParts.furinAngleDeg(elapsedMs: 600), 1.2, accuracy: 5e-11)
        XCTAssertEqual(LineParts.furinAngleDeg(elapsedMs: 1200), 0, accuracy: 5e-11)
        XCTAssertEqual(LineParts.furinAngleDeg(elapsedMs: 1800), -1.2, accuracy: 5e-11)
        XCTAssertEqual(LineParts.furinAngleDeg(elapsedMs: 2400 * 7 + 600), 1.2, accuracy: 5e-9)
        for ms in stride(from: 0.0, through: 9600.0, by: 16.0) {
            XCTAssertLessThanOrEqual(abs(LineParts.furinAngleDeg(elapsedMs: ms)), LineParts.furinMaxDeg + 1e-12)
        }
    }

    func testFurinItStandsUprightBeforeTheHoldAndOnAClockThatDoesNotRun() {
        let clocks: [Double] = [-1, -5000, -Double.infinity, Double.infinity, Double.nan]
        for ms in clocks {
            XCTAssertEqual(LineParts.furinAngleDeg(elapsedMs: ms), 0)
        }
    }

    func testFurinItNeverBumps() {
        // The steepest a sine of this size gets in one 16 ms frame.
        let steepest = (LineParts.furinMaxDeg * 2 * Double.pi * 16) / LineParts.furinPeriodMs
        var previous = LineParts.furinAngleDeg(elapsedMs: -16)
        for ms in stride(from: 0.0, through: 4800.0, by: 16.0) {
            let angle = LineParts.furinAngleDeg(elapsedMs: ms)
            XCTAssertLessThanOrEqual(abs(angle - previous), steepest + 1e-9)
            previous = angle
        }
    }

    func testFurinTheFootOfTheTallestFurinLineStaysInsideTheCutOutsMargin() {
        let height = 10 * partsViewport.width * 0.11
        XCTAssertLessThan(height * sin((LineParts.furinMaxDeg * Double.pi) / 180), 16)
    }

    func testFurinItHangsFromTheMiddleOfItsTopEdgeByAThreadUpToTheTopOfThePrintArea() {
        let bounds = SpikeRect(x: 100, y: 200, width: 40, height: 300)
        XCTAssertEqual(LineParts.furinPivot(bounds: bounds), StagePoint(x: 120, y: 200))
        XCTAssertEqual(
            LineParts.furinThread(bounds: bounds, area: partsArea),
            FurinThread(x: 120, top: partsArea.top, bottom: 200)
        )
        // Set against the top there is no thread to draw.
        var top = bounds
        top.y = partsArea.top
        XCTAssertNil(LineParts.furinThread(bounds: top, area: partsArea))
    }

    func testFurinALineIsLaidOutWithRoomForItsThreadEvenSetAgainstTheTop() throws {
        let area = LineParts.furinArea(partsArea)
        var expected = partsArea
        expected.top = partsArea.top + LineParts.furinThreadRoom
        XCTAssertEqual(area, expected)
        let d = direction(hold: .furin, orientation: .vertical)
        let layout = StageLayout.layoutLine(
            text: "夜の底の風", direction: d, viewportWidth: partsViewport.width, measure: partsMeasure, area: area
        )
        let thread = try XCTUnwrap(LineParts.furinThread(bounds: layout.bounds, area: partsArea))
        XCTAssertGreaterThanOrEqual(thread.bottom - thread.top, LineParts.furinThreadRoom - 1e-9)
        XCTAssertEqual(thread.x, layout.bounds.x + layout.bounds.width / 2, accuracy: 5e-9)
        // The hold needs no per-glyph geometry: the stage moves the block as one.
        XCTAssertEqual(LineParts.withLineParts(layout, direction: d, area: area), layout)
    }

    func testFurinTheThreadComesUpToInk0_4WithTheLineAndGoesWithItNeverBrighter() {
        // FURIN_THREAD_OPACITY is furinThreadMaxOpacity in Swift.
        let threadOpacity: Double = LineParts.furinThreadMaxOpacity
        XCTAssertEqual(threadOpacity, 0.4)
        XCTAssertEqual(LineParts.furinThreadOpacity(elapsedMs: -50), 0)
        XCTAssertEqual(LineParts.furinThreadOpacity(elapsedMs: 0), 0)
        XCTAssertEqual(LineParts.furinThreadOpacity(elapsedMs: LineParts.furinThreadFadeMs / 2), 0.2, accuracy: 5e-11)
        XCTAssertEqual(LineParts.furinThreadOpacity(elapsedMs: LineParts.furinThreadFadeMs), 0.4, accuracy: 5e-11)
        XCTAssertEqual(LineParts.furinThreadOpacity(elapsedMs: Double.infinity), 0.4, accuracy: 5e-11)
        XCTAssertEqual(LineParts.furinThreadLeavingOpacity(elapsedMs: 0, durationMs: 480), 0.4, accuracy: 5e-11)
        XCTAssertEqual(LineParts.furinThreadLeavingOpacity(elapsedMs: 240, durationMs: 480), 0.2, accuracy: 5e-11)
        XCTAssertEqual(LineParts.furinThreadLeavingOpacity(elapsedMs: 480, durationMs: 480), 0)
        XCTAssertEqual(LineParts.furinThreadLeavingOpacity(elapsedMs: Double.infinity, durationMs: 480), 0)
        XCTAssertEqual(LineParts.furinThreadLeavingOpacity(elapsedMs: 10, durationMs: 0), 0)
    }

    // MARK: - farCorner

    func testFarCornerALinePlacedInACornerTakesTheCornerDiagonallyOpposite() {
        XCTAssertEqual(LineParts.farCorner(bounds: block[.topLeft]!, area: partsArea, placement: .topLeft), .bottomRight)
        XCTAssertEqual(LineParts.farCorner(bounds: block[.topRight]!, area: partsArea, placement: .topRight), .bottomLeft)
        XCTAssertEqual(LineParts.farCorner(bounds: block[.bottomLeft]!, area: partsArea, placement: .bottomLeft), .topRight)
        XCTAssertEqual(LineParts.farCorner(bounds: block[.bottomRight]!, area: partsArea, placement: .bottomRight), .topLeft)
    }

    func testFarCornerAnyOtherLineTakesTheSideAwayFromItsBlockCentreRightAndBottomOnATie() {
        XCTAssertEqual(LineParts.farCorner(bounds: block[.topLeft]!, area: partsArea, placement: nil), .bottomRight)
        XCTAssertEqual(LineParts.farCorner(bounds: block[.bottomRight]!, area: partsArea, placement: .center), .topLeft)
        XCTAssertEqual(LineParts.farCorner(bounds: block[.topRight]!, area: partsArea, placement: nil), .bottomLeft)
        XCTAssertEqual(LineParts.farCorner(bounds: wholeArea, area: partsArea, placement: .center), .bottomRight)
    }

    // MARK: - colophon

    private let xs: Double = partsViewport.width * 0.045
    private let colophonRows = LineParts.colophonRows(
        ColophonFacts(serial: 7, glyphCount: 12, orientation: .vertical, font: .mincho)
    )

    private func colophon(_ bounds: SpikeRect, _ placement: Placement?, rows: [String]? = nil) -> Colophon? {
        LineParts.colophonLayout(
            rows: rows ?? colophonRows, bounds: bounds, area: partsArea, placement: placement,
            sizePx: xs, measure: partsMeasure, footRoom: footRoom
        )
    }

    private func baselines(of colophon: Colophon) -> [Double] {
        var ys: [Double] = []
        for g in colophon.glyphs where !ys.contains(g.y) { ys.append(g.y) }
        return ys
    }

    func testColophonThreeRowsTheLinesNumberItsGlyphCountHowItIsSet() {
        XCTAssertEqual(colophonRows, ["No. 07", "12字", "縦組・明朝"])
        XCTAssertEqual(
            LineParts.colophonRows(ColophonFacts(serial: 123, glyphCount: 3, orientation: .horizontal, font: .brush)),
            ["No. 123", "3字", "横組・筆"]
        )
        // A name for every face, none of them empty.
        XCTAssertEqual(
            FontKey.allCases.map(\.rawValue).sorted(),
            ["brush", "gothic", "gothic-heavy", "gothic-round", "mincho", "mincho-old"].sorted()
        )
        for font in FontKey.allCases { XCTAssertFalse(LineParts.colophonFaceName(font).isEmpty) }
    }

    func testColophonItSaysNothingAboutSyncTimeOrTheSong() {
        for font in FontKey.allCases {
            let text = LineParts.colophonRows(
                ColophonFacts(serial: 1, glyphCount: 1, orientation: .horizontal, font: font)
            ).joined(separator: "\n")
            XCTAssertNil(text.range(of: "同期|歌詞|再生|[0-9]:[0-9]", options: .regularExpression))
        }
    }

    func testColophonOppositeATopLeftLineFlushRightAtTheFootAboveTheFootVisualizersBand() throws {
        let c = try XCTUnwrap(colophon(block[.topLeft]!, .topLeft))
        XCTAssertEqual(c.corner, .bottomRight)
        XCTAssertEqual(c.sizePx, xs)
        XCTAssertTrue(insideArea(c.box))
        XCTAssertEqual(c.box.x + c.box.width, partsArea.right, accuracy: 5e-9)
        XCTAssertEqual(c.box.y + c.box.height, partsArea.bottom - footRoom, accuracy: 5e-9)
        // Thirteen printed glyphs (the space of "No. 07" is not one), typed in reading order.
        var printed = ""
        printed.unicodeScalars.append(contentsOf: c.glyphs.map(\.scalar))
        XCTAssertEqual(printed, "No.0712字縦組・明朝")
        XCTAssertEqual(c.glyphs.map(\.order), Array(0..<13))
        // Three rows 1.5 sizes apart, each ending on the right edge.
        let ys = baselines(of: c)
        XCTAssertEqual(ys.count, 3)
        XCTAssertEqual(ys[1] - ys[0], xs * LineParts.colophonRowGap, accuracy: 5e-9)
        for y in ys {
            let row = c.glyphs.filter { $0.y == y }
            XCTAssertEqual(row[row.count - 1].x + xs, partsArea.right, accuracy: 5e-9)
        }
        for g in c.glyphs {
            XCTAssertTrue(insideArea(SpikeRect(x: g.x, y: g.y - xs * 0.88, width: xs, height: xs)))
        }
    }

    func testColophonOppositeABottomRightLineFlushLeftHangingFromTheTop() throws {
        let c = try XCTUnwrap(colophon(block[.bottomRight]!, .bottomRight))
        XCTAssertEqual(c.corner, .topLeft)
        XCTAssertEqual(c.box.x, partsArea.left)
        XCTAssertEqual(c.box.y, partsArea.top)
        for y in baselines(of: c) {
            XCTAssertEqual(c.glyphs.first(where: { $0.y == y })?.x, partsArea.left)
        }
    }

    func testColophonItIsNotPrintedWhenTheCornerIsNotFreeOrThereIsNothingToPrint() throws {
        XCTAssertNil(colophon(wholeArea, .center))
        // Within the clearance of the block counts as taken.
        let free = try XCTUnwrap(colophon(block[.topLeft]!, .topLeft))
        let near = SpikeRect(
            x: partsArea.left,
            y: partsArea.top,
            width: free.box.x - partsArea.left - LineParts.colophonClearance / 2,
            height: partsArea.bottom - partsArea.top
        )
        XCTAssertNil(colophon(near, .topLeft))
        XCTAssertNil(colophon(block[.topLeft]!, .topLeft, rows: []))
    }

    func testColophonTypedOnOneGlyphEvery40msEachThereForGoodFromItsTurn() {
        XCTAssertEqual(LineParts.colophonStepMs, 40)
        XCTAssertEqual(LineParts.colophonOpacity, 0.5)
        XCTAssertEqual(LineParts.colophonTypingMs(glyphCount: 13), 520)
        XCTAssertEqual(LineParts.colophonGlyphOpacity(elapsedMs: -1, order: 0), 0)
        XCTAssertEqual(LineParts.colophonGlyphOpacity(elapsedMs: 0, order: 0), 1)
        XCTAssertEqual(LineParts.colophonGlyphOpacity(elapsedMs: 39, order: 1), 0)
        XCTAssertEqual(LineParts.colophonGlyphOpacity(elapsedMs: 40, order: 1), 1)
        XCTAssertEqual(LineParts.colophonGlyphOpacity(elapsedMs: 479, order: 12), 0)
        XCTAssertEqual(LineParts.colophonGlyphOpacity(elapsedMs: 480, order: 12), 1)
        XCTAssertEqual(LineParts.colophonGlyphOpacity(elapsedMs: Double.infinity, order: 12), 1)
    }

    // MARK: - seigaiha

    private let R: Double = (partsArea.right - partsArea.left) * LineParts.seigaihaRadiusRatio

    private func pointsOf(_ pattern: Seigaiha) -> [StagePoint] {
        (0..<pattern.rows).flatMap { LineParts.seigaihaSegments(pattern.scales, rank: $0) }
    }

    private func seigaiha(_ bounds: SpikeRect, _ placement: Placement?) -> Seigaiha? {
        LineParts.seigaihaLayout(bounds: bounds, area: partsArea, placement: placement, footRoom: footRoom)
    }

    func testSeigaihaAnArcGoesUnderTheScaleInFrontOfIt() {
        XCTAssertEqual(LineParts.seigaihaHiddenRad(r: R, radius: R, step: R / 2), 0.514, accuracy: 5e-4)
        // The inner arcs are reached too, a little further up.
        XCTAssertGreaterThan(
            LineParts.seigaihaHiddenRad(r: (2 * R) / 3, radius: R, step: R / 2),
            LineParts.seigaihaHiddenRad(r: R, radius: R, step: R / 2)
        )
        // An arc too small to reach the neighbour is not cut.
        XCTAssertEqual(LineParts.seigaihaHiddenRad(r: R / 100, radius: R, step: R / 2), 0)
    }

    func testSeigaihaFiveRowsAgainstTheFarCornerFifteenScalesOfThreeArcsInsideThePrintArea() throws {
        let pattern = try XCTUnwrap(seigaiha(block[.topLeft]!, .topLeft))
        XCTAssertEqual(pattern.corner, .bottomRight)
        XCTAssertEqual(pattern.rows, LineParts.seigaihaMaxRows)
        XCTAssertEqual(pattern.radius, R, accuracy: 5e-11)
        XCTAssertEqual(pattern.scales.count, 15)
        let ratios: [Double] = [1, 2.0 / 3.0, 1.0 / 3.0]
        for scale in pattern.scales {
            XCTAssertEqual(scale.arcs.count, 3)
            for (arc, v) in zip(scale.arcs, ratios) { XCTAssertEqual(arc.r / R, v, accuracy: 5e-11) }
            for arc in scale.arcs { XCTAssertGreaterThan(arc.to, arc.from) }
        }
        XCTAssertTrue(insideArea(pattern.box))
        XCTAssertEqual(pattern.box.x + pattern.box.width, partsArea.right, accuracy: 5e-9)
        XCTAssertEqual(pattern.box.y + pattern.box.height, partsArea.bottom - footRoom, accuracy: 5e-9)
        let points = pointsOf(pattern)
        XCTAssertGreaterThan(points.count, 0)
        XCTAssertEqual(points.count % 2, 0)
        for p in points {
            XCTAssertGreaterThanOrEqual(p.x, pattern.box.x - 1e-6)
            XCTAssertLessThanOrEqual(p.x, pattern.box.x + pattern.box.width + 1e-6)
            XCTAssertGreaterThanOrEqual(p.y, pattern.box.y - 1e-6)
            XCTAssertLessThanOrEqual(p.y, pattern.box.y + pattern.box.height + 1e-6)
        }
    }

    /// test.each over the four corner placements: nothing is drawn through a
    /// scale in front (hidden by geometry, nothing filled).
    private func checkNothingDrawnThroughAScaleInFront(_ placement: Placement) throws {
        let pattern = try XCTUnwrap(seigaiha(block[placement]!, placement))
        XCTAssertTrue(insideArea(pattern.box))
        // The scales open upward, so the row in front is the one below.
        let front = pattern.corner.rawValue.hasPrefix("top") ? 1 : -1
        var cut = 0
        for scale in pattern.scales {
            let cx = scale.arcs[0].cx
            let cy = scale.arcs[0].cy
            let fronts = pattern.scales.filter { $0.row == scale.row + front }.map { $0.arcs[0] }
            let beside = fronts.filter { abs(abs($0.cx - cx) - pattern.radius) < 1e-6 }
            // In front means lower on the screen, half a radius down.
            for f in beside { XCTAssertEqual(f.cy - cy, pattern.radius / 2, accuracy: 5e-9) }
            if beside.isEmpty {
                for arc in scale.arcs {
                    XCTAssertEqual(arc.from, 0)
                    XCTAssertEqual(arc.to, Double.pi, accuracy: 5e-13)
                }
            } else {
                cut += 1
            }
            for arc in scale.arcs {
                for i in 0...24 {
                    let a = arc.from + ((arc.to - arc.from) * Double(i)) / 24
                    let x = arc.cx + arc.r * cos(a)
                    let y = arc.cy - arc.r * sin(a)
                    // Above its own centre line (a half-circle opening upward).
                    XCTAssertLessThanOrEqual(y, cy + 1e-6)
                    for f in fronts {
                        XCTAssertGreaterThanOrEqual(hypot(x - f.cx, y - f.cy), pattern.radius - 1e-6)
                    }
                }
            }
        }
        XCTAssertGreaterThan(cut, 0)
    }

    func testSeigaihaOppositeATopLeftLineNothingIsDrawnThroughAScaleInFront() throws {
        try checkNothingDrawnThroughAScaleInFront(.topLeft)
    }

    func testSeigaihaOppositeATopRightLineNothingIsDrawnThroughAScaleInFront() throws {
        try checkNothingDrawnThroughAScaleInFront(.topRight)
    }

    func testSeigaihaOppositeABottomLeftLineNothingIsDrawnThroughAScaleInFront() throws {
        try checkNothingDrawnThroughAScaleInFront(.bottomLeft)
    }

    func testSeigaihaOppositeABottomRightLineNothingIsDrawnThroughAScaleInFront() throws {
        try checkNothingDrawnThroughAScaleInFront(.bottomRight)
    }

    func testSeigaihaTheScalesComeUpRankByRankFromTheCornerAndEveryRankHasSome() throws {
        let pattern = try XCTUnwrap(seigaiha(block[.topLeft]!, .topLeft))
        let cornerX = partsArea.right
        for rank in 0..<pattern.rows {
            XCTAssertGreaterThan(LineParts.seigaihaSegments(pattern.scales, rank: rank).count, 0)
        }
        XCTAssertEqual(LineParts.seigaihaSegments(pattern.scales, rank: pattern.rows).count, 0)
        XCTAssertEqual(pattern.scales.map(\.rank).max(), pattern.rows - 1)
        // The scale on the corner itself is rank 0.
        let first = try XCTUnwrap(pattern.scales.first(where: { $0.rank == 0 }))
        XCTAssertEqual(cornerX - first.arcs[0].cx, pattern.radius, accuracy: 5e-9)
    }

    func testSeigaihaFewerRowsDownToThreeWhenTheBlockIsNearNoneWhenTheCornerIsTaken() throws {
        let fiveHigh = try XCTUnwrap(seigaiha(block[.topLeft]!, .topLeft)).box
        // A block reaching down to just above where four rows would start.
        // Rows r high: one radius and half a radius per further row.
        let threeHeight = R + (Double(3 - 1) * R) / 2
        let threeBoxY = partsArea.bottom - footRoom - threeHeight
        let near = SpikeRect(
            x: partsArea.left,
            y: partsArea.top,
            width: partsArea.right - partsArea.left,
            height: threeBoxY - LineParts.seigaihaClearance - 1 - partsArea.top
        )
        let shrunk = try XCTUnwrap(seigaiha(near, .topLeft))
        XCTAssertEqual(shrunk.rows, LineParts.seigaihaMinRows)
        XCTAssertEqual(shrunk.scales.count, 6)
        XCTAssertLessThan(shrunk.box.height, fiveHigh.height)
        XCTAssertNil(seigaiha(wholeArea, .center))
    }

    func testSeigaihaThinLinesOnlyTheWholePatternAddsWellUnder1Over255ToTheScreenAverage() throws {
        XCTAssertEqual(LineParts.seigaihaStroke, 1)
        XCTAssertEqual(LineParts.seigaihaInkOpacity, 0.25)
        XCTAssertEqual(LineParts.seigaihaAccentOpacity, 0.3)
        let pattern = try XCTUnwrap(seigaiha(block[.topLeft]!, .topLeft))
        // White ink on black, the accent's opacity: an upper bound for any palette.
        let ink = LineParts.seigaihaInkLength(pattern) * LineParts.seigaihaStroke * LineParts.seigaihaAccentOpacity
        XCTAssertLessThan((255 * ink) / (partsViewport.width * partsViewport.height), 1)
        // The chords drawn are no longer than the arcs they stand for.
        let points = pointsOf(pattern)
        var drawn: Double = 0
        for i in stride(from: 0, to: points.count, by: 2) {
            drawn += hypot(points[i + 1].x - points[i].x, points[i + 1].y - points[i].y)
        }
        XCTAssertLessThanOrEqual(drawn, LineParts.seigaihaInkLength(pattern) + 1e-6)
        XCTAssertGreaterThan(drawn, LineParts.seigaihaInkLength(pattern) * 0.99)
    }

    func testSeigaihaItSpreadsOver600msAndThenStandsStill() {
        XCTAssertEqual(LineParts.seigaihaSpreadMs, 600)
        let ranks = 5
        for rank in 0..<ranks {
            XCTAssertEqual(LineParts.seigaihaRankOpacity(elapsedMs: -10, rank: rank, ranks: ranks), 0)
            XCTAssertEqual(LineParts.seigaihaRankOpacity(elapsedMs: 0, rank: rank, ranks: ranks), 0)
            XCTAssertEqual(LineParts.seigaihaRankOpacity(elapsedMs: 600, rank: rank, ranks: ranks), 1)
            XCTAssertEqual(LineParts.seigaihaRankOpacity(elapsedMs: 60_000, rank: rank, ranks: ranks), 1)
            XCTAssertEqual(LineParts.seigaihaRankOpacity(elapsedMs: Double.infinity, rank: rank, ranks: ranks), 1)
            var previous: Double = 0
            for ms in stride(from: 0.0, through: 600.0, by: 20.0) {
                let o = LineParts.seigaihaRankOpacity(elapsedMs: ms, rank: rank, ranks: ranks)
                XCTAssertGreaterThanOrEqual(o, previous)
                previous = o
            }
        }
        // From the corner outward: a nearer rank is never behind a farther one.
        for ms in stride(from: 0.0, through: 600.0, by: 20.0) {
            for rank in 1..<ranks {
                XCTAssertGreaterThanOrEqual(
                    LineParts.seigaihaRankOpacity(elapsedMs: ms, rank: rank - 1, ranks: ranks),
                    LineParts.seigaihaRankOpacity(elapsedMs: ms, rank: rank, ranks: ranks)
                )
            }
        }
        XCTAssertEqual(LineParts.seigaihaRankOpacity(elapsedMs: 60, rank: 0, ranks: ranks), 0.5, accuracy: 5e-11)
    }

    // MARK: - beat-breath (the camera)

    func testBeatBreathOnePlus0_008TimesPulseOnATrustedGridUpTo0_012InASurge() {
        // BEAT_BREATH_SCALE is beatBreathBaseScale in Swift.
        let breathScale: Double = LineParts.beatBreathBaseScale
        XCTAssertEqual(breathScale, 0.008)
        XCTAssertEqual(LineParts.beatBreathSurgeScale, 0.012)
        XCTAssertEqual(LineParts.beatBreathScale(pulse: 1, surge: 0, confidence: 0.9, silent: false), 1.008, accuracy: 5e-13)
        XCTAssertEqual(LineParts.beatBreathScale(pulse: 0.5, surge: 0, confidence: 0.9, silent: false), 1.004, accuracy: 5e-13)
        XCTAssertEqual(LineParts.beatBreathScale(pulse: 0, surge: 0, confidence: 0.9, silent: false), 1)
        XCTAssertEqual(LineParts.beatBreathScale(pulse: 1, surge: 1, confidence: 0.9, silent: false), 1.012, accuracy: 5e-13)
        XCTAssertEqual(LineParts.beatBreathScale(pulse: 1, surge: 0.5, confidence: 0.9, silent: false), 1.01, accuracy: 5e-13)
    }

    func testBeatBreathItRestsInSilenceAndOnAGridTheEngineDoesNotTrust() {
        XCTAssertEqual(LineParts.beatBreathScale(pulse: 1, surge: 1, confidence: 0.9, silent: true), 1)
        XCTAssertEqual(LineParts.beatBreathScale(pulse: 1, surge: 1, confidence: 0.5, silent: false), 1)
        XCTAssertEqual(LineParts.beatBreathScale(pulse: 1, surge: 1, confidence: 0.2, silent: false), 1)
        XCTAssertEqual(LineParts.beatBreathScale(pulse: 1, surge: 0, confidence: 0.49, silent: false), 1)
        // It comes in over the next 0.1 of confidence, so crossing the line does not jump.
        XCTAssertEqual(LineParts.beatBreathScale(pulse: 1, surge: 0, confidence: 0.55, silent: false), 1.004, accuracy: 5e-11)
        XCTAssertEqual(LineParts.beatBreathScale(pulse: 1, surge: 0, confidence: 0.6, silent: false), 1.008, accuracy: 5e-11)
    }

    func testBeatBreathWhateverComesInTheScaleStaysBetween1And1_012() {
        let odd: [Double] = [Double.nan, Double.infinity, -Double.infinity, -3, 0, 0.3, 1, 5]
        for pulse in odd {
            for surge in odd {
                for confidence in odd {
                    let scale = LineParts.beatBreathScale(pulse: pulse, surge: surge, confidence: confidence, silent: false)
                    XCTAssertGreaterThanOrEqual(scale, 1)
                    XCTAssertLessThanOrEqual(scale, 1 + LineParts.beatBreathSurgeScale)
                }
            }
        }
    }
}
