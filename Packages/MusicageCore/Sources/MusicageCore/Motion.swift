import Foundation

// Subset port of src/typesetting/motion.ts (Expo repo, commit 63e4e68):
// the `cut` / `fade` / `print` / `drop` / `rise` / `slide` entrances, the
// exits derived from them, and the `still` / `pulse` holds. Names and
// constants are kept identical to the TypeScript so the full port can grow
// from this file.
// Not ported yet: scatter, trace, gather, the other holds (shake, breathe,
// drift), reduced motion and beat anticipation anchoring (the drop / rise
// spring is ported without its anticipationMs re-parameterisation, which
// only matters when an entrance is anchored to a beat head).

public struct GlyphTransform: Equatable, Sendable {
    public var dx: Double
    public var dy: Double
    public var scale: Double
    public var opacity: Double
    public var rotateDeg: Double

    public init(dx: Double = 0, dy: Double = 0, scale: Double = 1, opacity: Double = 1, rotateDeg: Double = 0) {
        self.dx = dx
        self.dy = dy
        self.scale = scale
        self.opacity = opacity
        self.rotateDeg = rotateDeg
    }

    public static let identity = GlyphTransform()
}

public enum Entrance: String, CaseIterable, Sendable {
    case cut
    case fade
    case print
    case drop
    case rise
    case slide
}

/// The exit is derived deterministically from how the line entered
/// (exitForEntrance in motion.ts): a line that dropped in falls away, one
/// that rose leaves upward, a printed line is erased from the tail like
/// trace, and one that slid in slides on out to the right.
public enum ExitKind: String, CaseIterable, Sendable {
    case fall
    case rise
    case trace
    case fade
    case cut
    case slide
}

public enum Hold: String, CaseIterable, Sendable {
    case still
    case pulse
}

public struct MotionInput: Sendable {
    public var entrance: Entrance
    public var hold: Hold
    public var elapsedMs: Double
    public var glyphIndex: Int
    public var glyphCount: Int
    public var emphasized: Bool
    /// Stage clock "now", on the same basis as `lastOnsetAtMs` / `nextBeatAtMs`.
    public var timeMs: Double
    /// When the beat last jumped; <= 0 if none yet.
    public var lastOnsetAtMs: Double
    /// Predicted next beat head; <= 0 while there is no grid.
    public var nextBeatAtMs: Double
    /// Beat period in ms; <= 0 while there is no grid.
    public var periodMs: Double
    /// Smoothed low-band envelope, 0...1.
    public var low: Double
    /// TEMPO_FEEL_FACTOR of the song.
    public var feel: Double
    public var confidence: Double
    public var silent: Bool
    /// Deterministic per-line seed (scatter/gather directions in the full
    /// port; carried for parity with the TypeScript input).
    public var seed: Double
    /// True while this glyph's line is leaving: `elapsedMs` is then the time
    /// since the exit began and the transform is the exit derived from
    /// `entrance`.
    public var exiting: Bool

    public init(
        entrance: Entrance = .cut,
        hold: Hold = .still,
        elapsedMs: Double = 0,
        glyphIndex: Int = 0,
        glyphCount: Int = 5,
        emphasized: Bool = false,
        timeMs: Double = 0,
        lastOnsetAtMs: Double = 0,
        nextBeatAtMs: Double = 0,
        periodMs: Double = 0,
        low: Double = 0,
        feel: Double = 1,
        confidence: Double = 1,
        silent: Bool = false,
        seed: Double = 0,
        exiting: Bool = false
    ) {
        self.entrance = entrance
        self.hold = hold
        self.elapsedMs = elapsedMs
        self.glyphIndex = glyphIndex
        self.glyphCount = glyphCount
        self.emphasized = emphasized
        self.timeMs = timeMs
        self.lastOnsetAtMs = lastOnsetAtMs
        self.nextBeatAtMs = nextBeatAtMs
        self.periodMs = periodMs
        self.low = low
        self.feel = feel
        self.confidence = confidence
        self.silent = silent
        self.seed = seed
        self.exiting = exiting
    }
}

public enum Motion {
    public static let tempoFeelFactor: [String: Double] = [
        "still": 0.5, "sway": 1.0, "march": 1.3, "drive": 1.6,
    ]

    public static func entranceDurationMsBase(_ entrance: Entrance) -> Double {
        switch entrance {
        case .cut: return 0
        case .fade: return 300
        case .print: return 160
        case .drop: return 420
        case .rise: return 420
        case .slide: return 360
        }
    }

    static let printStaggerMs: Double = 70
    static let printSpreadMaxMs: Double = 900
    static let printPress: Double = 0.12
    static let slideStaggerMs: Double = 30
    static let slideSpreadMaxMs: Double = 600
    static let slideDistance: Double = 56
    static let slideExitDistance: Double = 48
    static let exitTraceStaggerMs: Double = 45
    static let exitTraceRampMs: Double = 110
    static let pulseDecayMs: Double = 120
    static let anticipationStart: Double = 0.85
    static let anticipationDepth: Double = 0.02

    static func cappedStagger(step: Double, spreadMax: Double, glyphIndex: Int, glyphCount: Int) -> Double {
        let last = glyphCount > 1 ? Double(glyphCount - 1) : 1
        let each = step * last > spreadMax ? spreadMax / last : step
        return each * Double(glyphIndex)
    }

    static func staggerMs(_ entrance: Entrance, glyphIndex: Int, glyphCount: Int) -> Double {
        switch entrance {
        case .print:
            return cappedStagger(step: printStaggerMs, spreadMax: printSpreadMaxMs, glyphIndex: glyphIndex, glyphCount: glyphCount)
        case .slide:
            return cappedStagger(step: slideStaggerMs, spreadMax: slideSpreadMaxMs, glyphIndex: glyphIndex, glyphCount: glyphCount)
        case .cut, .fade, .drop, .rise:
            return 0
        }
    }

    static func easeOut(_ t: Double) -> Double {
        let r = 1 - t
        return 1 - r * r * r
    }

    /// Damped spring 1 - e^(-6t)cos(9t); exactly 1 once t >= 1 so the glyph settles on identity.
    static func spring(_ t: Double) -> Double {
        if t <= 0 { return 0 }
        if t >= 1 { return 1 }
        return 1 - exp(-6 * t) * cos(9 * t)
    }

    public static func exitForEntrance(_ entrance: Entrance) -> ExitKind {
        switch entrance {
        case .drop: return .fall
        case .rise: return .rise
        case .print: return .trace
        case .fade: return .fade
        case .cut: return .cut
        case .slide: return .slide
        }
    }

    /// How long an exit runs. As in motion.ts, exits converge within one
    /// beat when a beat grid exists (the natural duration is capped at the
    /// period).
    public static func exitDurationMs(_ entrance: Entrance, glyphCount: Int, periodMs: Double) -> Double {
        let natural: Double
        switch exitForEntrance(entrance) {
        case .cut:
            return 0
        case .fall, .rise, .slide:
            natural = 320
        case .fade:
            natural = 300
        case .trace:
            let last = glyphCount > 0 ? glyphCount - 1 : 0
            natural = exitTraceRampMs + exitTraceStaggerMs * Double(last)
        }
        return periodMs > 0 ? min(natural, periodMs) : natural
    }

    /// The transform of a leaving glyph; `input.elapsedMs` is the time since
    /// the exit began. A negative elapsed holds the glyph exactly in place.
    static func exitTransform(_ input: MotionInput) -> GlyphTransform {
        if input.elapsedMs < 0 { return .identity }
        let duration = exitDurationMs(input.entrance, glyphCount: input.glyphCount, periodMs: input.periodMs)
        if duration <= 0 { return GlyphTransform(opacity: 0) }
        let p = clamp01(input.elapsedMs / duration)
        switch exitForEntrance(input.entrance) {
        case .fall:
            return GlyphTransform(dy: 60 * p * p, opacity: 1 - p)
        case .rise:
            return GlyphTransform(dy: -48 * p, opacity: 1 - p)
        case .slide:
            return GlyphTransform(dx: slideExitDistance * p * p, opacity: 1 - p)
        case .trace:
            // Erased from the tail: the last glyph starts first.
            let delay = exitTraceStaggerMs * Double(input.glyphCount - 1 - input.glyphIndex)
            let local = clamp01((input.elapsedMs - delay) / exitTraceRampMs)
            return GlyphTransform(opacity: 1 - local)
        case .fade, .cut:
            return GlyphTransform(opacity: 1 - p)
        }
    }

    static func clamp01(_ v: Double) -> Double {
        v < 0 ? 0 : (v > 1 ? 1 : v)
    }

    public static func entranceDurationMs(_ entrance: Entrance, glyphCount: Int) -> Double {
        let last = glyphCount > 0 ? glyphCount - 1 : 0
        return entranceDurationMsBase(entrance) + staggerMs(entrance, glyphIndex: last, glyphCount: glyphCount)
    }

    public static func entranceDone(_ entrance: Entrance, glyphCount: Int, elapsedMs: Double) -> Bool {
        elapsedMs >= entranceDurationMs(entrance, glyphCount: glyphCount)
    }

    /// 1 at the onset, decaying with a 120 ms time constant; 0 before it or without one.
    public static func derivePulse(timeMs: Double, lastOnsetAtMs: Double) -> Double {
        if lastOnsetAtMs <= 0 || timeMs < lastOnsetAtMs { return 0 }
        return exp(-(timeMs - lastOnsetAtMs) / pulseDecayMs)
    }

    /// Position inside the current beat, 0 at a head, approaching 1 at the next.
    public static func derivePhase(timeMs: Double, nextBeatAtMs: Double, periodMs: Double) -> Double {
        if nextBeatAtMs <= 0 || periodMs <= 0 { return 0 }
        let remaining = (nextBeatAtMs - timeMs) / periodMs
        let frac = remaining - floor(remaining)
        return frac == 0 ? 0 : 1 - frac
    }

    static func anticipation(_ phase: Double) -> Double {
        if phase <= anticipationStart { return 0 }
        return sin(((phase - anticipationStart) / (1 - anticipationStart)) * Double.pi)
    }

    public static func glyphTransform(_ input: MotionInput) -> GlyphTransform {
        if input.exiting {
            return exitTransform(input)
        }

        var dx: Double = 0
        var dy: Double = 0
        var scale: Double = 1
        var opacity: Double = 1
        let elapsedMs = input.elapsedMs

        switch input.entrance {
        case .cut:
            break
        case .fade:
            opacity = clamp01(elapsedMs / entranceDurationMsBase(.fade))
        case .print:
            let delay = staggerMs(.print, glyphIndex: input.glyphIndex, glyphCount: input.glyphCount)
            let local = clamp01((elapsedMs - delay) / entranceDurationMsBase(.print))
            scale = 1 + printPress * (1 - easeOut(local))
            opacity = local
        case .drop, .rise:
            // The spring without its beat-head anchoring (anticipationMs in
            // motion.ts): the glyph crosses home over the plain duration.
            let s = spring(elapsedMs / entranceDurationMsBase(input.entrance))
            dy = (input.entrance == .drop ? -40 : 24) * (1 - s)
            opacity = clamp01(s)
        case .slide:
            let delay = staggerMs(.slide, glyphIndex: input.glyphIndex, glyphCount: input.glyphCount)
            let e = easeOut(clamp01((elapsedMs - delay) / entranceDurationMsBase(.slide)))
            dx = -slideDistance * (1 - e)
            opacity = e
        }

        if input.hold != .still, entranceDone(input.entrance, glyphCount: input.glyphCount, elapsedMs: elapsedMs) {
            let damp = input.confidence < 0.5 ? 0.25 : 1
            let phase = derivePhase(timeMs: input.timeMs, nextBeatAtMs: input.nextBeatAtMs, periodMs: input.periodMs)
            if input.silent {
                // A silent room: the beat-driven holds rest at identity.
            } else if input.hold == .pulse {
                let waveDelay = input.periodMs > 0 && input.glyphCount > 0
                    ? (Double(input.glyphIndex) / Double(input.glyphCount)) * input.periodMs
                    : 0
                let pulse = derivePulse(timeMs: input.timeMs - waveDelay, lastOnsetAtMs: input.lastOnsetAtMs)
                let amplitude = (0.06 + 0.06 * input.low) * input.feel * (input.emphasized ? 1.6 : 1)
                scale = 1 + amplitude * pulse * damp - anticipationDepth * anticipation(phase) * damp
            }
        }

        return GlyphTransform(dx: dx, dy: dy, scale: scale, opacity: opacity, rotateDeg: 0)
    }
}
