import Foundation

// Subset port of src/typesetting/motion.ts (Expo repo, commit 63e4e68):
// the `print` and `fade` entrances and the `still` / `pulse` holds only, which
// is what the phase-1 spike animates. Names and constants are kept identical
// to the TypeScript so the full port can grow from this file.
// Not ported yet: drop, rise, scatter, trace, gather, slide, the other holds
// (shake, breathe, drift), exits, reduced motion and beat anticipation anchoring.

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
        silent: Bool = false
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
        }
    }

    static let printStaggerMs: Double = 70
    static let printSpreadMaxMs: Double = 900
    static let printPress: Double = 0.12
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
        case .cut, .fade:
            return 0
        }
    }

    static func easeOut(_ t: Double) -> Double {
        let r = 1 - t
        return 1 - r * r * r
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

        return GlyphTransform(dx: 0, dy: 0, scale: scale, opacity: opacity, rotateDeg: 0)
    }
}
