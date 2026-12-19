import Foundation

// Full port of src/typesetting/layout.ts (Expo repo, build 15c / 15d-2):
// printArea, and layoutLine with its size step-down (a line needing more
// than two columns / rows is retried one size smaller, down to xs),
// per-glyph emphasis sizing, micro typesetting (MicroType.swift, on the
// synced line only), greedy wrap, and placement of the whole block. Each
// glyph carries its column / row (`line`) for the line parts.
// Coordinates: canvas points, y grows downward, a glyph's (x, y) is its
// baseline origin, `ascent` is negative.

public struct PrintArea: Equatable, Sendable {
    public var left: Double
    public var right: Double
    public var top: Double
    public var bottom: Double
    /// The caption's baseline, at the left margin.
    public var captionBaseline: Double

    public init(left: Double, right: Double, top: Double, bottom: Double, captionBaseline: Double) {
        self.left = left
        self.right = right
        self.top = top
        self.bottom = bottom
        self.captionBaseline = captionBaseline
    }

    public var width: Double { right - left }
    public var height: Double { bottom - top }
}

public struct StageViewport: Equatable, Sendable {
    public var width: Double
    public var height: Double
    public var insetTop: Double
    public var insetBottom: Double

    public init(width: Double, height: Double, insetTop: Double, insetBottom: Double) {
        self.width = width
        self.height = height
        self.insetTop = insetTop
        self.insetBottom = insetBottom
    }
}

public enum StageLayout {
    public static let margin: Double = 24
    private static let topReserved: Double = 12 + 16
    private static let bottomReserved: Double = 18 + 48 + 16 + 48
    private static let captionGap: Double = 12
    private static let columnGap: Double = 1.4
    private static let rowGap: Double = 1.3
    private static let maxWrappedLines = 2
    private static let epsilon: Double = 1e-6

    /// The print area: between the reserved bands and inside the side
    /// margins. `captionAscent` is the caption font's (negative) ascent.
    public static func printArea(viewport: StageViewport, captionAscent: Double) -> PrintArea {
        let controlsTop = viewport.height - viewport.insetBottom - bottomReserved
        let captionBaseline = controlsTop - captionGap
        return PrintArea(
            left: margin,
            right: viewport.width - margin,
            top: viewport.insetTop + topReserved + margin,
            bottom: captionBaseline + captionAscent - margin,
            captionBaseline: captionBaseline
        )
    }

    public struct LineLayout: Equatable, Sendable {
        public var glyphs: [PlacedGlyph]
        public var emphasized: Set<Int>
        public var sizePx: Double
        public var bounds: SpikeRect
        public var columns: Int
    }

    private struct Cell {
        var scalar: Unicode.Scalar
        var index: Int
        var space: Bool
        var emphasized: Bool
        var sizePx: Double
        /// Micro typesetting's advance multiplier (1 without it).
        var track: Double
        /// Micro typesetting's space before the glyph, px (0 without it).
        var lead: Double
        var metrics: GlyphMetrics

        /// A rotated glyph's advance runs down the column.
        var verticalHeight: Double {
            VerticalRules.isRotated(scalar) ? max(sizePx, metrics.advance) : sizePx
        }
    }

    private struct Slot {
        var cell: Cell
        var line: Int
        var offset: Double
    }

    /// `micro`: micro typesetting (design spec §9.3 rule 6). Only the synced
    /// lyric stage's line asks for it; the nameplate, the lyric sheet and
    /// the clock leave it off. Wrapping and the size step are judged on the
    /// glyphs as micro typesetting sets them.
    public static func layoutLine(
        text: String,
        direction: LineDirection,
        viewportWidth: Double,
        measure: GlyphMeasure,
        area: PrintArea,
        micro: Bool = false
    ) -> LineLayout {
        let chars = Array(text.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars)
        let emphasis = Set(direction.emphasis)
        let microGlyphs: [MicroGlyph]? = micro ? microTypeset(chars, emphasized: { emphasis.contains($0) }) : nil
        var step = direction.size.orderIndex
        while true {
            let layout = layoutAtSize(
                chars: chars, direction: direction, viewportWidth: viewportWidth, measure: measure,
                area: area, step: step, micro: microGlyphs
            )
            if layout.columns <= maxWrappedLines || step == 0 {
                return placeBlock(layout, placement: direction.placement, area: area)
            }
            step -= 1
        }
    }

    /// Moves the laid-out block to its placement: its bounds into the centre
    /// or a corner of `area`. Without a placement the block stays where the
    /// classic layout put it.
    private static func placeBlock(_ layout: LineLayout, placement: Placement?, area: PrintArea) -> LineLayout {
        guard let placement, !layout.glyphs.isEmpty else { return layout }
        let b = layout.bounds
        let roomX = area.right - area.left - b.width
        let roomY = area.bottom - area.top - b.height
        let fx: Double = placement == .center ? 0.5 : (placement == .topLeft || placement == .bottomLeft ? 0 : 1)
        let fy: Double = placement == .center ? 0.5 : (placement == .topLeft || placement == .topRight ? 0 : 1)
        let dx = roomX >= 0 ? area.left + fx * roomX - b.x : 0
        let dy = roomY >= 0 ? area.top + fy * roomY - b.y : 0
        if dx == 0 && dy == 0 { return layout }
        var moved = layout
        moved.glyphs = layout.glyphs.map { g in
            var g = g
            g.x += dx
            g.y += dy
            return g
        }
        moved.bounds = SpikeRect(x: b.x + dx, y: b.y + dy, width: b.width, height: b.height)
        return moved
    }

    private static func layoutAtSize(
        chars: [Unicode.Scalar],
        direction: LineDirection,
        viewportWidth: Double,
        measure: GlyphMeasure,
        area: PrintArea,
        step: Int,
        micro: [MicroGlyph]?
    ) -> LineLayout {
        let size = DirectionSize.order[step]
        let sizePx = viewportWidth * size.ratio
        let emphasisPx = viewportWidth * DirectionSize.order[min(step + 1, DirectionSize.order.count - 1)].ratio
        let emphasis = Set(direction.emphasis)
        let cells: [Cell] = chars.enumerated().map { index, scalar in
            let emphasized = emphasis.contains(index)
            let m: MicroGlyph = micro.map { index < $0.count ? $0[index] : .plain } ?? .plain
            let cellPx = emphasized ? emphasisPx : sizePx * m.scale
            return Cell(
                scalar: scalar,
                index: index,
                space: CharacterSet.whitespacesAndNewlines.contains(scalar),
                emphasized: emphasized,
                sizePx: cellPx,
                track: m.track,
                lead: m.leadEm * sizePx,
                metrics: measure(scalar, cellPx)
            )
        }
        guard cells.contains(where: { !$0.space }) else {
            return LineLayout(glyphs: [], emphasized: [], sizePx: sizePx, bounds: SpikeRect(x: 0, y: 0, width: 0, height: 0), columns: 0)
        }

        let top = area.top
        let usableHeight = area.bottom - area.top
        let usableWidth = area.right - area.left
        let vertical = direction.orientation == .vertical
        let slots = vertical
            ? wrap(cells: cells, extentOf: { $0.verticalHeight }, limit: usableHeight)
            : wrap(cells: cells, extentOf: { $0.metrics.advance }, limit: usableWidth)
        let columns = (slots.map(\.line).max() ?? 0) + 1

        var glyphs: [PlacedGlyph] = []
        var boxes: [SpikeRect] = []
        if vertical {
            for slot in slots {
                let cell = slot.cell
                let centerX = (area.left + area.right) / 2 - Double(slot.line) * sizePx * columnGap
                let cellTop = top + slot.offset
                let height = cell.verticalHeight
                let o = VerticalRules.verticalOrigin(
                    cell.scalar, metrics: cell.metrics, sizePx: cell.sizePx, centerX: centerX,
                    cellTop: cellTop + (height - cell.sizePx) / 2
                )
                glyphs.append(PlacedGlyph(scalar: cell.scalar, index: cell.index, x: o.x, y: o.y, rotateDeg: o.rotateDeg, sizePx: cell.sizePx, metrics: cell.metrics, line: slot.line))
                boxes.append(SpikeRect(x: centerX - cell.sizePx / 2, y: cellTop, width: cell.sizePx, height: height))
            }
        } else {
            let first = cells.first { !$0.space }!
            let metrics = measure(first.scalar, sizePx)
            let blockHeight = -metrics.ascent + metrics.descent + Double(columns - 1) * sizePx * rowGap
            let firstBaseline = top + (usableHeight - blockHeight) / 2 - metrics.ascent
            for slot in slots {
                let cell = slot.cell
                let x = area.left + slot.offset
                let y = firstBaseline + Double(slot.line) * sizePx * rowGap
                glyphs.append(PlacedGlyph(scalar: cell.scalar, index: cell.index, x: x, y: y, rotateDeg: 0, sizePx: cell.sizePx, metrics: cell.metrics, line: slot.line))
                boxes.append(SpikeRect(x: x, y: y + cell.metrics.ascent, width: cell.metrics.advance, height: cell.metrics.descent - cell.metrics.ascent))
            }
        }
        return LineLayout(
            glyphs: glyphs,
            emphasized: Set(glyphs.filter { emphasis.contains($0.index) }.map(\.index)),
            sizePx: sizePx,
            bounds: union(boxes),
            columns: columns
        )
    }

    /// Greedy wrap: a cell that would overflow `limit` starts the next line.
    /// Spaces keep their extent but are not returned, and a space that lands
    /// at the start of a wrapped line is dropped. With micro typesetting a
    /// cell moves the cursor on by its tightened extent (`extent * track`)
    /// after its `lead`, but must fit whole (`lead + extent`) to stay on the
    /// line; a lead that would open a wrapped line is dropped.
    private static func wrap(cells: [Cell], extentOf: (Cell) -> Double, limit: Double) -> [Slot] {
        var slots: [Slot] = []
        var line = 0
        var cursor: Double = 0
        for cell in cells {
            let extent = extentOf(cell)
            if cursor > 0 && cursor + cell.lead + extent > limit + epsilon {
                line += 1
                cursor = 0
            }
            if cell.space {
                if cursor > 0 { cursor += extent }
                continue
            }
            let offset = cursor > 0 ? cursor + cell.lead : 0
            slots.append(Slot(cell: cell, line: line, offset: offset))
            cursor = offset + extent * cell.track
        }
        return slots
    }

    private static func union(_ boxes: [SpikeRect]) -> SpikeRect {
        guard let first = boxes.first else { return SpikeRect(x: 0, y: 0, width: 0, height: 0) }
        var left = first.x
        var top = first.y
        var right = first.x + first.width
        var bottom = first.y + first.height
        for b in boxes.dropFirst() {
            left = min(left, b.x)
            top = min(top, b.y)
            right = max(right, b.x + b.width)
            bottom = max(bottom, b.y + b.height)
        }
        return SpikeRect(x: left, y: top, width: right - left, height: bottom - top)
    }
}
