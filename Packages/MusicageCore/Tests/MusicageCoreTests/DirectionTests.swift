import Foundation
import XCTest
@testable import MusicageCore

// Mirrors src/direction/__tests__ (Expo repo, commit 63e4e68): determinism,
// the rule book's headline cases, the palette families and the validator.
// Test lines are invented text, never real lyrics.
final class DirectionTests: XCTestCase {
    private let lines = [
        "あさひの まち ひかりの うた",
        "かぜが わたる ほしの みち",
        "よるの しずく つきの ふね",
        "あさひの まち ひかりの うた",
        "うみの そこ ひかる いし",
        "あさひの まち ひかりの うた",
    ]

    func testFnv1aMatchesKnownValues() {
        // FNV-1a of "" is the offset basis; of "a" a published test vector.
        XCTAssertEqual(fnv1a(""), 0x811c9dc5)
        XCTAssertEqual(fnv1a("a"), 0xe40c292c)
        XCTAssertEqual(fnv1a("foobar"), 0xbf9cf968)
    }

    func testDeterministic() {
        let a = directSongByRules(lines: lines, seed: "だれか/なにか")
        let b = directSongByRules(lines: lines, seed: "だれか/なにか")
        XCTAssertEqual(a, b)
        let c = directSongByRules(lines: lines, seed: "べつの/うた")
        XCTAssertNotEqual(a.lines.map(\.entrance), c.lines.map(\.entrance))
    }

    func testEntranceBudget() {
        var line = directSongByRules(lines: ["かな"], seed: "19").lines[0]
        line.entrance = .trace
        func fit(_ ms: Double?, glyphCount: Int = 20, periodMs: Double = 0) -> LineDirection {
            Motion.fittedDirection(line, glyphCount: glyphCount, periodMs: periodMs, displayMs: ms)
        }
        XCTAssertEqual(fit(nil).entrance, .trace)
        XCTAssertEqual(fit(1000).entrance, .fade)
        XCTAssertEqual(fit(500).entrance, .cut)
        XCTAssertEqual(fit(0).entrance, .cut)
        line.entrance = .fade
        line.exit = .condense
        XCTAssertEqual(fit(700).exit, .auto)
        XCTAssertEqual(fit(700).entrance, .fade)
        XCTAssertEqual(fit(1000).exit, .condense)
        line.entrance = .rise
        line.exit = .auto
        // 420 ms entrance + 155 ms beat-capped exit = 92% of 625 ms.
        XCTAssertEqual(fit(625, periodMs: 155).entrance, .rise)
        XCTAssertEqual(fit(624, periodMs: 155).entrance, .fade)
        line.entrance = .slide
        XCTAssertEqual(fit(1000, glyphCount: 10).entrance, .fade)
        XCTAssertEqual(fit(1000, glyphCount: 10, periodMs: 200).entrance, .slide)
    }

    func testStrongEntrancesStayWithFirstKime() {
        let peaks: Set<Entrance> = [.drop, .gather, .kakejiku, .unroll, .print]
        let calm: Set<Entrance> = [.cut, .fade, .rise, .trace, .print, .slide, .trackIn, .trackOut, .underLift, .kanjiFirst]
        for seed in 0..<64 {
            let d = directSongByRules(lines: ["かな！中", "ためし！", "つぎ!", "", "また！"], seed: String(seed))
            XCTAssertTrue(calm.contains(d.lines[0].entrance))
            XCTAssertTrue(peaks.contains(d.lines[1].entrance))
            XCTAssertTrue(calm.contains(d.lines[2].entrance))
            XCTAssertTrue(peaks.contains(d.lines[4].entrance))
            XCTAssertFalse(d.lines.contains { $0.entrance == .scatter })
        }
    }

    func testReplayReusesFirstDirectionAndReservesXLForAllAppearances() {
        let seed = (0..<64).map(String.init).first { repeatModeFor($0) == .replay }!
        let texts = ["仮の合図!", "仮の合図!", "", "仮の合図!"]
        let song = directSongByRules(lines: texts, seed: seed)
        XCTAssertEqual(song.repeatMode, .replay)
        XCTAssertEqual(song.lines[0], song.lines[1])
        XCTAssertEqual(song.lines[0], song.lines[3])
        XCTAssertEqual(song.lines[0].size, .xl)
        XCTAssertEqual(song.lines[0].camera, .beatBreath)
        XCTAssertNotEqual(song.lines[0].hold, .shake)
        XCTAssertNotNil(validateSongDirection(song, lineTexts: texts))
    }

    func testSectionTraitsAndNovelty() {
        let texts = (1...10).map { "仮の行\($0)" }
        let traits = lineTraitsOf(texts, mode: .promote)
        XCTAssertTrue(traits[7]!.sectionTail)
        XCTAssertTrue(traits[8]!.sectionHead)
        XCTAssertEqual(traits[8]!.section, 1)
        XCTAssertEqual(novelty(Entrance.cut, [.cut, .fade]), 0.2)
        XCTAssertEqual(novelty(Entrance.cut, [.cut, .fade, .rise]), 0.6)
        XCTAssertEqual(novelty(Entrance.cut, [.cut] + Array(repeating: .fade, count: 6)), 1)
    }

    func testSectionAndSongPalettesConnectParts() {
        let texts = (1...12).map { "仮想文字のかたち\($0)" }
        let firstSection = 0..<8
        var selected: Set<Entrance> = []
        for i in 0..<64 {
            let song = directSongByRules(lines: texts, seed: String(i))
            selected.formUnion(song.lines.map(\.entrance))
            XCTAssertLessThanOrEqual(Set(song.lines.map(\.entrance)).count, 6)
            XCTAssertLessThanOrEqual(Set(song.lines[firstSection].map(\.entrance)).count, 3)
            XCTAssertEqual(Set(song.lines[firstSection].map(\.hold)).count, 1)
            XCTAssertNotEqual(song.lines[7].hold, song.lines[8].hold)
        }
        XCTAssertTrue(selected.contains(.kanjiFirst))
    }

    func testWeightedSelectionMatchesExpoGoldenSequence() {
        let texts = (1...12).map { "かりのもじ\($0)" }
        let song = directSongByRules(lines: texts, seed: "19")
        XCTAssertEqual(song.lines.map(\.entrance), [
            .trackOut, .underLift, .print, .trackOut, .underLift, .print,
            .trackOut, .underLift, .trace, .trackOut, .underLift, .trace,
        ])
        XCTAssertEqual(song.lines.map(\.placement), [
            .center, .bottomRight, .center, .bottomRight, .center, .bottomRight,
            .topLeft, .center, .bottomLeft, .bottomRight, .bottomLeft, .center,
        ])
        XCTAssertEqual(song.lines[1].ornament, .none)
    }

    func testNewEntrancesShareTheDisplayBudget() {
        var line = directSongByRules(lines: ["仮の合図"], seed: "20").lines[0]
        line.exit = .auto
        line.ornament = .none
        line.entrance = .unroll
        XCTAssertEqual(Motion.fittedDirection(line, glyphCount: 4, periodMs: 500, displayMs: 1000).entrance, .fade)
        line.entrance = .underLift
        XCTAssertEqual(Motion.fittedDirection(line, glyphCount: 4, periodMs: 500, displayMs: 1000).entrance, .underLift)
        line.exit = .underSink
        let short = Motion.fittedDirection(line, glyphCount: 4, periodMs: 500, displayMs: 1000)
        XCTAssertEqual(short.exit, .auto)
        XCTAssertEqual(short.entrance, .underLift)
    }

    func testKanjiFirstMovesTwoGroupsTogether() {
        let leading = Motion.glyphTransform(MotionInput(entrance: .kanjiFirst, elapsedMs: 150, leadingGlyph: true))
        let delayed = Motion.glyphTransform(MotionInput(entrance: .kanjiFirst, elapsedMs: 150))
        XCTAssertEqual(leading.opacity, 0.5)
        XCTAssertEqual(delayed.opacity, 0)
        XCTAssertTrue(Motion.leadsKanjiFirst("仮"))
        XCTAssertTrue(Motion.leadsKanjiFirst("３"))
        XCTAssertFalse(Motion.leadsKanjiFirst("か"))
    }

    func testLongOrdinaryLinesExcludeTracking() {
        let texts = ["あいうえおかきくけこさしすせそ", "たちつてとなにぬねのはひふへほ"]
        for seed in 0..<64 {
            let lines = directSongByRules(lines: texts, seed: String(seed)).lines
            XCTAssertFalse(lines.contains { $0.entrance == .trackIn || $0.entrance == .trackOut })
        }
    }

    func testLongLatinLineKeepsLatinEntrancePreferences() {
        let preferred: Set<Entrance> = [.slide, .cut, .rise]
        for seed in 0..<64 {
            let line = directSongByRules(lines: ["synthetic text sample number twenty"], seed: String(seed)).lines[0]
            XCTAssertTrue(preferred.contains(line.entrance))
        }
    }

    func testBudgetsHold() {
        let direction = directSongByRules(lines: lines, seed: "だれか/なにか")
        XCTAssertLessThanOrEqual(Set(direction.lines.map(\.font)).count, 2)
        XCTAssertLessThanOrEqual(direction.lines.filter { $0.size == .xl }.count, 3)
        XCTAssertEqual(direction.tempoFeel, .sway)
        XCTAssertEqual(direction.idleGlyphs, SongDirection.defaultIdleGlyphs)
    }

    func testKanjiHeavyLineTakesMincho() {
        // 4 kanji in 10 chars: the implementation's 0.4 threshold case.
        let direction = directSongByRules(lines: ["山川海空あいうえおか"], seed: "x/y")
        XCTAssertEqual(direction.lines[0].font, .mincho)
    }

    func testRepeatedLineIsAccentedAndReturningIsPromoted() {
        let seed = (0..<64).map(String.init).first { repeatModeFor($0) == .promote }!
        let direction = directSongByRules(lines: lines, seed: seed)
        // "あさひの まち…" appears three times: accented every time.
        for i in [0, 3, 5] {
            XCTAssertTrue(direction.lines[i].accent, "line \(i)")
        }
        // Its returns take the peak treatment: pulse hold, centre placement.
        for i in [3, 5] {
            XCTAssertEqual(direction.lines[i].hold, .pulse, "line \(i)")
            XCTAssertEqual(direction.lines[i].placement, .center, "line \(i)")
            XCTAssertTrue(direction.lines[i].ornament == .frame || direction.lines[i].ornament == .circle, "line \(i)")
        }
        XCTAssertFalse(direction.lines[1].accent)
    }

    func testEntrancesDoNotRepeatWithinTwoShownLines() {
        let direction = directSongByRules(lines: (1...12).map { "かりのもじ\($0)" }, seed: "19")
        for i in direction.lines.indices {
            let recent = direction.lines[max(0, i - 2)..<i].map(\.entrance)
            XCTAssertFalse(recent.contains(direction.lines[i].entrance), "line \(i)")
        }
    }

    func testLongLineLiesDownAndNeverScatters() {
        let long = "これはとてもながいぎょうで よこにねかせないと おさまらない ぶんしょうです"
        let direction = directSongByRules(lines: [long], seed: "x/y")
        XCTAssertEqual(direction.lines[0].orientation, .horizontal)
        XCTAssertFalse(direction.lines[0].entrance == .scatter || direction.lines[0].entrance == .gather)
    }

    func testBlankLineGetsTheFixedDirection() {
        let direction = directSongByRules(lines: ["うた", "", "うた"], seed: "x/y")
        let blank = direction.lines[1]
        XCTAssertEqual(blank.size, .xs)
        XCTAssertEqual(blank.entrance, .fade)
        XCTAssertEqual(blank.hold, .still)
        XCTAssertFalse(blank.accent)
        XCTAssertNil(blank.placement)
    }

    func testPaletteFamilyByDictionary() {
        // 海・涙 point at 深海 (umi, grain); 夜・月 point at 藍 (ai, void).
        XCTAssertEqual(paletteFamilyFor(lines: ["海の涙"], seed: "x/y").key, .umi)
        XCTAssertEqual(paletteFamilyFor(lines: ["夜の月"], seed: "x/y").key, .ai)
        let fallback = paletteFamilyFor(lines: ["てすとの ぎょう"], seed: "だれか/なにか")
        XCTAssertEqual(fallback.key, paletteFamilies[Int(fnv1a("だれか/なにか") % 8)].key)
        let direction = directSongByRules(lines: ["海の涙"], seed: "x/y")
        XCTAssertEqual(direction.texture, .grain)
        XCTAssertEqual(paletteFamilyKeyFor(direction.palette), .umi)
    }

    func testPaletteContrastFloors() {
        for family in paletteFamilies {
            XCTAssertGreaterThanOrEqual(contrastRatio(family.palette.ink, family.palette.background), 10, family.key.rawValue)
            XCTAssertGreaterThanOrEqual(contrastRatio(family.palette.accent, family.palette.background), 3.5, family.key.rawValue)
        }
    }

    func testMixHexAndLight() {
        XCTAssertEqual(mixHex("#000000", "#FFFFFF", 0.5), "#808080")
        XCTAssertEqual(mixHex("#0E0D0C", "#0E0D0C", 0.7), "#0E0D0C")
        let palette = Palette(background: "#000000", ink: "#FFFFFF", accent: "#000000")
        XCTAssertEqual(lightHexFor(palette), mixHex("#FFFFFF", "#000000", 0.4))
        XCTAssertEqual(surgeInk(palette, surge: 0), "#FFFFFF")
        XCTAssertEqual(surgeAccent(palette, surge: 1), "#000000")
    }

    func testValidatorAcceptsRuleOutputAndRejectsBreaks() {
        let direction = directSongByRules(lines: lines, seed: "だれか/なにか")
        XCTAssertNotNil(validateSongDirection(direction, lineTexts: lines))
        var broken = direction
        broken.lines[0].emphasis = [999]
        XCTAssertNil(validateSongDirection(broken, lineTexts: lines))
        var wrongCount = direction
        wrongCount.lines.removeLast()
        XCTAssertNil(validateSongDirection(wrongCount, lineTexts: lines))
        var badColor = direction
        badColor.palette.background = "black"
        XCTAssertNil(validateSongDirection(badColor, lineTexts: lines))
    }
}

final class MotionPortTests: XCTestCase {
    private func input(_ configure: (inout MotionInput) -> Void) -> MotionInput {
        var input = MotionInput()
        configure(&input)
        return input
    }

    func testScatterStartsDisplacedAndSettles() {
        let start = Motion.glyphTransform(input { $0.entrance = .scatter; $0.glyphIndex = 0; $0.glyphCount = 5; $0.elapsedMs = 0; $0.seed = 1 })
        XCTAssertEqual(start.opacity, 0)
        let settled = Motion.glyphTransform(input { $0.entrance = .scatter; $0.glyphIndex = 4; $0.glyphCount = 5; $0.elapsedMs = 5_000; $0.seed = 1 })
        XCTAssertEqual(settled, .identity)
    }

    func testTraceRevealsGlyphByGlyph() {
        let early = Motion.glyphTransform(input { $0.entrance = .trace; $0.glyphIndex = 2; $0.glyphCount = 5; $0.elapsedMs = 0 })
        XCTAssertEqual(early.opacity, 0)
        let mid = Motion.glyphTransform(input { $0.entrance = .trace; $0.glyphIndex = 2; $0.glyphCount = 5; $0.elapsedMs = 120 + 60 })
        XCTAssertEqual(mid.opacity, 0.5, accuracy: 1e-9)
    }

    func testGatherComesFromAfar() {
        let start = Motion.glyphTransform(input { $0.entrance = .gather; $0.glyphIndex = 1; $0.glyphCount = 5; $0.elapsedMs = 0; $0.seed = 3 })
        XCTAssertEqual(start.opacity, 0)
        XCTAssertGreaterThan(abs(start.dx) + abs(start.dy), 0)
        let settled = Motion.glyphTransform(input { $0.entrance = .gather; $0.glyphIndex = 1; $0.glyphCount = 5; $0.elapsedMs = 700; $0.seed = 3 })
        XCTAssertEqual(settled, .identity)
    }

    func testScatterExitDisperses() {
        XCTAssertEqual(Motion.exitForEntrance(.gather), .scatter)
        XCTAssertEqual(Motion.exitForEntrance(.scatter), .scatter)
        let leaving = Motion.glyphTransform(input { $0.entrance = .scatter; $0.exiting = true; $0.elapsedMs = 210; $0.glyphCount = 5; $0.seed = 2 })
        XCTAssertEqual(leaving.opacity, 0.5, accuracy: 1e-9)
        // An exit anchored in the future holds the glyph in place.
        let held = Motion.glyphTransform(input { $0.entrance = .scatter; $0.exiting = true; $0.elapsedMs = -100; $0.glyphCount = 5 })
        XCTAssertEqual(held, .identity)
    }

    func testExitCappedAtOneBeat() {
        XCTAssertEqual(Motion.exitDurationMs(.drop, glyphCount: 5, periodMs: 200), 200)
        XCTAssertEqual(Motion.exitDurationMs(.drop, glyphCount: 5, periodMs: 0), 320)
        XCTAssertEqual(Motion.exitDurationMs(.cut, glyphCount: 5, periodMs: 0), 0)
    }

    func testDropHeadLandsOnBeat() {
        XCTAssertEqual(Motion.dropHeadMs(fireAtMs: 1_000, nextBeatAtMs: 1_400, periodMs: 500, confidence: 0.9), 1_400)
        XCTAssertEqual(Motion.dropHeadMs(fireAtMs: 1_000, nextBeatAtMs: 900, periodMs: 500, confidence: 0.9), 1_400)
        // Too far away, or not trusted: at once.
        XCTAssertEqual(Motion.dropHeadMs(fireAtMs: 1_000, nextBeatAtMs: 2_500, periodMs: 500, confidence: 0.9), 1_000)
        XCTAssertEqual(Motion.dropHeadMs(fireAtMs: 1_000, nextBeatAtMs: 1_400, periodMs: 500, confidence: 0.4), 1_000)
        XCTAssertEqual(Motion.dropHeadMs(fireAtMs: 1_000, nextBeatAtMs: 0, periodMs: 0, confidence: 0.9), 1_000)
    }

    func testAnchoredDropCrouchesBeforeLanding() {
        // Elapsed is measured from the landing: halfway through the
        // anticipation window the glyph is crouched below its size.
        let before = Motion.glyphTransform(input {
            $0.entrance = .drop; $0.elapsedMs = -100; $0.anticipationMs = 200; $0.glyphCount = 5
        })
        XCTAssertLessThan(before.scale, 1)
        XCTAssertGreaterThan(before.scale, 0.9)
        let landed = Motion.glyphTransform(input {
            $0.entrance = .drop; $0.elapsedMs = 0; $0.anticipationMs = 200; $0.glyphCount = 5
        })
        XCTAssertEqual(landed.dy, 0, accuracy: 1e-9)
        XCTAssertEqual(landed.scale, 1, accuracy: 1e-9)
    }

    func testSilentRoomRestsBeatDrivenHoldsButNotDrift() {
        let pulseSilent = Motion.glyphTransform(input {
            $0.entrance = .cut; $0.hold = .pulse; $0.elapsedMs = 1_000; $0.silent = true
            $0.timeMs = 10_000; $0.lastOnsetAtMs = 10_000; $0.periodMs = 500; $0.nextBeatAtMs = 10_500
        })
        XCTAssertEqual(pulseSilent, .identity)
        let driftSilent = Motion.glyphTransform(input {
            $0.entrance = .cut; $0.hold = .drift; $0.elapsedMs = 1_000; $0.silent = true; $0.seed = 1
        })
        XCTAssertNotEqual(driftSilent.dx, 0)
    }

    func testReducedMotion() {
        let shown = Motion.glyphTransform(input { $0.entrance = .drop; $0.elapsedMs = 0; $0.reducedMotion = true })
        XCTAssertEqual(shown, .identity)
        let gone = Motion.glyphTransform(input { $0.entrance = .drop; $0.elapsedMs = 0; $0.exiting = true; $0.reducedMotion = true })
        XCTAssertEqual(gone.opacity, 0)
    }
}

final class StageLayoutTests: XCTestCase {
    /// A trivial measure: every glyph advances one em, ascent -0.8em, descent 0.2em.
    private let measure: GlyphMeasure = { _, sizePx in
        GlyphMetrics(advance: sizePx, ascent: -0.8 * sizePx, descent: 0.2 * sizePx)
    }
    private let area = PrintArea(left: 24, right: 366, top: 100, bottom: 600, captionBaseline: 640)

    private func direction(size: DirectionSize, orientation: LineOrientationX = .vertical, placement: Placement? = nil) -> LineDirection {
        LineDirection(
            font: .gothic, weight: .regular, size: size, orientation: orientation,
            entrance: .fade, hold: .still, emphasis: [], accent: false, ornament: .none, placement: placement
        )
    }

    func testPrintAreaBands() {
        let viewport = StageViewport(width: 390, height: 844, insetTop: 47, insetBottom: 34)
        let area = StageLayout.printArea(viewport: viewport, captionAscent: -10)
        XCTAssertEqual(area.left, 24)
        XCTAssertEqual(area.right, 366)
        XCTAssertEqual(area.top, 47 + 28 + 24, accuracy: 1e-9)
        // controlsTop = 844 - 34 - 130 = 680; captionBaseline = 668; bottom = 668 - 10 - 24.
        XCTAssertEqual(area.captionBaseline, 668, accuracy: 1e-9)
        XCTAssertEqual(area.bottom, 634, accuracy: 1e-9)
    }

    func testVerticalLineIsOneColumnCentred() {
        let layout = StageLayout.layoutLine(
            text: "あいうえお", direction: direction(size: .m), viewportWidth: 390, measure: measure, area: area
        )
        XCTAssertEqual(layout.columns, 1)
        XCTAssertEqual(layout.glyphs.count, 5)
        XCTAssertEqual(layout.sizePx, 390 * 0.08, accuracy: 1e-9)
        XCTAssertEqual(layout.bounds.width, layout.sizePx, accuracy: 1e-9)
    }

    func testWideRotatedGlyphUsesItsAdvanceForSpacingBoundsAndWrapping() {
        let wideMeasure: GlyphMeasure = { scalar, sizePx in
            GlyphMetrics(advance: scalar == "W" ? 1.5 * sizePx : sizePx,
                         ascent: -0.8 * sizePx, descent: 0.2 * sizePx)
        }
        let layout = StageLayout.layoutLine(
            text: "WW", direction: direction(size: .m), viewportWidth: 400, measure: wideMeasure, area: area
        )
        XCTAssertEqual(layout.columns, 1)
        XCTAssertEqual(layout.glyphs[0].rotateDeg, 90)
        XCTAssertEqual(layout.glyphs[0].y, area.top, accuracy: 1e-9)
        XCTAssertEqual(layout.glyphs[1].y, area.top + 48, accuracy: 1e-9)
        XCTAssertEqual(layout.bounds.height, 96, accuracy: 1e-9)

        var shortArea = area
        shortArea.bottom = area.top + 80
        let wrapped = StageLayout.layoutLine(
            text: "WW", direction: direction(size: .m), viewportWidth: 400, measure: wideMeasure, area: shortArea
        )
        XCTAssertEqual(wrapped.columns, 2)
        XCTAssertEqual(wrapped.glyphs.map(\.line), [0, 1])
        XCTAssertEqual(wrapped.bounds.height, 48, accuracy: 1e-9)
    }

    func testLongVerticalLineStepsDownInsteadOfWrappingPastTwoColumns() {
        // At xl (62.4 px cells) 20 glyphs need 3 columns in 500 pt; the
        // layout retries smaller until two columns hold it.
        let text = String(repeating: "あ", count: 20)
        let layout = StageLayout.layoutLine(
            text: text, direction: direction(size: .xl), viewportWidth: 390, measure: measure, area: area
        )
        XCTAssertLessThanOrEqual(layout.columns, 2)
        XCTAssertLessThan(layout.sizePx, 390 * 0.16)
        XCTAssertEqual(layout.glyphs.count, 20)
    }

    func testPlacementMovesTheBlock() {
        let centred = StageLayout.layoutLine(
            text: "あい", direction: direction(size: .s, placement: .center), viewportWidth: 390, measure: measure, area: area
        )
        XCTAssertEqual(centred.bounds.x + centred.bounds.width / 2, (area.left + area.right) / 2, accuracy: 1e-6)
        let corner = StageLayout.layoutLine(
            text: "あい", direction: direction(size: .s, placement: .topLeft), viewportWidth: 390, measure: measure, area: area
        )
        XCTAssertEqual(corner.bounds.x, area.left, accuracy: 1e-6)
        XCTAssertEqual(corner.bounds.y, area.top, accuracy: 1e-6)
    }

    func testEmphasisGlyphIsOneSizeUp() {
        var dir = direction(size: .m)
        dir.emphasis = [1]
        let layout = StageLayout.layoutLine(
            text: "あいう", direction: dir, viewportWidth: 390, measure: measure, area: area
        )
        XCTAssertEqual(layout.glyphs[1].sizePx, 390 * 0.11, accuracy: 1e-9)
        XCTAssertEqual(layout.glyphs[0].sizePx, 390 * 0.08, accuracy: 1e-9)
        XCTAssertEqual(layout.emphasized, [1])
    }

    func testBlankLineLaysOutEmpty() {
        let layout = StageLayout.layoutLine(
            text: "   ", direction: direction(size: .m), viewportWidth: 390, measure: measure, area: area
        )
        XCTAssertTrue(layout.glyphs.isEmpty)
        XCTAssertEqual(layout.columns, 0)
    }
}
