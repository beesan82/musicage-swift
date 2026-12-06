import Foundation

// Subset port of src/typesetting/layout.ts (Expo repo, commit 63e4e68) for the
// phase-1 spike: one line, one column (vertical) or one row (horizontal),
// placed at the centre of the given area. The rules that decide how a glyph
// sits in a vertical cell (ROTATED_IN_VERTICAL, SHIFTED_IN_VERTICAL,
// verticalOrigin) are ported exactly; size selection, wrapping into more
// columns, placements other than centre and ornaments are not.
//
// Coordinates follow the TypeScript: canvas points, y grows downward, a glyph's
// (x, y) is its baseline origin, `ascent` is negative (above the baseline).

public struct GlyphMetrics: Equatable, Sendable {
    public var advance: Double
    /// Negative: above the baseline (Skia's sign).
    public var ascent: Double
    /// Positive: below the baseline.
    public var descent: Double

    public init(advance: Double, ascent: Double, descent: Double) {
        self.advance = advance
        self.ascent = ascent
        self.descent = descent
    }
}

/// (character as one Unicode scalar, size) -> metrics, as GlyphMeasure in layout.ts.
public typealias GlyphMeasure = (Unicode.Scalar, Double) -> GlyphMetrics

public enum LineOrientation: String, CaseIterable, Sendable {
    case horizontal
    case vertical
}

public struct PlacedGlyph: Equatable, Sendable {
    public var scalar: Unicode.Scalar
    public var index: Int
    public var x: Double
    public var y: Double
    /// 0 or 90 (clockwise about the origin), as in layout.ts.
    public var rotateDeg: Double
    public var sizePx: Double
    public var metrics: GlyphMetrics
    /// Which column (vertical) or row (horizontal) of its line the glyph is
    /// in, 0 first (layout.ts `line`). The line parts group glyphs by it.
    public var line: Int = 0
    /// What the build 15c line parts need to know about this glyph
    /// (LineParts.withLineParts); nil on every glyph that takes no part.
    public var part: GlyphPart? = nil
}

/// Per-glyph geometry of the build 15c line parts (layout.ts GlyphPart).
public struct GlyphPart: Equatable, Sendable {
    /// Displacement, px, at the start of `track-in` / `track-out`; 0 otherwise.
    public var trackX: Double
    public var trackY: Double
    /// Displacement, px, per 1em of extra letter-spacing spread about the
    /// row's centre (`breathe`).
    public var emX: Double
    public var emY: Double
    /// From the glyph's origin to the block's centre x, px (`condense`).
    public var centerDx: Double

    public init(trackX: Double, trackY: Double, emX: Double, emY: Double, centerDx: Double) {
        self.trackX = trackX
        self.trackY = trackY
        self.emX = emX
        self.emY = emY
        self.centerDx = centerDx
    }
}

public struct SpikeRect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }
}

public enum VerticalRules {
    /// /[A-Za-z0-9ー（）「」『』【】()\[\]<>〈〉…‐–—]/ in layout.ts.
    public static func isRotated(_ s: Unicode.Scalar) -> Bool {
        switch s.value {
        case 0x41...0x5A, 0x61...0x7A, 0x30...0x39: return true
        default: break
        }
        return rotatedSet.contains(s.value)
    }

    private static let rotatedSet: Set<UInt32> = [
        0x30FC, // ー
        0xFF08, 0xFF09, // （ ）
        0x300C, 0x300D, // 「 」
        0x300E, 0x300F, // 『 』
        0x3010, 0x3011, // 【 】
        0x28, 0x29, // ( )
        0x5B, 0x5D, // [ ]
        0x3C, 0x3E, // < >
        0x3008, 0x3009, // 〈 〉
        0x2026, // …
        0x2010, // ‐
        0x2013, // –
        0x2014, // —
    ]

    /// /[、。，．]/ in layout.ts.
    public static func isShifted(_ s: Unicode.Scalar) -> Bool {
        switch s.value {
        case 0x3001, 0x3002, 0xFF0C, 0xFF0E: return true
        default: return false
        }
    }

    /// verticalOrigin in layout.ts: baseline origin and turn of a glyph in a vertical cell.
    public static func verticalOrigin(
        _ s: Unicode.Scalar,
        metrics: GlyphMetrics,
        sizePx: Double,
        centerX: Double,
        cellTop: Double
    ) -> (x: Double, y: Double, rotateDeg: Double) {
        let rotated = isRotated(s)
        let shift = !rotated && isShifted(s) ? sizePx / 2 : 0
        if rotated {
            return (
                x: centerX - (-metrics.ascent - metrics.descent) / 2,
                y: cellTop + (sizePx - metrics.advance) / 2,
                rotateDeg: 90
            )
        }
        return (
            x: centerX - metrics.advance / 2 + shift,
            y: cellTop - metrics.ascent - shift,
            rotateDeg: 0
        )
    }
}

public enum SpikeLayout {
    /// The characters of a line as layout.ts counts them (`[...text]`, code points).
    public static func scalars(of text: String) -> [Unicode.Scalar] {
        Array(text.unicodeScalars)
    }

    /// Lays one line out in a single column or row, centred in `area`.
    public static func layoutLine(
        _ text: String,
        sizePx: Double,
        orientation: LineOrientation,
        area: SpikeRect,
        measure: GlyphMeasure
    ) -> [PlacedGlyph] {
        let chars = scalars(of: text)
        guard !chars.isEmpty else { return [] }
        let metrics = chars.map { measure($0, sizePx) }

        switch orientation {
        case .vertical:
            let columnHeight = sizePx * Double(chars.count)
            let top = area.midY - columnHeight / 2
            return chars.enumerated().map { index, s in
                let m = metrics[index]
                let cellTop = top + sizePx * Double(index)
                let o = VerticalRules.verticalOrigin(s, metrics: m, sizePx: sizePx, centerX: area.midX, cellTop: cellTop)
                return PlacedGlyph(scalar: s, index: index, x: o.x, y: o.y, rotateDeg: o.rotateDeg, sizePx: sizePx, metrics: m)
            }
        case .horizontal:
            let width = metrics.reduce(0) { $0 + $1.advance }
            // Centre the row's ascent-to-descent box vertically, as the block centring in layout.ts.
            let ascent = metrics.map(\.ascent).min() ?? 0
            let descent = metrics.map(\.descent).max() ?? 0
            let baseline = area.midY - (ascent + descent) / 2
            var x = area.midX - width / 2
            var placed: [PlacedGlyph] = []
            placed.reserveCapacity(chars.count)
            for (index, s) in chars.enumerated() {
                let m = metrics[index]
                placed.append(PlacedGlyph(scalar: s, index: index, x: x, y: baseline, rotateDeg: 0, sizePx: sizePx, metrics: m))
                x += m.advance
            }
            return placed
        }
    }
}
