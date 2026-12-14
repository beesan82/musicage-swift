import XCTest
@testable import MusicageCore

// Expectations from the Expo stage's tests (src/typesetting/__tests__/
// LyricStage.test.tsx: "context lines beside the line on stage" and
// "ornaments are printed marks, and everything keeps to the print area"),
// on the same fixture: a 390x844 viewport with insets 47 / 34, and the jest
// font (every glyph sizePx wide, ascent -0.88, descent 0.12). The lines are
// the Expo tests' own fictional ones.

private let stageViewport = StageViewport(width: 390, height: 844, insetTop: 47, insetBottom: 34)
private let jestMeasure: GlyphMeasure = { _, sizePx in
    GlyphMetrics(advance: sizePx, ascent: -sizePx * 0.88, descent: sizePx * 0.12)
}
private let stageArea = StageLayout.printArea(viewport: stageViewport, captionAscent: -390 * 0.045 * 0.88)
private let numeralAscent = -390 * 0.06 * 0.88
private let numeralDescent = 390 * 0.06 * 0.12
private let xs = 390 * 0.045

private func line(_ orientation: LineOrientationX, _ ornament: Ornament = .none) -> LineDirection {
    LineDirection(
        font: .gothic, weight: .regular, size: .m, orientation: orientation,
        entrance: .fade, hold: .still, emphasis: [], accent: false, ornament: ornament
    )
}

private func innerArea(_ direction: LineDirection) -> PrintArea {
    lineArea(
        stageArea, ornament: direction.ornament, orientation: direction.orientation,
        numeralAscent: numeralAscent, numeralDescent: numeralDescent
    )
}

/// The synced line is set with micro typesetting (design spec §9.3 rule 6),
/// as the Expo tests' stageLayout sets it.
private func stageLayout(_ text: String, _ direction: LineDirection) -> StageLayout.LineLayout {
    StageLayout.layoutLine(
        text: text, direction: direction, viewportWidth: stageViewport.width,
        measure: jestMeasure, area: innerArea(direction), micro: true
    )
}

private struct Box {
    var left: Double
    var right: Double
    var top: Double
    var bottom: Double
}

/// Each glyph at its own size (micro typesetting sets some above or below xs).
private func boxOf(_ layout: ContextLineLayout) -> Box {
    Box(
        left: layout.glyphs.map(\.x).min() ?? 0,
        right: layout.glyphs.map { $0.x + $0.sizePx }.max() ?? 0,
        top: layout.glyphs.map { $0.y - $0.sizePx * 0.88 }.min() ?? 0,
        bottom: layout.glyphs.map { $0.y + $0.sizePx * 0.12 }.max() ?? 0
    )
}

private let texts = ["遠い灯の下で", "窓のむこうに朝を数えている", "名前のない歌"]

final class ContextLineTests: XCTestCase {
    private func context(
        _ side: ContextSide, lines: [String] = texts, direction: LineDirection
    ) -> (layout: ContextLineLayout?, bounds: SpikeRect) {
        let main = stageLayout(lines[1], direction)
        let layout = contextLine(
            text: side == .prev ? lines[0] : lines[2], side: side,
            mainBounds: main.bounds, vertical: direction.orientation == .vertical,
            viewportWidth: stageViewport.width, area: innerArea(direction), measure: jestMeasure
        )
        return (layout, main.bounds)
    }

    func testConstants() {
        XCTAssertEqual(ContextLineConstants.opacity, 0.5)
        XCTAssertEqual(ContextLineConstants.gap, 28)
        XCTAssertEqual(ContextLineConstants.ruleWidth, 10)
        XCTAssertEqual(ContextLineConstants.ruleHeight, 2)
    }

    func testGlyphsAreTheNeighbourTextAtGothicXs() throws {
        let prev = try XCTUnwrap(context(.prev, direction: line(.horizontal)).layout)
        XCTAssertEqual(prev.glyphs.map(\.scalar), Array(texts[0].unicodeScalars))
        // Gothic xs, never enlarged for emphasis, with micro typesetting:
        // 遠い灯の下で — the head glyph 1.18; の and the closing で, each
        // right after a kanji, 0.78.
        let h = MicroTypeConstants.headScale
        let p = MicroTypeConstants.particleScale
        let expected = [xs * h, xs, xs, xs * p, xs, xs * p]
        XCTAssertEqual(prev.glyphs.count, expected.count)
        for (got, want) in zip(prev.glyphs.map(\.sizePx), expected) {
            XCTAssertEqual(got, want, accuracy: 1e-9)
        }
        XCTAssertEqual(prev.sizePx, xs)
    }

    /// LyricStage.test.tsx: the previous and next lines of the rules' own
    /// three-line song, at their micro typesetting sizes.
    func testContextLineSizesFollowMicroTypesetting() throws {
        let h = MicroTypeConstants.headScale
        let p = MicroTypeConstants.particleScale
        let bounds = SpikeRect(x: 100, y: 300, width: 120, height: 40)
        let prev = try XCTUnwrap(contextLine(
            text: "夜の底で", side: .prev, mainBounds: bounds, vertical: false,
            viewportWidth: stageViewport.width, area: stageArea, measure: jestMeasure
        ))
        let next = try XCTUnwrap(contextLine(
            text: "走れ！", side: .next, mainBounds: bounds, vertical: false,
            viewportWidth: stageViewport.width, area: stageArea, measure: jestMeasure
        ))
        let prevWant = [xs * h, xs * p, xs, xs * p]
        let nextWant = [xs * h, xs, xs]
        XCTAssertEqual(prev.glyphs.count, prevWant.count)
        XCTAssertEqual(next.glyphs.count, nextWant.count)
        for (got, want) in zip(prev.glyphs.map(\.sizePx), prevWant) { XCTAssertEqual(got, want, accuracy: 1e-9) }
        for (got, want) in zip(next.glyphs.map(\.sizePx), nextWant) { XCTAssertEqual(got, want, accuracy: 1e-9) }
    }

    func testBlankOrMissingNeighbourHasNoContextLine() {
        let direction = line(.horizontal)
        let main = stageLayout(texts[1], direction)
        for text in [nil, "", "   "] as [String?] {
            XCTAssertNil(contextLine(
                text: text, side: .prev, mainBounds: main.bounds, vertical: false,
                viewportWidth: stageViewport.width, area: stageArea, measure: jestMeasure
            ))
        }
    }

    func testBesideAHorizontalLinePrevRightAlignedAboveNextLeftAlignedBelow() throws {
        let direction = line(.horizontal)
        let (prevLayout, bounds) = context(.prev, direction: direction)
        let (nextLayout, _) = context(.next, direction: direction)
        let prev = try XCTUnwrap(prevLayout)
        let next = try XCTUnwrap(nextLayout)
        XCTAssertEqual(boxOf(prev).bottom, bounds.y - 28, accuracy: 1e-5)
        XCTAssertEqual(boxOf(next).top, bounds.y + bounds.height + 28, accuracy: 1e-5)
        // prev ends, rule included, at the line's right edge; next starts,
        // rule included, at its left edge.
        XCTAssertEqual(prev.rule.x + prev.rule.width, bounds.x + bounds.width, accuracy: 1e-5)
        XCTAssertGreaterThan(prev.rule.x, boxOf(prev).right)
        XCTAssertEqual(next.rule.x, bounds.x, accuracy: 1e-5)
        XCTAssertLessThan(next.rule.x + next.rule.width, boxOf(next).left)
        XCTAssertEqual(prev.rule.width, 10)
        XCTAssertEqual(prev.rule.height, 2)
    }

    func testBesideAVerticalColumnBlockPrevUpperRightNextLowerLeft() throws {
        let direction = line(.vertical)
        let (prevLayout, bounds) = context(.prev, direction: direction)
        let (nextLayout, _) = context(.next, direction: direction)
        let prev = boxOf(try XCTUnwrap(prevLayout))
        let next = boxOf(try XCTUnwrap(nextLayout))
        XCTAssertGreaterThanOrEqual(prev.left, bounds.x + bounds.width + 28 - 1e-6)
        XCTAssertLessThan(prev.top, bounds.y + bounds.height / 2)
        XCTAssertLessThanOrEqual(next.right, bounds.x - 28 + 1e-6)
        XCTAssertGreaterThan(next.bottom, bounds.y + bounds.height / 2)
    }

    func testContextLinesStayInsideThePrintAreaBesideALongVerticalLine() throws {
        let long = ["遠い灯の下で", "窓のむこうに朝を数えているまだ名前のない歌をひとつ", "名前のない歌"]
        let direction = line(.vertical)
        for side in [ContextSide.prev, .next] {
            let box = boxOf(try XCTUnwrap(context(side, lines: long, direction: direction).layout))
            XCTAssertGreaterThanOrEqual(box.top, stageArea.top - 1e-6)
            XCTAssertLessThanOrEqual(box.bottom, stageArea.bottom + 1e-6)
            XCTAssertGreaterThanOrEqual(box.left, stageArea.left - 1e-6)
            XCTAssertLessThanOrEqual(box.right, stageArea.right + 1e-6)
        }
    }

    func testANextLineOfManyRowsIsPulledUpOffTheReservedBand() throws {
        let longNext = String(repeating: "朝を数えて", count: 24)
        let lines = ["遠い灯の下で", "窓のむこうに朝を数えている", longNext]
        let next = try XCTUnwrap(context(.next, lines: lines, direction: line(.horizontal)).layout)
        let box = boxOf(next)
        let controlsTop = stageViewport.height - stageViewport.insetBottom - (18 + 48 + 16 + 48)
        XCTAssertLessThan(stageArea.bottom, controlsTop)
        XCTAssertLessThanOrEqual(box.bottom, stageArea.bottom + 1e-6)
        XCTAssertLessThanOrEqual(next.rule.y + next.rule.height, stageArea.bottom + 1e-6)
        XCTAssertGreaterThanOrEqual(box.top, stageArea.top - 1e-6)
    }
}

final class OrnamentTests: XCTestCase {
    func testRuleIs3Wide12PastEachEnd8BelowAHorizontalLine() {
        let direction = line(.horizontal, .rule)
        let bounds = stageLayout(texts[1], direction).bounds
        let rule = ornamentRule(bounds: bounds, orientation: .horizontal)
        XCTAssertEqual(OrnamentConstants.ruleWidth, 3)
        XCTAssertEqual(OrnamentConstants.ruleInkOpacity, 0.7)
        XCTAssertEqual(rule, OrnamentSegment(
            x1: bounds.x - 12, y1: bounds.y + bounds.height + 8,
            x2: bounds.x + bounds.width + 12, y2: bounds.y + bounds.height + 8
        ))
    }

    func testRuleRunsToTheRightOfAVerticalLine() {
        let bounds = SpikeRect(x: 100, y: 200, width: 30, height: 300)
        XCTAssertEqual(
            ornamentRule(bounds: bounds, orientation: .vertical),
            OrnamentSegment(x1: 138, y1: 188, x2: 138, y2: 512)
        )
    }

    func testFrameIs8OutsideTheLineWithAHairline4FurtherOut() {
        let direction = line(.horizontal, .frame)
        let bounds = stageLayout(texts[1], direction).bounds
        let frame = ornamentFrame(bounds: bounds)
        func around(_ gap: Double) -> SpikeRect {
            SpikeRect(x: bounds.x - gap, y: bounds.y - gap, width: bounds.width + 2 * gap, height: bounds.height + 2 * gap)
        }
        XCTAssertEqual(frame.inner, around(8))
        XCTAssertEqual(frame.outer, around(12))
        XCTAssertEqual(OrnamentConstants.frameOpacity, 0.6)
        XCTAssertEqual(OrnamentConstants.frameWidth, 1.5)
        XCTAssertEqual(OrnamentConstants.frameOuterWidth, 0.5)
    }

    func testCircleRadiusIsSixTenthsOfTheLineHeight() {
        let direction = line(.horizontal, .circle)
        let bounds = stageLayout(texts[1], direction).bounds
        let circle = ornamentCircle(bounds: bounds, area: stageArea)
        XCTAssertEqual(circle.radius, bounds.height * 0.6, accuracy: 1e-5)
        XCTAssertEqual(OrnamentConstants.circleWidth, 1.5)
        XCTAssertEqual(OrnamentConstants.circleOpacity, 0.7)
    }

    func testCircleRadiusIsCappedToThePrintArea() {
        // A tall block near the left edge: the radius touches that edge.
        let bounds = SpikeRect(x: stageArea.left + 10, y: stageArea.top + 100, width: 20, height: 400)
        let circle = ornamentCircle(bounds: bounds, area: stageArea)
        XCTAssertEqual(circle.radius, 20 - 0.75, accuracy: 1e-9)
    }

    func testGridIsThePrintAreaInThreeColumnsAndFiveRows() {
        let grid = ornamentGrid(area: stageArea)
        XCTAssertEqual(grid.count, 4 + 6)
        XCTAssertEqual(OrnamentConstants.gridOpacity, 0.1)
        XCTAssertEqual(OrnamentConstants.gridWidth, 1)
        XCTAssertEqual(grid[0], OrnamentSegment(
            x1: stageArea.left + 0.5, y1: stageArea.top + 0.5,
            x2: stageArea.left + 0.5, y2: stageArea.bottom - 0.5
        ))
        XCTAssertEqual(grid[9].y1, stageArea.bottom - 0.5, accuracy: 1e-9)
        XCTAssertEqual(grid[9].x2, stageArea.right - 0.5, accuracy: 1e-9)
    }

    func testNumeralSitsAtTheTopRightWithA24By2RuleUnderIt() {
        let s = 390 * 0.06
        XCTAssertEqual(ornamentNumeralText(bar: 123), "23")
        let numeral = ornamentNumeral(
            area: stageArea, textWidth: 2 * s, ascent: numeralAscent, descent: numeralDescent
        )
        XCTAssertEqual(numeral.textX + 2 * s, stageArea.right, accuracy: 1e-5)
        XCTAssertEqual(numeral.baseline - s * 0.88, stageArea.top, accuracy: 1e-5)
        XCTAssertEqual(numeral.rule.width, 24)
        XCTAssertEqual(numeral.rule.height, 2)
        XCTAssertEqual(numeral.rule.x + numeral.rule.width, stageArea.right, accuracy: 1e-5)
        XCTAssertGreaterThan(numeral.rule.y, numeral.baseline)
    }

    func testReachPerOrnament() {
        XCTAssertEqual(
            ornamentReach(.rule, orientation: .horizontal, numeralAscent: numeralAscent, numeralDescent: numeralDescent),
            OrnamentReach(top: 0, right: 12, bottom: 9.5, left: 12)
        )
        XCTAssertEqual(
            ornamentReach(.rule, orientation: .vertical, numeralAscent: numeralAscent, numeralDescent: numeralDescent),
            OrnamentReach(top: 12, right: 9.5, bottom: 12, left: 0)
        )
        XCTAssertEqual(
            ornamentReach(.frame, orientation: .horizontal, numeralAscent: numeralAscent, numeralDescent: numeralDescent),
            OrnamentReach(top: 12.25, right: 12.25, bottom: 12.25, left: 12.25)
        )
        let numeral = ornamentReach(.numeral, orientation: .horizontal, numeralAscent: numeralAscent, numeralDescent: numeralDescent)
        XCTAssertEqual(numeral.top, 390 * 0.06 + 4 + 2 + 12, accuracy: 1e-9)
        XCTAssertEqual(numeral.bottom, 0)
        for ornament in [Ornament.none, .grid, .circle] {
            XCTAssertEqual(
                ornamentReach(ornament, orientation: .vertical, numeralAscent: numeralAscent, numeralDescent: numeralDescent),
                .none
            )
        }
    }

    /// The Expo sweep: the line, its context lines and its ornament stay
    /// inside the print area, for every ornament and both orientations.
    func testLineContextAndOrnamentStayInsideThePrintAreaForEveryOrnament() {
        let long = ["遠い灯の下で", "窓のむこうに朝を数えているまだ名前のない歌をひとつ", "名前のない歌"]
        let slack = 1e-6
        func assertInside(_ left: Double, _ top: Double, _ right: Double, _ bottom: Double, _ label: String) {
            XCTAssertGreaterThanOrEqual(left, stageArea.left - slack, label)
            XCTAssertGreaterThanOrEqual(top, stageArea.top - slack, label)
            XCTAssertLessThanOrEqual(right, stageArea.right + slack, label)
            XCTAssertLessThanOrEqual(bottom, stageArea.bottom + slack, label)
        }
        for orientation in [LineOrientationX.horizontal, .vertical] {
            for ornament in [Ornament.rule, .frame, .circle, .grid, .numeral, .none] {
                let label = "\(orientation.rawValue) \(ornament.rawValue)"
                let direction = line(orientation, ornament)
                let inner = innerArea(direction)
                let b = stageLayout(long[1], direction).bounds
                assertInside(b.x, b.y, b.x + b.width, b.y + b.height, label + " line")
                for side in [ContextSide.prev, .next] {
                    guard let context = contextLine(
                        text: side == .prev ? long[0] : long[2], side: side, mainBounds: b,
                        vertical: orientation == .vertical, viewportWidth: stageViewport.width,
                        area: inner, measure: jestMeasure
                    ) else {
                        XCTFail(label + " context")
                        continue
                    }
                    let box = boxOf(context)
                    assertInside(box.left, box.top, box.right, box.bottom, label + " context")
                    assertInside(
                        context.rule.x, context.rule.y,
                        context.rule.x + context.rule.width, context.rule.y + context.rule.height,
                        label + " context rule"
                    )
                }
                switch ornament {
                case .rule:
                    let r = ornamentRule(bounds: b, orientation: orientation)
                    let half = OrnamentConstants.ruleWidth / 2
                    if orientation == .vertical {
                        assertInside(r.x1 - half, r.y1, r.x2 + half, r.y2, label + " rule")
                    } else {
                        assertInside(r.x1, r.y1 - half, r.x2, r.y2 + half, label + " rule")
                    }
                case .frame:
                    let outer = ornamentFrame(bounds: b).outer
                    let half = OrnamentConstants.frameOuterWidth / 2
                    assertInside(
                        outer.x - half, outer.y - half,
                        outer.x + outer.width + half, outer.y + outer.height + half, label + " frame"
                    )
                case .circle:
                    let c = ornamentCircle(bounds: b, area: stageArea)
                    let reach = c.radius + OrnamentConstants.circleWidth / 2
                    assertInside(c.cx - reach, c.cy - reach, c.cx + reach, c.cy + reach, label + " circle")
                case .grid:
                    for s in ornamentGrid(area: stageArea) {
                        assertInside(s.x1 - 0.5, s.y1 - 0.5, s.x2 + 0.5, s.y2 + 0.5, label + " grid")
                    }
                case .numeral:
                    let s = 390 * 0.06
                    let n = ornamentNumeral(area: stageArea, textWidth: 2 * s, ascent: numeralAscent, descent: numeralDescent)
                    assertInside(n.textX, n.baseline + numeralAscent, n.textX + 2 * s, n.baseline + numeralDescent, label + " numeral")
                    assertInside(n.rule.x, n.rule.y, n.rule.x + n.rule.width, n.rule.y + n.rule.height, label + " numeral rule")
                    // The line starts below the numeral's block.
                    XCTAssertGreaterThanOrEqual(b.y, n.rule.y + n.rule.height + OrnamentConstants.numeralSpace - slack, label)
                case .none, .colophon, .seigaiha, .bouten:
                    break
                }
            }
        }
    }
}
