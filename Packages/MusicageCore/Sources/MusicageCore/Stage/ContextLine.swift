import Foundation

// Port of `contextLine` in src/typesetting/LyricStage.tsx (Expo repo, commit
// 63e4e68; visual overhaul spec §3c.3): a neighbour line (the previous or
// the next lyric line) laid out in gothic xs, horizontal, next to the line
// on stage, as a block of its text plus its accent rule.
// - Horizontal line: prev ends at the line's right edge, `gap` above it
//   (right-aligned); next starts at the line's left edge, `gap` below it
//   (left-aligned).
// - Vertical line: prev to the right of the column block, level with its
//   top; next to the left of it, level with its foot. Each wraps to the
//   room on its side; with room for fewer than `minGlyphs` it is placed as
//   for a horizontal line instead.
// The block is then clamped into `area` (the line's area: the print area
// less the room of the line's ornament); at the bottom the clamp wins over
// the top, so the block never slides under the controls.

public enum ContextLineConstants {
    /// Context lines sit in the lamp's half-shadow.
    public static let opacity: Double = 0.5
    /// Distance between the line on stage and a context line.
    public static let gap: Double = 28
    /// The context line's accent rule: 10x2, this far from its text.
    public static let ruleWidth: Double = 10
    public static let ruleHeight: Double = 2
    public static let ruleGap: Double = 6
    /// Beside a vertical line the room must hold at least this many xs
    /// glyphs a row.
    public static let minGlyphs: Double = 2
    public static let rowGap: Double = 1.3
}

public enum ContextSide: Equatable, Sendable {
    case prev
    case next
}

public struct ContextLineLayout: Equatable, Sendable {
    /// The glyphs, baseline origins, all upright, each at its own size
    /// (`sizePx` times its micro typesetting scale).
    public var glyphs: [PlacedGlyph]
    /// The accent rule: after the last glyph (prev) or before the first
    /// (next).
    public var rule: SpikeRect
    public var sizePx: Double
}

/// Lays a neighbour line out next to the line on stage. `text` is the
/// neighbour's text (nil when there is no such line); `mainBounds` the
/// bounds of the line on stage; `vertical` its orientation; `measure` the
/// gothic regular measure. Nil for a missing or blank line.
public func contextLine(
    text: String?,
    side: ContextSide,
    mainBounds b: SpikeRect,
    vertical: Bool,
    viewportWidth: Double,
    area: PrintArea,
    measure: GlyphMeasure
) -> ContextLineLayout? {
    let trimmed = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty { return nil }
    let chars = Array(trimmed.unicodeScalars)
    let sizePx = viewportWidth * DirectionSize.xs.ratio
    // Micro typesetting (design spec §9.3 rule 6) as on the line itself; a
    // context line has no emphasis. The row's height is taken at the
    // largest size it sets a glyph at, so an enlarged glyph stays inside
    // the block.
    let micro = microTypeset(chars, emphasized: { _ in false })
    let largest = micro.map(\.scale).max() ?? 1
    let first = measure(chars[0], sizePx * largest)
    let ascent = first.ascent
    let descent = first.descent
    let ruleSpan = ContextLineConstants.ruleWidth + ContextLineConstants.ruleGap
    let gap = ContextLineConstants.gap

    // Where the block goes: one horizontal edge and one vertical edge it
    // hangs from.
    let besideRoom = side == .prev
        ? area.right - (b.x + b.width + gap)
        : b.x - gap - area.left
    let beside = vertical && besideRoom >= ContextLineConstants.minGlyphs * sizePx + ruleSpan
    let maxWidth = (beside ? besideRoom : area.right - area.left) - ruleSpan

    // Greedy rows within maxWidth; spaces keep their advance but never
    // start a row. A row's cursor runs over its spaces; its width ends at
    // its last glyph, so a space before a wrap does not push a
    // right-aligned row off its edge.
    struct RowGlyph {
        var scalar: Unicode.Scalar
        var index: Int
        var offset: Double
        var sizePx: Double
        var metrics: GlyphMetrics
    }
    struct Row {
        var glyphs: [RowGlyph] = []
        var cursor: Double = 0
        var width: Double = 0
    }
    var rows: [Row] = [Row()]
    for (index, scalar) in chars.enumerated() {
        let m = micro[index]
        let glyphPx = sizePx * m.scale
        let metrics = measure(scalar, glyphPx)
        let advance = metrics.advance
        let lead = m.leadEm * sizePx
        if rows[rows.count - 1].cursor > 0 && rows[rows.count - 1].cursor + lead + advance > maxWidth {
            rows.append(Row())
        }
        let last = rows.count - 1
        if CharacterSet.whitespacesAndNewlines.contains(scalar) {
            if rows[last].cursor > 0 { rows[last].cursor += advance }
            continue
        }
        let offset = rows[last].cursor > 0 ? rows[last].cursor + lead : 0
        rows[last].glyphs.append(RowGlyph(scalar: scalar, index: index, offset: offset, sizePx: glyphPx, metrics: metrics))
        rows[last].cursor = offset + advance * m.track
        // The row ends at its last glyph's full advance, not its tightened one.
        rows[last].width = offset + advance
    }
    let pitch = sizePx * ContextLineConstants.rowGap
    let blockWidth = (rows.map(\.width).max() ?? 0) + ruleSpan
    let blockHeight = -ascent + descent + Double(rows.count - 1) * pitch

    var left: Double
    var top: Double
    if beside {
        left = side == .prev ? b.x + b.width + gap : b.x - gap - blockWidth
        top = side == .prev ? b.y : b.y + b.height - blockHeight
    } else {
        left = side == .prev ? b.x + b.width - blockWidth : b.x
        top = side == .prev ? b.y - gap - blockHeight : b.y + b.height + gap
    }
    left = max(area.left, min(left, area.right - blockWidth))
    top = min(max(top, area.top), area.bottom - blockHeight)

    // prev: rows right-aligned, the rule after the last row's end. next:
    // rows left-aligned after the rule's room, the rule before the first
    // row.
    var glyphs: [PlacedGlyph] = []
    for (line, row) in rows.enumerated() {
        let rowLeft = side == .prev ? left + blockWidth - ruleSpan - row.width : left + ruleSpan
        let baseline = top - ascent + Double(line) * pitch
        for g in row.glyphs {
            glyphs.append(PlacedGlyph(
                scalar: g.scalar, index: g.index, x: rowLeft + g.offset, y: baseline,
                rotateDeg: 0, sizePx: g.sizePx, metrics: g.metrics
            ))
        }
    }
    let ruleLine = side == .prev ? rows.count - 1 : 0
    let ruleBaseline = top - ascent + Double(ruleLine) * pitch
    return ContextLineLayout(
        glyphs: glyphs,
        rule: SpikeRect(
            x: side == .prev ? left + blockWidth - ContextLineConstants.ruleWidth : left,
            y: ruleBaseline + (ascent + descent) / 2 - ContextLineConstants.ruleHeight / 2,
            width: ContextLineConstants.ruleWidth,
            height: ContextLineConstants.ruleHeight
        ),
        sizePx: sizePx
    )
}
