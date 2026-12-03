import Foundation

// Port of src/typesetting/plainSheet.ts (Expo repo, commit 63e4e68): the
// lyric sheet, what the stage prints for a recognised song whose lyrics
// LRCLIB has only as plain text, without times. The stage does not know
// which line is being sung, so it does not pretend to: the whole text is
// set as one printed sheet, like the lyric card in a record sleeve, and all
// of it stays on view. Nothing in the body changes with time once it is in
// (no pages, no turning, no scrolling), nothing in it is ever highlighted,
// and nothing in the music reaches it.
//
// Vertical bands inside the print area, top to bottom:
//   the heading: the title (primary face, s, one row), titleArtistGap,
//     the artist (secondary face, xs, one row); each cut with the ellipsis
//   headingRuleGap, the accent rule 12x2, bodyGap
//   the body (the whole text)
//   meterGap
//   the band meter (MeterConstants.maxHeight tall, standing on area.bottom)
// and on the caption row, the note at the left.
//
// The body (plainParagraphs, then wrapping and fitting):
// - Lines are split at line breaks, trimmed, inner runs of blanks
//   collapsed. Blank lines separate paragraphs (any number of them is one
//   break).
// - Vertical when the text has any kana or kanji (titleOrientation), set
//   column by column from the right, each glyph placed as layoutLine places
//   it (verticalOrigin); horizontal otherwise, row by row down.
// - A line too long for a row wraps; its further rows are indented one em.
//   A Latin word is not broken unless it is longer than a row. A row never
//   starts with closing punctuation: the previous row's last token moves
//   down with it.
// - One empty row (column) between paragraphs; a tier never starts or ends
//   with it.
// - Fitting (fitPlainBody), the first that holds the whole text wins:
//   1. one tier at each of the size steps in turn (s first, the floor
//      last);
//   2. at the floor, 2, 3, ... tiers (vertical tiers stacked down the room,
//      horizontal ones side by side), each tier's rows (columns) at least
//      minTierEm long;
//   3. the last resort: below the floor, the size shrinks by squeezeFactor
//      (at the floor's leading), trying 1, 2, ... tiers at each size, until
//      the whole text fits.
//   Within a tier count, a paragraph that fits in a tier is kept in one
//   (fillTiers, keeping paragraphs); failing that the text flows from tier
//   to tier, breaking anywhere. The text is never cut short and never
//   turned.

public struct PlainSizeStep: Equatable, Sendable {
    /// A share of the viewport width (as DirectionSize.ratio).
    public var ratio: Double
    /// Rows or columns are sizePx x leading apart.
    public var leading: Double
}

public enum PlainSheetConstants {
    /// The body's sizes, largest first. The first is s; the last is the
    /// floor.
    public static let sizeSteps: [PlainSizeStep] = [
        PlainSizeStep(ratio: DirectionSize.s.ratio, leading: 1.7),
        PlainSizeStep(ratio: 0.053, leading: 1.65),
        PlainSizeStep(ratio: 0.047, leading: 1.6),
        PlainSizeStep(ratio: 0.041, leading: 1.55),
        PlainSizeStep(ratio: 0.036, leading: 1.5),
        PlainSizeStep(ratio: 0.032, leading: 1.45),
    ]
    /// At the floor and below it, a tier's rows (columns) are at least
    /// this many sizePx long.
    public static let minTierEm: Double = 8
    /// Between tiers, in sizePx.
    public static let tierGap: Double = 1.5
    /// The last resort: below the floor, the size shrinks by this factor
    /// at a time until the whole text fits.
    public static let squeezeFactor: Double = 0.9
    /// A guard on the last resort (no lyric comes near it): past it the
    /// text is set whole at that size, even over the room.
    public static let squeezeLimit = 60
    /// The indent of a wrapped line's further rows, in sizePx.
    public static let wrapIndent: Double = 1
    /// The body first shows this long after the sheet comes on (wall
    /// clock; longer than a drop's wait and scatter).
    public static let bodyDelayMs: Double = 1_500
    /// The body fades in over this, once; then it stays as it is.
    public static let bodyFadeMs: Double = 1_200
    /// The body fades out over this when the sheet leaves the stage.
    public static let exitMs: Double = 400

    static let titleArtistGap: Double = 8
    static let headingRuleGap: Double = 10
    static let bodyGap: Double = 20
    /// Between the body's room and the top of the meter's room (as on the
    /// nameplate).
    static let meterGap: Double = 20
    static let epsilon: Double = 1e-6
    static let zero: Unicode.Scalar = "0"
}

/// Latin letters, digits and the marks inside a word
/// (/[A-Za-z0-9À-ɏ'’-]/): a run of these is not broken across rows.
private func isWordChar(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.value {
    case 0x41...0x5A, 0x61...0x7A, 0x30...0x39, 0xC0...0x24F:
        return true
    case 0x27, 0x2019, 0x2D:
        return true
    default:
        return false
    }
}

/// Never at the head of a row (/^[、。，．,.!?！？」』）)\]］】〉ー…]$/).
private let noRowStart: Set<String> = [
    "、", "。", "，", "．", ",", ".", "!", "?", "！", "？",
    "」", "』", "）", ")", "]", "］", "】", "〉", "ー", "…",
]

/// What JavaScript's /\s/ and String.prototype.trim take as blank
/// (WhiteSpace and LineTerminator of ECMA-262), spelled out so that the
/// paragraphs, the trimming and the skipped glyphs match the TypeScript
/// scalar for scalar (Foundation's whitespacesAndNewlines differs: it has
/// U+0085 and lacks U+FEFF).
private func isPlainBlank(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.value {
    case 0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x20, 0xA0, 0x1680, 0x2000...0x200A,
         0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF:
        return true
    default:
        return false
    }
}

/// `text.trim()` as JavaScript does it.
private func plainTrimmed(_ text: String) -> String {
    var scalars = Array(text.unicodeScalars)
    while let last = scalars.last, isPlainBlank(last) { scalars.removeLast() }
    var start = 0
    while start < scalars.count, isPlainBlank(scalars[start]) { start += 1 }
    var view = String.UnicodeScalarView()
    view.append(contentsOf: scalars[start...])
    return String(view)
}

/// Math.floor of a count that is never negative; 0 when the value is not
/// finite (only with a size of 0, where the TypeScript has NaN or Infinity
/// and Swift's Int(_:) would trap).
private func floorCount(_ value: Double) -> Int {
    guard value.isFinite else { return 0 }
    return Int(min(value.rounded(.down), 1_000_000_000))
}

/// The room the body is set in.
public struct PlainRoom: Equatable, Sendable {
    public var left: Double
    public var right: Double
    public var top: Double
    public var bottom: Double

    public init(left: Double, right: Double, top: Double, bottom: Double) {
        self.left = left
        self.right = right
        self.top = top
        self.bottom = bottom
    }
}

/// One drawn piece of the body: a whole row (horizontal) or one glyph
/// (vertical).
public struct PlainRun: Equatable, Sendable {
    public var text: String
    /// Baseline origin, as for a PlacedGlyph.
    public var x: Double
    public var y: Double
    /// 90: drawn turned clockwise about its origin (Latin in a vertical
    /// column).
    public var rotateDeg: Double
}

/// The whole body as set (fitPlainBody).
public struct PlainBodyFit: Equatable, Sendable {
    public var sizePx: Double
    public var leading: Double
    /// The index into the size steps; their count when squeezed below the
    /// floor (the last resort).
    public var step: Int
    /// How many tiers the room is split into (1: none).
    public var tiers: Int
    /// Every run of the text, all drawn at once.
    public var runs: [PlainRun]
    public var bounds: SpikeRect
}

public struct PlainSheetTitle: Equatable, Sendable {
    /// What is printed (one row, s).
    public var text: String
    public var direction: LineDirection
    /// The title as the line on stage (as NameplateTitle.layout): its
    /// glyphs, size and box; one row, nothing emphasized.
    public var layout: StageLayout.LineLayout
}

public struct PlainSheetArtist: Equatable, Sendable {
    public var text: String
    public var glyphs: [PlacedGlyph]
    public var sizePx: Double
}

public struct PlainSheet: Equatable, Sendable {
    /// The title as the line on stage.
    public var title: PlainSheetTitle
    public var artist: PlainSheetArtist
    /// The accent rule between the heading and the body.
    public var rule: SpikeRect
    public var body: PlainBodyFit
    public var bodyOrientation: LineOrientationX
    public var bodyFont: FontKey
    public var meter: MeterRow
    /// The note's baseline origin and size (gothic xs, caption row, left).
    public var note: StageNote
}

/// The text's paragraphs, each a list of its lines (trimmed, blanks
/// collapsed). Empty when there is nothing printable: the stage keeps the
/// nameplate then.
public func plainParagraphs(_ text: String) -> [[String]] {
    // Split at \r\n, \r or \n (on scalars: a Swift Character would take
    // "\r\n" as one).
    var rawLines: [[Unicode.Scalar]] = [[]]
    var previousWasCarriageReturn = false
    for scalar in text.unicodeScalars {
        if scalar == "\r" {
            rawLines.append([])
            previousWasCarriageReturn = true
            continue
        }
        if scalar == "\n" {
            if !previousWasCarriageReturn { rawLines.append([]) }
            previousWasCarriageReturn = false
            continue
        }
        previousWasCarriageReturn = false
        rawLines[rawLines.count - 1].append(scalar)
    }

    var paragraphs: [[String]] = []
    var current: [String] = []
    for raw in rawLines {
        // Runs of blanks become one space; the ends are trimmed.
        var line = String.UnicodeScalarView()
        var pendingSpace = false
        for scalar in raw {
            if isPlainBlank(scalar) {
                pendingSpace = true
                continue
            }
            if pendingSpace && !line.isEmpty { line.append(" ") }
            pendingSpace = false
            line.append(scalar)
        }
        if line.isEmpty {
            if !current.isEmpty { paragraphs.append(current) }
            current = []
            continue
        }
        current.append(String(line))
    }
    if !current.isEmpty { paragraphs.append(current) }
    return paragraphs
}

/// A line as tokens: a Latin word, a single space, or one other character.
private func tokenize(_ line: String) -> [String] {
    var tokens: [String] = []
    var word = String.UnicodeScalarView()
    for scalar in line.unicodeScalars {
        if isWordChar(scalar) {
            word.append(scalar)
            continue
        }
        if !word.isEmpty { tokens.append(String(word)) }
        word = String.UnicodeScalarView()
        tokens.append(String(Character(scalar)))
    }
    if !word.isEmpty { tokens.append(String(word)) }
    return tokens
}

/// Wraps one line into rows: the first no longer than `limit`, the rest no
/// longer than `limit - indent` (they are indented). Greedy over tokens; a
/// word longer than its row is broken into characters; closing punctuation
/// never starts a row (the previous row's last token comes down with it,
/// when that row keeps at least one other and the pair fits).
public func wrapPlainLine(
    _ line: String, limit: Double, indent: Double, extentOf: (Unicode.Scalar) -> Double
) -> [String] {
    let eps = PlainSheetConstants.epsilon
    func extent(_ token: String) -> Double {
        token.unicodeScalars.reduce(0) { $0 + extentOf($1) }
    }
    func trimmedEnd(_ tokens: [String]) -> [String] {
        var out = tokens
        while out.last == " " { out.removeLast() }
        return out
    }
    var rows: [[String]] = []
    var row: [String] = []
    var used = 0.0
    // The token queue, kept reversed: the next token is the last element.
    var queue = Array(tokenize(line).reversed())
    while let token = queue.popLast() {
        if token == " " {
            if !row.isEmpty {
                row.append(token)
                used += extent(token)
            }
            continue
        }
        let size = extent(token)
        let room = rows.isEmpty ? limit : limit - indent
        if !row.isEmpty && used + size > room + eps {
            // Close the row.
            rows.append(trimmedEnd(row))
            row = []
            used = 0
            let previous = rows[rows.count - 1]
            if noRowStart.contains(token),
               let carried = previous.last,
               previous.filter({ $0 != " " }).count >= 2,
               extent(carried) + size <= limit - indent + eps {
                rows[rows.count - 1] = trimmedEnd(Array(previous.dropLast()))
                row = [carried]
                used = extent(carried)
            }
            queue.append(token)
            continue
        }
        if size > room + eps && token.unicodeScalars.count > 1 {
            // Back onto the queue character by character, first one next.
            for scalar in token.unicodeScalars.reversed() {
                queue.append(String(Character(scalar)))
            }
            continue
        }
        row.append(token)
        used += size
    }
    if !row.isEmpty { rows.append(trimmedEnd(row)) }
    return rows.map { $0.joined() }.filter { !$0.isEmpty }
}

public struct PlainSlot: Equatable, Sendable {
    public var text: String
    /// A wrapped line's further row: indented.
    public var continued: Bool

    public init(text: String, continued: Bool) {
        self.text = text
        self.continued = continued
    }
}

/// The wrapped text in tiers of at most `capacity` slots each, in reading
/// order; paragraphs are separated by one empty slot (nil), which never
/// starts or ends a tier. Keeping paragraphs: a paragraph that fits in a
/// tier is not split across two (it starts the next one instead); one
/// longer than a tier breaks between its lines, a line longer than a tier
/// between its rows. Flowing: the slots fill each tier in turn, breaking
/// anywhere.
public func fillTiers(_ paragraphs: [[[PlainSlot]]], capacity: Int, keepParagraphs: Bool) -> [[PlainSlot?]] {
    let cap = max(1, capacity)
    var tiers: [[PlainSlot?]] = []
    var tier: [PlainSlot?] = []
    func flush() {
        if !tier.isEmpty { tiers.append(tier) }
        tier = []
    }
    for lines in paragraphs {
        let size = lines.reduce(0) { $0 + $1.count }
        if !tier.isEmpty {
            let roomForBreak = keepParagraphs ? tier.count + 1 + size <= cap : tier.count + 1 < cap
            if roomForBreak {
                tier.append(nil)
            } else {
                flush()
            }
        }
        for rows in lines {
            if keepParagraphs && !tier.isEmpty && tier.count + rows.count > cap && rows.count <= cap { flush() }
            for row in rows {
                if tier.count >= cap { flush() }
                tier.append(row)
            }
        }
    }
    flush()
    return tiers
}

private func unionOf(_ boxes: [SpikeRect]) -> SpikeRect {
    guard let first = boxes.first else { return SpikeRect(x: 0, y: 0, width: 0, height: 0) }
    var left = first.x
    var top = first.y
    var right = first.x + first.width
    var bottom = first.y + first.height
    for box in boxes.dropFirst() {
        left = min(left, box.x)
        top = min(top, box.y)
        right = max(right, box.x + box.width)
        bottom = max(bottom, box.y + box.height)
    }
    return SpikeRect(x: left, y: top, width: right - left, height: bottom - top)
}

/// The ascent (most negative) and descent (largest) over every character
/// of `texts`.
private func extents(_ texts: [String], sizePx: Double, measure: GlyphMeasure) -> (ascent: Double, descent: Double) {
    var ascent = 0.0
    var descent = 0.0
    var any = false
    for text in texts {
        for scalar in text.unicodeScalars where !isPlainBlank(scalar) {
            let m = measure(scalar, sizePx)
            ascent = min(ascent, m.ascent)
            descent = max(descent, m.descent)
            any = true
        }
    }
    if !any {
        let m = measure(PlainSheetConstants.zero, sizePx)
        return (m.ascent, m.descent)
    }
    return (ascent, descent)
}

/// The most tiers of at least minTierEm that `span` holds at `sizePx` (at
/// least 1).
private func maxTiers(span: Double, sizePx: Double) -> Int {
    let c = PlainSheetConstants.self
    let gap = sizePx * c.tierGap
    return max(1, floorCount((span + gap) / (sizePx * c.minTierEm + gap) + c.epsilon))
}

/// Sets the whole text at `sizePx` in `tiers` tiers of the room; nil when
/// it does not all fit (unless `force`, the last resort's guard, which sets
/// it whole regardless, flowing, even over the room).
private func setBody(
    _ paragraphs: [[String]], vertical: Bool, room: PlainRoom, measure: GlyphMeasure,
    sizePx: Double, leading: Double, tiers: Int, force: Bool = false
) -> (runs: [PlainRun], bounds: SpikeRect)? {
    let c = PlainSheetConstants.self
    let width = room.right - room.left
    let height = max(0, room.bottom - room.top)
    let pitch = sizePx * leading
    let indent = sizePx * c.wrapIndent
    let gap = sizePx * c.tierGap
    // Vertical tiers are stacked down the room, horizontal ones side by
    // side.
    let tierSpan = max(0, ((vertical ? height : width) - Double(tiers - 1) * gap) / Double(tiers))
    let minSpan = (tiers > 1 ? c.minTierEm : 1) * sizePx
    if !force && tierSpan < minSpan - c.epsilon { return nil }
    // A vertical row is a column of square cells; a horizontal one
    // advances glyph by glyph.
    var wrapped: [[[PlainSlot]]] = []
    for lines in paragraphs {
        var wrappedLines: [[PlainSlot]] = []
        for line in lines {
            let rows = wrapPlainLine(line, limit: tierSpan, indent: indent) { scalar in
                vertical ? sizePx : measure(scalar, sizePx).advance
            }
            wrappedLines.append(rows.enumerated().map { PlainSlot(text: $0.element, continued: $0.offset > 0) })
        }
        wrapped.append(wrappedLines)
    }
    let bodyExtent = extents(paragraphs.flatMap { $0 }, sizePx: sizePx, measure: measure)
    let lineHeight = bodyExtent.descent - bodyExtent.ascent
    let across = vertical ? width - sizePx : height - lineHeight
    if !force && across < -c.epsilon { return nil }
    let capacity = floorCount(max(0, across) / pitch + c.epsilon) + 1
    var slotted = fillTiers(wrapped, capacity: capacity, keepParagraphs: true)
    if slotted.count > tiers { slotted = fillTiers(wrapped, capacity: capacity, keepParagraphs: false) }
    if !force && slotted.count > tiers { return nil }

    var runs: [PlainRun] = []
    var boxes: [SpikeRect] = []
    for (k, slots) in slotted.enumerated() {
        let tierStart = (vertical ? room.top : room.left) + Double(k) * (tierSpan + gap)
        for (i, slot) in slots.enumerated() {
            guard let slot else { continue }
            let lead = slot.continued ? indent : 0
            if vertical {
                let centerX = room.right - sizePx / 2 - Double(i) * pitch
                let top = tierStart + lead
                let chars = Array(slot.text.unicodeScalars)
                // A glyph wider than its tier (only in a degenerate room):
                // it does not fit.
                if !force && lead + Double(chars.count) * sizePx > tierSpan + c.epsilon { return nil }
                for (j, scalar) in chars.enumerated() where !isPlainBlank(scalar) {
                    let origin = VerticalRules.verticalOrigin(
                        scalar, metrics: measure(scalar, sizePx), sizePx: sizePx,
                        centerX: centerX, cellTop: top + Double(j) * sizePx
                    )
                    runs.append(PlainRun(
                        text: String(Character(scalar)), x: origin.x, y: origin.y, rotateDeg: origin.rotateDeg
                    ))
                }
                boxes.append(SpikeRect(
                    x: centerX - sizePx / 2, y: top, width: sizePx, height: Double(chars.count) * sizePx
                ))
            } else {
                let x = tierStart + lead
                let y = room.top - bodyExtent.ascent + Double(i) * pitch
                let rowExtent = rowWidth(slot.text, sizePx: sizePx, measure: measure)
                if !force && lead + rowExtent > tierSpan + c.epsilon { return nil }
                runs.append(PlainRun(text: slot.text, x: x, y: y, rotateDeg: 0))
                boxes.append(SpikeRect(x: x, y: y + bodyExtent.ascent, width: rowExtent, height: lineHeight))
            }
        }
    }
    return (runs, unionOf(boxes))
}

/// The whole text set in `room`, as large as it will go (see the fitting
/// rules at the top of this file). Never drops a character and never needs
/// a second sheet: everything comes back in one set of runs.
public func fitPlainBody(
    _ paragraphs: [[String]],
    orientation: LineOrientationX,
    room: PlainRoom,
    measure: GlyphMeasure,
    viewportWidth: Double
) -> PlainBodyFit {
    let c = PlainSheetConstants.self
    let vertical = orientation == .vertical
    let span = vertical ? max(0, room.bottom - room.top) : room.right - room.left
    let floorIndex = c.sizeSteps.count - 1
    // 1. One tier, at each size step in turn.
    for (step, sizeStep) in c.sizeSteps.enumerated() {
        let sizePx = viewportWidth * sizeStep.ratio
        if let set = setBody(
            paragraphs, vertical: vertical, room: room, measure: measure,
            sizePx: sizePx, leading: sizeStep.leading, tiers: 1
        ) {
            return PlainBodyFit(
                sizePx: sizePx, leading: sizeStep.leading, step: step, tiers: 1,
                runs: set.runs, bounds: set.bounds
            )
        }
    }
    // 2. At the floor, in tiers.
    let floorStep = c.sizeSteps[floorIndex]
    let floorPx = viewportWidth * floorStep.ratio
    let floorTiers = maxTiers(span: span, sizePx: floorPx)
    if floorTiers >= 2 {
        for tiers in 2...floorTiers {
            if let set = setBody(
                paragraphs, vertical: vertical, room: room, measure: measure,
                sizePx: floorPx, leading: floorStep.leading, tiers: tiers
            ) {
                return PlainBodyFit(
                    sizePx: floorPx, leading: floorStep.leading, step: floorIndex, tiers: tiers,
                    runs: set.runs, bounds: set.bounds
                )
            }
        }
    }
    // 3. The last resort: smaller than the floor, until the whole text
    // fits.
    var sizePx = floorPx
    for _ in 0..<c.squeezeLimit {
        sizePx *= c.squeezeFactor
        for tiers in 1...maxTiers(span: span, sizePx: sizePx) {
            if let set = setBody(
                paragraphs, vertical: vertical, room: room, measure: measure,
                sizePx: sizePx, leading: floorStep.leading, tiers: tiers
            ) {
                return PlainBodyFit(
                    sizePx: sizePx, leading: floorStep.leading, step: c.sizeSteps.count, tiers: tiers,
                    runs: set.runs, bounds: set.bounds
                )
            }
        }
    }
    let tiers = maxTiers(span: span, sizePx: sizePx)
    let forced = setBody(
        paragraphs, vertical: vertical, room: room, measure: measure,
        sizePx: sizePx, leading: floorStep.leading, tiers: tiers, force: true
    )
    return PlainBodyFit(
        sizePx: sizePx, leading: floorStep.leading, step: c.sizeSteps.count, tiers: tiers,
        runs: forced?.runs ?? [], bounds: forced?.bounds ?? SpikeRect(x: 0, y: 0, width: 0, height: 0)
    )
}

public func plainTitleDirection(faces: IdleFaces) -> LineDirection {
    LineDirection(
        font: faces.primary, weight: faces.anchorWeight, size: .s,
        orientation: .horizontal,
        entrance: .rise, hold: .still, emphasis: [], accent: false, ornament: .none
    )
}

/// Lays the lyric sheet out in `area` (the print area). Returns nil when
/// the title is blank or the text has nothing printable: the stage keeps
/// the nameplate (or idle) then.
public func composePlainSheet(
    track: IdleTrack,
    text: String,
    faces: IdleFaces,
    viewportWidth: Double,
    area: PrintArea,
    measureFor: (FontKey, FontWeight) -> GlyphMeasure
) -> PlainSheet? {
    let c = PlainSheetConstants.self
    let title = plainTrimmed(track.title)
    let paragraphs = plainParagraphs(text)
    if title.isEmpty || paragraphs.isEmpty { return nil }
    let width = area.right - area.left
    let xsPx = viewportWidth * DirectionSize.xs.ratio
    let sPx = viewportWidth * DirectionSize.s.ratio

    // The heading: the title, then the artist, one row each.
    let direction = plainTitleDirection(faces: faces)
    let titleMeasure = measureFor(direction.font, direction.weight)
    let titleText = fitRow(title, sizePx: sPx, measure: titleMeasure, width: width)
    let titleExtent = extents([titleText], sizePx: sPx, measure: titleMeasure)
    let titleBaseline = area.top - titleExtent.ascent
    let titleGlyphs = rowGlyphs(titleText, x: area.left, baseline: titleBaseline, sizePx: sPx, measure: titleMeasure)
    let layout = StageLayout.LineLayout(
        glyphs: titleGlyphs,
        emphasized: [],
        sizePx: sPx,
        bounds: SpikeRect(
            x: area.left,
            y: titleBaseline + titleExtent.ascent,
            width: rowWidth(titleText, sizePx: sPx, measure: titleMeasure),
            height: titleExtent.descent - titleExtent.ascent
        ),
        columns: 1
    )

    let secondary = measureFor(faces.secondary, .regular)
    let artist = plainTrimmed(track.artist)
    let artistText = artist.isEmpty ? "" : fitRow(artist, sizePx: xsPx, measure: secondary, width: width)
    let artistExtent = extents([artistText], sizePx: xsPx, measure: secondary)
    let artistBaseline = titleBaseline + titleExtent.descent + c.titleArtistGap - artistExtent.ascent
    let artistGlyphs = artistText.isEmpty
        ? []
        : rowGlyphs(artistText, x: area.left, baseline: artistBaseline, sizePx: xsPx, measure: secondary)
    let rule = SpikeRect(
        x: area.left,
        y: artistBaseline + artistExtent.descent + c.headingRuleGap,
        width: NameplateConstants.ruleWidth,
        height: NameplateConstants.ruleHeight
    )

    // The meter on the foot of the print area, the body between.
    let meter = MeterRow(x: area.left, width: width, baseline: area.bottom, maxHeight: MeterConstants.maxHeight)
    let room = PlainRoom(
        left: area.left,
        right: area.right,
        top: rule.y + rule.height + c.bodyGap,
        bottom: area.bottom - MeterConstants.maxHeight - c.meterGap
    )
    let orientation = titleOrientation(paragraphs.flatMap { $0 }.joined())
    let font = faces.primary
    let body = fitPlainBody(
        paragraphs, orientation: orientation, room: room,
        measure: measureFor(font, .regular), viewportWidth: viewportWidth
    )

    return PlainSheet(
        title: PlainSheetTitle(text: titleText, direction: direction, layout: layout),
        artist: PlainSheetArtist(text: artistText, glyphs: artistGlyphs, sizePx: xsPx),
        rule: rule,
        body: body,
        bodyOrientation: orientation,
        bodyFont: font,
        meter: meter,
        note: StageNote(x: area.left, y: area.captionBaseline, sizePx: xsPx)
    )
}

/// The body's opacity `elapsedMs` after its start: 0 before it, then one
/// fade in over bodyFadeMs, then 1 for good.
public func plainBodyOpacity(elapsedMs: Double) -> Double {
    if !(elapsedMs > 0) { return 0 }
    return min(1, elapsedMs / PlainSheetConstants.bodyFadeMs)
}

/// The leaving body's opacity: from `fromOpacity` to 0 over exitMs.
public func plainBodyLeavingOpacity(elapsedMs: Double, fromOpacity: Double) -> Double {
    let p = elapsedMs / PlainSheetConstants.exitMs
    return fromOpacity * (p <= 0 ? 1 : (p >= 1 ? 0 : 1 - p))
}
