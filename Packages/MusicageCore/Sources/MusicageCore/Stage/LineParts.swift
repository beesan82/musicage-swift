import Foundation

// Port of src/typesetting/lineParts.ts (Expo repo, build 15c; design spec
// §9.2): the geometry and the timing of the line parts, as pure functions.
// Motion.swift moves the glyphs with them; the app's StageRenderer draws the
// marks they add (the scroll's rod, the proof slashes, the condense rule, the
// furin thread, the colophon, the seigaiha).
//
// Each part is a reimplementation after the design of a JIZURA part (852wa,
// MIT License), as in the Expo repo; no code is copied.
//   track-in / track-out  <- trackIn / trackOut
//   breathe (the letter-spacing breath) <- breathe
//   condense              <- tzCondense
//   kakejiku              <- wzKakejiku
//   proof-delete          <- tzProofDelete
//   furin                 <- wzFurin (the hold)
//   colophon              <- tyColophon
//   seigaiha              <- seigaiha
//   beat-breath           <- xqBeatBreath
// Ruby is a type and its validation only (DirectionTypes.swift): nothing lays
// it out or draws it, in Expo as here.
//
// beat-breath is the one part that rides the beat (never the loudness); the
// others listen to nothing. Every speed is fixed, so nothing can read as
// following the singing. Names and constants are those of the TypeScript.

public enum StageCorner: String, CaseIterable, Sendable {
    case topLeft = "top-left"
    case topRight = "top-right"
    case bottomLeft = "bottom-left"
    case bottomRight = "bottom-right"

    var isTop: Bool { self == .topLeft || self == .topRight }
    var isRight: Bool { self == .topRight || self == .bottomRight }

    init(top: Bool, right: Bool) {
        switch (top, right) {
        case (true, false): self = .topLeft
        case (true, true): self = .topRight
        case (false, false): self = .bottomLeft
        case (false, true): self = .bottomRight
        }
    }
}

public struct ProofSlash: Equatable, Sendable {
    /// The glyph's code-point index (keys).
    public var index: Int
    /// Position among the placed glyphs: the order they are struck in.
    public var order: Int
    /// The slash runs from the cell's upper right to its lower left.
    public var from: StagePoint
    public var to: StagePoint
}

public struct CondenseRule: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var opacity: Double
}

public struct FurinThread: Equatable, Sendable {
    public var x: Double
    public var top: Double
    public var bottom: Double
}

public struct ColophonFacts: Equatable, Sendable {
    /// The line's number among the song's displayed (non-empty) lines, from 1.
    public var serial: Int
    /// How many glyphs the line sets (spaces not counted).
    public var glyphCount: Int
    public var orientation: LineOrientationX
    public var font: FontKey

    public init(serial: Int, glyphCount: Int, orientation: LineOrientationX, font: FontKey) {
        self.serial = serial
        self.glyphCount = glyphCount
        self.orientation = orientation
        self.font = font
    }
}

public struct ColophonGlyph: Equatable, Sendable {
    public var scalar: Unicode.Scalar
    /// Baseline origin.
    public var x: Double
    public var y: Double
    /// Position among the colophon's printed glyphs: the order they are typed in.
    public var order: Int
}

public struct Colophon: Equatable, Sendable {
    public var corner: StageCorner
    public var box: SpikeRect
    public var sizePx: Double
    public var glyphs: [ColophonGlyph]
}

public struct SeigaihaArc: Equatable, Sendable {
    public var cx: Double
    public var cy: Double
    public var r: Double
    /// The arc's ends, radians: 0 points right, π/2 up, π left. `from` < `to`.
    public var from: Double
    public var to: Double
}

public struct SeigaihaScale: Equatable, Sendable {
    /// Rows counted from the print area's edge, columns from the corner's side.
    public var row: Int
    public var col: Int
    /// How far from the corner, in steps: the order the scales come up in.
    public var rank: Int
    public var arcs: [SeigaihaArc]
}

public struct Seigaiha: Equatable, Sendable {
    public var corner: StageCorner
    public var rows: Int
    public var radius: Double
    public var box: SpikeRect
    public var scales: [SeigaihaScale]
}

public enum LineParts {
    static func clamp01(_ v: Double) -> Double {
        v < 0 ? 0 : (v > 1 ? 1 : v)
    }

    /// Ease-out cubic on 0..1: fast away, settling without overshoot.
    static func easeOut(_ t: Double) -> Double {
        let r = 1 - t
        return 1 - r * r * r
    }

    // MARK: track-in / track-out and the letter-spacing breath

    /// track-in starts this much extra letter-spacing open, em (less when the open block would not fit).
    public static let trackInStartEm: Double = 0.6
    /// track-out starts this much letter-spacing closed, em: just short of the glyphs touching.
    public static let trackOutStartEm: Double = -0.15
    /// The fit gate of design spec §9.3: the tracking entrances suit lines up to this many glyphs.
    public static let trackMaxGlyphs = 14
    /// The letter-spacing breath of `breathe`: at most this share of the advance, either way.
    public static let breatheTrackingEm: Double = 0.04

    /// Whether a direction uses a part that needs per-glyph geometry.
    static func needsParts(entrance: Entrance, hold: Hold, exit: LineExit) -> Bool {
        entrance == .trackIn || entrance == .trackOut || hold == .breathe || exit == .condense
    }

    /// The line's layout with each glyph's `part` filled in, for a direction
    /// that uses a tracking entrance, the breathe hold or the condense exit;
    /// any other direction gets the layout back as it is.
    ///
    /// Letter-spacing is spread about each row's (column's) own centre, along
    /// the way the line runs: glyph k of n sits (k − (n−1)/2) em from the
    /// centre per 1em of spacing. For track-in the starting spacing is cut
    /// down until the open block fits the area along that axis, and the open
    /// block is shifted into the area when the line sits near an edge.
    public static func withLineParts(
        _ layout: StageLayout.LineLayout, direction: LineDirection, area: PrintArea
    ) -> StageLayout.LineLayout {
        if !needsParts(entrance: direction.entrance, hold: direction.hold, exit: direction.exit)
            || layout.glyphs.isEmpty {
            return layout
        }
        let vertical = direction.orientation == .vertical
        let em = layout.sizePx
        let b = layout.bounds

        var counts: [Int: Int] = [:]
        let positions: [(row: Int, k: Int)] = layout.glyphs.map { glyph in
            let k = counts[glyph.line] ?? 0
            counts[glyph.line] = k + 1
            return (glyph.line, k)
        }
        let longest = counts.values.max() ?? 1

        var startEm: Double = 0
        var shift: Double = 0
        if direction.entrance == .trackOut {
            startEm = trackOutStartEm
        } else if direction.entrance == .trackIn && longest > 1 {
            let start = vertical ? b.y : b.x
            let length = vertical ? b.height : b.width
            let areaStart = vertical ? area.top : area.left
            let areaEnd = vertical ? area.bottom : area.right
            let room = areaEnd - areaStart - length
            startEm = max(0, min(trackInStartEm, room / (Double(longest - 1) * em)))
            if startEm > 0 {
                let half = (Double(longest - 1) / 2) * startEm * em
                if start - half < areaStart {
                    shift = areaStart - (start - half)
                } else if start + length + half > areaEnd {
                    shift = areaEnd - (start + length + half)
                }
            }
        }

        let centerX = b.x + b.width / 2
        var moved = layout
        moved.glyphs = layout.glyphs.enumerated().map { i, glyph in
            let (row, k) = positions[i]
            let n = counts[row] ?? 1
            let perEm = (Double(k) - Double(n - 1) / 2) * em
            let track = startEm == 0 ? 0 : perEm * startEm + shift
            var g = glyph
            g.part = GlyphPart(
                trackX: vertical ? 0 : track,
                trackY: vertical ? track : 0,
                emX: vertical ? 0 : perEm,
                emY: vertical ? perEm : 0,
                centerDx: centerX - glyph.x
            )
            return g
        }
        return moved
    }

    // The lift and sink share a rule and a clip at the far edge of the block.
    public static func underRuleFrame(
        span: Double, elapsedMs: Double, leavingMs: Double? = nil
    ) -> (offset: Double, ruleScale: Double, opacity: Double, visible: Bool) {
        let progress = leavingMs.map { $0 > 0 ? clamp01(elapsedMs / $0) : 1 }
        let time = progress.map { (1 - $0) * 800 } ?? elapsedMs
        let rise = clamp01((time - 200) / 400)
        let scale = clamp01(time / 200)
        return (
            span * (1 - easeOut(rise)),
            progress.map { min(4 * $0, scale) } ?? scale,
            progress == nil ? 0.6 * (1 - clamp01((time - 600) / 200)) : 0.6,
            progress.map { $0 < 0.75 } ?? (time > 200)
        )
    }

    static let boutenDiameterEm = 0.12

    public static func boutenDots(
        _ glyphs: [PlacedGlyph], emphasis: Set<Int>, vertical: Bool, measure: GlyphMeasure
    ) -> [SpikeRect] {
        glyphs.filter { emphasis.contains($0.index) }.map { glyph in
            let cell = glyphCell(glyph, vertical: vertical, measure: measure)
            let d = glyph.sizePx * boutenDiameterEm
            let cx = vertical ? cell.x + cell.width + d : cell.x + cell.width / 2
            let cy = vertical ? cell.y + cell.height / 2 : cell.y - d
            return SpikeRect(x: cx - d / 2, y: cy - d / 2, width: d, height: d)
        }
    }

    // MARK: kakejiku (the hanging scroll)

    /// The rod: a 2px accent bar reaching this far past each side of the block, a small knob on each end.
    public static let kakejikuRodHeight: Double = 2
    public static let kakejikuRodOverhang: Double = 6
    public static let kakejikuKnobWidth: Double = 3
    public static let kakejikuKnobHeight: Double = 6
    /// Once the rod has stopped at the foot it fades over this long.
    public static let kakejikuRodFadeMs: Double = 200
    /// Further than any screen, px.
    public static let kakejikuFar: Double = 100_000

    /// How far down the rod has rolled, 0 at the block's top and 1 at its foot.
    public static func kakejikuProgress(elapsedMs: Double, durationMs: Double) -> Double {
        if elapsedMs < 0 { return 0 }
        if durationMs <= 0 { return 1 }
        return easeOut(clamp01(elapsedMs / durationMs))
    }

    /// The y of the rod's centre line.
    public static func kakejikuRodY(bounds: SpikeRect, elapsedMs: Double, durationMs: Double) -> Double {
        bounds.y + bounds.height * kakejikuProgress(elapsedMs: elapsedMs, durationMs: durationMs)
    }

    /// The reveal line: the line shows above this y and is hidden below it.
    public static func kakejikuRevealY(bounds: SpikeRect, elapsedMs: Double, durationMs: Double) -> Double {
        if elapsedMs < 0 { return -kakejikuFar }
        if kakejikuProgress(elapsedMs: elapsedMs, durationMs: durationMs) >= 1 { return kakejikuFar }
        return kakejikuRodY(bounds: bounds, elapsedMs: elapsedMs, durationMs: durationMs)
    }

    /// The rod is there from the start of the entrance, and fades once it has stopped.
    public static func kakejikuRodOpacity(elapsedMs: Double, durationMs: Double) -> Double {
        if elapsedMs < 0 { return 0 }
        return 1 - clamp01((elapsedMs - durationMs) / kakejikuRodFadeMs)
    }

    // MARK: proof-delete

    public static let proofStepMs: Double = 40
    public static let proofDrawMs: Double = 80
    public static let proofGlyphFadeMs: Double = 160
    public static let proofMarksFadeMs: Double = 120
    public static let proofSlashWidth: Double = 1
    static let proofSlashInset: Double = 0.12

    public static func proofStrikeEndMs(durationMs: Double) -> Double {
        durationMs - min(proofMarksFadeMs, durationMs / 4)
    }

    public static func proofGroupSize(glyphCount: Int, durationMs: Double) -> Int {
        let steps = Int(floor((proofStrikeEndMs(durationMs: durationMs) - proofDrawMs) / proofStepMs)) + 1
        let groups = steps > 1 ? steps : 1
        let size = Int(ceil(Double(glyphCount) / Double(groups)))
        return size > 1 ? size : 1
    }

    public static func proofStartMs(order: Int, glyphCount: Int, durationMs: Double) -> Double {
        floor(Double(order) / Double(proofGroupSize(glyphCount: glyphCount, durationMs: durationMs))) * proofStepMs
    }

    public static func proofStrokeProgress(elapsedMs: Double, order: Int, glyphCount: Int, durationMs: Double) -> Double {
        clamp01((elapsedMs - proofStartMs(order: order, glyphCount: glyphCount, durationMs: durationMs)) / proofDrawMs)
    }

    public static func proofGlyphOpacity(elapsedMs: Double, order: Int, glyphCount: Int, durationMs: Double) -> Double {
        if durationMs <= 0 || elapsedMs >= durationMs { return 0 }
        let from = proofStartMs(order: order, glyphCount: glyphCount, durationMs: durationMs) + proofDrawMs / 2
        let own = 1 - clamp01((elapsedMs - from) / proofGlyphFadeMs)
        let end = proofStrikeEndMs(durationMs: durationMs)
        let together = 1 - clamp01((elapsedMs - end) / (durationMs - end))
        return own < together ? own : together
    }

    public static func proofMarksOpacity(elapsedMs: Double, durationMs: Double) -> Double {
        if durationMs <= 0 || elapsedMs >= durationMs { return 0 }
        let end = proofStrikeEndMs(durationMs: durationMs)
        return 1 - clamp01((elapsedMs - end) / (durationMs - end))
    }

    /// The box a placed glyph sits in: its square cell in a vertical line
    /// (the inverse of verticalOrigin), its advance box in a horizontal one.
    public static func glyphCell(_ glyph: PlacedGlyph, vertical: Bool, measure: GlyphMeasure) -> SpikeRect {
        let m = measure(glyph.scalar, glyph.sizePx)
        let size = glyph.sizePx
        if !vertical {
            return SpikeRect(x: glyph.x, y: glyph.y + m.ascent, width: m.advance, height: m.descent - m.ascent)
        }
        if glyph.rotateDeg == 90 || VerticalRules.isRotated(glyph.scalar) {
            let centerX = glyph.x + (-m.ascent - m.descent) / 2
            return SpikeRect(x: centerX - size / 2, y: glyph.y - (size - m.advance) / 2, width: size, height: size)
        }
        let shift = VerticalRules.isShifted(glyph.scalar) ? size / 2 : 0
        let centerX = glyph.x - shift + m.advance / 2
        return SpikeRect(x: centerX - size / 2, y: glyph.y + shift + m.ascent, width: size, height: size)
    }

    /// One slash per glyph of the leaving line, upper right to lower left across its cell.
    public static func proofSlashes(_ glyphs: [PlacedGlyph], vertical: Bool, measure: GlyphMeasure) -> [ProofSlash] {
        glyphs.enumerated().map { order, glyph in
            let cell = glyphCell(glyph, vertical: vertical, measure: measure)
            let ix = cell.width * proofSlashInset
            let iy = cell.height * proofSlashInset
            return ProofSlash(
                index: glyph.index, order: order,
                from: StagePoint(x: cell.x + cell.width - ix, y: cell.y + iy),
                to: StagePoint(x: cell.x + ix, y: cell.y + cell.height - iy)
            )
        }
    }

    // MARK: to-dot

    /// The ink points are round, this wide, px (ExitDots: Skia round points, strokeWidth 2).
    public static let toDotWidth: Double = 2

    /// Ink takes over as the shrinking letter reaches its dot, then fades away.
    public static func toDotOpacity(elapsedMs: Double, durationMs: Double) -> Double {
        if durationMs <= 0 { return 0 }
        let p = elapsedMs / durationMs
        return 0.6 * (p < 0.75 ? clamp01((p - 0.65) / 0.1) : clamp01((1 - p) * 4))
    }

    /// Where each glyph of a `to-dot` line ends: the centre of its cell, in
    /// the order of the placed glyphs (LyricStage.tsx `dotCenters`).
    public static func toDotCenters(_ glyphs: [PlacedGlyph], vertical: Bool, measure: GlyphMeasure) -> [StagePoint] {
        glyphs.map { glyph in
            let cell = glyphCell(glyph, vertical: vertical, measure: measure)
            return StagePoint(x: cell.x + cell.width / 2, y: cell.y + cell.height / 2)
        }
    }

    // MARK: condense

    public static let condenseFoldShare: Double = 0.6
    public static let condenseRuleWidth: Double = 2
    public static let condenseRuleOpacity: Double = 0.7

    public static func condenseFold(elapsedMs: Double, durationMs: Double) -> Double {
        if durationMs <= 0 { return 1 }
        return clamp01(elapsedMs / (durationMs * condenseFoldShare))
    }

    public static func condenseScaleX(elapsedMs: Double, durationMs: Double) -> Double {
        let p = condenseFold(elapsedMs: elapsedMs, durationMs: durationMs)
        return 1 - p * p
    }

    public static func condenseGlyphOpacity(elapsedMs: Double, durationMs: Double) -> Double {
        1 - condenseFold(elapsedMs: elapsedMs, durationMs: durationMs)
    }

    public static func condenseRule(bounds: SpikeRect, elapsedMs: Double, durationMs: Double) -> CondenseRule {
        let x = bounds.x + bounds.width / 2 - condenseRuleWidth / 2
        let centerY = bounds.y + bounds.height / 2
        if elapsedMs < 0 || durationMs <= 0 || elapsedMs >= durationMs {
            return CondenseRule(x: x, y: centerY, width: condenseRuleWidth, height: 0, opacity: 0)
        }
        let fold = condenseFold(elapsedMs: elapsedMs, durationMs: durationMs)
        let foldMs = durationMs * condenseFoldShare
        let shrink = clamp01((elapsedMs - foldMs) / (durationMs - foldMs))
        let height = bounds.height * (1 - shrink * shrink)
        return CondenseRule(
            x: x, y: centerY - height / 2, width: condenseRuleWidth, height: height,
            opacity: condenseRuleOpacity * fold
        )
    }

    // MARK: furin

    public static let furinMaxDeg: Double = 1.2
    public static let furinPeriodMs: Double = 2400
    public static let furinThreadWidth: Double = 1
    /// FURIN_THREAD_OPACITY (renamed: Swift would read the bare name
    /// beside the function `furinThreadOpacity(elapsedMs:)` as ambiguous).
    public static let furinThreadMaxOpacity: Double = 0.4
    public static let furinThreadRoom: Double = 28
    public static let furinThreadFadeMs: Double = 300

    /// The block's angle, degrees, `elapsedMs` after the hold began.
    public static func furinAngleDeg(elapsedMs: Double) -> Double {
        if !(elapsedMs > 0) || !elapsedMs.isFinite { return 0 }
        return furinMaxDeg * sin((2 * Double.pi * elapsedMs) / furinPeriodMs) + 0
    }

    /// Where the block hangs from: the middle of its top edge.
    public static func furinPivot(bounds: SpikeRect) -> StagePoint {
        StagePoint(x: bounds.x + bounds.width / 2, y: bounds.y)
    }

    /// The area a furin line is laid out in: the line's area less the thread's room at the top.
    public static func furinArea(_ area: PrintArea) -> PrintArea {
        var a = area
        a.top += furinThreadRoom
        return a
    }

    public static func furinThread(bounds: SpikeRect, area: PrintArea) -> FurinThread? {
        let pivot = furinPivot(bounds: bounds)
        if !(pivot.y > area.top) { return nil }
        return FurinThread(x: pivot.x, top: area.top, bottom: pivot.y)
    }

    public static func furinThreadOpacity(elapsedMs: Double) -> Double {
        furinThreadMaxOpacity * clamp01(elapsedMs / furinThreadFadeMs)
    }

    public static func furinThreadLeavingOpacity(elapsedMs: Double, durationMs: Double) -> Double {
        if durationMs <= 0 { return 0 }
        return furinThreadMaxOpacity * (1 - clamp01(elapsedMs / durationMs))
    }

    // MARK: the far corner

    public static func farCorner(bounds: SpikeRect, area: PrintArea, placement: Placement?) -> StageCorner {
        if let placement, placement != .center {
            let top = !(placement == .topLeft || placement == .topRight)
            let right = placement == .topLeft || placement == .bottomLeft
            return StageCorner(top: top, right: right)
        }
        let blockX = bounds.x + bounds.width / 2
        let blockY = bounds.y + bounds.height / 2
        let top = blockY > (area.top + area.bottom) / 2
        let right = !(blockX > (area.left + area.right) / 2)
        return StageCorner(top: top, right: right)
    }

    static func overlaps(_ a: SpikeRect, _ b: SpikeRect, gap: Double) -> Bool {
        a.x - gap < b.x + b.width
            && b.x < a.x + a.width + gap
            && a.y - gap < b.y + b.height
            && b.y < a.y + a.height + gap
    }

    // MARK: colophon

    public static let colophonStepMs: Double = 40
    public static let colophonOpacity: Double = 0.5
    public static let colophonRowGap: Double = 1.5
    public static let colophonClearance: Double = 8

    public static func colophonFaceName(_ font: FontKey) -> String {
        switch font {
        case .mincho: return "明朝"
        case .minchoOld: return "オールド明朝"
        case .gothic: return "ゴシック"
        case .gothicHeavy: return "太ゴシック"
        case .gothicRound: return "丸ゴシック"
        case .brush: return "筆"
        }
    }

    public static func colophonRows(_ facts: ColophonFacts) -> [String] {
        let serial = facts.serial < 10 && facts.serial >= 0 ? "0\(facts.serial)" : "\(facts.serial)"
        return [
            "No. \(serial)",
            "\(facts.glyphCount)字",
            "\(facts.orientation == .vertical ? "縦組" : "横組")・\(colophonFaceName(facts.font))",
        ]
    }

    public static func colophonLayout(
        rows: [String], bounds: SpikeRect, area: PrintArea, placement: Placement?,
        sizePx: Double, measure: GlyphMeasure, footRoom: Double = 0
    ) -> Colophon? {
        if rows.isEmpty { return nil }
        let corner = farCorner(bounds: bounds, area: area, placement: placement)
        let ref = measure("字", sizePx)
        let pitch = sizePx * colophonRowGap
        let set: [(cells: [(scalar: Unicode.Scalar, offset: Double)], width: Double)] = rows.map { row in
            var cursor: Double = 0
            let cells = row.unicodeScalars.map { s -> (scalar: Unicode.Scalar, offset: Double) in
                let offset = cursor
                cursor += measure(s, sizePx).advance
                return (s, offset)
            }
            return (cells, cursor)
        }
        let width = set.map(\.width).max() ?? 0
        let height = -ref.ascent + ref.descent + Double(rows.count - 1) * pitch
        let right = corner.isRight
        let box = SpikeRect(
            x: right ? area.right - width : area.left,
            y: corner.isTop ? area.top : area.bottom - footRoom - height,
            width: width, height: height
        )
        if width > area.right - area.left || height > area.bottom - footRoom - area.top { return nil }
        if overlaps(box, bounds, gap: colophonClearance) { return nil }
        var glyphs: [ColophonGlyph] = []
        for (line, row) in set.enumerated() {
            let rowLeft = right ? box.x + width - row.width : box.x
            for cell in row.cells where !CharacterSet.whitespacesAndNewlines.contains(cell.scalar) {
                glyphs.append(ColophonGlyph(
                    scalar: cell.scalar, x: rowLeft + cell.offset,
                    y: box.y - ref.ascent + Double(line) * pitch, order: glyphs.count
                ))
            }
        }
        return Colophon(corner: corner, box: box, sizePx: sizePx, glyphs: glyphs)
    }

    public static func colophonTypingMs(glyphCount: Int) -> Double {
        Double(glyphCount) * colophonStepMs
    }

    /// Type, not a fade: 1 from its turn on, and for good.
    public static func colophonGlyphOpacity(elapsedMs: Double, order: Int) -> Double {
        elapsedMs >= Double(order) * colophonStepMs ? 1 : 0
    }

    // MARK: seigaiha

    public static let seigaihaSpreadMs: Double = 600
    public static let seigaihaStroke: Double = 1
    public static let seigaihaInkOpacity: Double = 0.25
    public static let seigaihaAccentOpacity: Double = 0.3
    public static let seigaihaMinRows = 3
    public static let seigaihaMaxRows = 5
    public static let seigaihaRadiusRatio: Double = 0.055
    public static let seigaihaArcs = 3
    public static let seigaihaClearance: Double = 8
    static let seigaihaChordRad = Double.pi / 24

    public static func seigaihaHiddenRad(r: Double, radius: Double, step: Double) -> Double {
        let reach = (radius * radius + step * step).squareRoot()
        let v = (r * r + step * step) / (2 * r * reach)
        if !(v < 1) { return 0 }
        return max(0, acos(v) - atan2(step, radius))
    }

    static func seigaihaAt(corner: StageCorner, rows: Int, radius: Double, area: PrintArea, footRoom: Double) -> Seigaiha {
        let step = radius / 2
        let top = corner.isTop
        let right = corner.isRight
        let width = 2 * Double(rows) * radius
        let height = radius + Double(rows - 1) * step
        let box = SpikeRect(
            x: right ? area.right - width : area.left,
            y: top ? area.top : area.bottom - footRoom - height,
            width: width, height: height
        )
        func unitOf(_ row: Int, _ col: Int) -> Int { 1 + (row % 2) + 2 * col }
        struct Key: Hashable { var row: Int; var unit: Int }
        var present = Set<Key>()
        for row in 0..<rows {
            for col in 0..<(rows - row) { present.insert(Key(row: row, unit: unitOf(row, col))) }
        }
        let front = top ? 1 : -1
        var scales: [SeigaihaScale] = []
        for row in 0..<rows {
            for col in 0..<(rows - row) {
                let unit = unitOf(row, col)
                let cx = right ? area.right - Double(unit) * radius : area.left + Double(unit) * radius
                let cy = top ? box.y + radius + Double(row) * step : box.y + height - Double(row) * step
                let inner = present.contains(Key(row: row + front, unit: unit - 1))
                let outer = present.contains(Key(row: row + front, unit: unit + 1))
                let onRight = right ? inner : outer
                let onLeft = right ? outer : inner
                var arcs: [SeigaihaArc] = []
                for k in 0..<seigaihaArcs {
                    let r = radius * Double(seigaihaArcs - k) / Double(seigaihaArcs)
                    let hidden = seigaihaHiddenRad(r: r, radius: radius, step: step)
                    arcs.append(SeigaihaArc(
                        cx: cx, cy: cy, r: r,
                        from: onRight ? hidden : 0, to: Double.pi - (onLeft ? hidden : 0)
                    ))
                }
                scales.append(SeigaihaScale(row: row, col: col, rank: row + col, arcs: arcs))
            }
        }
        return Seigaiha(corner: corner, rows: rows, radius: radius, box: box, scales: scales)
    }

    public static func seigaihaLayout(
        bounds: SpikeRect, area: PrintArea, placement: Placement?, footRoom: Double = 0
    ) -> Seigaiha? {
        let corner = farCorner(bounds: bounds, area: area, placement: placement)
        let radius = (area.right - area.left) * seigaihaRadiusRatio
        if !(radius > 0) { return nil }
        for rows in stride(from: seigaihaMaxRows, through: seigaihaMinRows, by: -1) {
            let pattern = seigaihaAt(corner: corner, rows: rows, radius: radius, area: area, footRoom: footRoom)
            let box = pattern.box
            if box.width > area.right - area.left || box.height > area.bottom - footRoom - area.top { continue }
            if !overlaps(box, bounds, gap: seigaihaClearance) { return pattern }
        }
        return nil
    }

    /// The scales of one rank as line segments, two points each.
    public static func seigaihaSegments(_ scales: [SeigaihaScale], rank: Int) -> [StagePoint] {
        var points: [StagePoint] = []
        for scale in scales where scale.rank == rank {
            for arc in scale.arcs {
                let chords = max(1, Int(ceil((arc.to - arc.from) / seigaihaChordRad)))
                for i in 0..<chords {
                    let a = arc.from + (arc.to - arc.from) * Double(i) / Double(chords)
                    let b = arc.from + (arc.to - arc.from) * Double(i + 1) / Double(chords)
                    points.append(StagePoint(x: arc.cx + arc.r * cos(a), y: arc.cy - arc.r * sin(a)))
                    points.append(StagePoint(x: arc.cx + arc.r * cos(b), y: arc.cy - arc.r * sin(b)))
                }
            }
        }
        return points
    }

    public static func seigaihaInkLength(_ pattern: Seigaiha) -> Double {
        var length: Double = 0
        for scale in pattern.scales {
            for arc in scale.arcs { length += arc.r * (arc.to - arc.from) }
        }
        return length
    }

    public static func seigaihaRankOpacity(elapsedMs: Double, rank: Int, ranks: Int) -> Double {
        if ranks <= 0 { return 1 }
        return clamp01((elapsedMs / seigaihaSpreadMs) * Double(ranks) - Double(rank))
    }

    // MARK: beat-breath (the camera)

    /// BEAT_BREATH_SCALE (renamed beside the function `beatBreathScale(...)`).
    public static let beatBreathBaseScale: Double = 0.008
    public static let beatBreathSurgeScale: Double = 0.012
    public static let beatBreathMinConfidence: Double = 0.5
    public static let beatBreathFullConfidence: Double = 0.6

    /// The camera's scale about the lamp's centre: 1 + 0.008 × pulse, the
    /// share rising to 0.012 with the surge. Rides the beat's pulse, never
    /// the loudness. Out-of-range and non-finite inputs stay in 1...1.012.
    public static func beatBreathScale(pulse: Double, surge: Double, confidence: Double, silent: Bool) -> Double {
        if silent { return 1 }
        let trust = clamp01(
            (confidence - beatBreathMinConfidence) / (beatBreathFullConfidence - beatBreathMinConfidence)
        )
        let s = clamp01(surge)
        let share = beatBreathBaseScale * (1 - s) + beatBreathSurgeScale * s
        let scale = 1 + share * clamp01(pulse) * trust
        let maxScale = 1 + beatBreathSurgeScale
        if !(scale >= 1) { return 1 }
        return scale > maxScale ? maxScale : scale
    }
}
