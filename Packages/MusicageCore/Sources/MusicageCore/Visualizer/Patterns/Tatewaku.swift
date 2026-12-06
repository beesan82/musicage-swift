import Foundation

// Port of src/visualizer/patterns/tatewaku.ts (Expo repo, build 15b step 2,
// 35e31dd / 2b9a2cb): `tatewaku` 立涌 (design spec §9.1, back pattern). The
// traditional pattern of rising steam: vertical lines that wave, each the
// mirror of its neighbours, so the columns between them swell and pinch in
// turn up the print area. It takes the place of `curtain`, whose 32
// full-height rules had to be drawn at 0.18 to stay under the light cap and
// could not be seen. Here the same height is spent on TATEWAKU_LINES lines,
// so each can be drawn at the back patterns' full opacity.
//
// What the music moves: the steam rises (the waves travel upward) faster
// with the energy, the swelling widens with it, and a beat swells the
// columns a little more for the beat flash's decay. Nothing flashes, and
// the lines' opacity and number never change. In silence the rising slows
// to a stop and the lines settle to the narrow printed pattern
// (TATEWAKU_AMP_REST), which is also the still picture under reduced motion.
//
// Not ported (build 15d-3): a surge's reach widening the swell and the kime
// swell. Without them the swell stays within 0..1, as in 15b.

public enum TatewakuConstants {
    /// TATEWAKU_LINES: lines across the print area, one in the middle of
    /// each of as many equal columns.
    public static let lines = 6
    /// TATEWAKU_SEGMENTS: segments a line is drawn in, top to foot.
    public static let segments = 32
    /// TATEWAKU_WAVELENGTH: one wave's height, in columns' widths.
    public static let wavelength: Double = 3.6
    /// TATEWAKU_AMP_REST / MAX: a line's swing to each side, in columns'
    /// widths: at rest (silence, reduced motion) … at the most.
    public static let ampRest: Double = 0.1
    public static let ampMax: Double = 0.26
    /// TATEWAKU_AMP_BEAT: the share of the swing a beat adds at its peak
    /// (inside TATEWAKU_AMP_MAX).
    public static let ampBeat: Double = 0.05
    /// TATEWAKU_SWAY_MIN: with sound the sway never heads under this.
    public static let swayMin: Double = 0.25
    /// TATEWAKU_TAU_MS: the sway and the rising speed follow the energy with
    /// this time constant, ms: cloth, not a meter.
    public static let tauMs: Double = 500
    /// TATEWAKU_RISE_MIN / MAX: how fast the steam rises, in waves per
    /// second, from a quiet song to a loud one.
    public static let riseMin: Double = 0.06
    public static let riseMax: Double = 0.3
    /// TATEWAKU_STOP_TAU_MS / RISE_STOP: in silence the rising slows with
    /// this time constant, and under RISE_STOP it has stopped (from the top
    /// speed in about 1.36 s).
    public static let stopTauMs: Double = 375
    public static let riseStop: Double = 0.008
    /// TATEWAKU_BEAT_CONFIDENCE: the beat confidence at which a beat's
    /// swell is whole.
    public static let beatConfidence: Double = 0.5
    public static let stroke: Double = 1
    /// TATEWAKU_OPACITY: the lines' opacity (the back patterns' cap).
    public static let opacity: Double = VizDiscipline.backOpacityMax
    /// On the nameplate: lines twice as thick. The opacity stays: six
    /// full-height lines at 2 px and the nameplate's 0.6 would pass its
    /// steady cap on the smallest screen.
    public static let plateStroke: Double = 2
    public static let plateOpacity: Double = VizDiscipline.backOpacityMax
}

public func tatewakuLook(_ presence: VisualizerPresence = .standard) -> LineLook {
    presence == .plate
        ? LineLook(stroke: TatewakuConstants.plateStroke, opacity: TatewakuConstants.plateOpacity)
        : LineLook(stroke: TatewakuConstants.stroke, opacity: TatewakuConstants.opacity)
}

/// What the sway heads for: nothing in silence, else TATEWAKU_SWAY_MIN … 1
/// by the energy's reading.
public func tatewakuSwayTarget(energy: Double, silence: Double, gain: Double) -> Double {
    if silence >= 0.5 { return 0 }
    return vizClamp01(
        TatewakuConstants.swayMin + (1 - TatewakuConstants.swayMin) * bandTarget(energy, silence: silence, gain: gain)
    )
}

/// How fast the steam rises for an energy reading, waves per second.
public func tatewakuRise(_ energyReading: Double) -> Double {
    TatewakuConstants.riseMin + (TatewakuConstants.riseMax - TatewakuConstants.riseMin) * vizClamp01(energyReading)
}

/// A line's swing to each side, px, in columns `pitch` wide: the rest
/// swing, widened by the sway, and by a beat's swell; never over
/// TATEWAKU_AMP_MAX of the column, so a line stays in its own column and
/// never meets its mirror.
public func tatewakuAmplitude(sway: Double, swell: Double, pitch: Double) -> Double {
    let p = pitch > 0 ? pitch : 0
    let s = swell.isFinite ? (swell < 0 ? 0 : swell > 1 ? 1 : swell) : 0
    let share = TatewakuConstants.ampRest
        + (TatewakuConstants.ampMax - TatewakuConstants.ampBeat - TatewakuConstants.ampRest) * vizClamp01(sway)
        + TatewakuConstants.ampBeat * s
    return p * (share > TatewakuConstants.ampMax ? TatewakuConstants.ampMax : share)
}

/// The pattern's running values. (TatewakuState / tatewakuFrame's state.)
public struct TatewakuState: Equatable, Sendable {
    /// How wide the columns swell, 0..1 (the energy, slowly).
    public var sway: Double
    /// The beat's swell, 0..1, decaying like the beat flash.
    public var swell: Double
    /// Waves per second the steam rises at.
    public var speed: Double
    /// How far the waves have risen, in waves, kept in 0..1.
    public var phase: Double
    public var onsetSeenAtMs: Double

    public init(sway: Double = 0, swell: Double = 0, speed: Double = 0, phase: Double = 0, onsetSeenAtMs: Double = 0) {
        self.sway = sway
        self.swell = swell
        self.speed = speed
        self.phase = phase
        self.onsetSeenAtMs = onsetSeenAtMs
    }
}

public struct TatewakuInput: Sendable {
    public var energy: Double
    public var onsetAtMs: Double
    public var confidence: Double
    public var silence: Double
    public var gain: Double

    public init(
        energy: Double = 0, onsetAtMs: Double = 0, confidence: Double = 0.9,
        silence: Double = 0, gain: Double = VizDiscipline.gain
    ) {
        self.energy = energy
        self.onsetAtMs = onsetAtMs
        self.confidence = confidence
        self.silence = silence
        self.gain = gain
    }
}

public struct TatewakuFrame: Equatable, Sendable {
    public var state: TatewakuState
    /// Nothing moved: the frame changed none of the values the points are
    /// made from.
    public var settled: Bool
}

/// One frame of the pattern. With sound the sway and the rising speed
/// follow the energy; a new onset from the beat engine sets the swell to
/// the beat's confidence over TATEWAKU_BEAT_CONFIDENCE, and the swell
/// decays. In silence the sway and the swell fall to nothing and the rising
/// slows to a stop: the lines stand as the narrow printed pattern, where
/// they were. The frame's time is capped, so a late frame never jumps the
/// waves.
public func tatewakuFrame(_ state: TatewakuState, _ input: TatewakuInput, dtMs: Double) -> TatewakuFrame {
    let dt = frameDt(dtMs)
    let silent = input.silence >= 0.5
    let sway = follow(
        state.sway, tatewakuSwayTarget(energy: input.energy, silence: input.silence, gain: input.gain),
        dtMs: dt, tauMs: TatewakuConstants.tauMs
    )
    var speed = state.speed.isFinite && state.speed > 0 ? state.speed : 0
    if silent {
        speed = followTo(speed, 0, dtMs: dt, tauMs: TatewakuConstants.stopTauMs, lo: 0, hi: TatewakuConstants.riseMax)
        if speed < TatewakuConstants.riseStop { speed = 0 }
    } else {
        let rise = tatewakuRise(bandTarget(input.energy, silence: input.silence, gain: input.gain))
        speed = followTo(speed, rise, dtMs: dt, tauMs: TatewakuConstants.tauMs, lo: 0, hi: TatewakuConstants.riseMax)
    }
    let onset = input.onsetAtMs.isFinite && input.onsetAtMs > 0 && input.onsetAtMs > state.onsetSeenAtMs
    let beat = onset && !silent
    var swell = state.swell.isFinite ? (state.swell < 0 ? 0 : state.swell > 1 ? 1 : state.swell) : 0
    if beat {
        swell = vizClamp01(input.confidence / TatewakuConstants.beatConfidence)
    } else if dt > 0 {
        swell *= exp(-dt / VizFollow.flashDecayMs)
        if swell < VizFollow.snap { swell = 0 }
    }
    let phase0 = state.phase.isFinite ? state.phase - floor(state.phase) : 0
    let risen = phase0 + (speed * dt) / 1000
    let phase = risen - floor(risen)
    let next = TatewakuState(
        sway: sway, swell: swell, speed: speed, phase: phase,
        onsetSeenAtMs: onset ? input.onsetAtMs : state.onsetSeenAtMs
    )
    return TatewakuFrame(
        state: next,
        settled: sway == state.sway && swell == state.swell && speed == state.speed && phase == state.phase
    )
}

/// Line `line` (0 at the left) as polyline points, top to foot. It stands
/// in the middle of its column and swings to each side by the amplitude,
/// the odd lines the mirror of the even ones; a growing phase carries the
/// waves upward. Every point is kept inside the area.
public func tatewakuLinePoints(line: Int, sway: Double, swell: Double, phase: Double, area: VizArea) -> [VizPoint] {
    var points: [VizPoint] = []
    points.reserveCapacity(TatewakuConstants.segments + 1)
    let width = area.right - area.left
    let height = area.bottom - area.top
    let pitch = width > 0 ? width / Double(TatewakuConstants.lines) : 0
    let x0 = area.left + pitch * (Double(line) + 0.5)
    let side: Double = line % 2 == 0 ? 1 : -1
    let amplitude = tatewakuAmplitude(sway: sway, swell: swell, pitch: pitch)
    let wave = TatewakuConstants.wavelength * pitch
    let turn = phase.isFinite ? phase : 0
    for s in 0...TatewakuConstants.segments {
        let down = (height * Double(s)) / Double(TatewakuConstants.segments)
        let along = wave > 0 ? down / wave : 0
        let x = x0 + side * amplitude * sin(2 * Double.pi * (along + turn))
        points.append(VizPoint(
            x: x < area.left ? area.left : x > area.right ? area.right : x,
            y: area.top + down
        ))
    }
    return points
}

/// The worst case (Discipline.swift) on a print area up to `width` ×
/// `height`: every line at the widest swing. A line's slope is never over
/// 2π × TATEWAKU_AMP_MAX / TATEWAKU_WAVELENGTH, which bounds its length
/// whatever the phase. No flash.
public func tatewakuBudget(
    _ width: Double = 430, _ height: Double = 932, _ presence: VisualizerPresence = .standard
) -> VisualizerBudget {
    let look = tatewakuLook(presence)
    let steepest = (2 * Double.pi * TatewakuConstants.ampMax) / TatewakuConstants.wavelength
    let line = (width > 0 && height > 0 ? height : 0) * hypot(1, steepest)
    return VisualizerBudget(
        steadyInk: Double(TatewakuConstants.lines) * line * look.stroke * look.opacity, flashArea: 0, flashInk: 0
    )
}
