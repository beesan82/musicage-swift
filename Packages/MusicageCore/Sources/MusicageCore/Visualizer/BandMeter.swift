import Foundation

// Port of the formulas of src/typesetting/bandMeter.ts (Expo repo; the
// BandMeter.tsx component's frame and drawing are PatternRunner's in
// PatternScene.swift): the band meter, the stage's answer to the music when
// it has no lyrics to follow. A row of thin printed rules at the foot of the
// print area, each standing a little taller as the band it listens to rises.
// The band readings go through the visualizer's reach mapping (vizReading at
// VIZ_GAIN) before a first-order follower, so nothing jumps; the brightness
// never moves at all, the height is capped, and so is how far a rule can
// travel in one frame. In silence the row lies at its base. The row is the
// `bars` pattern; `bars-bold`, the lyric sheet's pattern, is the same row
// with more rules, a peak tick over each rule, and on a kick the low third's
// ticks lit in the accent.
//
// Build 15b step 2 (Expo 35e31dd / 2b9a2cb, design spec §9.1 "罫バー強化版の
// 仕上げ"): a tick holds where its rule pushed it for METER_PEAK_HOLD_MS
// before it falls, and it is a cap wider than its rule (METER_PEAK_OVERHANG
// each side), so `bars-bold` is told from `bars` on the device.
//
// The nameplate (Expo b537212, design spec §9.6, 2026-12-05) draws the same
// rows at the `plate` presence (meterLook): a taller band, thicker rules, a
// darker ink. What moves is still the height alone, by the same follower.

public enum MeterConstants {
    /// METER_RULE_COUNT: rules across the row.
    public static let ruleCount = 24
    /// METER_RULE_WIDTH: width of one rule, px.
    public static let ruleWidth: Double = 2
    /// METER_BASE_HEIGHT: a rule's height with no sound, px.
    public static let baseHeight: Double = 3
    /// METER_MAX_HEIGHT: a rule's height at full band energy and full shape.
    public static let maxHeight: Double = 36
    /// METER_OPACITY: ink opacity of the rules (the foot patterns' cap).
    public static let opacity: Double = VizDiscipline.footOpacityMax
    /// METER_BOLD_RULE_COUNT: rules across the `bars-bold` row.
    public static let boldRuleCount = 48
    /// METER_PEAK_HEIGHT: height of a `bars-bold` peak tick, px.
    public static let peakHeight: Double = 2
    /// METER_PEAK_GAP: gap between a rule's top and its peak tick, px.
    public static let peakGap: Double = 1
    /// METER_PEAK_FALL_MS: a peak tick falls the rule's full reach in this
    /// long, ms.
    public static let peakFallMs: Double = 600
    /// METER_PEAK_HOLD_MS: a peak tick stays where its rule pushed it this
    /// long before it starts to fall, ms.
    public static let peakHoldMs: Double = 300
    /// METER_PEAK_OVERHANG: a peak tick reaches this far past its rule on
    /// each side, px: a cap, not the rule's own tip.
    public static let peakOverhang: Double = 1
    /// METER_KICK_SIDE: the share of the row from the left (the low end)
    /// whose ticks a kick lights.
    public static let kickSide: Double = 1.0 / 3.0
    /// METER_KICK_LOW_FULL: the low reading (after the reach mapping) at
    /// which a kick lights the ticks fully.
    public static let kickLowFull: Double = 0.5
    /// METER_TAU_MS: time constant of the follower from the band envelope to
    /// the drawn height (the beat pulse's decay).
    public static let tauMs: Double = 120
    /// METER_SHAPE_MIN: the least a rule's shape scales its band reading.
    public static let shapeMin: Double = 0.72
    /// METER_MAX_DT_MS: the longest step the follower takes in one frame,
    /// ms; a late frame counts as this long.
    public static let maxDtMs: Double = 50
    /// METER_FRAME_STEP_PX: the most a rule can move in one frame at 60 fps,
    /// px: the follower's step over a full-travel change.
    public static let frameStepPx: Double = (36.0 - 3.0) * (1 - exp(-(1000.0 / 60.0) / 120.0))
    /// PLATE_METER_MAX_HEIGHT: the band's height on the nameplate, px (the
    /// rules travel 53 px instead of 33). Not taller, so that on a 390 × 844
    /// screen the title's room still takes 17 glyphs a column at s.
    public static let plateMaxHeight: Double = 56
    /// PLATE_METER_RULE_WIDTH: width of one `bars` rule on the nameplate, px.
    public static let plateRuleWidth: Double = 4
    /// PLATE_METER_PEAK_HEIGHT: height of a `bars-bold` peak tick on the
    /// nameplate, px.
    public static let platePeakHeight: Double = 3
}

private func clamp01(_ v: Double) -> Double {
    // NaN and ±Infinity included: a broken reading is no reading, never a
    // stuck rule.
    if !v.isFinite { return v == .infinity ? 1 : 0 }
    return v < 0 ? 0 : v > 1 ? 1 : v
}

private func cappedDt(_ dtMs: Double) -> Double {
    dtMs > MeterConstants.maxDtMs ? MeterConstants.maxDtMs : dtMs > 0 ? dtMs : 0
}

/// What the follower heads for: the band envelope through the reach mapping
/// (vizReading: 0..1, saturating), and 0 while the room is silent.
public func meterTarget(band: Double, silence: Double, gain: Double = VizDiscipline.gain) -> Double {
    if silence >= 0.5 { return 0 }
    return vizReading(band: band, gain: gain)
}

/// One frame of the follower from `current` toward `target` (both 0..1): a
/// first-order step with METER_TAU_MS, the frame's time capped at
/// METER_MAX_DT_MS. A reading that is not a number restarts from 0.
public func meterFollow(current: Double, target: Double, dtMs: Double) -> Double {
    let from = clamp01(current)
    let dt = cappedDt(dtMs)
    if dt <= 0 { return from }
    return from + (clamp01(target) - from) * (1 - exp(-dt / MeterConstants.tauMs))
}

/// The band reading at position `p` across the row (0 = left, 1 = right):
/// the low band at the left edge, the mid band at the centre, the high band
/// at the right edge, linear in between.
public func meterBandAt(_ p: Double, low: Double, mid: Double, high: Double) -> Double {
    let x = clamp01(p)
    if x <= 0.5 {
        let t = x / 0.5
        return low + (mid - low) * t
    }
    let t = (x - 0.5) / 0.5
    return mid + (high - mid) * t
}

/// A rule's fixed shape factor, METER_SHAPE_MIN..1, from its index: a
/// deterministic hash, so the row has the uneven profile of a printed scale
/// and the same rule is always the same height for the same reading.
public func meterShape(index: Int, count: Int) -> Double {
    let x = sin((Double(index) + 1) * 12.9898 + Double(count) * 78.233) * 43758.5453
    let frac = x - floor(x)
    return MeterConstants.shapeMin + (1 - MeterConstants.shapeMin) * frac
}

/// A rule's height for a band reading 0..1 and its shape factor, in a band
/// `maxHeight` tall.
public func meterRuleHeight(value: Double, shape: Double, maxHeight: Double = MeterConstants.maxHeight) -> Double {
    MeterConstants.baseHeight
        + (maxHeight - MeterConstants.baseHeight) * clamp01(value) * shape
}

/// Left edge of rule `index` in a row starting at `x` and `width` wide,
/// rules (`ruleWidth` wide) evenly spaced edge to edge.
public func meterRuleX(
    index: Int, count: Int, x: Double, width: Double, ruleWidth: Double = MeterConstants.ruleWidth
) -> Double {
    if count <= 1 { return x }
    return x + ((width - ruleWidth) * Double(index)) / Double(count - 1)
}

/// One frame of a `bars-bold` peak (in the rule's reach, value × shape,
/// 0..1): it jumps up to the rule and otherwise falls the full reach per
/// METER_PEAK_FALL_MS, never below the rule. The frame is capped like the
/// follower's.
public func meterPeakFollow(peak: Double, value: Double, dtMs: Double) -> Double {
    let v = clamp01(value)
    let p = clamp01(peak)
    let dt = cappedDt(dtMs)
    let fallen = p - dt / MeterConstants.peakFallMs
    return v > fallen ? v : fallen
}

/// How long a peak has stood over its rule after this frame, ms: 0 while
/// the rule is at it (or pushing it up), else the time since. Kept from
/// growing past the hold by more than one capped frame, so a fallen peak's
/// count stops changing.
public func meterPeakHeld(heldMs: Double, peak: Double, value: Double, dtMs: Double) -> Double {
    if clamp01(value) >= clamp01(peak) { return 0 }
    let dt = cappedDt(dtMs)
    let held = (heldMs > 0 ? heldMs : 0) + dt
    let most = MeterConstants.peakHoldMs + MeterConstants.maxDtMs
    return held > most ? most : held
}

/// The part of this frame a peak spends falling: nothing while it is held
/// (`heldMs` after the frame, meterPeakHeld, within `holdMs`), then the time
/// past the hold, at most the frame (capped).
public func meterPeakFallDt(heldMs: Double, dtMs: Double, holdMs: Double = MeterConstants.peakHoldMs) -> Double {
    let dt = cappedDt(dtMs)
    let over = heldMs - (holdMs > 0 ? holdMs : 0)
    if !(over > 0) { return 0 }
    return over < dt ? over : dt
}

/// One frame of every `bars-bold` peak. `previous` is the row's table:
/// `count` peaks (each in its rule's reach, 0..1) and then `count` held
/// times (meterPeakHeld). A peak jumps up with its rule, holds
/// METER_PEAK_HOLD_MS where it was left, then falls (meterPeakFollow).
/// Returns the new table, or nil when no entry changed.
public func meterPeaksFrame(
    _ previous: [Double],
    count: Int,
    low: Double,
    mid: Double,
    high: Double,
    shapes: [Double],
    dtMs: Double,
    holdMs: Double = MeterConstants.peakHoldMs
) -> [Double]? {
    let n = max(0, count)
    var next = [Double](repeating: 0, count: n * 2)
    var changed = previous.count != n * 2
    for i in 0..<n {
        let p = n <= 1 ? 0 : Double(i) / Double(n - 1)
        let reach = meterBandAt(p, low: low, mid: mid, high: high) * (i < shapes.count ? shapes[i] : 1)
        let peak0 = i < previous.count ? previous[i] : 0
        let held0 = n + i < previous.count ? previous[n + i] : 0
        let held = meterPeakHeld(heldMs: held0, peak: peak0, value: reach, dtMs: dtMs)
        let peak = meterPeakFollow(
            peak: peak0, value: reach, dtMs: meterPeakFallDt(heldMs: held, dtMs: dtMs, holdMs: holdMs)
        )
        next[i] = peak
        next[n + i] = held
        // `!=` is true for a NaN entry too, as `!==` is in the original.
        if !(peak == peak0) || !(held == held0) { changed = true }
    }
    return changed ? next : nil
}

/// A peak tick's width over a rule `ruleWidth` wide, px.
public func meterPeakWidth(_ ruleWidth: Double = MeterConstants.ruleWidth) -> Double {
    ruleWidth + MeterConstants.peakOverhang * 2
}

/// A peak tick's left edge over the rule at `ruleX`: centred on the rule,
/// and kept inside the row (`x` … `x + width`) at its two ends.
public func meterPeakX(ruleX: Double, x: Double, width: Double, ruleWidth: Double = MeterConstants.ruleWidth) -> Double {
    let left = ruleX - MeterConstants.peakOverhang
    let most = x + width - meterPeakWidth(ruleWidth)
    if left < x || most < x { return x }
    return left > most ? most : left
}

/// How far a tick stands clear of its rule after the band's reach steps
/// down from `from` to `to` (0..1), frame by frame at `frameMs`, in a band
/// whose travel is `travelPx`: the widest gap between the peak and the
/// rule's top, px, and for how long the gap is at least `visiblePx`, ms.
/// With `holdMs` 0 (the tick as first built) a step of a fifth of the travel
/// or less gives no gap at all.
public func meterPeakClearance(
    from: Double,
    to: Double,
    holdMs: Double = MeterConstants.peakHoldMs,
    travelPx: Double = MeterConstants.maxHeight - MeterConstants.baseHeight,
    visiblePx: Double = 3,
    frameMs: Double = 1000.0 / 60.0
) -> (maxGapPx: Double, visibleMs: Double) {
    var rule = clamp01(from)
    var table = [rule, 0]
    var maxGapPx = 0.0
    var visibleMs = 0.0
    var t = 0.0
    while t < 2000 {
        rule = meterFollow(current: rule, target: to, dtMs: frameMs)
        table = meterPeaksFrame(
            table, count: 1, low: rule, mid: rule, high: rule, shapes: [1], dtMs: frameMs, holdMs: holdMs
        ) ?? table
        let gap = (table[0] - rule) * travelPx
        if gap > maxGapPx { maxGapPx = gap }
        if gap >= visiblePx { visibleMs += frameMs }
        t += frameMs
    }
    return (maxGapPx, visibleMs)
}

/// The top of a peak tick for a peak 0..1: just over the reach it marks,
/// never above the band (baseline − maxHeight).
public func meterPeakTop(
    peak: Double,
    baseline: Double,
    maxHeight: Double = MeterConstants.maxHeight,
    peakHeight: Double = MeterConstants.peakHeight
) -> Double {
    let reach = MeterConstants.baseHeight
        + (maxHeight - MeterConstants.baseHeight) * clamp01(peak)
    let top = baseline - reach - MeterConstants.peakGap - peakHeight
    let highest = baseline - maxHeight
    return top < highest ? highest : top
}

/// Whether rule `index` of `count` is on the low side a kick lights.
public func meterKickSide(index: Int, count: Int) -> Bool {
    let p = count <= 1 ? 0 : Double(index) / Double(count - 1)
    return p <= MeterConstants.kickSide
}

/// How brightly a kick lights the low side's ticks, 0..1: the beat pulse
/// weighted by the low reading, nothing in silence.
public func meterKickFlash(pulse: Double, low: Double, silence: Double) -> Double {
    if silence >= 0.5 { return 0 }
    return clamp01(pulse) * clamp01(clamp01(low) / MeterConstants.kickLowFull)
}

/// The two meter rows. (MeterVariant.)
public enum MeterVariant: String, CaseIterable, Sendable {
    case bars
    case barsBold = "bars-bold"

    /// Rules in a row of this variant.
    public var ruleCount: Int { meterRuleCount(self) }
}

/// Rules in a row of `variant`.
public func meterRuleCount(_ variant: MeterVariant) -> Int {
    variant == .barsBold ? MeterConstants.boldRuleCount : MeterConstants.ruleCount
}

/// How a row is drawn: the band's height, the rules' width, the ticks'
/// height, the one opacity. (MeterLook.)
public struct MeterLook: Equatable, Sendable {
    public var maxHeight: Double
    public var ruleWidth: Double
    public var peakHeight: Double
    public var opacity: Double

    public init(maxHeight: Double, ruleWidth: Double, peakHeight: Double, opacity: Double) {
        self.maxHeight = maxHeight
        self.ruleWidth = ruleWidth
        self.peakHeight = peakHeight
        self.opacity = opacity
    }
}

/// The row's look at a presence. `standard` is the row as it always was. On
/// the nameplate (`plate`) the band is PLATE_METER_MAX_HEIGHT tall and the
/// ink PLATE_FOOT_OPACITY_MAX; `bars` has rules twice as wide, `bars-bold`
/// keeps its 48 rules at 2 px (48 wider ones would pass the nameplate's
/// light cap on the smallest screen) and gets a taller tick.
public func meterLook(_ variant: MeterVariant, _ presence: VisualizerPresence = .standard) -> MeterLook {
    if presence != .plate {
        return MeterLook(
            maxHeight: MeterConstants.maxHeight,
            ruleWidth: MeterConstants.ruleWidth,
            peakHeight: MeterConstants.peakHeight,
            opacity: MeterConstants.opacity
        )
    }
    return MeterLook(
        maxHeight: MeterConstants.plateMaxHeight,
        ruleWidth: variant == .barsBold ? MeterConstants.ruleWidth : MeterConstants.plateRuleWidth,
        peakHeight: MeterConstants.platePeakHeight,
        opacity: VizDiscipline.plateFootOpacityMax
    )
}

/// The height of the band a foot pattern draws in at a presence, px.
public func footBandHeight(_ presence: VisualizerPresence = .standard) -> Double {
    presence == .plate ? MeterConstants.plateMaxHeight : MeterConstants.maxHeight
}

/// The row's worst case (Discipline.swift): every rule at full reach, every
/// tick drawn; a kick lights the low side's ticks, accent at the rules'
/// opacity. `bars` never flashes.
public func meterBudget(_ variant: MeterVariant, _ presence: VisualizerPresence = .standard) -> VisualizerBudget {
    let look = meterLook(variant, presence)
    let count = meterRuleCount(variant)
    let rules = Double(count) * look.ruleWidth * look.maxHeight * look.opacity
    if variant == .bars {
        return VisualizerBudget(steadyInk: rules, flashArea: 0, flashInk: 0)
    }
    let tick = meterPeakWidth(look.ruleWidth) * look.peakHeight
    var lit = 0
    for i in 0..<count where meterKickSide(index: i, count: count) { lit += 1 }
    return VisualizerBudget(
        steadyInk: rules + Double(count) * tick * look.opacity,
        flashArea: Double(lit) * tick,
        flashInk: Double(lit) * tick * look.opacity
    )
}
