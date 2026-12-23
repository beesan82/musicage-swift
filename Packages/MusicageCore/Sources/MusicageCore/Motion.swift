import Foundation

// Full port of src/typesetting/motion.ts (Expo repo, build 15c): all twelve
// entrances (the nine of 63e4e68 plus kakejiku / track-in / track-out), the
// exits derived from them and the two named exits (proof-delete,
// condense), all six holds (furin and the letter-spacing breath of
// breathe included), the beat's continuous pulse / phase derivation, the
// beat-head anticipation anchoring of drop / rise, and the recognition
// drop's beat-head landing. Names and constants are identical to the
// TypeScript. The line parts' geometry and timing are LineParts.swift.

public struct GlyphTransform: Equatable, Sendable {
    public var dx: Double
    public var dy: Double
    public var scale: Double
    public var opacity: Double
    public var rotateDeg: Double
    /// Horizontal squeeze on the screen's x axis, about the glyph's origin.
    /// Only the `condense` exit sets it (the block folding to its centre
    /// line); 1 otherwise.
    public var scaleX: Double

    public init(
        dx: Double = 0, dy: Double = 0, scale: Double = 1, opacity: Double = 1, rotateDeg: Double = 0,
        scaleX: Double = 1
    ) {
        self.dx = dx
        self.dy = dy
        self.scale = scale
        self.opacity = opacity
        self.rotateDeg = rotateDeg
        self.scaleX = scaleX
    }

    public static let identity = GlyphTransform()
}

public enum Entrance: String, CaseIterable, Sendable {
    case cut
    case drop
    case rise
    case scatter
    case trace
    case fade
    case print
    case gather
    case slide
    // Design spec §9.2 (build 15c): the hanging scroll let down over the
    // line, the letter-spacing closing in, the letter-spacing opening out.
    case kakejiku, unroll
    case underLift = "under-lift"
    case kanjiFirst = "kanji-first"
    case trackIn = "track-in"
    case trackOut = "track-out"
}

/// The exit is derived deterministically from how the line entered
/// (exitForEntrance in motion.ts).
public enum ExitKind: String, CaseIterable, Sendable {
    case fall
    case rise
    case scatter
    case trace
    case fade
    case cut
    case slide
}

/// How the line leaves (design spec §9.2, build 15c). `auto`: the exit
/// follows from the entrance. `proofDelete`: struck out glyph by glyph like
/// a proof correction. `condense`: folded into one vertical rule.
/// `toDot`: each glyph shrinks into an ink point at the centre of its cell
/// (the stage draws the points, LineParts.toDotOpacity).
public enum LineExit: String, CaseIterable, Sendable {
    case auto
    case proofDelete = "proof-delete"
    case condense
    case underSink = "under-sink"
    case keyLast = "key-last"
    case toDot = "to-dot"
}

public enum Hold: String, CaseIterable, Sendable {
    case still
    case pulse
    case drift
    case shake
    case breathe
    /// Design spec §9.2 (build 15c): the block hangs from a thread and
    /// sways like the paper strip of a wind chime (the stage swings the
    /// block; the glyphs themselves rest).
    case furin, notan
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
    public var bar: Int
    public var confidence: Double
    public var reducedMotion: Bool
    /// True while the beat calls the room silent: the beat-driven holds
    /// (pulse, shake, breathe) stand still; drift and furin go on.
    public var silent: Bool
    /// Deterministic per-line seed (line index + 1 on the stage).
    public var seed: Double
    /// Extra breathe phase for this glyph (the idle grid wave); 0 for line glyphs.
    public var phaseOffset: Double
    /// How long before its landing the entrance was confirmed (landsAtMs
    /// minus startedAtMs); 0 when the entrance is not anchored to a beat
    /// head. With a positive value, `elapsedMs` is measured from the landing.
    public var anticipationMs: Double
    /// True while this glyph's line is leaving.
    public var exiting: Bool
    /// How the line leaves; only read while `exiting`.
    public var exit: LineExit
    /// Exit length captured at handover so a new tempo cannot change an active exit.
    public var leavingMs: Double?
    /// Where the glyph starts a `track-in` / `track-out` entrance, px from
    /// home (LineParts.withLineParts). 0 otherwise.
    public var trackX: Double
    public var trackY: Double
    /// The glyph's displacement per 1em of extra letter-spacing, px: the
    /// letter-spacing breath of `breathe`. 0: the glyph only breathes in scale.
    public var emX: Double
    public var emY: Double
    /// From the glyph's origin to its block's centre x, px (`condense`).
    public var centerDx: Double
    public var leadingGlyph: Bool
    public var notanAtExitMs: Double?
    /// From the glyph's origin to the centre of its cell, px (`to-dot`: the
    /// glyph is carried there as it shrinks). 0 otherwise.
    public var dotDx: Double
    public var dotDy: Double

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
        bar: Int = 0,
        confidence: Double = 1,
        reducedMotion: Bool = false,
        silent: Bool = false,
        seed: Double = 0,
        phaseOffset: Double = 0,
        anticipationMs: Double = 0,
        exiting: Bool = false,
        exit: LineExit = .auto,
        leavingMs: Double? = nil,
        trackX: Double = 0,
        trackY: Double = 0,
        emX: Double = 0,
        emY: Double = 0,
        centerDx: Double = 0,
        leadingGlyph: Bool = false,
        notanAtExitMs: Double? = nil,
        dotDx: Double = 0,
        dotDy: Double = 0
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
        self.bar = bar
        self.confidence = confidence
        self.reducedMotion = reducedMotion
        self.silent = silent
        self.seed = seed
        self.phaseOffset = phaseOffset
        self.anticipationMs = anticipationMs
        self.exiting = exiting
        self.exit = exit
        self.leavingMs = leavingMs
        self.trackX = trackX
        self.trackY = trackY
        self.emX = emX
        self.emY = emY
        self.centerDx = centerDx
        self.leadingGlyph = leadingGlyph
        self.notanAtExitMs = notanAtExitMs
        self.dotDx = dotDx
        self.dotDy = dotDy
    }
}

public enum Motion {
    public static let tempoFeelFactor: [String: Double] = [
        "still": 0.5, "sway": 1.0, "march": 1.3, "drive": 1.6,
    ]

    public static func entranceDurationMsBase(_ entrance: Entrance) -> Double {
        switch entrance {
        case .cut: return 0
        case .drop: return 420
        case .rise: return 420
        case .scatter: return 600
        case .trace: return 500
        case .fade: return 300
        case .print: return 160
        case .gather: return 700
        case .slide: return 360
        // Design spec §9.2 (build 15c). kakejiku: the rod's roll down the
        // block (two beats at most on a grid, see entranceDurationMs); the
        // tracking entrances: the whole line at once.
        case .kakejiku, .unroll: return 800
        case .underLift: return 600
        case .kanjiFirst: return kanjiFirstDelayMs + kanjiFirstRampMs
        case .trackIn: return 600
        case .trackOut: return 500
        }
    }

    static let kanjiFirstDelayMs: Double = 180
    static let kanjiFirstRampMs: Double = 300

    public static func leadsKanjiFirst(_ scalar: Unicode.Scalar) -> Bool {
        glyphKind(scalar) == .kanji || (0x30...0x39).contains(scalar.value) || (0xFF10...0xFF19).contains(scalar.value)
    }

    static let scatterStaggerMs: Double = 40
    static let traceStaggerMs: Double = 60
    static let traceRampMs: Double = 120
    static let printStaggerMs: Double = 70
    static let printSpreadMaxMs: Double = 900
    static let printPress: Double = 0.12
    static let gatherDistance: Double = 90
    static let slideStaggerMs: Double = 30
    static let slideSpreadMaxMs: Double = 600
    static let slideDistance: Double = 56
    static let slideExitDistance: Double = 48
    /// track-out has no fade of its own in the spec: the closed-up line inks
    /// in over this long.
    static let trackOutInkMs: Double = 200
    /// kakejiku: on a beat grid the rod is down within this many beats.
    static let kakejikuMaxBeats: Double = 2
    /// breathe (design spec §9.2 item 3): the scale breathes within ±1.5%
    /// and the letter-spacing within ±4% of the advance, in the same phase.
    /// Neither amplitude listens to the room. Off the grid the cycle is a
    /// fixed 4 s.
    static let breatheScale: Double = 0.015
    static let breatheFreePeriodMs: Double = 4000
    static let scatterWideGlyphCount = 8
    static let exitTraceStaggerMs: Double = 45
    static let exitTraceRampMs: Double = 110
    /// proof-delete and condense run this long without a beat grid.
    public static let partExitMs: Double = 480
    static let pulseDecayMs: Double = 120
    static let anticipationStart: Double = 0.85
    static let anticipationDepth: Double = 0.02
    /// The spring's argument at which it first reaches 1.
    static let landingSpringU = Double.pi / 18
    /// How far the glyph crouches at the middle of the anticipation window.
    static let landingCrouch: Double = 0.08
    /// The longest the recognition drop waits for a beat head.
    public static let dropMaxWaitMs: Double = 1_000

    static func cappedStagger(step: Double, spreadMax: Double, glyphIndex: Int, glyphCount: Int) -> Double {
        let last = glyphCount > 1 ? Double(glyphCount - 1) : 1
        let each = step * last > spreadMax ? spreadMax / last : step
        return each * Double(glyphIndex)
    }

    /// How long glyph `glyphIndex` waits before its entrance starts. Scatter
    /// rides the beat grid when there is one (sixteenth-note delays spread
    /// over one beat, two for wide lines).
    static func staggerMs(_ entrance: Entrance, glyphIndex: Int, glyphCount: Int, periodMs: Double) -> Double {
        switch entrance {
        case .scatter:
            if periodMs > 0 && glyphCount > 0 {
                let beats = glyphCount > scatterWideGlyphCount ? 2.0 : 1.0
                let raw = (Double(glyphIndex) / Double(glyphCount)) * beats * periodMs
                let sixteenth = periodMs / 4
                return (raw / sixteenth).rounded() * sixteenth
            }
            return scatterStaggerMs * Double(glyphIndex)
        case .trace:
            return traceStaggerMs * Double(glyphIndex)
        case .print:
            return cappedStagger(step: printStaggerMs, spreadMax: printSpreadMaxMs, glyphIndex: glyphIndex, glyphCount: glyphCount)
        case .slide:
            return cappedStagger(step: slideStaggerMs, spreadMax: slideSpreadMaxMs, glyphIndex: glyphIndex, glyphCount: glyphCount)
        case .cut, .drop, .rise, .fade, .gather, .kakejiku, .unroll, .underLift, .kanjiFirst, .trackIn, .trackOut:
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

    /// Deterministic hash to [-1, 1] (hashSigned in motion.ts).
    static func hashSigned(_ a: Double, _ b: Double) -> Double {
        let x = sin(a * 12.9898 + b * 78.233) * 43758.5453
        return (x - floor(x)) * 2 - 1
    }

    static func clamp01(_ v: Double) -> Double {
        v < 0 ? 0 : (v > 1 ? 1 : v)
    }

    public static func exitForEntrance(_ entrance: Entrance) -> ExitKind {
        switch entrance {
        case .drop: return .fall
        case .rise: return .rise
        case .scatter, .gather: return .scatter
        case .trace, .print: return .trace
        // The build 15c entrances have no exit of their own to mirror: the
        // line fades unless its direction names an exit.
        case .fade, .kakejiku, .unroll, .underLift, .kanjiFirst, .trackIn, .trackOut: return .fade
        case .cut: return .cut
        case .slide: return .slide
        }
    }

    /// How long an exit runs. Exits converge within one beat when a beat
    /// grid exists (the natural duration is capped at the period). A named
    /// exit (proof-delete, condense) runs whatever the entrance was, a
    /// `cut` line's too.
    public static func exitDurationMs(
        _ entrance: Entrance, glyphCount: Int, periodMs: Double, exit: LineExit = .auto
    ) -> Double {
        if exit != .auto {
            return periodMs > 0 && periodMs < partExitMs ? periodMs : partExitMs
        }
        let natural: Double
        switch exitForEntrance(entrance) {
        case .cut:
            return 0
        case .fall, .rise, .slide:
            natural = 320
        case .scatter:
            natural = 420
        case .fade:
            natural = 300
        case .trace:
            let last = glyphCount > 0 ? glyphCount - 1 : 0
            natural = exitTraceRampMs + exitTraceStaggerMs * Double(last)
        }
        return periodMs > 0 ? min(natural, periodMs) : natural
    }

    /// The display-time check from Expo's fitGuard: give up a named exit
    /// first, then use a whole-line fade or cut if the motion still runs long.
    ///
    /// `charCount` is the trimmed line's code points, internal spaces
    /// included (fitGuard's `ctx.chars.length`): a `to-dot` line longer than
    /// TO_DOT_MAX_LENGTH leaves by `auto`. Without it that check is skipped.
    public static func fittedDirection(
        _ direction: LineDirection, glyphCount: Int, periodMs: Double, displayMs: Double?,
        charCount: Int? = nil
    ) -> LineDirection {
        var fitted = direction
        if fitted.exit == .proofDelete && periodMs > 0 && periodMs < 400 && glyphCount > 10 {
            fitted.exit = .auto
        }
        if fitted.exit == .toDot, let charCount, charCount > toDotMaxLength {
            fitted.exit = .auto
        }
        if fitted.entrance == .underLift && fitted.ornament != .none { fitted.entrance = .fade }
        guard let displayMs else { return fitted }
        let limit = 0.92 * max(0, displayMs)
        func overBudget() -> Bool {
            let enter = entranceDurationMs(fitted.entrance, glyphCount: glyphCount, periodMs: periodMs)
            let exit = exitDurationMs(fitted.entrance, glyphCount: glyphCount, periodMs: periodMs, exit: fitted.exit)
            return enter + exit > limit
        }
        if fitted.exit != .auto && overBudget() { fitted.exit = .auto }
        if fitted.entrance != .fade && fitted.entrance != .cut && overBudget() { fitted.entrance = .fade }
        if fitted.entrance != .cut && overBudget() { fitted.entrance = .cut }
        return fitted
    }

    /// When the recognition drop lands: the first beat head at or after the
    /// fire time. Without a grid, with low confidence, or when the head is
    /// further than dropMaxWaitMs away, the drop lands at once.
    public static func dropHeadMs(fireAtMs: Double, nextBeatAtMs: Double, periodMs: Double, confidence: Double) -> Double {
        if nextBeatAtMs <= 0 || periodMs <= 0 || confidence < 0.5 { return fireAtMs }
        var head = nextBeatAtMs
        if head < fireAtMs { head += ceil((fireAtMs - head) / periodMs) * periodMs }
        return head - fireAtMs > dropMaxWaitMs ? fireAtMs : head
    }

    /// The transform of a leaving glyph; `input.elapsedMs` is the time since
    /// the exit began. A negative elapsed holds the glyph exactly in place.
    static func exitTransform(_ input: MotionInput) -> GlyphTransform {
        if input.elapsedMs < 0 { return .identity }
        let exit = input.exit
        let duration = input.leavingMs ?? exitDurationMs(
            input.entrance, glyphCount: input.glyphCount, periodMs: input.periodMs, exit: exit
        )
        if duration <= 0 { return GlyphTransform(opacity: 0) }
        if exit == .proofDelete {
            // Struck out from the head of the line: the glyph stays put and
            // fades under its slash (the stage draws the slashes on the
            // same timing).
            return GlyphTransform(opacity: LineParts.proofGlyphOpacity(
                elapsedMs: input.elapsedMs, order: input.glyphIndex,
                glyphCount: input.glyphCount, durationMs: duration
            ))
        }
        if exit == .condense {
            // Folded to the block's centre line: squeezed across, thinning
            // out. The squeeze is about the glyph's own origin, so the
            // origin is carried toward the centre line by the same factor.
            let scaleX = LineParts.condenseScaleX(elapsedMs: input.elapsedMs, durationMs: duration)
            return GlyphTransform(
                dx: input.centerDx * (1 - scaleX) + 0,
                opacity: LineParts.condenseGlyphOpacity(elapsedMs: input.elapsedMs, durationMs: duration),
                scaleX: scaleX
            )
        }
        let p = clamp01(input.elapsedMs / duration)
        if exit == .underSink { return GlyphTransform(opacity: p < 1 ? 1 : 0) }
        if exit == .keyLast {
            return GlyphTransform(opacity: 1 - clamp01(2 * p - (input.emphasized ? 1 : 0)))
        }
        if exit == .toDot {
            // Gone by the last quarter, where only the ink point is left.
            let shrink = clamp01(p / 0.75)
            return GlyphTransform(
                dx: input.dotDx * shrink, dy: input.dotDy * shrink,
                scale: 1 - shrink, opacity: 1 - shrink
            )
        }
        switch exitForEntrance(input.entrance) {
        case .fall:
            return GlyphTransform(dy: 60 * p * p, opacity: 1 - p)
        case .rise:
            return GlyphTransform(dy: -48 * p, opacity: 1 - p)
        case .slide:
            return GlyphTransform(dx: slideExitDistance * p * p, opacity: 1 - p)
        case .scatter:
            return GlyphTransform(
                dx: 44 * hashSigned(input.seed, Double(input.glyphIndex * 3 + 1)) * p,
                dy: 44 * hashSigned(input.seed, Double(input.glyphIndex * 3 + 2)) * p,
                scale: 1,
                opacity: 1 - p,
                rotateDeg: 14 * hashSigned(input.seed, Double(input.glyphIndex * 3 + 3)) * p
            )
        case .trace:
            // Erased from the tail: the last glyph starts first.
            let delay = exitTraceStaggerMs * Double(input.glyphCount - 1 - input.glyphIndex)
            let local = clamp01((input.elapsedMs - delay) / exitTraceRampMs)
            return GlyphTransform(opacity: 1 - local)
        case .fade, .cut:
            return GlyphTransform(opacity: 1 - p)
        }
    }

    /// How long an entrance runs for the whole line: the duration plus the
    /// last glyph's stagger. kakejiku: the rod's fixed roll, or two beats
    /// when that is shorter.
    public static func entranceDurationMs(_ entrance: Entrance, glyphCount: Int, periodMs: Double = 0) -> Double {
        if entrance == .kakejiku || entrance == .unroll {
            let natural = entranceDurationMsBase(.kakejiku)
            let cap = kakejikuMaxBeats * periodMs
            return periodMs > 0 && cap < natural ? cap : natural
        }
        let last = glyphCount > 0 ? glyphCount - 1 : 0
        return entranceDurationMsBase(entrance) + staggerMs(entrance, glyphIndex: last, glyphCount: glyphCount, periodMs: periodMs)
    }

    public static func entranceDone(_ entrance: Entrance, glyphCount: Int, elapsedMs: Double, periodMs: Double = 0) -> Bool {
        elapsedMs >= entranceDurationMs(entrance, glyphCount: glyphCount, periodMs: periodMs)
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

    /// Pull-back before the beat lands: 0 until 85% of the phase, a half-sine to 1 and back.
    static func anticipation(_ phase: Double) -> Double {
        if phase <= anticipationStart { return 0 }
        return sin(((phase - anticipationStart) / (1 - anticipationStart)) * Double.pi)
    }

    private static func notanOpacity(_ elapsedMs: Double, glyphIndex: Int, glyphCount: Int) -> Double {
        let position = Double(glyphIndex) / Double(max(2, glyphCount - 1))
        let cycle = max(0, elapsedMs) / 6000 - position
        return 1 - 0.09 * (1 - cos(2 * Double.pi * cycle))
    }

    public static func glyphTransform(_ input: MotionInput) -> GlyphTransform {
        var dx: Double = 0
        var dy: Double = 0
        var scale: Double = 1
        var opacity: Double = 1
        var rotateDeg: Double = 0
        if input.reducedMotion {
            // A leaving glyph under reduced motion is simply gone.
            return GlyphTransform(dx: dx, dy: dy, scale: scale, opacity: input.exiting ? 0 : 1, rotateDeg: rotateDeg)
        }
        if input.exiting {
            var leaving = exitTransform(input)
            if let frozen = input.notanAtExitMs {
                leaving.opacity *= notanOpacity(frozen, glyphIndex: input.glyphIndex, glyphCount: input.glyphCount)
            }
            return leaving
        }

        let entrance = input.entrance
        let elapsedMs = input.elapsedMs
        let glyphIndex = input.glyphIndex
        switch entrance {
        case .drop, .rise:
            let duration = entranceDurationMsBase(entrance)
            var s: Double
            if input.anticipationMs > 0 {
                // Anchored to a beat head: the spring is re-parameterised so
                // the glyph crosses home exactly at the landing (elapsed 0).
                if elapsedMs < 0 {
                    let a = clamp01(1 + elapsedMs / input.anticipationMs)
                    s = spring(landingSpringU * a)
                    scale = 1 - landingCrouch * sin(Double.pi * a)
                } else {
                    s = spring(landingSpringU + (1 - landingSpringU) * (elapsedMs / duration))
                }
            } else {
                s = spring(elapsedMs / duration)
            }
            dy = (entrance == .drop ? -40 : 24) * (1 - s)
            opacity = clamp01(s)
        case .kanjiFirst:
            let delay = input.leadingGlyph ? 0 : kanjiFirstDelayMs
            let local = clamp01((elapsedMs - delay) / kanjiFirstRampMs)
            dy = (input.leadingGlyph ? -24 : 2) * (1 - easeOut(local))
            opacity = local
        case .scatter:
            let delay = staggerMs(entrance, glyphIndex: glyphIndex, glyphCount: input.glyphCount, periodMs: input.periodMs)
            let s = spring((elapsedMs - delay) / entranceDurationMsBase(.scatter))
            let r = 1 - s
            dx = 30 * hashSigned(input.seed, Double(glyphIndex * 3 + 1)) * r
            dy = 30 * hashSigned(input.seed, Double(glyphIndex * 3 + 2)) * r
            rotateDeg = 12 * hashSigned(input.seed, Double(glyphIndex * 3 + 3)) * r
            opacity = clamp01(s)
        case .trace:
            let delay = staggerMs(entrance, glyphIndex: glyphIndex, glyphCount: input.glyphCount, periodMs: input.periodMs)
            opacity = clamp01((elapsedMs - delay) / traceRampMs)
        case .fade:
            opacity = clamp01(elapsedMs / entranceDurationMsBase(.fade))
        case .print:
            let delay = staggerMs(entrance, glyphIndex: glyphIndex, glyphCount: input.glyphCount, periodMs: input.periodMs)
            let local = clamp01((elapsedMs - delay) / entranceDurationMsBase(.print))
            scale = 1 + printPress * (1 - easeOut(local))
            opacity = local
        case .gather:
            // All at once, each glyph from its own direction, on the same spring.
            let s = spring(elapsedMs / entranceDurationMsBase(.gather))
            let r = 1 - s
            let angle = Double.pi * hashSigned(input.seed, Double(glyphIndex * 5 + 4))
            dx = gatherDistance * cos(angle) * r
            dy = gatherDistance * sin(angle) * r
            opacity = clamp01(s)
        case .slide:
            let delay = staggerMs(entrance, glyphIndex: glyphIndex, glyphCount: input.glyphCount, periodMs: input.periodMs)
            let e = easeOut(clamp01((elapsedMs - delay) / entranceDurationMsBase(.slide)))
            dx = -slideDistance * (1 - e)
            opacity = e
        case .trackIn, .trackOut:
            // The letter-spacing comes home, every glyph at once and none
            // changing size: track-in closes from wide open as it inks in,
            // track-out opens from just short of touching.
            let e = easeOut(clamp01(elapsedMs / entranceDurationMsBase(entrance)))
            dx = input.trackX * (1 - e)
            dy = input.trackY * (1 - e)
            opacity = entrance == .trackIn ? e : clamp01(elapsedMs / trackOutInkMs)
        case .kakejiku, .unroll, .underLift, .cut:
            // kakejiku: the glyphs neither move nor fade; the stage reveals
            // them under the rod with a clip.
            break
        }

        if input.hold == .notan {
            opacity *= notanOpacity(elapsedMs, glyphIndex: glyphIndex, glyphCount: input.glyphCount)
        } else if input.hold != .still,
           entranceDone(entrance, glyphCount: input.glyphCount, elapsedMs: elapsedMs, periodMs: input.periodMs) {
            // Never look synced on a guess: everything the beat drives is
            // quartered while the engine's confidence is low.
            let damp = input.confidence < 0.5 ? 0.25 : 1
            let phase = derivePhase(timeMs: input.timeMs, nextBeatAtMs: input.nextBeatAtMs, periodMs: input.periodMs)
            let hold = input.hold
            if input.silent && hold != .drift && hold != .furin {
                // A silent room: the beat-driven holds rest at identity.
            } else if hold == .pulse {
                // The character wave: the pulse travels across the line over one beat.
                let waveDelay = input.periodMs > 0 && input.glyphCount > 0
                    ? (Double(glyphIndex) / Double(input.glyphCount)) * input.periodMs
                    : 0
                let pulse = derivePulse(timeMs: input.timeMs - waveDelay, lastOnsetAtMs: input.lastOnsetAtMs)
                let amplitude = (0.06 + 0.06 * input.low) * input.feel * (input.emphasized ? 1.6 : 1)
                scale = 1 + amplitude * pulse * damp - anticipationDepth * anticipation(phase) * damp
            } else if hold == .shake {
                let pulse = derivePulse(timeMs: input.timeMs, lastOnsetAtMs: input.lastOnsetAtMs)
                if pulse > 0.5 {
                    let step = input.periodMs > 0
                        ? floor(input.timeMs / input.periodMs) * 16 + floor(phase * 16)
                        : floor(elapsedMs / 60)
                    let k = input.seed + Double(glyphIndex) * 7.31
                    dx = 1.5 * hashSigned(k, step) * damp
                    dy = 1.5 * hashSigned(k + 0.5, step + 101) * damp
                }
            } else if hold == .breathe {
                // Two bars a breath on a grid the engine trusts; a fixed 4 s
                // otherwise (a wall-clock breath claims nothing about the
                // beat, so it is not damped). The scale and the
                // letter-spacing breathe in the same phase.
                let onGrid = input.periodMs > 0 && input.nextBeatAtMs > 0 && input.confidence >= 0.5
                let cycle = (onGrid
                    ? (Double(input.bar % 2) + phase) / 2
                    : input.timeMs / breatheFreePeriodMs) + input.phaseOffset
                let wave = sin(2 * Double.pi * cycle)
                scale = 1 + breatheScale * wave
                dx = input.emX * LineParts.breatheTrackingEm * wave
                dy = input.emY * LineParts.breatheTrackingEm * wave
            } else if hold == .furin {
                // The stage sways the whole block about its pivot; the
                // glyphs themselves rest.
            } else if hold == .drift {
                let amplitude = 2 + 4 * input.low
                dx = amplitude * sin(elapsedMs / 1300 + Double(glyphIndex) * 1.7 + input.seed)
                dy = amplitude * sin(elapsedMs / 1700 + Double(glyphIndex) * 2.3 + input.seed * 0.5 + 1)
            }
        }

        // `+ 0` normalises -0 to 0.
        return GlyphTransform(dx: dx + 0, dy: dy + 0, scale: scale, opacity: opacity, rotateDeg: rotateDeg + 0)
    }
}
