import Foundation

// Port of src/visualizer/follow.ts (Expo repo, build 15b da8a87c): the
// shared steps of the 15b patterns (design spec §9.1 "輝度の規律": every
// motion follows by a first-order lag, a frame's time is capped at 50 ms,
// and a broken band reading never passes the cap or the base). Pure
// functions, so each pattern's frame is a plain function the tests run
// without a GPU.

public enum VizFollow {
    /// VIZ_MAX_DT_MS: the longest a frame counts for, ms (the band meter's
    /// METER_MAX_DT_MS).
    public static let maxDtMs: Double = 50
    /// KICK_LOW_MIN: a kick (design spec §9.1 "キック（低域のオンセット）")
    /// is an onset the beat engine locked onto (lastOnsetAtMs moved), with
    /// sound, while the low band's reading stands at least this high.
    public static let kickLowMin: Double = 0.25
    /// KICK_REFRACTORY_MS: no two kicks closer than this, ms (333 BPM):
    /// bounds how often anything flashes.
    public static let kickRefractoryMs: Double = 180
    /// FOLLOW_SNAP: a follower this close to its target is put on it, so a
    /// still room settles exactly.
    public static let snap: Double = 1e-4
    /// FLASH_DECAY_MS: the beat flash's decay (motion.ts derivePulse: the
    /// engine's 120 ms).
    public static let flashDecayMs: Double = 120
}

/// 0..1; NaN and −∞ as 0, +∞ as 1. (follow.ts clamp01.)
public func vizClamp01(_ v: Double) -> Double {
    if !v.isFinite { return v == .infinity ? 1 : 0 }
    return v < 0 ? 0 : v > 1 ? 1 : v
}

/// A frame's time as a pattern counts it: 0..VIZ_MAX_DT_MS; broken or
/// negative is 0.
public func frameDt(_ dtMs: Double) -> Double {
    if !(dtMs > 0) { return 0 }
    return dtMs > VizFollow.maxDtMs ? VizFollow.maxDtMs : dtMs
}

/// One frame of a first-order follower from `current` toward `target`
/// within lo..hi, time constant `tauMs`, the frame capped by frameDt. A
/// broken current restarts from `lo`; one within FOLLOW_SNAP of the target
/// lands on it.
public func followTo(
    _ current: Double, _ target: Double, dtMs: Double, tauMs: Double, lo: Double, hi: Double
) -> Double {
    let from = current.isFinite ? (current < lo ? lo : current > hi ? hi : current) : lo
    let to = target.isFinite ? (target < lo ? lo : target > hi ? hi : target) : target == .infinity ? hi : lo
    let dt = frameDt(dtMs)
    if dt <= 0 || !(tauMs > 0) { return from }
    let next = from + (to - from) * (1 - exp(-dt / tauMs))
    return abs(to - next) < VizFollow.snap ? to : next
}

/// followTo within 0..1.
public func follow(_ current: Double, _ target: Double, dtMs: Double, tauMs: Double) -> Double {
    followTo(current, target, dtMs: dtMs, tauMs: tauMs, lo: 0, hi: 1)
}

/// What a follower of a band heads for: nothing in silence, else the
/// band's reading at `gain`.
public func bandTarget(_ band: Double, silence: Double, gain: Double) -> Double {
    if silence >= 0.5 { return 0 }
    return vizReading(band: band, gain: gain)
}

/// Whether this frame brings a kick: the engine's onset moved since the
/// last frame, the room has sound, the low band reads at least
/// KICK_LOW_MIN, and the previous kick is KICK_REFRACTORY_MS behind (its
/// onset time; 0 = none yet).
public func kickAt(
    previousOnsetAtMs: Double,
    onsetAtMs: Double,
    lowReading: Double,
    silence: Double,
    lastKickAtMs: Double
) -> Bool {
    if !(onsetAtMs > 0) || !(onsetAtMs > previousOnsetAtMs) { return false }
    if silence >= 0.5 { return false }
    if !(vizClamp01(lowReading) >= VizFollow.kickLowMin) { return false }
    return lastKickAtMs <= 0 || onsetAtMs - lastKickAtMs >= VizFollow.kickRefractoryMs
}

/// The beat flash `ageMs` after it: 1 at once, decaying with
/// FLASH_DECAY_MS; 0 for a broken or negative age.
public func flashAt(_ ageMs: Double) -> Double {
    if !(ageMs >= 0) || !ageMs.isFinite { return 0 }
    return exp(-ageMs / VizFollow.flashDecayMs)
}
