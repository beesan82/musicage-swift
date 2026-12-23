import Foundation

// Port of src/visualizer/patterns/rain.ts (Expo repo): `rain` 雨 (back
// pattern). On each kick one to three drops fall on scattered sites of the
// print area: an accent dot drops FALL_HEIGHT over FALL_MS, and where it
// lands a thin ring spreads and fades as a ripple's does. The sites are the
// song's (its seed and the running drop index), so the same song rains on
// the same places. The ring table, the clock and the kick are the ripple's
// (Ripple.swift); only where a ring is born and how it is drawn differ.
//
// Not ported, as in Ripple.swift (build 15d-3): a surge's reach on the
// reading and the kime landing that bears a drop. With them absent the Expo
// functions reduce to what is here.

public enum RainConstants {
    /// FALL_MS: a drop falls this long before it lands, ms.
    public static let fallMs: Double = 120
    /// FALL_HEIGHT: a drop starts this far above its site, px.
    public static let fallHeight: Double = 18
    /// DROP_RADIUS: the falling dot's radius, px.
    public static let dropRadius: Double = 2
    /// Under reduced motion: two still rings, one at each of the song's
    /// first two sites (RainPattern.tsx `[18, 36]`).
    public static let stillRadii: [Double] = [18, 36]
}

/// Avalanche adjacent drop indices before mapping them to independent
/// coordinates. (rain.ts scatter: the same 32-bit steps as Math.imul.)
func rainScatter(seed: UInt32, index: Int) -> Double {
    var value = seed ^ (UInt32(truncatingIfNeeded: index + 1) &* 0x9e37_79b9)
    value = (value ^ (value >> 16)) &* 0x85eb_ca6b
    value = (value ^ (value >> 13)) &* 0xc2b2_ae35
    return Double(value ^ (value >> 16)) / 4_294_967_296
}

/// Where drop `index` of the song lands, inside the print area.
public func rainPoint(seed: UInt32, index: Int, area: VizArea) -> VizPoint {
    VizPoint(
        x: area.left + rainScatter(seed: seed, index: index * 2) * (area.right - area.left),
        y: area.top + rainScatter(seed: seed, index: index * 2 + 1) * (area.bottom - area.top)
    )
}

public struct RainBirth: Equatable, Sendable {
    public var rings: [Double]
    /// The song's next drop index.
    public var nextIndex: Int
}

/// The table with this kick's drops born at `now`: one, and up to two more
/// as the energy's reading rises. Every drop's ring spreads at
/// RIPPLE_SPEED_MIN.
public func rainBirth(
    _ rings: [Double], now: Double, seed: UInt32, index: Int, reading: Double, area: VizArea
) -> RainBirth {
    let count = 1 + min(2, Int((3 * vizClamp01(reading)).rounded(.down)))
    var next = rings
    for i in 0..<count {
        let point = rainPoint(seed: seed, index: index + i, area: area)
        next = rippleBirth(next, now: now, cx: point.x, cy: point.y, speed: RippleConstants.speedMin)
    }
    return RainBirth(rings: next, nextIndex: index + count)
}

/// One drop `age` ms after its birth: falling (the dot `lift` px above its
/// site, at `drop` of the look's opacity), then landed (the ring at `radius`
/// and `ring` of the look's opacity).
public struct RainShape: Equatable, Sendable {
    public var lift: Double
    public var drop: Double
    public var radius: Double
    public var ring: Double
}

public func rainShape(age: Double) -> RainShape {
    let falling = age >= 0 && age < RainConstants.fallMs
    let landed = age >= RainConstants.fallMs && age < RippleConstants.lifeMs
    return RainShape(
        lift: falling ? RainConstants.fallHeight * (1 - age / RainConstants.fallMs) : 0,
        drop: falling ? flashAt(age) : 0,
        radius: rippleRadius(ageMs: age - RainConstants.fallMs, speed: RippleConstants.speedMin),
        ring: landed ? rippleOpacity(ageMs: age, max: 1) : 0
    )
}

/// How the drops are drawn at a presence: the ripple's stroke, and its
/// opacity shared among the RIPPLE_MAX_RINGS slots.
public struct RainLook: Equatable, Sendable {
    public var stroke: Double
    public var opacity: Double
    public var dropRadius: Double
}

public func rainLook(_ presence: VisualizerPresence = .standard) -> RainLook {
    let look = rippleLook(presence)
    return RainLook(
        stroke: look.stroke, opacity: look.opacity / Double(RippleConstants.maxRings),
        dropRadius: RainConstants.dropRadius
    )
}

/// The worst case (Discipline.swift): every slot at the largest radius and
/// full opacity simultaneously; the flash is every slot's falling dot.
public func rainBudget(_ presence: VisualizerPresence = .standard) -> VisualizerBudget {
    let look = rainLook(presence)
    let slots = Double(RippleConstants.maxRings)
    let circumference = 2 * Double.pi * rainShape(age: RippleConstants.lifeMs).radius
    let flashArea = slots * Double.pi * RainConstants.dropRadius * RainConstants.dropRadius
    return VisualizerBudget(
        steadyInk: slots * circumference * look.stroke * look.opacity,
        flashArea: flashArea,
        flashInk: flashArea * look.opacity
    )
}
