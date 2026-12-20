import Foundation

public enum LanternConstants {
    public static let restLight = 0.26
    public static let tauMs = 850.0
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

public struct LanternLook: Equatable, Sendable {
    public let radius: Double
    public let opacity: Double
}

public func lanternLook(light: Double, presence: VisualizerPresence = .standard) -> LanternLook {
    let strength = vizClamp01(light)
    let minRadius = presence == .plate ? 38.0 : 34.0
    let maxRadius = presence == .plate ? 65.0 : 60.0
    let maxOpacity = presence == .plate ? 0.52 : 0.4
    return LanternLook(radius: minRadius + (maxRadius - minRadius) * strength, opacity: maxOpacity * strength)
}
