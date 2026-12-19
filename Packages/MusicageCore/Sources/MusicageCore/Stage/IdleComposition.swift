import Foundation

// Port of src/typesetting/idleComposition.ts (Expo repo, commit 63e4e68):
// the idle composition, shown while no lyric line is active. The idle
// screen is a wall clock. It follows the wall clock, not the beat, so it
// keeps time through silence too.
//
// - Time row: HH:MM (24-hour, zero-padded) in mincho-old, very large, then
//   :SS in gothic at secondsRatio of its size and secondsAlpha, on the same
//   baseline. The colons never blink; once a second only the digits change.
//   The size is fitted so the whole of HH:MM:SS takes timeWidth of the
//   print area's width, clamped to [clockMinPx, clockMaxPx]. Its baseline
//   sits timeBaseline of the way down the print area; the row is centred.
// - Digits sit in fixed cells as wide as the widest digit (tabular figures
//   laid out by hand), so a changing digit never moves its neighbours.
// - Date row: M月D日（曜） in gothic, ink at dateAlpha, centred, its
//   baseline dateGapRatio of the time's size plus dateGapPx below the
//   time's. Only the weekday kanji is in the accent.
// - Indices are stable bands per row (date 0+, time 100+, seconds 200+), so
//   recomposing every second swaps characters, never glyph keys.
// - `focus` is the centre of the HH:MM box: the lamp rests on the time.
// - The band meter stands on the foot of the print area. The date row keeps
//   clockMeterGap above the meter's full height, so a short stage never
//   sets the date over the rules.
//
// The clock's glyphs do not move while it stands: the stage raises them
// once (the `rise` entrance) each time idle comes on and then holds them
// still. (An earlier idle poster breathed in a wave across its grid; the
// clock that replaced it does not.)

/// The row's place for a band meter: its rules stand on `baseline` and
/// grow up to `maxHeight`.
public struct MeterRow: Equatable, Sendable {
    public var x: Double
    public var width: Double
    public var baseline: Double
    public var maxHeight: Double

    public init(x: Double, width: Double, baseline: Double, maxHeight: Double) {
        self.x = x
        self.width = width
        self.baseline = baseline
        self.maxHeight = maxHeight
    }
}

/// A point in canvas points.
public struct StagePoint: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// A row of text on the caption row: its baseline origin and size.
public struct StageNote: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var sizePx: Double

    public init(x: Double, y: Double, sizePx: Double) {
        self.x = x
        self.y = y
        self.sizePx = sizePx
    }
}

/// The wall-clock fields the idle clock prints (local time). `weekday` is
/// 0 for Sunday, as JavaScript's Date.getDay().
public struct ClockTime: Equatable, Sendable {
    public var hour: Int
    public var minute: Int
    public var second: Int
    public var month: Int
    public var day: Int
    public var weekday: Int

    public init(hour: Int, minute: Int, second: Int, month: Int, day: Int, weekday: Int) {
        self.hour = hour
        self.minute = minute
        self.second = second
        self.month = month
        self.day = day
        self.weekday = weekday
    }
}

extension ClockTime {
    /// The fields of `date` in `calendar` (its time zone is the local time
    /// the clock shows). Calendar counts weekdays from 1 for Sunday; the
    /// clock, as JavaScript, from 0.
    public init(date: Date, calendar: Calendar = .current) {
        let parts = calendar.dateComponents([.hour, .minute, .second, .month, .day, .weekday], from: date)
        self.init(
            hour: parts.hour ?? 0,
            minute: parts.minute ?? 0,
            second: parts.second ?? 0,
            month: parts.month ?? 1,
            day: parts.day ?? 1,
            weekday: (parts.weekday ?? 1) - 1
        )
    }
}

/// Which of the idle clock's two faces sets a glyph: the time row the
/// primary, the seconds and the date the secondary.
public enum IdleFace: String, Equatable, Sendable {
    case primary
    case secondary
}

public struct IdleGlyph: Equatable, Sendable {
    public var scalar: Unicode.Scalar
    public var index: Int
    public var x: Double
    public var y: Double
    public var sizePx: Double
    public var face: IdleFace
    /// Drawn in the accent, statically (the weekday kanji of the date).
    public var accent: Bool
    /// Opacity multiplier on top of the motion's opacity (the seconds and
    /// the date); 1 for the time.
    public var alpha: Double
}

public struct IdleCaption: Equatable, Sendable {
    public var text: String
    public var x: Double
    public var y: Double
    public var sizePx: Double

    public init(text: String, x: Double, y: Double, sizePx: Double) {
        self.text = text
        self.x = x
        self.y = y
        self.sizePx = sizePx
    }
}

public struct IdleComposition: Equatable, Sendable {
    public var glyphs: [IdleGlyph]
    public var caption: IdleCaption?
    /// The lamp's centre in points: the centre of the time row's HH:MM.
    public var focus: StagePoint
    public var meter: MeterRow
}

public struct IdleTrack: Equatable, Sendable {
    public var title: String
    public var artist: String

    public init(title: String, artist: String) {
        self.title = title
        self.artist = artist
    }
}

/// The caption's text for a recognized track: artist, an em dash, title.
public func captionText(_ track: IdleTrack) -> String {
    "\(track.artist) — \(track.title)"
}

public enum ClockConstants {
    /// The clock's faces: the time row, and the seconds, the date and the
    /// caption.
    public static let timeFace: FontKey = .minchoOld
    public static let textFace: FontKey = .gothic
    /// HH:MM:SS takes this share of the print area's width.
    static let timeWidth: Double = 0.94
    /// Bounds on the time's size; the fit lands near 120 px on a 390 pt
    /// stage.
    public static let minPx: Double = 48
    public static let maxPx: Double = 168
    /// The time's baseline, as a share of the print area's height from its
    /// top.
    static let timeBaseline: Double = 0.38
    static let secondsRatio: Double = 0.32
    static let secondsAlpha: Double = 0.55
    /// The date: a little larger than the `s` size (0.06).
    static let dateSizeRatio: Double = 0.066
    static let dateAlpha: Double = 0.75
    static let dateGapRatio: Double = 0.55
    static let dateGapPx: Double = 28
    /// Between the date's descent and the top of the meter's room (the
    /// nameplate's meter gap).
    public static let meterGap: Double = 20
    /// Measured at this size and scaled: advances are linear in the size.
    static let referencePx: Double = 100

    static let dateIndex = 0
    static let timeIndex = 100
    static let secondsIndex = 200

    static let digits: [Unicode.Scalar] = Array("0123456789".unicodeScalars)
    static let weekdays: [String] = ["日", "月", "火", "水", "木", "金", "土"]
    static let colon: Unicode.Scalar = ":"
    static let zero: Unicode.Scalar = "0"
}

private func pad2(_ n: Int) -> String {
    n < 10 ? "0\(n)" : "\(n)"
}

/// The widest digit's advance at `sizePx`: the cell every digit is centred
/// in.
private func digitCell(_ measure: GlyphMeasure, _ sizePx: Double) -> Double {
    ClockConstants.digits.map { measure($0, sizePx).advance }.max() ?? 0
}

/// Width of a run of digits and colons laid out in digit cells.
private func runWidth(_ text: String, _ measure: GlyphMeasure, _ sizePx: Double) -> Double {
    let cell = digitCell(measure, sizePx)
    return text.unicodeScalars.reduce(0.0) { width, scalar in
        width + (scalar == ClockConstants.colon ? measure(scalar, sizePx).advance : cell)
    }
}

/// Places a run of digits and colons from `left` on `baseline`, each digit
/// centred in its cell.
private func placeRun(
    _ text: String, left: Double, baseline: Double, sizePx: Double,
    measure: GlyphMeasure, firstIndex: Int, face: IdleFace, alpha: Double
) -> [IdleGlyph] {
    let cell = digitCell(measure, sizePx)
    var x = left
    var glyphs: [IdleGlyph] = []
    for (i, scalar) in text.unicodeScalars.enumerated() {
        let advance = measure(scalar, sizePx).advance
        let width = scalar == ClockConstants.colon ? advance : cell
        glyphs.append(IdleGlyph(
            scalar: scalar, index: firstIndex + i,
            x: x + (width - advance) / 2, y: baseline, sizePx: sizePx,
            face: face, accent: false, alpha: alpha
        ))
        x += width
    }
    return glyphs
}

/// The idle clock at `now`. `measure` is the text face (gothic: the
/// seconds, the date, the caption and the print area); `timeMeasure` the
/// time face (mincho-old).
public func composeClock(
    now: ClockTime,
    viewport: StageViewport,
    track: IdleTrack?,
    measure: GlyphMeasure,
    timeMeasure: GlyphMeasure
) -> IdleComposition {
    let c = ClockConstants.self
    let captionPx = viewport.width * DirectionSize.xs.ratio
    let area = StageLayout.printArea(viewport: viewport, captionAscent: measure(c.zero, captionPx).ascent)
    let centreX = (area.left + area.right) / 2

    let hhmm = "\(pad2(now.hour)):\(pad2(now.minute))"
    let ss = ":\(pad2(now.second))"

    // Fit HH:MM:SS to the width from a reference measurement. The cells
    // come from the widest digit, so the size does not depend on the
    // current time.
    let unit = (runWidth("00:00", timeMeasure, c.referencePx)
        + c.secondsRatio * runWidth(":00", measure, c.referencePx)) / c.referencePx
    let fit = (c.timeWidth * (area.right - area.left)) / unit
    let timePx = min(c.maxPx, max(c.minPx, fit))
    let secondsPx = timePx * c.secondsRatio
    let timeWidth = runWidth("00:00", timeMeasure, timePx)
    let groupWidth = timeWidth + runWidth(":00", measure, secondsPx)
    let left = centreX - groupWidth / 2

    // The time's top never rises above the print area's top.
    let timeMetrics = timeMeasure(c.zero, timePx)
    let timeBaseline = max(
        area.top + c.timeBaseline * (area.bottom - area.top),
        area.top - timeMetrics.ascent
    )

    let time = placeRun(
        hhmm, left: left, baseline: timeBaseline, sizePx: timePx,
        measure: timeMeasure, firstIndex: c.timeIndex, face: .primary, alpha: 1
    )
    let seconds = placeRun(
        ss, left: left + timeWidth, baseline: timeBaseline, sizePx: secondsPx,
        measure: measure, firstIndex: c.secondsIndex, face: .secondary, alpha: c.secondsAlpha
    )

    // The meter on the foot of the print area, as on the nameplate.
    let meter = MeterRow(
        x: area.left, width: area.right - area.left,
        baseline: area.bottom, maxHeight: MeterConstants.maxHeight
    )

    // The date row, centred by its own width (it changes once a day), each
    // character advancing by its advance width (a full-width bracket's em
    // box, not its narrow ink). Its foot never drops into the meter's room.
    let datePx = viewport.width * c.dateSizeRatio
    let weekday = c.weekdays[((now.weekday % 7) + 7) % 7]
    let dateText = "\(now.month)月\(now.day)日（\(weekday)）"
    let dateChars = Array(dateText.unicodeScalars)
    let weekdayAt = dateChars.count - 2
    let advances = dateChars.map { measure($0, datePx).advance }
    let dateBaseline = min(
        timeBaseline + c.dateGapRatio * timePx + c.dateGapPx,
        meter.baseline - meter.maxHeight - c.meterGap - measure(c.zero, datePx).descent
    )
    var dateX = centreX - advances.reduce(0, +) / 2
    var date: [IdleGlyph] = []
    for (i, scalar) in dateChars.enumerated() {
        date.append(IdleGlyph(
            scalar: scalar, index: c.dateIndex + i, x: dateX, y: dateBaseline,
            sizePx: datePx, face: .secondary, accent: i == weekdayAt, alpha: c.dateAlpha
        ))
        dateX += advances[i]
    }

    return IdleComposition(
        glyphs: date + time + seconds,
        caption: track.map {
            IdleCaption(text: captionText($0), x: area.left, y: area.captionBaseline, sizePx: captionPx)
        },
        focus: StagePoint(
            x: left + timeWidth / 2,
            y: timeBaseline + (timeMetrics.ascent + timeMetrics.descent) / 2
        ),
        meter: meter
    )
}

/// The nameplate's two faces (visual overhaul spec §3e).
public struct IdleFaces: Equatable, Sendable {
    /// The title's face.
    public var primary: FontKey
    /// The artist's face.
    public var secondary: FontKey
    /// Bold when the primary face is gothic (the only face with a bold
    /// file).
    public var anchorWeight: FontWeight

    public init(primary: FontKey, secondary: FontKey, anchorWeight: FontWeight) {
        self.primary = primary
        self.secondary = secondary
        self.anchorWeight = anchorWeight
    }

    /// Before a song is recognised: an old mincho over gothic.
    public static let unrecognized = IdleFaces(primary: .minchoOld, secondary: .gothic, anchorWeight: .regular)
}

/// The faces for a song. The primary face is the face of the most of the
/// song's line directions; a tie goes to the face that appears on the
/// earlier line. The secondary is the song's other face (the next by the
/// same count, should a direction carry more than two), or gothic when the
/// song has one face only. With no song, or a song without line
/// directions, the unrecognized faces.
public func idleFaces(_ direction: SongDirection?) -> IdleFaces {
    guard let direction, !direction.lines.isEmpty else { return .unrecognized }
    // Each face with its count, in the order of its first line; the sort
    // below keeps that order between equal counts.
    var order: [FontKey] = []
    var counts: [FontKey: Int] = [:]
    for line in direction.lines {
        if counts[line.font] == nil { order.append(line.font) }
        counts[line.font, default: 0] += 1
    }
    let ranked = order.enumerated().sorted { a, b in
        let countA = counts[a.element] ?? 0
        let countB = counts[b.element] ?? 0
        if countA != countB { return countA > countB }
        return a.offset < b.offset
    }.map(\.element)
    let primary = ranked[0]
    return IdleFaces(
        primary: primary,
        secondary: ranked.count > 1 ? ranked[1] : .gothic,
        anchorWeight: primary == .gothic ? .bold : .regular
    )
}
