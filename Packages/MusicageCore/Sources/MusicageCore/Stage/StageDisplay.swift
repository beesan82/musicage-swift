import Foundation

// The stage's display-side rules that the Expo app keeps in
// src/display/useBurnInDrift.ts, src/textures/TextureBackground.tsx and
// src/typesetting/LyricStage.tsx, as plain functions so the app's renderer
// and its chrome read the same numbers and the reduced-motion behaviour is
// testable. Values are the Expo constants as recorded in the port study
// (DRIFT_RADIUS_PX, the 73 s / 113 s cycles, REDUCED_MOTION_LAMP, the
// `% 3600` wrap of iTime, LINE_SHADOW_*).

/// An offset in points (the burn-in drift, a context line's shift).
public struct StageOffset: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = StageOffset(x: 0, y: 0)
}

/// Burn-in drift: the stage, the wordmark and the controls wander
/// together by at most this many points.
public let driftRadiusPx: Double = 8
/// The two slow cycles, in seconds. They share no small common multiple,
/// so the path does not repeat for a long time.
public let driftPeriodXSeconds: Double = 73
public let driftPeriodYSeconds: Double = 113

/// Where the drift is at `timeSeconds` (any steadily advancing seconds
/// value; the app passes the wall clock). Computed from the time alone,
/// never accumulated. Under reduced motion the stage rests at zero.
public func burnInDrift(timeSeconds: Double, reducedMotion: Bool) -> StageOffset {
    if reducedMotion { return .zero }
    return StageOffset(
        x: driftRadiusPx * sin(2 * Double.pi * timeSeconds / driftPeriodXSeconds),
        y: driftRadiusPx * sin(2 * Double.pi * timeSeconds / driftPeriodYSeconds)
    )
}

/// The textures' time wraps every hour: the shaders take it as a float,
/// and a session left running for days would otherwise lose the grain's
/// fine steps to float precision.
public let textureTimeWrapSeconds: Double = 3_600

/// The textures' iTime for a monotonic `nowMs`: seconds, wrapped hourly,
/// and held at 0 under reduced motion (the grain freezes).
public func textureTimeSeconds(nowMs: Double, reducedMotion: Bool) -> Double {
    if reducedMotion { return 0 }
    let seconds = (nowMs / 1_000).truncatingRemainder(dividingBy: textureTimeWrapSeconds)
    return seconds < 0 ? seconds + textureTimeWrapSeconds : seconds
}

/// Under reduced motion the lamp does not breathe with the room: it is
/// held at this opening.
public let reducedMotionLamp: Double = 0.3

/// The current line's grounding shadow: the background colour at this
/// alpha, offset down, blurred. Only the line on stage has it — not the
/// context lines, the caption, or a line on its way out.
public let lineShadowAlpha: Double = 0.6
public let lineShadowDy: Double = 2
public let lineShadowBlur: Double = 3

/// The caption row (the idle caption, the artist row and the note of the
/// nameplate and the lyric sheet) is printed at this strength
/// (CAPTION_OPACITY in LyricStage.tsx).
public let captionOpacity: Double = 0.6
/// The idle caption's accent rule: 12x2, this far above its text
/// (CAPTION_RULE_* in LyricStage.tsx).
public let captionRuleWidth: Double = 12
public let captionRuleHeight: Double = 2
public let captionRuleGap: Double = 6

/// The recognition drop's dip as the textures take it: nothing under
/// reduced motion (the ground does not flash), otherwise `dip`.
public func textureDropAmount(dip: Double, reducedMotion: Bool) -> Double {
    reducedMotion ? 0 : dip
}

/// Whether the beat-head glow is drawn at all: never under reduced motion.
public func glowEnabled(reducedMotion: Bool) -> Bool {
    !reducedMotion
}
