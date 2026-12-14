import Foundation

// Port of the geometry in src/typesetting/Ornaments.tsx (Expo repo, commit
// 63e4e68; visual overhaul spec §3d): the ornaments are printed marks, in
// spot colour and weight, the rule overhanging the line, the frame doubled.
// All of them stay inside the print area; `ornamentReach` tells the layout
// how much room the rule, the frame and the numeral need around the line.
// The Expo file is a Skia component; here the same numbers are plain values
// the app's Canvas strokes and fills.

public enum OrnamentConstants {
    public static let ruleGap: Double = 8
    public static let ruleWidth: Double = 3
    /// How far the rule runs past each end of the line.
    public static let ruleOverhang: Double = 12
    public static let ruleInkOpacity: Double = 0.7
    public static let frameOpacity: Double = 0.6
    public static let frameGap: Double = 8
    public static let frameWidth: Double = 1.5
    /// The double rule: a hairline this far outside the frame.
    public static let frameOuterGap: Double = 4
    public static let frameOuterWidth: Double = 0.5
    public static let circleOpacity: Double = 0.7
    public static let circleWidth: Double = 1.5
    public static let circleRadius: Double = 0.6
    public static let gridColumns = 3
    public static let gridRows = 5
    public static let gridOpacity: Double = 0.1
    public static let gridWidth: Double = 1
    /// The numeral's ink rule: 24x2, this far below the numeral's descent.
    public static let numeralRuleWidth: Double = 24
    public static let numeralRuleHeight: Double = 2
    public static let numeralRuleGap: Double = 4
    /// Between the numeral's rule and the line (and its context lines) below.
    public static let numeralSpace: Double = 12
}

/// Room an ornament takes outside the line's bounds.
public struct OrnamentReach: Equatable, Sendable {
    public var top: Double
    public var right: Double
    public var bottom: Double
    public var left: Double

    public init(top: Double = 0, right: Double = 0, bottom: Double = 0, left: Double = 0) {
        self.top = top
        self.right = right
        self.bottom = bottom
        self.left = left
    }

    public static let none = OrnamentReach()
}

/// Room an ornament takes outside the line's bounds (or, for the numeral,
/// at the head of the print area), so the line can be laid out inside the
/// print area minus this and the ornament still lands inside the print
/// area. The circle and the grid need none: the circle's radius is capped
/// to the print area instead, and the grid is the print area itself.
/// `numeralAscent` is negative (above the baseline), as everywhere.
public func ornamentReach(
    _ ornament: Ornament,
    orientation: LineOrientationX,
    numeralAscent: Double,
    numeralDescent: Double,
    maxGlyphPx: Double = 0
) -> OrnamentReach {
    switch ornament {
    case .bouten:
        let reach = maxGlyphPx * 1.5 * LineParts.boutenDiameterEm
        return orientation == .vertical ? OrnamentReach(right: reach) : OrnamentReach(top: reach)
    case .rule:
        let across = OrnamentConstants.ruleGap + OrnamentConstants.ruleWidth / 2
        if orientation == .vertical {
            return OrnamentReach(
                top: OrnamentConstants.ruleOverhang, right: across,
                bottom: OrnamentConstants.ruleOverhang, left: 0
            )
        }
        return OrnamentReach(
            top: 0, right: OrnamentConstants.ruleOverhang,
            bottom: across, left: OrnamentConstants.ruleOverhang
        )
    case .frame:
        let r = OrnamentConstants.frameGap + OrnamentConstants.frameOuterGap
            + OrnamentConstants.frameOuterWidth / 2
        return OrnamentReach(top: r, right: r, bottom: r, left: r)
    case .numeral:
        let block = -numeralAscent + numeralDescent
            + OrnamentConstants.numeralRuleGap + OrnamentConstants.numeralRuleHeight
        return OrnamentReach(top: block + OrnamentConstants.numeralSpace)
    // The colophon and the seigaiha take a corner away from the line
    // (LineParts.swift), not room around it.
    case .none, .grid, .circle, .colophon, .seigaiha:
        return .none
    }
}

/// The print area less an ornament's reach: where the line and its context
/// lines go.
public func lineArea(
    _ area: PrintArea,
    ornament: Ornament,
    orientation: LineOrientationX,
    numeralAscent: Double,
    numeralDescent: Double,
    maxGlyphPx: Double = 0
) -> PrintArea {
    let reach = ornamentReach(
        ornament, orientation: orientation,
        numeralAscent: numeralAscent, numeralDescent: numeralDescent, maxGlyphPx: maxGlyphPx
    )
    return PrintArea(
        left: area.left + reach.left,
        right: area.right - reach.right,
        top: area.top + reach.top,
        bottom: area.bottom - reach.bottom,
        captionBaseline: area.captionBaseline
    )
}

/// A stroked segment (the rule, a grid line).
public struct OrnamentSegment: Equatable, Sendable {
    public var x1: Double
    public var y1: Double
    public var x2: Double
    public var y2: Double

    public init(x1: Double, y1: Double, x2: Double, y2: Double) {
        self.x1 = x1
        self.y1 = y1
        self.x2 = x2
        self.y2 = y2
    }
}

/// The rule: under a horizontal line, to the right of a vertical one,
/// overhanging both ends. Stroked `OrnamentConstants.ruleWidth` wide, in
/// the accent at full strength on an accent line, else in the ink at
/// `ruleInkOpacity`.
public func ornamentRule(bounds: SpikeRect, orientation: LineOrientationX) -> OrnamentSegment {
    let right = bounds.x + bounds.width
    let bottom = bounds.y + bounds.height
    if orientation == .vertical {
        let x = right + OrnamentConstants.ruleGap
        return OrnamentSegment(
            x1: x, y1: bounds.y - OrnamentConstants.ruleOverhang,
            x2: x, y2: bottom + OrnamentConstants.ruleOverhang
        )
    }
    let y = bottom + OrnamentConstants.ruleGap
    return OrnamentSegment(
        x1: bounds.x - OrnamentConstants.ruleOverhang, y1: y,
        x2: right + OrnamentConstants.ruleOverhang, y2: y
    )
}

/// The frame's two rectangles around the line: the inner one stroked
/// `frameWidth`, the outer hairline `frameOuterWidth`, both in the ink at
/// `frameOpacity`.
public func ornamentFrame(bounds: SpikeRect) -> (inner: SpikeRect, outer: SpikeRect) {
    func around(_ gap: Double) -> SpikeRect {
        SpikeRect(
            x: bounds.x - gap, y: bounds.y - gap,
            width: bounds.width + 2 * gap, height: bounds.height + 2 * gap
        )
    }
    return (
        around(OrnamentConstants.frameGap),
        around(OrnamentConstants.frameGap + OrnamentConstants.frameOuterGap)
    )
}

/// The circle around the line's centre: its radius is 0.6 of the line's
/// height unless that would leave the print area (a tall vertical line),
/// then it touches the area's nearest edge. Stroked `circleWidth` in the
/// accent at `circleOpacity`.
public func ornamentCircle(bounds: SpikeRect, area: PrintArea) -> (cx: Double, cy: Double, radius: Double) {
    let cx = bounds.x + bounds.width / 2
    let cy = bounds.y + bounds.height / 2
    let fit = min(cx - area.left, area.right - cx, cy - area.top, area.bottom - cy)
        - OrnamentConstants.circleWidth / 2
    return (cx, cy, max(0, min(bounds.height * OrnamentConstants.circleRadius, fit)))
}

/// The grid: the print area itself, its outer lines inset by half a
/// stroke, 3 columns by 5 rows. Stroked `gridWidth` in the ink at
/// `gridOpacity`. Verticals first, then horizontals.
public func ornamentGrid(area: PrintArea) -> [OrnamentSegment] {
    let half = OrnamentConstants.gridWidth / 2
    let left = area.left + half
    let top = area.top + half
    let right = area.right - half
    let bottom = area.bottom - half
    var segments: [OrnamentSegment] = []
    for i in 0...OrnamentConstants.gridColumns {
        let x = left + Double(i) * (right - left) / Double(OrnamentConstants.gridColumns)
        segments.append(OrnamentSegment(x1: x, y1: top, x2: x, y2: bottom))
    }
    for i in 0...OrnamentConstants.gridRows {
        let y = top + Double(i) * (bottom - top) / Double(OrnamentConstants.gridRows)
        segments.append(OrnamentSegment(x1: left, y1: y, x2: right, y2: y))
    }
    return segments
}

/// The numeral's text: the bar number, two digits at most.
public func ornamentNumeralText(bar: Int) -> String {
    String(bar % 100)
}

/// The numeral (gothic s, in the accent) at the top right of the print
/// area, the ink rule right-aligned beneath it. `textWidth` is the
/// numeral's advance width; `ascent` is negative.
public func ornamentNumeral(
    area: PrintArea, textWidth: Double, ascent: Double, descent: Double
) -> (textX: Double, baseline: Double, rule: SpikeRect) {
    let x = area.right - textWidth
    let y = area.top - ascent
    return (
        x, y,
        SpikeRect(
            x: area.right - OrnamentConstants.numeralRuleWidth,
            y: y + descent + OrnamentConstants.numeralRuleGap,
            width: OrnamentConstants.numeralRuleWidth,
            height: OrnamentConstants.numeralRuleHeight
        )
    )
}
