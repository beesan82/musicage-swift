import Foundation

// Port of src/visualizer/patterns/ring.ts (Expo repo, build 15b step 2,
// 35e31dd / 2b9a2cb): `ring` 円環スペクトラム (design spec §9.1, back
// pattern). RING_RULES short rules stand on a circle about the middle of
// the print area, pointing outward (the inside is left to the line on
// stage). The foot of the circle listens to the low band and its top to the
// high band, the two sides alike: the left half is the right half mirrored.
// A rule's length follows its band (the band meter's blend and its uneven
// printed profile), and on a beat the circle breathes out by at most
// RING_BREATH of its radius. Nothing flashes: the beat is in the radius
// only.
//
// Not ported (build 15d-3): a surge's reach widening the breath and the
// kime breath. Without them the breath stays within 0..1, as in 15b.

public enum RingConstants {
    /// RING_RULES: rules on the circle: half on each side.
    public static let rules = 64
    /// RING_RADIUS: the circle's radius, as a share of the print area's
    /// shorter side.
    public static let radius: Double = 0.34
    /// RING_REACH: a rule's length at full band and full shape, as a share
    /// of the same side.
    public static let reach: Double = 0.13
    /// RING_BASE: a rule's length with no sound, px: the ring stays a
    /// printed dial in silence.
    public static let base: Double = 3
    /// RING_BREATH: the most a beat widens the radius (§9.1: within 2 %).
    public static let breath: Double = 0.02
    /// RING_BREATH_CONFIDENCE: the beat confidence at which the breath is
    /// whole; under it the breath is weaker in proportion.
    public static let breathConfidence: Double = 0.5
    /// RING_TAU_MS: the rules follow their bands with this time constant.
    public static let tauMs: Double = 120
    public static let stroke: Double = 1.5
    /// RING_OPACITY: the rules' opacity (the back patterns' cap). It never
    /// moves.
    public static let opacity: Double = VizDiscipline.backOpacityMax
    /// On the nameplate: thicker rules at the nameplate's back cap.
    public static let plateStroke: Double = 2
    public static let plateOpacity: Double = VizDiscipline.plateBackOpacityMax
}

/// How a line pattern is drawn at a presence: its stroke and opacity.
/// (RingLook / TatewakuLook.)
public struct LineLook: Equatable, Sendable {
    public var stroke: Double
    public var opacity: Double

    public init(stroke: Double, opacity: Double) {
        self.stroke = stroke
        self.opacity = opacity
    }
}

public func ringLook(_ presence: VisualizerPresence = .standard) -> LineLook {
    presence == .plate
        ? LineLook(stroke: RingConstants.plateStroke, opacity: RingConstants.plateOpacity)
        : LineLook(stroke: RingConstants.stroke, opacity: RingConstants.opacity)
}

/// The side the ring is measured by: the print area's shorter one, px.
public func ringSize(_ area: VizArea) -> Double {
    let width = area.right - area.left
    let height = area.bottom - area.top
    let size = width < height ? width : height
    return size > 0 ? size : 0
}

/// The circle's radius for a breath 0..1: RING_RADIUS × size, at most
/// RING_BREATH wider on a beat. The rules' lengths do not depend on it, so
/// the light budget does not either.
public func ringRadius(size: Double, breath: Double) -> Double {
    let b = breath.isFinite ? (breath < 0 ? 0 : breath > 1 ? 1 : breath) : 0
    return RingConstants.radius * (size > 0 ? size : 0) * (1 + RingConstants.breath * b)
}

/// A rule's length for its band reading 0..1 and its shape factor:
/// RING_BASE … RING_REACH × size.
public func ringRuleLength(band: Double, shape: Double, size: Double) -> Double {
    let reach = RingConstants.reach * (size > 0 ? size : 0)
    let travel = reach > RingConstants.base ? reach - RingConstants.base : 0
    let s = shape.isFinite ? (shape < 0 ? 0 : shape > 1 ? 1 : shape) : 0
    return RingConstants.base + travel * vizClamp01(band) * s
}

/// The band reading of rule `m` of a side (0 at the foot of the circle …
/// the last at its top): low at the foot, mid at the sides, high at the top.
public func ringBandAt(_ m: Double, low: Double, mid: Double, high: Double) -> Double {
    let half = Double(RingConstants.rules / 2)
    let q = half <= 1 ? 0 : m / (half - 1)
    return vizClamp01(meterBandAt(q, low: vizClamp01(low), mid: vizClamp01(mid), high: vizClamp01(high)))
}

/// The ring's running values. (RingState / ringFrame's state.)
public struct RingState: Equatable, Sendable {
    public var low: Double
    public var mid: Double
    public var high: Double
    /// The beat's breath, 0..1, decaying like the beat flash.
    public var breath: Double
    /// The onset the last frame saw.
    public var onsetSeenAtMs: Double

    public init(low: Double = 0, mid: Double = 0, high: Double = 0, breath: Double = 0, onsetSeenAtMs: Double = 0) {
        self.low = low
        self.mid = mid
        self.high = high
        self.breath = breath
        self.onsetSeenAtMs = onsetSeenAtMs
    }
}

/// What a ring frame reads from the beat.
public struct RingInput: Sendable {
    public var low: Double
    public var mid: Double
    public var high: Double
    public var onsetAtMs: Double
    public var confidence: Double
    public var silence: Double
    public var gain: Double

    public init(
        low: Double = 0, mid: Double = 0, high: Double = 0, onsetAtMs: Double = 0,
        confidence: Double = 0.9, silence: Double = 0, gain: Double = VizDiscipline.gain
    ) {
        self.low = low
        self.mid = mid
        self.high = high
        self.onsetAtMs = onsetAtMs
        self.confidence = confidence
        self.silence = silence
        self.gain = gain
    }
}

public struct RingFrame: Equatable, Sendable {
    public var state: RingState
    /// Nothing moved: the frame changed none of the values the points are
    /// made from.
    public var settled: Bool
}

/// One frame of the ring. The three followers head for their bands'
/// readings (0 in silence). A new onset from the beat engine, with sound,
/// sets the breath to the beat's confidence over RING_BREATH_CONFIDENCE (a
/// guessed beat barely breathes); the breath then decays with the beat
/// flash's time constant. In silence everything comes to rest: the rules at
/// their base, no breath.
public func ringFrame(_ state: RingState, _ input: RingInput, dtMs: Double) -> RingFrame {
    let dt = frameDt(dtMs)
    let low = follow(state.low, bandTarget(input.low, silence: input.silence, gain: input.gain), dtMs: dt, tauMs: RingConstants.tauMs)
    let mid = follow(state.mid, bandTarget(input.mid, silence: input.silence, gain: input.gain), dtMs: dt, tauMs: RingConstants.tauMs)
    let high = follow(state.high, bandTarget(input.high, silence: input.silence, gain: input.gain), dtMs: dt, tauMs: RingConstants.tauMs)
    let onset = input.onsetAtMs.isFinite && input.onsetAtMs > 0 && input.onsetAtMs > state.onsetSeenAtMs
    let beat = onset && input.silence < 0.5
    var breath = state.breath.isFinite ? (state.breath < 0 ? 0 : state.breath > 1 ? 1 : state.breath) : 0
    if beat {
        breath = vizClamp01(input.confidence / RingConstants.breathConfidence)
    } else if dt > 0 {
        breath *= exp(-dt / VizFollow.flashDecayMs)
        if breath < VizFollow.snap { breath = 0 }
    }
    let next = RingState(
        low: low, mid: mid, high: high, breath: breath,
        onsetSeenAtMs: onset ? input.onsetAtMs : state.onsetSeenAtMs
    )
    return RingFrame(
        state: next,
        settled: low == state.low && mid == state.mid && high == state.high && breath == state.breath
    )
}

/// The rules as `lines` points (pairs: the end on the circle, then the
/// outer end), for each rule of a side the right one and then its mirror on
/// the left. Rule `m` stands half a step off the vertical, so no rule lies
/// on the axis and the two sides never share one. Every point is kept
/// inside the area.
public func ringPoints(low: Double, mid: Double, high: Double, breath: Double, area: VizArea) -> [VizPoint] {
    var points: [VizPoint] = []
    points.reserveCapacity(RingConstants.rules * 2)
    let size = ringSize(area)
    let cx = (area.left + area.right) / 2
    let cy = (area.top + area.bottom) / 2
    let r = ringRadius(size: size, breath: breath)
    let half = RingConstants.rules / 2
    for m in 0..<half {
        let length = ringRuleLength(
            band: ringBandAt(Double(m), low: low, mid: mid, high: high),
            shape: meterShape(index: m, count: half), size: size
        )
        // 0 at the foot of the circle (y grows downward), π at its top.
        let angle = ((Double(m) + 0.5) * Double.pi) / Double(half)
        let sx = sin(angle)
        let sy = cos(angle)
        let yIn = cy + sy * r
        let yOut = cy + sy * (r + length)
        let y0 = yIn < area.top ? area.top : yIn > area.bottom ? area.bottom : yIn
        let y1 = yOut < area.top ? area.top : yOut > area.bottom ? area.bottom : yOut
        let dIn = sx * r
        let dOut = sx * (r + length)
        let rightIn = cx + dIn > area.right ? area.right : cx + dIn
        let rightOut = cx + dOut > area.right ? area.right : cx + dOut
        let leftIn = cx - dIn < area.left ? area.left : cx - dIn
        let leftOut = cx - dOut < area.left ? area.left : cx - dOut
        points.append(VizPoint(x: rightIn, y: y0))
        points.append(VizPoint(x: rightOut, y: y1))
        points.append(VizPoint(x: leftIn, y: y0))
        points.append(VizPoint(x: leftOut, y: y1))
    }
    return points
}

/// The worst case (Discipline.swift) on a print area up to `width` ×
/// `height`: every rule at its full reach. No flash.
public func ringBudget(
    _ width: Double = 430, _ height: Double = 932, _ presence: VisualizerPresence = .standard
) -> VisualizerBudget {
    let look = ringLook(presence)
    let size = ringSize(VizArea(left: 0, right: width, top: 0, bottom: height))
    let longest = ringRuleLength(band: 1, shape: 1, size: size)
    return VisualizerBudget(
        steadyInk: Double(RingConstants.rules) * longest * look.stroke * look.opacity, flashArea: 0, flashInk: 0
    )
}
