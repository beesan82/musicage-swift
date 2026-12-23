import Foundation

// Port of src/visualizer/patterns/lantern.ts (Expo repo): `lantern` 灯り
// (back pattern). One amber light behind the type, a narrow cream core
// falling off into a halo; its strength and its radius follow the room's
// energy through one slow follower, with a breath whose phase is the
// song's. No flash layer. The Watch (BRIEF21) and the phone's back pattern
// (BRIEF23, PatternScene.swift) share everything here.

public enum LanternConstants {
    public static let restLight = 0.26
    public static let tauMs = 850.0
    /// Where the light stands in its area: half way across, 61% down.
    public static let centreX = 0.5
    public static let centreY = 0.61
    /// STOPS: the alpha stops are kept here so the budget uses the same
    /// profile as the renderers.
    public static let stops: [LanternStop] = [
        LanternStop(position: 0, red: 255, green: 224, blue: 166, alpha: 1),
        LanternStop(position: 0.12, red: 255, green: 181, blue: 81, alpha: 0.42),
        LanternStop(position: 0.4, red: 241, green: 130, blue: 40, alpha: 0.1),
        LanternStop(position: 1, red: 218, green: 93, blue: 25, alpha: 0),
    ]
}

/// One stop of the light's radial profile: its place along the radius
/// (0..1), its colour in 0...255 and its alpha.
public struct LanternStop: Equatable, Sendable {
    public var position: Double
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(position: Double, red: Double, green: Double, blue: Double, alpha: Double) {
        self.position = position
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }
}

/// The song key used by Expo's lyric stage.
public func lanternSeed(artist: String, title: String) -> UInt32 {
    fnv1a("viz-song:\(artist)/\(title)")
}

/// The normalized strength of the Expo lantern.
public func lanternLight(seed: UInt32, timeMs: Double, envelope: Double) -> Double {
    let time = timeMs.isFinite ? timeMs : 0
    let mixed = (seed ^ (seed >> 16)) &* 0x045d9f3b
    let phase = (Double(mixed) / 4_294_967_296) * 2 * Double.pi
    let breath = 0.08 * sin(time / 960 + phase) + 0.04 * sin(time / 1_710 - phase * 2)
    return LanternConstants.restLight + vizClamp01(envelope) * (0.62 + breath)
}

/// The Watch feeds the wrist meter's RMS envelope and silence gate. The
/// Expo beat term also goes through the slow follower when supplied.
public func lanternEnvelope(
    _ current: Double, energy: Double, pulse: Double = 0, confidence: Double = 0,
    silence: Double, gain: Double = VizDiscipline.gain, dtMs: Double
) -> Double {
    let level = bandTarget(energy, silence: silence, gain: gain)
    let beat = silence >= 0.5 ? 0 : vizClamp01(pulse) * vizClamp01(confidence)
    return follow(current, level + (1 - level) * 0.14 * beat, dtMs: dtMs, tauMs: LanternConstants.tauMs)
}

/// The light's reach at a presence. (lanternLook in lantern.ts.)
public struct LanternRange: Equatable, Sendable {
    public let minRadius: Double
    public let maxRadius: Double
    public let maxOpacity: Double
}

public func lanternRange(_ presence: VisualizerPresence = .standard) -> LanternRange {
    presence == .plate
        ? LanternRange(minRadius: 38, maxRadius: 65, maxOpacity: 0.52)
        : LanternRange(minRadius: 34, maxRadius: 60, maxOpacity: 0.4)
}

public struct LanternLook: Equatable, Sendable {
    public let radius: Double
    public let opacity: Double
}

public func lanternLook(light: Double, presence: VisualizerPresence = .standard) -> LanternLook {
    let strength = vizClamp01(light)
    let range = lanternRange(presence)
    return LanternLook(
        radius: range.minRadius + (range.maxRadius - range.minRadius) * strength,
        opacity: range.maxOpacity * strength
    )
}

/// Upper bound each annulus by its inner alpha, assuming white on black.
public func lanternWeightedArea(radius: Double) -> Double {
    let stops = LanternConstants.stops
    var weighted = 0.0
    for i in 1..<stops.count {
        let inner = stops[i - 1]
        let outer = stops[i]
        weighted += (outer.position * outer.position - inner.position * inner.position) * inner.alpha
    }
    return Double.pi * radius * radius * weighted
}

/// The worst case (Discipline.swift): the whole light at its largest and
/// brightest. There is no flash.
public func lanternBudget(_ presence: VisualizerPresence = .standard) -> VisualizerBudget {
    let range = lanternRange(presence)
    return VisualizerBudget(
        steadyInk: lanternWeightedArea(radius: range.maxRadius) * range.maxOpacity,
        flashArea: 0,
        flashInk: 0
    )
}
