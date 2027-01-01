import Foundation

// Port of src/visualizer/patterns/stipple.ts (Expo repo, c6539cd, the
// pattern-bias fix of 2026-12-09): `stipple` 点描グリッド (design spec §9.1,
// back pattern). STIPPLE_COLS × STIPPLE_ROWS dots stand evenly over the
// print area. A row's dots swell with its band, from STIPPLE_R_MIN to
// STIPPLE_R_MAX: the foot row listens to the low band, the top row to the
// high band (the band meter's blend, read upward). On each beat one swell
// runs up the grid from the foot to the top; the next beat starts it again
// from the foot (one at a time). Its swell is the pattern's beat flash: the
// swelling dots are lit in the accent, the light decaying like the beat's
// pulse while the swell itself runs on in the ink.
//
// What the light caps ask (Discipline.swift): every dot at its largest
// radius at once stays under +3/255 on the smallest screen, so the dots'
// opacity is set from their number (STIPPLE_OPACITY), not at the back
// patterns' cap. A swell never makes a dot larger than STIPPLE_R_MAX.
//
// In silence the bands fall to nothing and the dots to their smallest; no
// swell starts (one under way runs out). Under reduced motion the grid is
// the still print of the smallest dots.
//
// The line's cut-out on the synced stage is the shared one (Cutout.swift),
// as for `ripple`: the whole grid is drawn and the cut-out's soft edge
// erases it around the line.
//
// Not ported, as in Ring.swift and Ripple.swift (build 15d-3): a surge's
// reach widening the swell and the kime landing that starts one. With them
// absent (reach 1, no kime) the Expo functions reduce to what is here; the
// radius still takes a strength up to REACH_MAX, as the original does.

public enum StippleConstants {
    /// STIPPLE_COLS: dots across the print area.
    public static let cols = 12
    /// STIPPLE_ROWS: rows of dots up the print area (0 at the foot).
    public static let rows = 24
    /// STIPPLE_R_MIN / STIPPLE_R_MAX: a dot's radius with no sound and at
    /// its fullest, px.
    public static let rMin: Double = 1
    public static let rMax: Double = 2.5
    /// STIPPLE_OPACITY: the dots' opacity. 288 dots at STIPPLE_R_MAX and the
    /// back cap 0.45 would add 2.6/255 on a 375 × 667 screen, too close to
    /// the cap of 3 once the swell's light is on top; 0.4 leaves room
    /// (2.3/255).
    public static let opacity: Double = 0.4
    /// STIPPLE_TAU_MS: the rows follow their bands with this time constant,
    /// ms (the meter's).
    public static let tauMs: Double = 120
    /// STIPPLE_WAVE_GAIN: a beat's swell, added to a row's band reading at
    /// its peak.
    public static let waveGain: Double = 0.5
    /// STIPPLE_WAVE_WIDTH: the swell's half-width, as a share of the grid's
    /// height (about three rows).
    public static let waveWidth: Double = 0.12
    /// STIPPLE_WAVE_PERIOD_SHARE: the swell runs the grid in this share of
    /// the beat's period …
    public static let wavePeriodShare: Double = 0.8
    /// STIPPLE_WAVE_MS: … or in this long without a period, ms …
    public static let waveMs: Double = 400
    /// STIPPLE_WAVE_MIN_MS / STIPPLE_WAVE_MAX_MS: … and never faster or
    /// slower than these, ms.
    public static let waveMinMs: Double = 200
    public static let waveMaxMs: Double = 600
    /// STIPPLE_BEAT_CONFIDENCE: the beat confidence at which a beat's swell
    /// is whole; under it, weaker in proportion.
    public static let beatConfidence: Double = 0.5
    /// On the nameplate (design spec §9.6): larger dots, darker, under the
    /// nameplate's caps.
    public static let plateRMin: Double = 1.25
    public static let plateRMax: Double = 3
    public static let plateOpacity: Double = 0.5
    /// REACH_MAX (link.ts): the most a surge's reach multiplies a swell's
    /// strength by. The reach itself is not ported; the radius keeps the
    /// original's bound.
    public static let reachMax: Double = 1.35
}

/// How the dots are drawn at a presence. (StippleLook.)
public struct StippleLook: Equatable, Sendable {
    public var rMin: Double
    public var rMax: Double
    public var opacity: Double

    public init(rMin: Double, rMax: Double, opacity: Double) {
        self.rMin = rMin
        self.rMax = rMax
        self.opacity = opacity
    }
}

public func stippleLook(_ presence: VisualizerPresence = .standard) -> StippleLook {
    presence == .plate
        ? StippleLook(
            rMin: StippleConstants.plateRMin, rMax: StippleConstants.plateRMax,
            opacity: StippleConstants.plateOpacity
        )
        : StippleLook(rMin: StippleConstants.rMin, rMax: StippleConstants.rMax, opacity: StippleConstants.opacity)
}

/// Row `row`'s height in the grid, 0 at the foot … 1 at the top.
public func stippleRowAt(_ row: Int) -> Double {
    StippleConstants.rows <= 1 ? 0 : Double(row) / Double(StippleConstants.rows - 1)
}

/// Row `row`'s band reading: low at the foot, mid in the middle, high at the
/// top.
public func stippleBandAt(_ row: Int, low: Double, mid: Double, high: Double) -> Double {
    vizClamp01(meterBandAt(stippleRowAt(row), low: vizClamp01(low), mid: vizClamp01(mid), high: vizClamp01(high)))
}

/// Where the swell's crest is, in grid heights, `progress` (0..1) into its
/// run: from STIPPLE_WAVE_WIDTH under the foot row to as far over the top
/// row, so it comes in and goes out without a jump.
public func stippleCrest(_ progress: Double) -> Double {
    let p = progress.isFinite ? (progress < 0 ? 0 : progress > 1 ? 1 : progress) : 1
    return -StippleConstants.waveWidth + (1 + 2 * StippleConstants.waveWidth) * p
}

/// How much of the swell reaches row `row`, 0..1: a tent STIPPLE_WAVE_WIDTH
/// to each side of the crest. Nothing once the run is over (or broken).
public func stippleSwellAt(_ row: Int, progress: Double) -> Double {
    if !(progress >= 0) || progress >= 1 { return 0 }
    let d = abs(stippleRowAt(row) - stippleCrest(progress))
    return d >= StippleConstants.waveWidth ? 0 : 1 - d / StippleConstants.waveWidth
}

/// A dot's radius for its band reading and the swell's share on its row (at
/// `strength`, 0..REACH_MAX): rMin … rMax, never past rMax however strong
/// the swell.
public func stippleRadius(band: Double, swell: Double, strength: Double, rMin: Double, rMax: Double) -> Double {
    let s = strength.isFinite
        ? (strength < 0 ? 0 : strength > StippleConstants.reachMax ? StippleConstants.reachMax : strength)
        : 0
    let lo = rMin.isFinite && rMin > 0 ? rMin : 0
    let hi = rMax.isFinite && rMax > lo ? rMax : lo
    return lo + (hi - lo) * vizClamp01(vizClamp01(band) + StippleConstants.waveGain * s * vizClamp01(swell))
}

/// How long a swell takes to run the grid for the beat's period, ms.
public func stippleWaveMs(periodMs: Double) -> Double {
    if !(periodMs > 0) || !periodMs.isFinite { return StippleConstants.waveMs }
    let ms = periodMs * StippleConstants.wavePeriodShare
    return ms < StippleConstants.waveMinMs
        ? StippleConstants.waveMinMs
        : ms > StippleConstants.waveMaxMs ? StippleConstants.waveMaxMs : ms
}

/// The grid's running values. (StippleState.)
public struct StippleState: Equatable, Sendable {
    public var low: Double
    public var mid: Double
    public var high: Double
    /// How far the swell has run, 0..1; 1 = no swell under way.
    public var progress: Double
    /// How long the swell under way takes, ms (fixed when it starts).
    public var waveMs: Double
    /// The swell's strength, 0..REACH_MAX (0 with none under way).
    public var strength: Double
    /// The swell's light, 0..1, decaying like the beat flash.
    public var flash: Double
    /// The onset the last frame saw.
    public var onsetSeenAtMs: Double

    public init(
        low: Double = 0, mid: Double = 0, high: Double = 0, progress: Double = 1,
        waveMs: Double = StippleConstants.waveMs, strength: Double = 0, flash: Double = 0,
        onsetSeenAtMs: Double = 0
    ) {
        self.low = low
        self.mid = mid
        self.high = high
        self.progress = progress
        self.waveMs = waveMs
        self.strength = strength
        self.flash = flash
        self.onsetSeenAtMs = onsetSeenAtMs
    }
}

/// What a stipple frame reads from the beat.
public struct StippleInput: Sendable {
    public var low: Double
    public var mid: Double
    public var high: Double
    public var onsetAtMs: Double
    public var confidence: Double
    /// The beat's period, ms (0 = none).
    public var periodMs: Double
    public var silence: Double
    public var gain: Double

    public init(
        low: Double = 0, mid: Double = 0, high: Double = 0, onsetAtMs: Double = 0,
        confidence: Double = 0.9, periodMs: Double = 0, silence: Double = 0,
        gain: Double = VizDiscipline.gain
    ) {
        self.low = low
        self.mid = mid
        self.high = high
        self.onsetAtMs = onsetAtMs
        self.confidence = confidence
        self.periodMs = periodMs
        self.silence = silence
        self.gain = gain
    }
}

public struct StippleFrame: Equatable, Sendable {
    public var state: StippleState
    /// Nothing moved: the frame changed none of the values the dots are
    /// drawn from.
    public var settled: Bool
}

/// One frame of the grid. The three followers head for their bands'
/// readings (0 in silence). A new onset from the beat engine, with sound,
/// starts a swell from the foot (over any under way) at the beat's
/// confidence over STIPPLE_BEAT_CONFIDENCE; a guessed beat barely swells and
/// a beat of no confidence starts none. The swell's light starts at the same
/// share and decays with the beat flash's time constant. The swell runs at
/// the speed fixed when it started and ends at the top. The frame's time is
/// capped, so a late frame never jumps.
public func stippleFrame(_ state: StippleState, _ input: StippleInput, dtMs: Double) -> StippleFrame {
    let dt = frameDt(dtMs)
    let tau = StippleConstants.tauMs
    let low = follow(state.low, bandTarget(input.low, silence: input.silence, gain: input.gain), dtMs: dt, tauMs: tau)
    let mid = follow(state.mid, bandTarget(input.mid, silence: input.silence, gain: input.gain), dtMs: dt, tauMs: tau)
    let high = follow(state.high, bandTarget(input.high, silence: input.silence, gain: input.gain), dtMs: dt, tauMs: tau)
    let sound = input.silence < 0.5
    let onset = input.onsetAtMs.isFinite && input.onsetAtMs > 0 && input.onsetAtMs > state.onsetSeenAtMs

    var progress = state.progress.isFinite ? (state.progress < 0 ? 0 : state.progress > 1 ? 1 : state.progress) : 1
    var waveMs = state.waveMs.isFinite && state.waveMs > 0 ? state.waveMs : StippleConstants.waveMs
    var strength = state.strength.isFinite
        ? (state.strength < 0 ? 0 : state.strength > StippleConstants.reachMax ? StippleConstants.reachMax : state.strength)
        : 0
    var flash = state.flash.isFinite ? vizClamp01(state.flash) : 0

    let share = onset ? vizClamp01(input.confidence / StippleConstants.beatConfidence) : 0
    if sound && share > 0 {
        progress = 0
        waveMs = stippleWaveMs(periodMs: input.periodMs)
        strength = share
        flash = share
    } else {
        if progress < 1 && dt > 0 {
            progress += dt / waveMs
            if progress >= 1 { progress = 1 }
        }
        if dt > 0 {
            flash *= exp(-dt / VizFollow.flashDecayMs)
            if flash < VizFollow.snap { flash = 0 }
        }
    }
    if progress >= 1 {
        progress = 1
        strength = 0
        flash = 0
    }
    let next = StippleState(
        low: low, mid: mid, high: high, progress: progress, waveMs: waveMs, strength: strength,
        flash: flash, onsetSeenAtMs: onset ? input.onsetAtMs : state.onsetSeenAtMs
    )
    return StippleFrame(
        state: next,
        settled: low == state.low && mid == state.mid && high == state.high
            && progress == state.progress && strength == state.strength && flash == state.flash
    )
}

/// Row `row`'s dots (left to right), each inset from the area's edges by
/// `inset` (the largest radius), so no dot ever leaves the area. Nothing for
/// an area too small to hold the inset.
public func stippleRowPoints(_ row: Int, area: VizArea, inset: Double) -> [VizPoint] {
    let pad = inset.isFinite && inset > 0 ? inset : 0
    let width = area.right - area.left - 2 * pad
    let height = area.bottom - area.top - 2 * pad
    if !(width >= 0) || !(height >= 0) { return [] }
    let y = area.bottom - pad - height * stippleRowAt(row)
    let cols = StippleConstants.cols
    return (0..<cols).map { col in
        VizPoint(
            x: area.left + pad + (cols <= 1 ? width / 2 : (width * Double(col)) / Double(cols - 1)),
            y: y
        )
    }
}

/// The swell's light on row `row`, as a share of the look's opacity: the
/// light left × how much of the swell is on the row; never above 1.
/// (StipplePattern.tsx `lit`, before the look's opacity.)
public func stippleLit(_ row: Int, progress: Double, flash: Double) -> Double {
    if !(flash > 0) { return 0 }
    let share = stippleSwellAt(row, progress: progress)
    return share > 0 ? (flash > 1 ? 1 : flash) * share : 0
}

/// The most rows the swell's tent can touch at once.
public func stippleSwellRowsMax() -> Int {
    Int((2 * StippleConstants.waveWidth * Double(StippleConstants.rows - 1)).rounded(.up)) + 1
}

/// The worst case (Discipline.swift): every dot at its largest radius at
/// once (more than any band and swell make), each a disc of that radius at
/// the look's opacity. The flash is the swell's light: the most rows its
/// tent can touch at once, each dot at the largest radius, lit at the look's
/// opacity on top of its ink.
public func stippleBudget(_ presence: VisualizerPresence = .standard) -> VisualizerBudget {
    let look = stippleLook(presence)
    let disc = Double.pi * look.rMax * look.rMax
    let steadyInk = Double(StippleConstants.cols * StippleConstants.rows) * disc * look.opacity
    let flashArea = Double(stippleSwellRowsMax() * StippleConstants.cols) * disc
    return VisualizerBudget(steadyInk: steadyInk, flashArea: flashArea, flashInk: flashArea * look.opacity)
}
