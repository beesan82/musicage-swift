import Foundation

// Port of src/typesetting/nameplate.ts (Expo repo, commit 63e4e68): what
// the stage prints for a recognised song it cannot follow line by line (no
// synced lyrics). The song's title is the line on stage, set large in the
// primary face; the artist stands small in the secondary face above the
// band meter at the foot of the print area; the caption row below carries a
// short honest note (RecognitionCopy). The title takes the `pulse` hold, so
// it breathes on the beat heads like a lyric line would, and the meter
// answers the bands.
//
// Vertical bands inside the print area, top to bottom:
//   title area  (the title, centred in it)
//   artistGap
//   accent rule 12x2, ruleGap, artist line (secondary face, s)
//   meterGap
//   the meter (PLATE_METER_MAX_HEIGHT tall, standing on area.bottom)
// and on the caption baseline, the note (gothic xs, like the idle caption).
//
// The meter's room is the nameplate's own, taller than the clock's and the
// lyric sheet's (design spec §9.6, 2026-12-05; Expo b537212): the song's
// pattern is drawn stronger here. The rest of the composition is as before,
// with 20 px less room for the title above.
//
// Fitting a long name:
// - The title steps down xl -> l -> m -> s, at most two columns (rows), as
//   any line does (layoutLine). It never goes below s: a title that would
//   need xs, or would not keep to its area at s, is cut to the longest head
//   that does, ending in the ellipsis.
// - The artist is one row: s, else xs, else cut at xs with the ellipsis.
// Nothing is ever printed outside the print area.

public enum NameplateConstants {
    /// The smallest size a nameplate's title is set in; below it the title
    /// is cut instead.
    public static let titleMinSize: DirectionSize = .s
    /// Ends a name cut to fit.
    public static let ellipsis = "…"
    /// Between the title's area and the artist's accent rule.
    static let artistGap: Double = 24
    /// Between the artist's descent and the top of the meter's room.
    static let meterGap: Double = 20
    /// The artist line's accent rule (the idle caption's 12x2).
    public static let ruleWidth: Double = 12
    public static let ruleHeight: Double = 2
    static let ruleGap: Double = 6
    static let epsilon: Double = 1e-6
    static let zero: Unicode.Scalar = "0"
}

public struct NameplateTitle: Equatable, Sendable {
    /// What is printed: the title, or its head cut to fit.
    public var text: String
    public var direction: LineDirection
    public var layout: StageLayout.LineLayout
}

public struct NameplateArtist: Equatable, Sendable {
    /// What is printed: the artist, or its head cut to fit.
    public var text: String
    public var glyphs: [PlacedGlyph]
    public var sizePx: Double
    public var rule: SpikeRect
}

public struct Nameplate: Equatable, Sendable {
    /// The title as the line on stage.
    public var title: NameplateTitle
    public var artist: NameplateArtist
    public var meter: MeterRow
    /// The note's baseline origin and size (gothic xs on the caption row).
    public var note: StageNote
}

/// Kana and kanji, as the Expo CJK class:
/// /[぀-ヿ㐀-䶿一-鿿豈-﫿ｦ-ﾟ]/u.
func isCjk(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.value {
    case 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0xFF66...0xFF9F:
        return true
    default:
        return false
    }
}

func isBlank(_ scalar: Unicode.Scalar) -> Bool {
    CharacterSet.whitespacesAndNewlines.contains(scalar)
}

/// A title with any kana or kanji stands vertical, as the object's own
/// writing does; a Latin title lies horizontal.
public func titleOrientation(_ title: String) -> LineOrientationX {
    title.unicodeScalars.contains(where: isCjk) ? .vertical : .horizontal
}

public func titleDirection(_ title: String, faces: IdleFaces) -> LineDirection {
    LineDirection(
        font: faces.primary, weight: faces.anchorWeight, size: .xl,
        orientation: titleOrientation(title),
        entrance: .rise, hold: .pulse, emphasis: [], accent: false, ornament: .none
    )
}

/// A horizontal row of glyphs from `x` on `baseline`; spaces advance but
/// are not placed.
public func rowGlyphs(_ text: String, x: Double, baseline: Double, sizePx: Double, measure: GlyphMeasure) -> [PlacedGlyph] {
    var glyphs: [PlacedGlyph] = []
    var cursor = x
    for (index, scalar) in text.unicodeScalars.enumerated() {
        let metrics = measure(scalar, sizePx)
        if !isBlank(scalar) {
            glyphs.append(PlacedGlyph(
                scalar: scalar, index: index, x: cursor, y: baseline,
                rotateDeg: 0, sizePx: sizePx, metrics: metrics
            ))
        }
        cursor += metrics.advance
    }
    return glyphs
}

public func rowWidth(_ text: String, sizePx: Double, measure: GlyphMeasure) -> Double {
    text.unicodeScalars.reduce(0) { $0 + measure($1, sizePx).advance }
}

/// The first `count` characters (trailing blanks dropped) ended with the
/// ellipsis.
private func cutText(_ chars: [Unicode.Scalar], _ count: Int) -> String {
    var head = Array(chars.prefix(count))
    while let last = head.last, isBlank(last) { head.removeLast() }
    var text = String.UnicodeScalarView()
    text.append(contentsOf: head)
    return String(text) + NameplateConstants.ellipsis
}

/// The longest cut of `chars` for which `fits` holds, by bisection (a
/// longer head never fits where a shorter one does not); nil if not even
/// one character does.
private func longestCut<T>(
    _ chars: [Unicode.Scalar], attempt: (String) -> T, fits: (T) -> Bool
) -> (text: String, value: T)? {
    var best: (text: String, value: T)?
    var lo = 1
    var hi = chars.count - 1
    while lo <= hi {
        let mid = (lo + hi) / 2
        let text = cutText(chars, mid)
        let value = attempt(text)
        if fits(value) {
            best = (text: text, value: value)
            lo = mid + 1
        } else {
            hi = mid - 1
        }
    }
    return best
}

/// One row of `text` no wider than `width`: the text itself, or its
/// longest head that fits with the ellipsis.
public func fitRow(_ text: String, sizePx: Double, measure: GlyphMeasure, width: Double) -> String {
    let eps = NameplateConstants.epsilon
    if rowWidth(text, sizePx: sizePx, measure: measure) <= width + eps { return text }
    let best = longestCut(
        Array(text.unicodeScalars),
        attempt: { rowWidth($0, sizePx: sizePx, measure: measure) },
        fits: { $0 <= width + eps }
    )
    return best?.text ?? NameplateConstants.ellipsis
}

private func within(_ bounds: SpikeRect, _ area: PrintArea) -> Bool {
    let eps = NameplateConstants.epsilon
    return bounds.x >= area.left - eps
        && bounds.x + bounds.width <= area.right + eps
        && bounds.y >= area.top - eps
        && bounds.y + bounds.height <= area.bottom + eps
}

/// Lays the nameplate out in `area` (the print area). Returns nil when the
/// title is blank: there is nothing to print, and the stage shows idle
/// instead.
public func composeNameplate(
    track: IdleTrack,
    faces: IdleFaces,
    viewportWidth: Double,
    area: PrintArea,
    measureFor: (FontKey, FontWeight) -> GlyphMeasure
) -> Nameplate? {
    let c = NameplateConstants.self
    let title = track.title.trimmingCharacters(in: .whitespacesAndNewlines)
    if title.isEmpty { return nil }
    let artist = track.artist.trimmingCharacters(in: .whitespacesAndNewlines)
    let secondary = measureFor(faces.secondary, .regular)

    // The meter stands on the foot of the print area.
    let meterTop = area.bottom - MeterConstants.plateMaxHeight
    let meter = MeterRow(
        x: area.left, width: area.right - area.left,
        baseline: area.bottom, maxHeight: MeterConstants.plateMaxHeight
    )

    // The artist line above it, in s; a name too wide for the area drops
    // to xs, and one too wide even then is cut to fit.
    let areaWidth = area.right - area.left
    var artistPx = viewportWidth * DirectionSize.s.ratio
    var artistText = artist
    if !artist.isEmpty, rowWidth(artist, sizePx: artistPx, measure: secondary) > areaWidth + c.epsilon {
        artistPx = viewportWidth * DirectionSize.xs.ratio
        artistText = fitRow(artist, sizePx: artistPx, measure: secondary, width: areaWidth)
    }
    // The row's extent over all its characters: a name mixing kana and
    // Latin letters keeps clear of the rule above and the meter below
    // whichever comes first.
    var ascent = 0.0
    var descent = 0.0
    let extentChars: [Unicode.Scalar] = artistText.isEmpty ? [c.zero] : Array(artistText.unicodeScalars)
    for scalar in extentChars {
        let m = secondary(scalar, artistPx)
        ascent = min(ascent, m.ascent)
        descent = max(descent, m.descent)
    }
    let artistBaseline = meterTop - c.meterGap - descent
    let rule = SpikeRect(
        x: area.left,
        y: artistBaseline + ascent - c.ruleGap - c.ruleHeight,
        width: c.ruleWidth,
        height: c.ruleHeight
    )
    let artistGlyphs: [PlacedGlyph] = artistText.isEmpty
        ? []
        : rowGlyphs(artistText, x: area.left, baseline: artistBaseline, sizePx: artistPx, measure: secondary)

    // The title in what is left above, centred in it either way
    // (layoutLine centres a horizontal line itself; a vertical one is
    // shifted here). The orientation is the whole title's, so a cut title
    // keeps it.
    let titleArea = PrintArea(
        left: area.left, right: area.right, top: area.top,
        bottom: rule.y - c.artistGap, captionBaseline: area.captionBaseline
    )
    let direction = titleDirection(title, faces: faces)
    let titleMeasure = measureFor(direction.font, direction.weight)
    let minPx = viewportWidth * c.titleMinSize.ratio
    let setTitle: (String) -> StageLayout.LineLayout = { text in
        StageLayout.layoutLine(
            text: text, direction: direction, viewportWidth: viewportWidth,
            measure: titleMeasure, area: titleArea
        )
    }
    let fits: (StageLayout.LineLayout) -> Bool = { candidate in
        !candidate.glyphs.isEmpty && candidate.sizePx >= minPx - c.epsilon && within(candidate.bounds, titleArea)
    }
    var titleText = title
    var layout = setTitle(title)
    if !fits(layout) {
        // Too long for two lines at the smallest title size: the longest
        // head that fits. (If not even one character does, the area is
        // degenerate and the whole title is left as layoutLine set it.)
        if let best = longestCut(Array(title.unicodeScalars), attempt: setTitle, fits: fits) {
            titleText = best.text
            layout = best.value
        }
    }
    if direction.orientation == .vertical, !layout.glyphs.isEmpty {
        let room = titleArea.bottom - titleArea.top - layout.bounds.height
        let shift = max(0, room / 2)
        if shift > 0 {
            layout.glyphs = layout.glyphs.map { glyph in
                var moved = glyph
                moved.y += shift
                return moved
            }
            layout.bounds = SpikeRect(
                x: layout.bounds.x, y: layout.bounds.y + shift,
                width: layout.bounds.width, height: layout.bounds.height
            )
        }
    }

    return Nameplate(
        title: NameplateTitle(text: titleText, direction: direction, layout: layout),
        artist: NameplateArtist(text: artistText, glyphs: artistGlyphs, sizePx: artistPx, rule: rule),
        meter: meter,
        note: StageNote(x: area.left, y: area.captionBaseline, sizePx: viewportWidth * DirectionSize.xs.ratio)
    )
}
