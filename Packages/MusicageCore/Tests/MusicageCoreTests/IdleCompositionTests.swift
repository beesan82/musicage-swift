import Foundation
import XCTest
@testable import MusicageCore

// Port of src/typesetting/__tests__/idleComposition.test.ts (Expo repo): the
// idle clock's composition and the nameplate's faces, against the same fake
// measures and the same expected numbers.

private let clockViewport = StageViewport(width: 390, height: 844, insetTop: 59, insetBottom: 34)

// Proportional figures, so a changing digit would move its neighbours unless
// the clock lays the digits out in fixed cells. Ascent -0.88, descent 0.12.
private func clockEm(_ ch: Unicode.Scalar, digit: Double, one: Double, colon: Double) -> Double {
    if ch == "1" { return one }
    if ch.value >= 0x30 && ch.value <= 0x39 { return digit }
    if ch == ":" { return colon }
    return 1
}

private func clockTextMeasure(_ ch: Unicode.Scalar, _ size: Double) -> GlyphMetrics {
    GlyphMetrics(
        advance: size * clockEm(ch, digit: 0.6, one: 0.4, colon: 0.3),
        ascent: -size * 0.88, descent: size * 0.12
    )
}

private func clockTimeMeasure(_ ch: Unicode.Scalar, _ size: Double) -> GlyphMetrics {
    GlyphMetrics(
        advance: size * clockEm(ch, digit: 0.55, one: 0.35, colon: 0.28),
        ascent: -size * 0.88, descent: size * 0.12
    )
}

/// Every character `k` em wide (the clamp test).
private func clockScaledMeasure(_ k: Double) -> GlyphMeasure {
    { _, size in GlyphMetrics(advance: size * k, ascent: -size * 0.88, descent: size * 0.12) }
}

// As in a real face: a full-width bracket is a narrow stroke at one side of
// its 1 em box, a kanji fills most of its box, a digit is narrower than its
// advance. Em units; the ink runs from `left` to `right` of the origin.
private struct ClockInkGlyph {
    var advance: Double
    var left: Double
    var right: Double
}

private func clockInkGlyph(_ ch: Unicode.Scalar) -> ClockInkGlyph {
    if ch == "（" { return ClockInkGlyph(advance: 1, left: 0.6, right: 0.9) }
    if ch == "）" { return ClockInkGlyph(advance: 1, left: 0.1, right: 0.4) }
    if ch.value >= 0x30 && ch.value <= 0x39 { return ClockInkGlyph(advance: 0.6, left: 0.08, right: 0.52) }
    if ch == ":" { return ClockInkGlyph(advance: 0.3, left: 0.1, right: 0.2) }
    return ClockInkGlyph(advance: 1, left: 0.06, right: 0.94)
}

/// The glyph advances and the metrics (what advanceMeasure gives in the TS).
private func clockAdvanceMeasure(_ ch: Unicode.Scalar, _ size: Double) -> GlyphMetrics {
    GlyphMetrics(advance: clockInkGlyph(ch).advance * size, ascent: -size * 0.88, descent: size * 0.12)
}

/// What the stage measured with before: the ink's width as the advance.
private func clockInkWidthMeasure(_ ch: Unicode.Scalar, _ size: Double) -> GlyphMetrics {
    let g = clockInkGlyph(ch)
    return GlyphMetrics(advance: (g.right - g.left) * size, ascent: -size * 0.88, descent: size * 0.12)
}

final class IdleCompositionTests: XCTestCase {
    /// toBeCloseTo(x, 6) in the TS: within 5e-7.
    private let tol = 5e-7

    private let track = IdleTrack(title: "Night Drive", artist: "Kei")

    // The print area, from MusicageApp's layout (independent of the module's
    // constants): wordmark row 12 + 16 below the top inset, then a 24px
    // margin; the controls (18 + 48 + 16 + 48) above the bottom inset, the
    // caption baseline 12 above them, its xs ascent and a 24px margin above
    // that; 24px side margins.
    private let xs: Double = DirectionSize.xs.ratio * 390
    private let captionY: Double = 844 - 34 - (18 + 48 + 16 + 48) - 12 // 668
    private let areaLeft: Double = 24
    private let areaRight: Double = 366
    private let areaTop: Double = 59 + 12 + 16 + 24
    private var areaBottom: Double { captionY - xs * 0.88 - 24 }
    private let centreX: Double = 195

    // The clock's sizes for these measures: the widest digit is the cell.
    // HH:MM = 4 cells + a colon in the time face; :SS = a colon + 2 cells in
    // the text face at 0.32.
    private let timeEm: Double = 4 * 0.55 + 0.28
    private let secondsEm: Double = 0.32 * (0.3 + 2 * 0.6)
    private var timePx: Double { (0.94 * (areaRight - areaLeft)) / (timeEm + secondsEm) }
    private var groupWidth: Double { timePx * (timeEm + secondsEm) }
    private var groupLeft: Double { centreX - groupWidth / 2 }
    private var timeBaseline: Double { areaTop + 0.38 * (areaBottom - areaTop) }

    // 2026-11-08 is a Sunday; 2026-12-31 a Thursday; 2027-01-01 a Friday.
    private let sundayMorning = ClockTime(hour: 9, minute: 5, second: 7, month: 11, day: 8, weekday: 0)
    private let newYearsEve = ClockTime(hour: 23, minute: 59, second: 59, month: 12, day: 31, weekday: 4)
    private let newYear = ClockTime(hour: 0, minute: 0, second: 0, month: 1, day: 1, weekday: 5)
    private let sundayNextMinute = ClockTime(hour: 9, minute: 6, second: 0, month: 11, day: 8, weekday: 0)
    private var times: [ClockTime] {
        [
            sundayMorning,
            ClockTime(hour: 9, minute: 5, second: 8, month: 11, day: 8, weekday: 0),
            sundayNextMinute,
            ClockTime(hour: 11, minute: 11, second: 11, month: 11, day: 8, weekday: 0),
            ClockTime(hour: 19, minute: 48, second: 30, month: 11, day: 8, weekday: 0),
            newYearsEve,
            newYear,
        ]
    }

    private struct Rows {
        var date: [IdleGlyph]
        var time: [IdleGlyph]
        var seconds: [IdleGlyph]
        var all: [IdleGlyph]
    }

    private struct Box {
        var left: Double
        var top: Double
        var right: Double
        var bottom: Double
    }

    private struct Cell: Equatable {
        var index: Int
        var centre: Double
        var y: Double
        var sizePx: Double
    }

    private struct Spot: Equatable {
        var index: Int
        var x: Double
        var y: Double
        var sizePx: Double
    }

    private func compose(_ now: ClockTime) -> IdleComposition {
        composeClock(
            now: now, viewport: clockViewport, track: nil,
            measure: clockTextMeasure, timeMeasure: clockTimeMeasure
        )
    }

    private func band(_ glyphs: [IdleGlyph], _ from: Int) -> [IdleGlyph] {
        glyphs.filter { $0.index >= from && $0.index < from + 100 }.sorted { $0.index < $1.index }
    }

    private func rows(_ now: ClockTime) -> Rows {
        let glyphs = compose(now).glyphs
        return Rows(date: band(glyphs, 0), time: band(glyphs, 100), seconds: band(glyphs, 200), all: glyphs)
    }

    private func text(_ glyphs: [IdleGlyph]) -> String {
        var view = String.UnicodeScalarView()
        view.append(contentsOf: glyphs.map(\.scalar))
        return String(view)
    }

    private func measureOf(_ g: IdleGlyph) -> GlyphMetrics {
        g.face == .primary ? clockTimeMeasure(g.scalar, g.sizePx) : clockTextMeasure(g.scalar, g.sizePx)
    }

    private func boxOf(_ g: IdleGlyph) -> Box {
        let m = measureOf(g)
        return Box(left: g.x, top: g.y + m.ascent, right: g.x + m.advance, bottom: g.y + m.descent)
    }

    // MARK: - The clock

    func testIsDeterministicForTheSameTime() {
        let again = ClockTime(hour: 9, minute: 5, second: 7, month: 11, day: 8, weekday: 0)
        XCTAssertEqual(compose(sundayMorning), compose(again))
    }

    func testPrintsTimeSecondsAndDateTwentyFourHourAndZeroPadded() {
        XCTAssertEqual(text(rows(sundayMorning).time), "09:05")
        XCTAssertEqual(text(rows(sundayMorning).seconds), ":07")
        XCTAssertEqual(text(rows(sundayMorning).date), "11月8日（日）")
        XCTAssertEqual(text(rows(newYearsEve).time), "23:59")
        XCTAssertEqual(text(rows(newYearsEve).seconds), ":59")
        XCTAssertEqual(text(rows(newYearsEve).date), "12月31日（木）")
        XCTAssertEqual(text(rows(newYear).time), "00:00")
        XCTAssertEqual(text(rows(newYear).seconds), ":00")
        XCTAssertEqual(text(rows(newYear).date), "1月1日（金）")
    }

    func testIndicesAreFixedBandsPerRow() {
        for now in times {
            let r = rows(now)
            XCTAssertEqual(r.date.map(\.index), Array(0..<r.date.count))
            XCTAssertEqual(r.time.map(\.index), [100, 101, 102, 103, 104])
            XCTAssertEqual(r.seconds.map(\.index), [200, 201, 202])
            XCTAssertEqual(r.all.count, r.date.count + 8)
        }
    }

    func testANewSecondOrMinuteOnlySwapsCharacters() {
        func cellsOf(_ now: ClockTime) -> [Cell] {
            let r = rows(now)
            return (r.time + r.seconds).map { g in
                Cell(index: g.index, centre: g.x + measureOf(g).advance / 2, y: g.y, sizePx: g.sizePx)
            }
        }
        let first = cellsOf(sundayMorning)
        for now in times.dropFirst() {
            let next = cellsOf(now)
            XCTAssertEqual(next.map(\.index), first.map(\.index))
            for (i, c) in next.enumerated() where i < first.count {
                XCTAssertEqual(c.centre, first[i].centre, accuracy: tol)
                XCTAssertEqual(c.y, first[i].y)
                XCTAssertEqual(c.sizePx, first[i].sizePx)
            }
            XCTAssertEqual(compose(now).focus, compose(sundayMorning).focus)
        }
        // The date row too, inside one day.
        func date(_ now: ClockTime) -> [Spot] {
            rows(now).date.map { Spot(index: $0.index, x: $0.x, y: $0.y, sizePx: $0.sizePx) }
        }
        XCTAssertEqual(date(sundayNextMinute), date(sundayMorning))
    }

    func testTheRowTakes94PercentOfThePrintAreaWidthCentredWithSecondsAt032() {
        for now in times {
            let r = rows(now)
            for g in r.time { XCTAssertEqual(g.sizePx, timePx, accuracy: tol) }
            for g in r.seconds { XCTAssertEqual(g.sizePx, timePx * 0.32, accuracy: tol) }
            // The row's ends are cell edges: the first time cell and the last seconds cell.
            let firstGlyph = r.time[0]
            let firstCell = firstGlyph.x + measureOf(firstGlyph).advance / 2 - (0.55 * timePx) / 2
            let last = r.seconds[2]
            let lastCell = last.x + measureOf(last).advance / 2 + (0.6 * last.sizePx) / 2
            XCTAssertEqual(firstCell, groupLeft, accuracy: tol)
            XCTAssertEqual(lastCell - firstCell, groupWidth, accuracy: tol)
            XCTAssertEqual((firstCell + lastCell) / 2, centreX, accuracy: tol)
        }
        XCTAssertGreaterThanOrEqual(timePx, ClockConstants.minPx)
        XCTAssertLessThanOrEqual(timePx, ClockConstants.maxPx)
    }

    func testTheTimeSizeIsClamped() {
        XCTAssertEqual(ClockConstants.minPx, 48)
        XCTAssertEqual(ClockConstants.maxPx, 168)
        let narrow = composeClock(
            now: sundayMorning, viewport: clockViewport, track: nil,
            measure: clockScaledMeasure(0.05), timeMeasure: clockScaledMeasure(0.05)
        ).glyphs
        XCTAssertEqual(band(narrow, 100)[0].sizePx, ClockConstants.maxPx)
        let wide = composeClock(
            now: sundayMorning, viewport: clockViewport, track: nil,
            measure: clockScaledMeasure(5), timeMeasure: clockScaledMeasure(5)
        ).glyphs
        XCTAssertEqual(band(wide, 100)[0].sizePx, ClockConstants.minPx)
    }

    func testBaselines() {
        let r = rows(sundayMorning)
        for g in r.time + r.seconds { XCTAssertEqual(g.y, timeBaseline, accuracy: tol) }
        for g in r.date { XCTAssertEqual(g.y, timeBaseline + 0.55 * timePx + 28, accuracy: tol) }
    }

    func testTheDateRowIsCentredALittleLargerThanS() {
        for now in times {
            let date = rows(now).date
            let boxes = date.map(boxOf)
            XCTAssertEqual((boxes[0].left + boxes[boxes.count - 1].right) / 2, centreX, accuracy: tol)
            for g in date {
                XCTAssertGreaterThanOrEqual(g.sizePx, 390 * DirectionSize.s.ratio)
                XCTAssertLessThan(g.sizePx, 390 * DirectionSize.m.ratio)
            }
        }
    }

    func testEveryGlyphBoxStaysInsideThePrintArea() {
        // rotateDeg and emphasized are not on IdleGlyph: the clock is always
        // upright and never emphasized.
        for now in times {
            for g in compose(now).glyphs {
                let box = boxOf(g)
                XCTAssertGreaterThanOrEqual(box.top, areaTop - 1e-6)
                XCTAssertLessThanOrEqual(box.bottom, areaBottom + 1e-6)
                XCTAssertGreaterThanOrEqual(box.left, areaLeft - 1e-6)
                XCTAssertLessThanOrEqual(box.right, areaRight + 1e-6)
            }
        }
    }

    func testFocusIsTheCentreOfTheTimeBox() {
        let timeWidth = timeEm * timePx
        let focus = compose(sundayMorning).focus
        XCTAssertEqual(focus.x, groupLeft + timeWidth / 2, accuracy: tol)
        XCTAssertEqual(focus.y, timeBaseline + ((-0.88 + 0.12) / 2) * timePx, accuracy: tol)
    }

    func testFacesAccentAndAlpha() {
        let weekdays = Set("日月火水木金土".unicodeScalars)
        for now in times {
            let r = rows(now)
            for g in r.time {
                XCTAssertEqual(g.face, .primary)
                XCTAssertFalse(g.accent)
                // Unset in the TS, which reads as 1.
                XCTAssertEqual(g.alpha, 1)
            }
            for g in r.seconds {
                XCTAssertEqual(g.face, .secondary)
                XCTAssertFalse(g.accent)
                XCTAssertEqual(g.alpha, 0.55)
            }
            for g in r.date {
                XCTAssertEqual(g.face, .secondary)
                XCTAssertEqual(g.alpha, 0.75)
            }
            let accents = r.all.filter(\.accent)
            XCTAssertEqual(accents.count, 1)
            XCTAssertEqual(accents.first, r.date[r.date.count - 2])
            if let accent = accents.first {
                XCTAssertTrue(weekdays.contains(accent.scalar))
            }
        }
    }

    func testCaption() {
        XCTAssertEqual(captionText(track), "Kei — Night Drive")
        let withTrack = composeClock(
            now: sundayMorning, viewport: clockViewport, track: track,
            measure: clockTextMeasure, timeMeasure: clockTimeMeasure
        )
        XCTAssertEqual(
            withTrack.caption,
            IdleCaption(text: "Kei — Night Drive", x: 24, y: captionY, sizePx: xs)
        )
        // The caption's box clears the controls, and the clock does not move when a track appears.
        XCTAssertLessThanOrEqual(captionY + xs * 0.12, 844 - 34 - 130)
        XCTAssertEqual(withTrack.glyphs, compose(sundayMorning).glyphs)
        XCTAssertEqual(withTrack.focus, compose(sundayMorning).focus)
        XCTAssertNil(compose(sundayMorning).caption)
    }

    // MARK: - The date row against a font whose ink is not its advance

    private struct Ink {
        var left: Double
        var right: Double
    }

    private func inkOf(_ g: IdleGlyph) -> Ink {
        let ink = clockInkGlyph(g.scalar)
        return Ink(left: g.x + ink.left * g.sizePx, right: g.x + ink.right * g.sizePx)
    }

    /// 2026-11-08 is a Sunday: one date for each weekday 日月火水木金土.
    private var week: [ClockTime] {
        (0..<7).map { ClockTime(hour: 9, minute: 5, second: 7, month: 11, day: 8 + $0, weekday: $0) }
    }

    private func dateRow(_ now: ClockTime, _ m: @escaping GlyphMeasure) -> [IdleGlyph] {
        band(composeClock(now: now, viewport: clockViewport, track: nil, measure: m, timeMeasure: m).glyphs, 0)
    }

    func testTheFakeFaceHasAdvancesWiderThanItsInk() {
        // The portable part of the TS advanceMeasure test: the fake's numbers.
        let bracket = clockAdvanceMeasure("（", 20)
        XCTAssertEqual(bracket.advance, 20)
        XCTAssertEqual(bracket.ascent, -17.6, accuracy: 1e-10)
        XCTAssertEqual(bracket.descent, 2.4, accuracy: 1e-10)
        XCTAssertEqual(clockAdvanceMeasure("1", 10).advance, 6, accuracy: 1e-10)
        XCTAssertEqual(clockInkWidthMeasure("（", 20).advance, 6, accuracy: 1e-10)
    }

    func testOnEveryWeekdayNoTwoGlyphsOfTheDateRowOverlap() {
        var seen = Set<Unicode.Scalar>()
        for now in week {
            let date = dateRow(now, clockAdvanceMeasure)
            let weekday = date[date.count - 2]
            let opening = date[date.count - 3]
            let closing = date[date.count - 1]
            seen.insert(weekday.scalar)
            XCTAssertEqual(opening.scalar, "（")
            XCTAssertEqual(closing.scalar, "）")
            for i in 1..<date.count {
                XCTAssertLessThanOrEqual(inkOf(date[i - 1]).right, inkOf(date[i]).left + 1e-6)
            }
            // The brackets sit at a natural distance from the weekday: clear
            // of it, but not further off than half a character.
            let size = weekday.sizePx
            let before = inkOf(weekday).left - inkOf(opening).right
            let after = inkOf(closing).left - inkOf(weekday).right
            for gap in [before, after] {
                XCTAssertGreaterThanOrEqual(gap, 0.1 * size)
                XCTAssertLessThanOrEqual(gap, 0.5 * size)
            }
            XCTAssertEqual(before, after, accuracy: tol)
        }
        XCTAssertEqual(seen, Set("日月火水木金土".unicodeScalars))
    }

    func testMeasuredByTheInkBoxTheWeekdayRunsIntoItsOpeningBracket() {
        let date = dateRow(week[3], clockInkWidthMeasure)
        XCTAssertGreaterThan(inkOf(date[date.count - 3]).right, inkOf(date[date.count - 2]).left)
    }

    // MARK: - The band meter row under the clock

    func testTheMeterStandsOnTheFootOfThePrintArea() {
        XCTAssertEqual(MeterConstants.maxHeight, 36)
        for now in times {
            let meter = compose(now).meter
            XCTAssertEqual(meter.x, areaLeft)
            XCTAssertEqual(meter.width, areaRight - areaLeft)
            XCTAssertEqual(meter.baseline, areaBottom, accuracy: tol)
            XCTAssertEqual(meter.maxHeight, MeterConstants.maxHeight)
        }
    }

    func testTheDateKeepsClearAboveTheMeterOnATallStageAndOnAShortOne() {
        XCTAssertEqual(ClockConstants.meterGap, 20)
        let short = StageViewport(width: 390, height: 560, insetTop: 59, insetBottom: 34)
        for viewport in [clockViewport, short] {
            for now in times {
                let clock = composeClock(
                    now: now, viewport: viewport, track: nil,
                    measure: clockTextMeasure, timeMeasure: clockTimeMeasure
                )
                let meterTop = clock.meter.baseline - clock.meter.maxHeight
                for g in band(clock.glyphs, 0) {
                    XCTAssertLessThanOrEqual(boxOf(g).bottom, meterTop - ClockConstants.meterGap + 1e-6)
                }
            }
        }
        // On the tall stage the date is where it always was (the meter did not move it).
        for g in rows(sundayMorning).date {
            XCTAssertEqual(g.y, timeBaseline + 0.55 * timePx + 28, accuracy: tol)
        }
    }

    // MARK: - ClockTime from a Date (Swift only)

    func testClockTimeReadsADateInTheCalendarsZoneWithSundayAsZero() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, _ second: Int) throws -> ClockTime {
            let parts = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
            return ClockTime(date: try XCTUnwrap(calendar.date(from: parts)), calendar: calendar)
        }
        XCTAssertEqual(try at(2026, 11, 8, 9, 5, 7), sundayMorning)
        XCTAssertEqual(try at(2026, 12, 31, 23, 59, 59), newYearsEve)
        XCTAssertEqual(try at(2027, 1, 1, 0, 0, 0), newYear)
    }

    // MARK: - idleFaces (now the nameplate's faces)

    private func line(_ font: FontKey) -> LineDirection {
        LineDirection(
            font: font, weight: .regular, size: .m, orientation: .horizontal,
            entrance: .fade, hold: .still, emphasis: [], accent: false, ornament: Ornament.none
        )
    }

    private func song(_ fonts: [FontKey]) -> SongDirection {
        SongDirection(
            palette: .defaultPalette, texture: .paper, tempoFeel: .sway,
            idleGlyphs: SongDirection.defaultIdleGlyphs, lines: fonts.map(line)
        )
    }

    func testClockFaces() {
        XCTAssertEqual(ClockConstants.timeFace, .minchoOld)
        XCTAssertEqual(ClockConstants.textFace, .gothic)
    }

    func testBeforeASongIsRecognised() {
        XCTAssertEqual(idleFaces(nil), IdleFaces(primary: .minchoOld, secondary: .gothic, anchorWeight: .regular))
        XCTAssertEqual(IdleFaces.unrecognized, idleFaces(nil))
    }

    func testARecognisedSongItsMostUsedFaceOverItsOtherFace() {
        XCTAssertEqual(
            idleFaces(song([.gothic, .brush, .brush, .gothic, .brush])),
            IdleFaces(primary: .brush, secondary: .gothic, anchorWeight: .regular)
        )
    }

    func testATieGoesToTheFaceOfTheEarlierLine() {
        let first = idleFaces(song([.mincho, .gothicRound, .gothicRound, .mincho]))
        XCTAssertEqual(first.primary, .mincho)
        XCTAssertEqual(first.secondary, .gothicRound)
        let second = idleFaces(song([.gothicRound, .mincho, .mincho, .gothicRound]))
        XCTAssertEqual(second.primary, .gothicRound)
        XCTAssertEqual(second.secondary, .mincho)
    }

    func testOneFaceOnlyGothicIsTheSecondary() {
        let faces = idleFaces(song([.mincho, .mincho]))
        XCTAssertEqual(faces.primary, .mincho)
        XCTAssertEqual(faces.secondary, .gothic)
    }

    func testAGothicPrimarySetsTheAnchorsBold() {
        XCTAssertEqual(
            idleFaces(song([.gothic, .gothic, .mincho])),
            IdleFaces(primary: .gothic, secondary: .mincho, anchorWeight: .bold)
        )
        XCTAssertEqual(
            idleFaces(song([.gothic])),
            IdleFaces(primary: .gothic, secondary: .gothic, anchorWeight: .bold)
        )
    }

    func testASongWithoutLineDirectionsFallsBackToTheUnrecognisedFaces() {
        XCTAssertEqual(idleFaces(song([])), .unrecognized)
    }

    func testNeverMoreThanTwoFaces() {
        let faces = idleFaces(song([.brush, .mincho, .gothicHeavy, .brush]))
        XCTAssertLessThanOrEqual(Set([faces.primary, faces.secondary]).count, 2)
        XCTAssertEqual(faces.primary, .brush)
        XCTAssertEqual(faces.secondary, .mincho)
    }
}
