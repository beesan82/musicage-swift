import Foundation

// Port of src/visualizer/patterns/wave.ts (Expo repo, build 15b da8a87c,
// the nameplate's look from b537212): `wave` 波形の線 (design spec §9.1,
// foot pattern). One continuous line made from the band envelopes, not the
// audio waveform (the ear passes features only), flowing right to left over
// about 3 s, with two faint after-lines behind it.
//
// The history is written only when a sample is pushed (every WAVE_STEP_MS),
// never per frame; between pushes the line slides, and the presence
// (silence lays it on its base) scales it about its base.

/// A point in stage coordinates, px.
public struct VizPoint: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// The print area as a back pattern sees it (Area in the original).
public struct VizArea: Equatable, Sendable {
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

    public init(_ area: PrintArea) {
        self.init(left: area.left, right: area.right, top: area.top, bottom: area.bottom)
    }
}

/// The band at the foot of the print area, where a foot pattern draws.
public struct VizRow: Equatable, Sendable {
    public var x: Double
    public var width: Double
    public var baseline: Double

    public init(x: Double, width: Double, baseline: Double) {
        self.x = x
        self.width = width
        self.baseline = baseline
    }
}

/// The main line or an after-line: later by `lag` samples, lower by `scale`.
public struct WaveLine: Equatable, Sendable {
    public var lag: Int
    public var scale: Double
    public var width: Double
    public var opacity: Double

    public init(lag: Int, scale: Double, width: Double, opacity: Double) {
        self.lag = lag
        self.scale = scale
        self.width = width
        self.opacity = opacity
    }
}

public enum WaveConstants {
    /// WAVE_SAMPLES: samples across the row (the oldest at the left edge,
    /// the newest at the right).
    public static let samples = 64
    /// WAVE_STEP_MS: one sample per this, ms: 64 × 48 ≈ 3.07 s of history.
    public static let stepMs: Double = 48
    /// WAVE_TAU_MS: the level and the presence follow with this time
    /// constant, ms (the meter's).
    public static let tauMs: Double = 120
    /// WAVE_SLOPE_MAX: a sample moves at most this share of the travel from
    /// the one before (12 px of 36).
    public static let slopeMax: Double = 1.0 / 3.0
    /// WAVE_BASE: the line's base above the band's baseline, px.
    public static let base: Double = 3
    /// WAVE_TOP_PAD: kept free under the band's top, px.
    public static let topPad: Double = 1
    /// WAVE_SPAN: the travel of the line above its base, px.
    public static let span: Double = MeterConstants.maxHeight - base - topPad
    /// WAVE_MIX: how the line mixes the bands: low-leaning, so a kick lifts
    /// its head.
    public static let mixLow: Double = 0.5
    public static let mixMid: Double = 0.3
    public static let mixHigh: Double = 0.2
    /// WAVE_LINES: the main line and its two after-lines.
    public static let lines: [WaveLine] = [
        WaveLine(lag: 0, scale: 1, width: 1.5, opacity: VizDiscipline.footOpacityMax),
        WaveLine(lag: 2, scale: 0.82, width: 1, opacity: 0.3),
        WaveLine(lag: 4, scale: 0.64, width: 1, opacity: 0.16),
    ]
    /// WAVE_PLATE_LINES: the lines on the nameplate: the same three, twice
    /// as thick and darker, in the nameplate's taller band.
    public static let plateLines: [WaveLine] = [
        WaveLine(lag: 0, scale: 1, width: 3, opacity: VizDiscipline.plateFootOpacityMax),
        WaveLine(lag: 2, scale: 0.82, width: 2, opacity: 0.4),
        WaveLine(lag: 4, scale: 0.64, width: 2, opacity: 0.22),
    ]
}

/// How the wave is drawn at a presence: the band it is clipped to, the
/// line's travel in it, the lines. (WaveLook.)
public struct WaveLook: Equatable, Sendable {
    public var bandHeight: Double
    public var span: Double
    public var lines: [WaveLine]
}

public func waveLook(_ presence: VisualizerPresence = .standard) -> WaveLook {
    let bandHeight = footBandHeight(presence)
    return WaveLook(
        bandHeight: bandHeight,
        span: bandHeight - WaveConstants.base - WaveConstants.topPad,
        lines: presence == .plate ? WaveConstants.plateLines : WaveConstants.lines
    )
}

/// An empty history: every sample at the base.
public func waveEmptyHistory() -> [Double] {
    [Double](repeating: 0, count: WaveConstants.samples + 1)
}

/// What the line's level heads for: the low-leaning mix of the bands'
/// readings, 0 in silence.
public func waveLevelTarget(low: Double, mid: Double, high: Double, silence: Double, gain: Double) -> Double {
    if silence >= 0.5 { return 0 }
    return vizClamp01(
        WaveConstants.mixLow * bandTarget(low, silence: 0, gain: gain)
            + WaveConstants.mixMid * bandTarget(mid, silence: 0, gain: gain)
            + WaveConstants.mixHigh * bandTarget(high, silence: 0, gain: gain)
    )
}

/// One frame of the level (or the presence): the meter's follower.
public func waveFollow(_ current: Double, _ target: Double, dtMs: Double) -> Double {
    follow(current, target, dtMs: dtMs, tauMs: WaveConstants.tauMs)
}

/// The history with one more sample: the oldest drops off the left,
/// `level` joins at the right, moved at most WAVE_SLOPE_MAX from the newest
/// so the line never jumps more than 12 px between two samples.
public func wavePush(_ history: [Double], level: Double) -> [Double] {
    var next: [Double] = []
    if history.count > 1 {
        for i in 1..<history.count { next.append(vizClamp01(history[i])) }
    }
    let last = next.last ?? 0
    let v = vizClamp01(level)
    let lo = last - WaveConstants.slopeMax
    let hi = last + WaveConstants.slopeMax
    next.append(v < lo ? lo : v > hi ? hi : v)
    while next.count < WaveConstants.samples + 1 { next.insert(0, at: 0) }
    return next
}

/// Whether every sample lies on the base.
public func waveFlat(_ history: [Double]) -> Bool {
    history.allSatisfy { $0 == 0 }
}

/// The px between two samples in a row `width` wide (the row spans
/// WAVE_SAMPLES − 1 steps).
public func waveStepPx(_ width: Double) -> Double {
    max(0, width) / Double(WaveConstants.samples - 1)
}

/// Where the line's base lies: its presence scales it about this y.
public func waveBaseY(_ baseline: Double) -> Double {
    baseline - WaveConstants.base
}

/// One of the lines as points, before the slide and the presence: sample i
/// at x = right + step × (i − WAVE_SAMPLES + 1) (the newest one step off the
/// right edge, sliding in as the head goes 0 → 1), y over the base by the
/// sample × `span` × the line's scale. An after-line reads `lag` samples
/// back.
public func wavePoints(
    _ history: [Double], row: VizRow, lag: Int, scale: Double, span: Double = WaveConstants.span
) -> [VizPoint] {
    let step = waveStepPx(row.width)
    let right = row.x + max(0, row.width)
    let base = waveBaseY(row.baseline)
    var points: [VizPoint] = []
    points.reserveCapacity(history.count)
    for i in 0..<history.count {
        let from = i - lag
        let v = from >= 0 ? vizClamp01(history[from]) : 0
        points.append(VizPoint(
            x: right + step * Double(i - WaveConstants.samples + 1),
            y: base - v * span * vizClamp01(scale)
        ))
    }
    return points
}

/// The slide between pushes, px: the head 0..1 of one step to the left.
public func waveSlideX(head: Double, width: Double) -> Double {
    // `+ 0` turns -0 (head 0) into +0 without changing any other value.
    -vizClamp01(head) * waveStepPx(width) + 0
}

public struct WaveFrame: Equatable, Sendable {
    public var level: Double
    public var presence: Double
    /// 0..1 of the way to the next push.
    public var head: Double
    /// Samples to push this frame (0 most frames).
    public var pushes: Int
    /// The line has laid down in silence over a history not yet flat:
    /// clear it (one write).
    public var clear: Bool
    /// Nothing moves any more: silent, laid on the base, the level at 0.
    public var settled: Bool
}

/// The bands a frame reads. (The input of waveFrame.)
public struct WaveInput: Sendable {
    public var low: Double
    public var mid: Double
    public var high: Double
    public var silence: Double
    public var gain: Double

    public init(low: Double, mid: Double, high: Double, silence: Double, gain: Double) {
        self.low = low
        self.mid = mid
        self.high = high
        self.silence = silence
        self.gain = gain
    }
}

/// One frame of the line: the level and the presence follow, the head
/// moves by the frame's time over WAVE_STEP_MS and wraps into pushes. In
/// silence the head stops once the presence has gone (the line lies on its
/// base), its history is cleared once, and the frame is settled. The
/// frame's time is capped (frameDt), so a late frame pushes at most one or
/// two samples.
public func waveFrame(
    level: Double, presence: Double, head: Double, flat: Bool, input: WaveInput, dtMs: Double
) -> WaveFrame {
    let silent = input.silence >= 0.5
    let levelNext = waveFollow(
        level,
        waveLevelTarget(low: input.low, mid: input.mid, high: input.high, silence: input.silence, gain: input.gain),
        dtMs: dtMs
    )
    let presenceNext = waveFollow(presence, silent ? 0 : 1, dtMs: dtMs)
    let dt = frameDt(dtMs)
    // In silence the line stops flowing once it has laid down (presence 0).
    let flowing = !(silent && presenceNext == 0)
    var h = vizClamp01(head) + (flowing ? dt / WaveConstants.stepMs : 0)
    var pushes = 0
    while h >= 1 && pushes < WaveConstants.samples + 1 {
        h -= 1
        pushes += 1
    }
    if h >= 1 { h = 0 }
    return WaveFrame(
        level: levelNext,
        presence: presenceNext,
        head: h,
        pushes: pushes,
        clear: !flowing && !flat,
        settled: !flowing && levelNext == 0
    )
}

/// The worst case (Discipline.swift) on a row up to `rowWidth` wide: each
/// line's length is at most the row's width plus one rise per step (the
/// slope cap: 12 px, about 17 px on the nameplate), its ink length × width
/// × opacity. No flash.
public func waveBudget(_ rowWidth: Double = 430, _ presence: VisualizerPresence = .standard) -> VisualizerBudget {
    let look = waveLook(presence)
    let step = waveStepPx(rowWidth)
    let rise = WaveConstants.slopeMax * look.span
    let length = Double(WaveConstants.samples - 1) * hypot(step, rise)
    var steadyInk = 0.0
    for line in look.lines { steadyInk += length * line.width * line.opacity }
    return VisualizerBudget(steadyInk: steadyInk, flashArea: 0, flashInk: 0)
}
