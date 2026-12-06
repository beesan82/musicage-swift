import Foundation
import XCTest
@testable import MusicageCore

// Port of src/typesetting/__tests__/nameplate.test.ts (Expo repo): the
// nameplate of a recognised song without synced lyrics (Nameplate.swift).
// Same inputs and expected numbers; the measure is the jest Font's (every
// glyph sizePx wide, ascent -0.88, descent 0.12). The songs are fictional.
final class NameplateTests: XCTestCase {
    private let viewport = StageViewport(width: 390, height: 844, insetTop: 47, insetBottom: 34)
    private let measure: GlyphMeasure = { _, sizePx in
        GlyphMetrics(advance: sizePx, ascent: -sizePx * 0.88, descent: sizePx * 0.12)
    }
    private let xs = 390 * DirectionSize.xs.ratio
    private let s = 390 * DirectionSize.s.ratio
    private let faces = IdleFaces.unrecognized
    private let song = IdleTrack(title: "架空の歌", artist: "架空の人")
    private let latin = IdleTrack(title: "Imaginary Song", artist: "Nobody Band")
    private let ellipsis = NameplateConstants.ellipsis
    /// toBeCloseTo(_, 6) in jest: within 5e-7.
    private let close = 5e-7
    private let eps = 1e-6

    private var area: PrintArea {
        StageLayout.printArea(viewport: viewport, captionAscent: -xs * 0.88)
    }

    private func compose(_ track: IdleTrack? = nil) throws -> Nameplate {
        let measure = self.measure
        return try XCTUnwrap(composeNameplate(
            track: track ?? song, faces: faces, viewportWidth: viewport.width,
            area: area, measureFor: { _, _ in measure }
        ))
    }

    private func nonBlankCount(_ text: String) -> Int {
        text.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }.count
    }

    private func chars(_ glyphs: [PlacedGlyph]) -> String {
        var view = String.UnicodeScalarView()
        view.append(contentsOf: glyphs.map(\.scalar))
        return String(view)
    }

    /// `n` characters cycling through `pool` (code points).
    private func cycle(_ pool: String, _ n: Int) -> String {
        let scalars = Array(pool.unicodeScalars)
        var view = String.UnicodeScalarView()
        for i in 0..<n { view.append(scalars[i % scalars.count]) }
        return String(view)
    }

    private func fictional(_ n: Int) -> String {
        cycle("架空夜歌", n)
    }

    private func latinOf(_ n: Int) -> String {
        cycle("Imaginary Song ", n).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The title keeps to the room above the artist's rule (ARTIST_GAP 24).
    private func assertWithinTitleRoom(_ plate: Nameplate, in area: PrintArea, file: StaticString = #filePath, line: UInt = #line) {
        let bounds = plate.title.layout.bounds
        let bottom = plate.artist.rule.y - 24
        XCTAssertGreaterThanOrEqual(bounds.x, area.left - eps, file: file, line: line)
        XCTAssertLessThanOrEqual(bounds.x + bounds.width, area.right + eps, file: file, line: line)
        XCTAssertGreaterThanOrEqual(bounds.y, area.top - eps, file: file, line: line)
        XCTAssertLessThanOrEqual(bounds.y + bounds.height, bottom + eps, file: file, line: line)
    }

    // MARK: titleOrientation / titleDirection

    func testATitleWithKanaOrKanjiStandsVerticalALatinTitleLiesHorizontal() {
        XCTAssertEqual(titleOrientation("架空の歌"), .vertical)
        XCTAssertEqual(titleOrientation("ヨル"), .vertical)
        XCTAssertEqual(titleOrientation("Imaginary Song"), .horizontal)
        XCTAssertEqual(titleOrientation("Song ひとつ"), .vertical)
    }

    func testTheTitleIsTheLineOnStageInThePrimaryFaceAtXlRisingHoldingPulse() {
        XCTAssertEqual(
            titleDirection("架空の歌", faces: faces),
            LineDirection(
                font: faces.primary, weight: faces.anchorWeight, size: .xl, orientation: .vertical,
                entrance: .rise, hold: .pulse, emphasis: [], accent: false, ornament: .none
            )
        )
        let gothic = IdleFaces(primary: .gothic, secondary: .mincho, anchorWeight: .bold)
        let direction = titleDirection("Imaginary Song", faces: gothic)
        XCTAssertEqual(direction.font, .gothic)
        XCTAssertEqual(direction.weight, .bold)
        XCTAssertEqual(direction.orientation, .horizontal)
    }

    func testConstantsAreTheExpoValues() {
        XCTAssertEqual(NameplateConstants.titleMinSize, .s)
        XCTAssertEqual(NameplateConstants.ellipsis, "…")
        XCTAssertEqual(NameplateConstants.ruleWidth, 12)
        XCTAssertEqual(NameplateConstants.ruleHeight, 2)
        XCTAssertEqual(NameplateConstants.artistGap, 24)
        XCTAssertEqual(NameplateConstants.meterGap, 20)
        XCTAssertEqual(NameplateConstants.ruleGap, 6)
    }

    // MARK: composeNameplate

    func testABlankTitlePrintsNothing() {
        let measure = self.measure
        XCTAssertNil(composeNameplate(
            track: IdleTrack(title: "   ", artist: "x"), faces: faces,
            viewportWidth: viewport.width, area: area, measureFor: { _, _ in measure }
        ))
    }

    func testTheMeterStandsOnTheFootOfThePrintAreaEdgeToEdge() throws {
        let area = self.area
        XCTAssertEqual(
            try compose().meter,
            MeterRow(x: area.left, width: area.right - area.left, baseline: area.bottom, maxHeight: MeterConstants.plateMaxHeight)
        )
    }

    // Expo b537212 (design spec §9.6): the nameplate's meter room is its own.
    func testTheMeterRoomIsTheNameplatesOwn56pxTallerThanTheClocks36() throws {
        XCTAssertEqual(MeterConstants.plateMaxHeight, 56)
        XCTAssertGreaterThan(MeterConstants.plateMaxHeight, MeterConstants.maxHeight)
        XCTAssertEqual(try compose().meter.maxHeight, MeterConstants.plateMaxHeight)
    }

    func testTheTallerMeterLeavesTheTitleWholeAndClearOfTheArtistsRule() throws {
        let area = self.area
        // The short vertical title is not stepped down for the meter's sake.
        XCTAssertEqual(try compose(song).title.layout.sizePx, 390 * DirectionSize.xl.ratio, accuracy: close)
        for track in [song, latin] {
            let plate = try compose(track)
            XCTAssertEqual(plate.title.text, track.title)
            let bounds = plate.title.layout.bounds
            XCTAssertGreaterThanOrEqual(bounds.y, area.top - 1e-6)
            // ARTIST_GAP (24 px) over the artist's rule.
            XCTAssertLessThanOrEqual(bounds.y + bounds.height, plate.artist.rule.y - 24 + 1e-6)
            // And everything under the title stays over the meter's room.
            let meterTop = plate.meter.baseline - plate.meter.maxHeight
            for glyph in plate.artist.glyphs {
                XCTAssertLessThanOrEqual(glyph.y + s * 0.12, meterTop - 20 + 1e-6)
            }
        }
    }

    func testTheArtistStandsSmallAboveTheMeterUnderA12x2AccentRuleFromTheLeftMargin() throws {
        let area = self.area
        let artist = try compose().artist
        XCTAssertEqual(artist.sizePx, s)
        XCTAssertEqual(chars(artist.glyphs), song.artist)
        let baseline = area.bottom - MeterConstants.plateMaxHeight - 20 - s * 0.12
        for glyph in artist.glyphs {
            XCTAssertEqual(glyph.y, baseline, accuracy: close)
            XCTAssertEqual(glyph.rotateDeg, 0)
        }
        XCTAssertEqual(artist.glyphs[0].x, area.left)
        XCTAssertEqual(artist.glyphs[1].x, area.left + s, accuracy: close)
        XCTAssertEqual(artist.rule.x, area.left)
        XCTAssertEqual(artist.rule.width, NameplateConstants.ruleWidth)
        XCTAssertEqual(artist.rule.height, NameplateConstants.ruleHeight)
        // The rule's foot sits 6px above the artist's ascent.
        XCTAssertEqual(artist.rule.y + NameplateConstants.ruleHeight, baseline - s * 0.88 - 6, accuracy: close)
    }

    func testAnArtistTooWideAtSDropsToXsSpacesAdvanceButAreNotPlaced() throws {
        // 16 glyphs: 374px at s (wider than the 342px area), 281px at xs.
        let wide = IdleTrack(title: "架空の歌", artist: "Nobody Band Trio")
        let artist = try compose(wide).artist
        XCTAssertEqual(artist.sizePx, xs)
        XCTAssertEqual(artist.text, wide.artist)
        XCTAssertEqual(artist.glyphs.count, nonBlankCount(wide.artist))
    }

    func testAnArtistTooWideEvenAtXsIsCutToItsLongestHeadThatFits() throws {
        // 40 glyphs at xs is 702px; 19 glyphs (18 + the ellipsis) is the most that fits in 342px.
        let wide = IdleTrack(title: "架空の歌", artist: "A very long imaginary artist name indeed")
        let artist = try compose(wide).artist
        XCTAssertEqual(artist.sizePx, xs)
        XCTAssertEqual(artist.text, "A very long imagin\(ellipsis)")
        XCTAssertEqual(chars(artist.glyphs), "Averylongimagin…")
        let last = try XCTUnwrap(artist.glyphs.last)
        XCTAssertLessThanOrEqual(last.x + xs, area.right + eps)
    }

    func testACutNeverEndsInASpaceBeforeTheEllipsis() throws {
        // The head of 18 would end in a space here; it is dropped.
        let artist = try compose(IdleTrack(title: "架空の歌", artist: "Imaginary artists of nowhere at all")).artist
        let scalars = Array(artist.text.unicodeScalars)
        XCTAssertGreaterThanOrEqual(scalars.count, 2)
        XCTAssertEqual(String(scalars[scalars.count - 1]), ellipsis)
        XCTAssertFalse(CharacterSet.whitespacesAndNewlines.contains(scalars[scalars.count - 2]))
    }

    func testAVerticalTitleIsCentredInTheRoomAboveTheArtistsRule() throws {
        let area = self.area
        let plate = try compose()
        XCTAssertEqual(plate.title.direction.orientation, .vertical)
        let titleBottom = plate.artist.rule.y - 24
        let bounds = plate.title.layout.bounds
        XCTAssertGreaterThanOrEqual(bounds.y, area.top - eps)
        XCTAssertLessThanOrEqual(bounds.y + bounds.height, titleBottom + eps)
        XCTAssertEqual(bounds.y - area.top, titleBottom - (bounds.y + bounds.height), accuracy: close)
        XCTAssertGreaterThanOrEqual(bounds.x, area.left - eps)
        XCTAssertLessThanOrEqual(bounds.x + bounds.width, area.right + eps)
        XCTAssertEqual(plate.title.layout.glyphs.count, 4)
    }

    func testAHorizontalTitleIsOneGlyphPerNonSpaceCharacterAboveTheArtist() throws {
        let area = self.area
        let plate = try compose(latin)
        XCTAssertEqual(plate.title.direction.orientation, .horizontal)
        XCTAssertEqual(plate.title.layout.glyphs.count, nonBlankCount(latin.title))
        let bounds = plate.title.layout.bounds
        XCTAssertGreaterThanOrEqual(bounds.y, area.top - eps)
        XCTAssertLessThanOrEqual(bounds.y + bounds.height, plate.artist.rule.y - 24 + eps)
        XCTAssertGreaterThanOrEqual(bounds.x, area.left - eps)
        XCTAssertLessThanOrEqual(bounds.x + bounds.width, area.right + eps)
    }

    // MARK: fitting a long title (never below s, never outside its area)
    //
    // The room above the artist's rule is about 418px tall and 342px wide:
    // vertical s takes 17 glyphs a column, horizontal s 14 a row.

    func testAShortTitleIsPrintedWholeAtXl() throws {
        let plate = try compose()
        XCTAssertEqual(plate.title.text, song.title)
        XCTAssertEqual(plate.title.layout.sizePx, 390 * DirectionSize.xl.ratio)
    }

    func testAVerticalTitleThatFitsTwoColumnsAtSIsPrintedWholeAtS() throws {
        let title = fictional(34)
        let plate = try compose(IdleTrack(title: title, artist: song.artist))
        XCTAssertEqual(plate.title.text, title)
        XCTAssertEqual(plate.title.layout.sizePx, s)
        XCTAssertEqual(plate.title.layout.columns, 2)
        assertWithinTitleRoom(plate, in: area)
    }

    func testAVerticalTitleTooLongForTwoColumnsAtSIsCutToTheLongestHeadThatFits() throws {
        let plate = try compose(IdleTrack(title: fictional(60), artist: song.artist))
        XCTAssertEqual(plate.title.text, "\(fictional(33))\(ellipsis)")
        XCTAssertEqual(plate.title.layout.sizePx, s)
        XCTAssertEqual(plate.title.layout.columns, 2)
        XCTAssertEqual(plate.title.layout.glyphs.count, 34)
        let last = try XCTUnwrap(plate.title.layout.glyphs.last)
        XCTAssertEqual(String(last.scalar), ellipsis)
        // The orientation is the whole title's.
        XCTAssertEqual(plate.title.direction.orientation, .vertical)
        assertWithinTitleRoom(plate, in: area)
    }

    func testAHorizontalTitleTooLongForTwoRowsAtSIsCutTheSameWay() throws {
        let title = latinOf(120)
        let plate = try compose(IdleTrack(title: title, artist: latin.artist))
        XCTAssertEqual(plate.title.direction.orientation, .horizontal)
        XCTAssertTrue(plate.title.text.hasSuffix(ellipsis))
        XCTAssertTrue(title.hasPrefix(String(plate.title.text.dropLast())))
        XCTAssertEqual(plate.title.layout.sizePx, s)
        XCTAssertLessThanOrEqual(plate.title.layout.columns, 2)
        assertWithinTitleRoom(plate, in: area)
    }

    func testALongTitleMixingKanaAndLatinLettersStandsVerticalAndKeepsToItsArea() throws {
        let title = String(repeating: "Imaginary ", count: 4) + "の" + String(repeating: "夜歌", count: 12)
        let plate = try compose(IdleTrack(title: title, artist: "Nobody 架空の人 Band"))
        XCTAssertEqual(plate.title.direction.orientation, .vertical)
        XCTAssertGreaterThanOrEqual(plate.title.layout.sizePx, s)
        assertWithinTitleRoom(plate, in: area)
    }

    private func assertEveryTitleLengthKeepsToItsArea(_ of: (Int) -> String, file: StaticString = #filePath, line: UInt = #line) throws {
        let area = self.area
        for n in 1...120 {
            let title = of(n)
            if title.isEmpty { continue }
            let plate = try compose(IdleTrack(title: title, artist: "A very long imaginary artist name indeed"))
            XCTAssertGreaterThanOrEqual(plate.title.layout.sizePx, s, "n=\(n)", file: file, line: line)
            XCTAssertLessThanOrEqual(plate.title.layout.columns, 2, "n=\(n)", file: file, line: line)
            assertWithinTitleRoom(plate, in: area, file: file, line: line)
            let lastArtist = try XCTUnwrap(plate.artist.glyphs.last, file: file, line: line)
            XCTAssertLessThanOrEqual(lastArtist.x + plate.artist.sizePx, area.right + eps, "n=\(n)", file: file, line: line)
        }
    }

    func testEveryVerticalTitleLengthFrom1To120KeepsToItsAreaAtSOrLarger() throws {
        try assertEveryTitleLengthKeepsToItsArea { self.fictional($0) }
    }

    func testEveryHorizontalTitleLengthFrom1To120KeepsToItsAreaAtSOrLarger() throws {
        try assertEveryTitleLengthKeepsToItsArea { self.latinOf($0) }
    }

    func testOnASmallScreenTheSameRulesHold() throws {
        // iPhone SE size.
        let small = StageViewport(width: 320, height: 568, insetTop: 20, insetBottom: 0)
        let smallArea = StageLayout.printArea(viewport: small, captionAscent: -320 * DirectionSize.xs.ratio * 0.88)
        let smallS = 320 * DirectionSize.s.ratio
        let measure = self.measure
        for title in [fictional(80), latinOf(120), song.title] {
            let plate = try XCTUnwrap(composeNameplate(
                track: IdleTrack(title: title, artist: "Nobody 架空の人 Band and Friends"), faces: faces,
                viewportWidth: small.width, area: smallArea, measureFor: { _, _ in measure }
            ))
            XCTAssertGreaterThanOrEqual(plate.title.layout.sizePx, smallS)
            assertWithinTitleRoom(plate, in: smallArea)
        }
    }

    func testAnArtistMixingScriptsKeepsClearOfTheMeterByItsDeepestDescent() throws {
        // Latin letters narrower and deeper than kana here, as in a real face.
        let mixed: GlyphMeasure = { scalar, sizePx in
            let v = scalar.value
            let latinOrSpace = (0x41...0x5A).contains(v) || (0x61...0x7A).contains(v) || v == 0x20
            return latinOrSpace
                ? GlyphMetrics(advance: sizePx * 0.55, ascent: -sizePx * 0.75, descent: sizePx * 0.25)
                : GlyphMetrics(advance: sizePx, ascent: -sizePx * 0.88, descent: sizePx * 0.12)
        }
        let area = self.area
        let plate = try XCTUnwrap(composeNameplate(
            track: IdleTrack(title: song.title, artist: "架空のNobody"), faces: faces,
            viewportWidth: viewport.width, area: area, measureFor: { _, _ in mixed }
        ))
        let baseline = plate.artist.glyphs[0].y
        let meterTop = area.bottom - MeterConstants.plateMaxHeight
        // The deepest descent (the Latin letters') ends METER_GAP (20px) above the meter.
        XCTAssertEqual(baseline + s * 0.25, meterTop - 20, accuracy: close)
        // The rule clears the tallest ascent (the kana's) by 6px.
        XCTAssertEqual(plate.artist.rule.y + NameplateConstants.ruleHeight, baseline - s * 0.88 - 6, accuracy: close)
    }

    func testTheNoteSitsOnTheCaptionRowAtTheLeftMarginInXs() throws {
        let area = self.area
        XCTAssertEqual(try compose().note, StageNote(x: area.left, y: area.captionBaseline, sizePx: xs))
    }

    func testASongWithoutAnArtistStillPrintsItsTitleAndMeter() throws {
        let plate = try compose(IdleTrack(title: "架空の歌", artist: ""))
        XCTAssertEqual(plate.artist.glyphs, [])
        XCTAssertEqual(plate.title.layout.glyphs.count, 4)
        XCTAssertEqual(plate.meter.baseline, area.bottom)
    }
}
