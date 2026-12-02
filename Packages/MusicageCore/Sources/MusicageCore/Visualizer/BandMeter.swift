import Foundation

// Port of the formulas of src/typesetting/bandMeter.ts (Expo repo; the
// BandMeter.tsx component is not ported): the band meter, the stage's answer
// to the music when it has no lyrics to follow. A row of thin printed rules
// at the foot of the print area, each standing a little taller as the band
// it listens to rises. The band readings go through the visualizer's reach
// mapping (vizReading at VIZ_GAIN) before a first-order follower, so nothing
// jumps; the brightness never moves at all, the height is capped, and so is
// how far a rule can travel in one frame. In silence the row lies at its
// base. The row is the `bars` pattern; `bars-bold`, the lyric sheet's
// pattern, is the same row with more rules, a peak tick over each rule, and
// on a kick the low third's ticks lit in the accent.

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

/// A rule's height for a band reading 0..1 and its shape factor.
public func meterRuleHeight(value: Double, shape: Double) -> Double {
    MeterConstants.baseHeight
        + (MeterConstants.maxHeight - MeterConstants.baseHeight) * clamp01(value) * shape
}

/// Left edge of rule `index` in a row starting at `x` and `width` wide,
/// rules evenly spaced edge to edge.
public func meterRuleX(index: Int, count: Int, x: Double, width: Double) -> Double {
    if count <= 1 { return x }
    return x + ((width - MeterConstants.ruleWidth) * Double(index)) / Double(count - 1)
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

/// The top of a peak tick for a peak 0..1: just over the reach it marks,
/// never above the band (baseline − METER_MAX_HEIGHT).
public func meterPeakTop(peak: Double, baseline: Double) -> Double {
    let reach = MeterConstants.baseHeight
        + (MeterConstants.maxHeight - MeterConstants.baseHeight) * clamp01(peak)
    let top = baseline - reach - MeterConstants.peakGap - MeterConstants.peakHeight
    let highest = baseline - MeterConstants.maxHeight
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

/// The row's worst case (Discipline.swift): every rule at full reach, every
/// tick drawn; a kick lights the low side's ticks, accent at the rules'
/// opacity. `bars` never flashes.
public func meterBudget(_ variant: MeterVariant) -> VisualizerBudget {
    let count = meterRuleCount(variant)
    let rules = Double(count) * MeterConstants.ruleWidth * MeterConstants.maxHeight * MeterConstants.opacity
    if variant == .bars {
        return VisualizerBudget(steadyInk: rules, flashArea: 0, flashInk: 0)
    }
    let tick = MeterConstants.ruleWidth * MeterConstants.peakHeight
    var lit = 0
    for i in 0..<count where meterKickSide(index: i, count: count) { lit += 1 }
    return VisualizerBudget(
        steadyInk: rules + Double(count) * tick * MeterConstants.opacity,
        flashArea: Double(lit) * tick,
        flashInk: Double(lit) * tick * MeterConstants.opacity
    )
}
