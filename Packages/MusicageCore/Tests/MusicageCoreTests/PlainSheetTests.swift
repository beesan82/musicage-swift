import Foundation
import XCTest
@testable import MusicageCore

// Port of src/typesetting/__tests__/plainSheet.test.ts (Expo repo): the lyric
// sheet (PlainSheet.swift). The measure is the jest Font's: every glyph
// sizePx wide, ascent -0.88, descent 0.12. Every text here is fictional,
// taken from the TypeScript tests as they are.

private enum Fixture {
    static let viewport = StageViewport(width: 390, height: 844, insetTop: 47, insetBottom: 34)
    static func measure(_ scalar: Unicode.Scalar, _ sizePx: Double) -> GlyphMetrics {
        GlyphMetrics(advance: sizePx, ascent: -sizePx * 0.88, descent: sizePx * 0.12)
    }
    static let xs: Double = 390 * DirectionSize.xs.ratio
    static let s: Double = 390 * DirectionSize.s.ratio
    static let area = StageLayout.printArea(viewport: viewport, captionAscent: -xs * 0.88)
    static let faces = IdleFaces.unrecognized
    static let song = IdleTrack(title: "架空の歌", artist: "架空の人")
    static let steps = PlainSheetConstants.sizeSteps
    static let pitch: Double = s * steps[0].leading
    static let floorIndex = steps.count - 1
    static let floorPx: Double = 390 * steps[steps.count - 1].ratio
    static let squeezed = steps.count
    static let eps: Double = 1e-6
    /// toBeCloseTo(x, 6) in jest: within 0.5e-6.
    static let close6: Double = 5e-7
    /// toBeCloseTo(x, 9) in jest: within 0.5e-9.
    static let close9: Double = 5e-10
    /// The foot of the body's room: above the meter's room.
    static let bodyFoot: Double = area.bottom - MeterConstants.maxHeight - 20
    /// A room for fitPlainBody of its own: 342 wide, 392 tall (about the stage's).
    static let room = PlainRoom(left: area.left, right: area.right, top: 180, bottom: 572)
}

/// /[぀-ヿ一-鿿]/ of the TypeScript test's `fit`.
private func hasKanaOrKanji(_ text: String) -> Bool {
    text.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) || (0x4E00...0x9FFF).contains($0.value) }
}

/// /\s/ of JavaScript, as far as these texts go.
private func isSpace(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.value {
    case 0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x20, 0xA0, 0x3000: return true
    default: return false
    }
}

private func scalars(_ text: String) -> [Unicode.Scalar] {
    Array(text.unicodeScalars)
}

/// Every printed character of the body, in drawing order (spaces dropped).
private func printedOf(_ body: PlainBodyFit) -> [Unicode.Scalar] {
    body.runs.flatMap { Array($0.text.unicodeScalars) }.filter { $0 != " " }
}

/// The text without its blanks.
private func textOf(_ text: String) -> [Unicode.Scalar] {
    text.unicodeScalars.filter { !isSpace($0) }
}

private func repeated(_ text: String, _ count: Int) -> String {
    String(repeating: text, count: count)
}

private func lines(_ count: Int, _ line: (Int) -> String) -> String {
    (0..<count).map(line).joined(separator: "\n")
}

final class PlainSheetTests: XCTestCase {
    private func fit(_ text: String, room: PlainRoom = Fixture.room) -> PlainBodyFit {
        fitPlainBody(
            plainParagraphs(text),
            orientation: hasKanaOrKanji(text) ? .vertical : .horizontal,
            room: room,
            measure: Fixture.measure,
            viewportWidth: 390
        )
    }

    private func composeOptional(_ text: String, track: IdleTrack = Fixture.song) -> PlainSheet? {
        composePlainSheet(
            track: track, text: text, faces: Fixture.faces, viewportWidth: Fixture.viewport.width,
            area: Fixture.area, measureFor: { _, _ in Fixture.measure }
        )
    }

    private func compose(
        _ text: String, track: IdleTrack = Fixture.song, file: StaticString = #filePath, line: UInt = #line
    ) throws -> PlainSheet {
        try XCTUnwrap(composeOptional(text, track: track), "expected a lyric sheet", file: file, line: line)
    }

    /// The top of the body's room: under the heading's rule and the body gap.
    private func bodyTop(of sheet: PlainSheet) -> Double {
        sheet.rule.y + sheet.rule.height + 20
    }

    /// The body's own box lies inside the room.
    private func expectWithin(
        _ body: PlainBodyFit, _ room: PlainRoom, file: StaticString = #filePath, line: UInt = #line
    ) {
        let b = body.bounds
        XCTAssertGreaterThanOrEqual(b.x, room.left - Fixture.eps, file: file, line: line)
        XCTAssertLessThanOrEqual(b.x + b.width, room.right + Fixture.eps, file: file, line: line)
        XCTAssertGreaterThanOrEqual(b.y, room.top - Fixture.eps, file: file, line: line)
        XCTAssertLessThanOrEqual(b.y + b.height, room.bottom + Fixture.eps, file: file, line: line)
    }

    // MARK: - plainParagraphs

    func testParagraphsSplitAtLineBreaksTrimAndCollapseBlanks() {
        XCTAssertEqual(
            plainParagraphs("\n\n  灯の  ない部屋 \r\n針を下ろす\n\n\n \n\u{3000}\n回る\r黒い円\n\n"),
            [
                ["灯の ない部屋", "針を下ろす"],
                ["回る", "黒い円"],
            ]
        )
    }

    func testNothingPrintableIsNoParagraphAtAll() {
        XCTAssertEqual(plainParagraphs(""), [])
        XCTAssertEqual(plainParagraphs(" \n\n\t\n\u{3000}"), [])
    }

    func testASingleLineIsOneParagraphOfOneLine() {
        XCTAssertEqual(plainParagraphs("ひとつだけ"), [["ひとつだけ"]])
    }

    // MARK: - wrapPlainLine (unit extents: limit 5, indent 1)

    private func wrap(_ line: String) -> [String] {
        wrapPlainLine(line, limit: 5, indent: 1) { _ in 1 }
    }

    func testWrapALineThatFitsIsOneRow() {
        XCTAssertEqual(wrap("あいう"), ["あいう"])
    }

    func testWrapFurtherRowsAreOneShorter() {
        XCTAssertEqual(wrap("あいうえおかきくけこさし"), ["あいうえお", "かきくけ", "こさし"])
    }

    func testWrapALatinWordIsNotBrokenAndSpacesNeverStartOrEndARow() {
        XCTAssertEqual(wrap("ab cd efg"), ["ab cd", "efg"])
        XCTAssertEqual(wrap("あいうえお かき"), ["あいうえお", "かき"])
    }

    func testWrapAWordLongerThanARowIsBrokenByCharacters() {
        XCTAssertEqual(wrap("abcdefghij"), ["abcde", "fghi", "j"])
    }

    func testWrapClosingPunctuationNeverStartsARow() {
        XCTAssertEqual(wrap("あいうえお。"), ["あいうえ", "お。"])
        XCTAssertEqual(wrap("あいうえお」かき"), ["あいうえ", "お」かき"])
    }

    func testWrapARowOfOneTokenKeepsIt() {
        XCTAssertEqual(wrap("abcde。"), ["abcde", "。"])
    }

    // MARK: - fillTiers

    private var rowCounter = 0

    private func row() -> PlainSlot {
        rowCounter += 1
        return PlainSlot(text: "r\(rowCounter)", continued: false)
    }

    /// A paragraph of `count` one-row lines.
    private func para(_ count: Int) -> [[PlainSlot]] {
        (0..<count).map { _ in [row()] }
    }

    private func texts(_ tiers: [[PlainSlot?]]) -> [[String?]] {
        tiers.map { $0.map { $0?.text } }
    }

    private func flat(_ tiers: [[PlainSlot?]]) -> [String] {
        tiers.flatMap { $0 }.compactMap { $0?.text }
    }

    func testFillKeepingParagraphsThatFitShareATier() {
        rowCounter = 0
        let tiers = fillTiers([para(3), para(3)], capacity: 10, keepParagraphs: true)
        XCTAssertEqual(texts(tiers), [["r1", "r2", "r3", nil, "r4", "r5", "r6"]])
    }

    func testFillKeepingAParagraphThatDoesNotFitStartsTheNextTier() {
        rowCounter = 0
        let tiers = fillTiers([para(8), para(4)], capacity: 10, keepParagraphs: true)
        XCTAssertEqual(tiers.map(\.count), [8, 4])
    }

    func testFillKeepingALongParagraphBreaksBetweenLinesALongLineBetweenRows() {
        rowCounter = 0
        XCTAssertEqual(fillTiers([para(25)], capacity: 10, keepParagraphs: true).map(\.count), [10, 10, 5])
        let longLine: [[PlainSlot]] = [(0..<12).map { PlainSlot(text: "w\($0)", continued: $0 > 0) }]
        XCTAssertEqual(fillTiers([longLine], capacity: 10, keepParagraphs: true).map(\.count), [10, 2])
    }

    func testFillKeepingAWrappedLineInOneTierWhenItFitsInAFreshOne() {
        rowCounter = 0
        let twoRows = [PlainSlot(text: "a", continued: false), PlainSlot(text: "b", continued: true)]
        XCTAssertEqual(
            texts(fillTiers([para(9) + [twoRows]], capacity: 10, keepParagraphs: true)),
            [
                ["r1", "r2", "r3", "r4", "r5", "r6", "r7", "r8", "r9"],
                ["a", "b"],
            ]
        )
    }

    func testFillFlowingFillsEachTierInTurn() {
        rowCounter = 0
        let paragraphs = [para(6), para(6), para(6)]
        XCTAssertEqual(fillTiers(paragraphs, capacity: 10, keepParagraphs: true).count, 3)
        rowCounter = 0
        XCTAssertEqual(
            texts(fillTiers([para(6), para(6), para(6)], capacity: 10, keepParagraphs: false)),
            [
                ["r1", "r2", "r3", "r4", "r5", "r6", nil, "r7", "r8", "r9"],
                ["r10", "r11", "r12", nil, "r13", "r14", "r15", "r16", "r17", "r18"],
            ]
        )
    }

    func testFillFlowingTheEmptySlotNeverEndsATier() {
        rowCounter = 0
        XCTAssertEqual(
            texts(fillTiers([para(9), para(2)], capacity: 10, keepParagraphs: false)),
            [
                ["r1", "r2", "r3", "r4", "r5", "r6", "r7", "r8", "r9"],
                ["r10", "r11"],
            ]
        )
    }

    func testFillEveryRowAppearsExactlyOnceInOrderWhateverTheCapacity() {
        for keep in [true, false] {
            rowCounter = 0
            let paragraphs = [para(2), para(7), para(1), para(13), para(4)]
            let all = paragraphs.flatMap { $0 }.flatMap { $0 }.map(\.text)
            for cap in [0, 1, 2, 3, 5, 10, 40] {
                let tiers = fillTiers(paragraphs, capacity: cap, keepParagraphs: keep)
                XCTAssertEqual(flat(tiers), all, "keep \(keep), capacity \(cap)")
                for tier in tiers {
                    XCTAssertLessThanOrEqual(tier.count, max(1, cap), "keep \(keep), capacity \(cap)")
                    XCTAssertFalse(tier.isEmpty)
                    if let first = tier.first { XCTAssertNotNil(first, "keep \(keep), capacity \(cap)") }
                    if let last = tier.last { XCTAssertNotNil(last, "keep \(keep), capacity \(cap)") }
                }
            }
        }
    }

    // MARK: - fitPlainBody: the whole text on one sheet, as large as it will go

    func testFitAShortTextIsSetAtSInOneTier() {
        let body = fit("灯のない部屋\n針を下ろす")
        XCTAssertEqual(body.step, 0)
        XCTAssertEqual(body.tiers, 1)
        XCTAssertEqual(body.sizePx, Fixture.s)
        XCTAssertEqual(body.leading, Fixture.steps[0].leading)
        XCTAssertEqual(printedOf(body), scalars("灯のない部屋針を下ろす"))
    }

    func testFitATextTooLongForSStepsDownToTheFirstSizeThatHoldsItAll() {
        // Twelve columns: s holds 9 across the room, the next step 10, the one after 12.
        let text = lines(12) { _ in "あいうえおかき" }
        let body = fit(text)
        XCTAssertEqual(body.step, 2)
        XCTAssertEqual(body.tiers, 1)
        XCTAssertEqual(body.sizePx, 390 * Fixture.steps[2].ratio, accuracy: Fixture.close9)
        XCTAssertEqual(body.leading, Fixture.steps[2].leading)
        XCTAssertEqual(printedOf(body), textOf(text))
        expectWithin(body, Fixture.room)
    }

    func testTheSizeStepsGoDownAndTheirLeadingTightens() {
        let steps = Fixture.steps
        XCTAssertEqual(steps.count, 6)
        XCTAssertEqual(steps[0].ratio, DirectionSize.s.ratio)
        for i in 1..<steps.count {
            XCTAssertLessThan(steps[i].ratio, steps[i - 1].ratio)
            XCTAssertLessThanOrEqual(steps[i].leading, steps[i - 1].leading)
        }
    }

    func testFitVerticalPastTheFloorTiersStackedDownTheRoom() throws {
        // 26 columns (three paragraphs of eight, two empty columns): the floor holds 19 across.
        let text = (0..<3).map { p in lines(8) { _ in "あいう\(p)え" } }.joined(separator: "\n\n")
        let body = fit(text)
        let room = Fixture.room
        let floorPx = Fixture.floorPx
        XCTAssertEqual(body.step, Fixture.floorIndex)
        XCTAssertEqual(body.tiers, 2)
        XCTAssertEqual(body.sizePx, floorPx, accuracy: Fixture.close9)
        XCTAssertEqual(printedOf(body), textOf(text))
        expectWithin(body, room)
        let gap = floorPx * PlainSheetConstants.tierGap
        let tierSpan = (room.bottom - room.top - gap) / 2
        // The third paragraph starts the lower tier, in its rightmost column.
        let thirdStart = try XCTUnwrap(body.runs.firstIndex { $0.text == "2" })
        let third = body.runs[thirdStart - 3]
        XCTAssertEqual(third.text, "あ")
        XCTAssertEqual(third.x + floorPx / 2, room.right - floorPx / 2, accuracy: Fixture.close6)
        XCTAssertGreaterThan(third.y, room.top + tierSpan + gap)
        // The first two share the upper tier.
        let secondStart = try XCTUnwrap(body.runs.firstIndex { $0.text == "1" })
        let second = body.runs[secondStart - 3]
        XCTAssertLessThan(second.y, room.top + tierSpan)
        XCTAssertLessThan(second.x, body.runs[0].x)
    }

    func testFitHorizontalPastTheFloorTiersSideBySide() throws {
        // 30 rows: the floor holds 21 down the room.
        let text = lines(30) { _ in "abc def" }
        let body = fit(text)
        let room = Fixture.room
        XCTAssertEqual(body.step, Fixture.floorIndex)
        XCTAssertEqual(body.tiers, 2)
        XCTAssertEqual(body.runs.count, 30)
        let gap = Fixture.floorPx * PlainSheetConstants.tierGap
        let tierSpan = (room.right - room.left - gap) / 2
        XCTAssertGreaterThanOrEqual(tierSpan, PlainSheetConstants.minTierEm * Fixture.floorPx)
        var lefts: [Double] = []
        for run in body.runs where !lefts.contains(run.x) { lefts.append(run.x) }
        XCTAssertEqual(lefts.count, 2)
        guard lefts.count == 2 else { return }
        XCTAssertEqual(lefts[0], room.left, accuracy: Fixture.close6)
        XCTAssertEqual(lefts[1], room.left + tierSpan + gap, accuracy: Fixture.close6)
        // The second tier starts again at the top.
        let firstOfSecond = try XCTUnwrap(body.runs.first { $0.x == lefts[1] })
        XCTAssertEqual(firstOfSecond.y, body.runs[0].y, accuracy: Fixture.close6)
        expectWithin(body, room)
    }

    func testFitFlowsAcrossTiersWhenKeepingParagraphsWholeWouldTakeAnother() {
        // Three paragraphs of twelve columns: kept whole they need three tiers of 19, flowing they fill two.
        let text = (0..<3).map { _ in lines(12) { _ in "あいう" } }.joined(separator: "\n\n")
        let body = fit(text)
        XCTAssertEqual(body.step, Fixture.floorIndex)
        XCTAssertEqual(body.tiers, 2)
        XCTAssertEqual(printedOf(body), textOf(text))
        expectWithin(body, Fixture.room)
    }

    func testFitTheLastResortSmallerThanTheFloorUntilAllOfItFits() {
        let cases: [(String, String)] = [
            ("many lines", lines(100) { _ in "あいうえおかきくけこ" }),
            ("one extremely long line", repeated("あいうえお", 400)),
            ("a long Latin text", lines(120) { "line \($0) of the fictional verse" }),
        ]
        for (name, text) in cases {
            let body = fit(text)
            XCTAssertEqual(body.step, Fixture.squeezed, name)
            XCTAssertLessThan(body.sizePx, Fixture.floorPx, name)
            XCTAssertGreaterThan(body.sizePx, 1, name)
            XCTAssertEqual(printedOf(body), textOf(text), name)
            expectWithin(body, Fixture.room)
        }
    }

    func testFitADegenerateRoomStillSetsEveryCharacterInOrder() {
        var flatRoom = Fixture.room
        flatRoom.bottom = flatRoom.top
        for text in ["あいう\n\nえお", "abc\ndef"] {
            XCTAssertEqual(printedOf(fit(text, room: flatRoom)), textOf(text))
        }
    }

    func testFitBlankLinesAroundAFewCharactersIsSetAtS() {
        let body = fit("\n\n\n\n\u{3000}\n\nあ\n\n\n\n\n\nい\n\n")
        XCTAssertEqual(body.step, 0)
        XCTAssertEqual(body.tiers, 1)
        XCTAssertEqual(body.runs.map(\.text), ["あ", "い"])
        guard body.runs.count == 2 else { return }
        XCTAssertEqual(body.runs[0].x - body.runs[1].x, 2 * Fixture.pitch, accuracy: Fixture.close6)
    }

    func testFitOneLatinWordLongerThanARowBreaksIntoRowsStillAtS() {
        let body = fit(repeated("x", 40))
        XCTAssertEqual(body.step, 0)
        XCTAssertEqual(printedOf(body), scalars(repeated("x", 40)))
        expectWithin(body, Fixture.room)
    }

    // MARK: - composePlainSheet

    func testComposeABlankTitleOrNothingPrintableMakesNoSheet() {
        XCTAssertNil(composeOptional("あ", track: IdleTrack(title: "  ", artist: "x")))
        XCTAssertNil(composeOptional(" \n\n "))
    }

    func testComposeTheHeading() throws {
        let sheet = try compose("灯のない部屋")
        let area = Fixture.area
        let s = Fixture.s
        let xs = Fixture.xs
        XCTAssertEqual(sheet.title.direction, plainTitleDirection(faces: Fixture.faces))
        XCTAssertEqual(sheet.title.direction.size, .s)
        XCTAssertEqual(sheet.title.direction.orientation, .horizontal)
        XCTAssertEqual(sheet.title.direction.hold, .still)
        XCTAssertFalse(sheet.title.direction.accent)
        XCTAssertEqual(sheet.title.direction.ornament, Ornament.none)
        XCTAssertEqual(sheet.title.text, "架空の歌")
        XCTAssertEqual(sheet.title.layout.glyphs.count, 4)
        for g in sheet.title.layout.glyphs {
            XCTAssertEqual(g.sizePx, s)
            XCTAssertEqual(g.y, area.top + s * 0.88, accuracy: Fixture.close6)
        }
        XCTAssertTrue(sheet.title.layout.emphasized.isEmpty)
        XCTAssertEqual(sheet.title.layout.bounds.y, area.top, accuracy: Fixture.close6)
        XCTAssertEqual(sheet.artist.text, "架空の人")
        XCTAssertEqual(sheet.artist.sizePx, xs)
        let firstArtist = try XCTUnwrap(sheet.artist.glyphs.first)
        let artistTop = firstArtist.y - xs * 0.88
        XCTAssertGreaterThan(artistTop, sheet.title.layout.bounds.y + sheet.title.layout.bounds.height)
        XCTAssertEqual(sheet.rule.x, area.left)
        XCTAssertEqual(sheet.rule.width, 12)
        XCTAssertEqual(sheet.rule.height, 2)
        XCTAssertGreaterThan(sheet.rule.y, firstArtist.y + xs * 0.12)
    }

    func testComposeALongTitleAndArtistAreCutWithTheEllipsis() throws {
        let sheet = try compose("あ", track: IdleTrack(title: repeated("う", 40), artist: repeated("え", 40)))
        XCTAssertTrue(sheet.title.text.hasSuffix(NameplateConstants.ellipsis))
        XCTAssertTrue(sheet.artist.text.hasSuffix(NameplateConstants.ellipsis))
        let b = sheet.title.layout.bounds
        XCTAssertLessThanOrEqual(b.x + b.width, Fixture.area.right + Fixture.eps)
        let lastArtist = try XCTUnwrap(sheet.artist.glyphs.last)
        XCTAssertLessThanOrEqual(lastArtist.x + Fixture.xs, Fixture.area.right + Fixture.eps)
    }

    func testComposeTheMeterStandsOnTheFootAndTheNoteOnTheCaptionRow() throws {
        let sheet = try compose("あ")
        let area = Fixture.area
        XCTAssertEqual(
            sheet.meter,
            MeterRow(x: area.left, width: area.right - area.left, baseline: area.bottom, maxHeight: MeterConstants.maxHeight)
        )
        XCTAssertEqual(MeterConstants.maxHeight, 36)
        XCTAssertEqual(sheet.note, StageNote(x: area.left, y: area.captionBaseline, sizePx: Fixture.xs))
    }

    func testComposeALatinTextLiesHorizontal() throws {
        let sheet = try compose("Lamp low\nNeedle down")
        XCTAssertEqual(sheet.bodyOrientation, .horizontal)
        XCTAssertEqual(sheet.body.sizePx, Fixture.s)
        XCTAssertEqual(sheet.body.step, 0)
        XCTAssertEqual(sheet.body.tiers, 1)
        XCTAssertEqual(sheet.bodyFont, Fixture.faces.primary)
        let runs = sheet.body.runs
        XCTAssertEqual(runs.map(\.text), ["Lamp low", "Needle down"])
        guard runs.count == 2 else { return }
        for r in runs {
            XCTAssertEqual(r.x, Fixture.area.left)
            XCTAssertEqual(r.rotateDeg, 0)
        }
        XCTAssertEqual(runs[1].y - runs[0].y, Fixture.pitch, accuracy: Fixture.close6)
        XCTAssertEqual(runs[0].y - Fixture.s * 0.88, bodyTop(of: sheet), accuracy: Fixture.close6)
    }

    func testComposeAWrappedHorizontalLineIndentsItsFurtherRowsByOneEm() throws {
        let sheet = try compose("aaaa bbbb cccc dddd eeee")
        let runs = sheet.body.runs
        // 14 glyphs of S fit in a row of 342px, 13 in an indented one.
        XCTAssertEqual(runs.map(\.text), ["aaaa bbbb cccc", "dddd eeee"])
        guard runs.count == 2 else { return }
        XCTAssertEqual(runs[0].x, Fixture.area.left)
        XCTAssertEqual(runs[1].x, Fixture.area.left + Fixture.s, accuracy: Fixture.close6)
    }

    func testComposeKanaOrKanjiSetTheBodyVertical() throws {
        let sheet = try compose("\n\n\nあい\n\n\n\n\nうA\n\n")
        XCTAssertEqual(sheet.bodyOrientation, .vertical)
        let runs = sheet.body.runs
        XCTAssertEqual(runs.map(\.text), ["あ", "い", "う", "A"])
        guard runs.count == 4 else { return }
        let s = Fixture.s
        let firstCenter = Fixture.area.right - s / 2
        XCTAssertEqual(runs[0].x + s / 2, firstCenter, accuracy: Fixture.close6)
        // The second paragraph is two pitches to the left (one empty column between).
        XCTAssertEqual(runs[2].x + s / 2, firstCenter - 2 * Fixture.pitch, accuracy: Fixture.close6)
        // Down the column one cell at a time; the Latin letter turned as layoutLine turns it.
        XCTAssertEqual(runs[1].y - runs[0].y, s, accuracy: Fixture.close6)
        XCTAssertEqual(runs[3].rotateDeg, 90)
        XCTAssertEqual(runs[0].rotateDeg, 0)
    }

    func testComposeASingleLineIsSetWholeAtS() throws {
        let sheet = try compose("ひとつだけの行")
        XCTAssertEqual(sheet.body.step, 0)
        XCTAssertEqual(sheet.body.tiers, 1)
        XCTAssertEqual(sheet.body.sizePx, Fixture.s)
        XCTAssertEqual(sheet.body.runs.count, 7)
    }

    func testComposeALongTextIsSetWholeOnTheOneSheetSmaller() throws {
        let cases: [(String, String)] = [
            ("vertical", "あいうえおかきくけこ"),
            ("horizontal", "abc defg hijk lmno pqrs"),
        ]
        for (name, line) in cases {
            let text = (0..<12).map { _ in lines(4) { _ in line } }.joined(separator: "\n\n")
            let sheet = try compose(text)
            let area = Fixture.area
            XCTAssertEqual(sheet.bodyOrientation.rawValue, name)
            XCTAssertGreaterThan(sheet.body.step, 0, name)
            XCTAssertLessThan(sheet.body.sizePx, Fixture.s, name)
            let b = sheet.body.bounds
            XCTAssertGreaterThanOrEqual(b.x, area.left - Fixture.eps, name)
            XCTAssertLessThanOrEqual(b.x + b.width, area.right + Fixture.eps, name)
            XCTAssertGreaterThanOrEqual(b.y, bodyTop(of: sheet) - Fixture.eps, name)
            XCTAssertLessThanOrEqual(b.y + b.height, Fixture.bodyFoot + Fixture.eps, name)
            // Every character of the text printed once, in order.
            XCTAssertEqual(printedOf(sheet.body), textOf(text), name)
        }
    }

    func testComposeTheSameTextAlwaysSetsTheSameSheet() throws {
        let text = "あいう\nえお\n\nかき"
        XCTAssertEqual(try compose(text), try compose(text))
    }

    // MARK: - The body's opacity: one fade in, then it stays

    func testBodyOpacityIsOneFadeInThenOneForGood() {
        let fade = PlainSheetConstants.bodyFadeMs
        XCTAssertEqual(fade, 1_200)
        XCTAssertEqual(plainBodyOpacity(elapsedMs: -1_500), 0)
        XCTAssertEqual(plainBodyOpacity(elapsedMs: 0), 0)
        XCTAssertEqual(plainBodyOpacity(elapsedMs: .nan), 0)
        XCTAssertEqual(plainBodyOpacity(elapsedMs: fade / 2), 0.5, accuracy: Fixture.close6)
        XCTAssertEqual(plainBodyOpacity(elapsedMs: fade), 1)
        var t = fade
        while t < 3_600_000 {
            XCTAssertEqual(plainBodyOpacity(elapsedMs: t), 1)
            t += 7_919
        }
    }

    // Not in plainSheet.test.ts: the leaving fade of PlainBody.tsx
    // (fromOpacity x (1 - p), p over exitMs) and the timing constants.
    func testLeavingOpacityFadesFromWhereItWasOverTheExit() {
        XCTAssertEqual(PlainSheetConstants.bodyDelayMs, 1_500)
        XCTAssertEqual(PlainSheetConstants.exitMs, 400)
        XCTAssertEqual(plainBodyLeavingOpacity(elapsedMs: -10, fromOpacity: 0.8), 0.8)
        XCTAssertEqual(plainBodyLeavingOpacity(elapsedMs: 0, fromOpacity: 0.8), 0.8)
        XCTAssertEqual(plainBodyLeavingOpacity(elapsedMs: 200, fromOpacity: 0.8), 0.4, accuracy: Fixture.close6)
        XCTAssertEqual(plainBodyLeavingOpacity(elapsedMs: 400, fromOpacity: 0.8), 0)
        XCTAssertEqual(plainBodyLeavingOpacity(elapsedMs: 9_999, fromOpacity: 1), 0)
    }
}
