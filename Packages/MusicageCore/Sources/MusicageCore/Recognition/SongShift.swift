import Foundation

// Port of src/recognition/songShift.ts (Expo repo, branch
// feat/auto-follow-sync, with the reference guard of commit ca88797 of
// 2026-12-03; design spec §10.1):
// the acoustic side of following a song change. Has the sound of the room
// changed, and stayed changed, against the song the stage is showing? It
// only looks at the ear's features (the band balance and the level, in dB);
// what to do about a change (ask ShazamKit again, how often) is decided in
// SongFollow.swift. A change inside one song (a quiet verse into a loud
// chorus) can also trip it, which is why its verdict is never more than a
// reason to ask again. All numbers are first values, to be tuned on the
// device.

/// Audible time the reference needs before a deviation counts.
public let shiftReferenceMs: Double = 20_000
/// Time constant of the "what it sounds like now" follower.
public let shiftRecentTauMs: Double = 4_000
/// How long the deviation has to hold, in audible time.
public let shiftHoldMs: Double = 6_000
/// Deviation of low - mid or high - mid (dB) that counts as a change.
public let shiftBalanceDb: Double = 6
/// Deviation of the overall level (dB) that counts as a change.
public let shiftLevelDb: Double = 12
/// A frame never counts for more than this (dropped frames, a resumed ear).
private let shiftMaxFrameMs: Double = 100

public struct SongShiftFrame: Equatable, Sendable {
    public var timestampMs: Double
    /// The beat engine's slow level follower, on the ear's 0...1 scale.
    public var energy: Double
    public var low: Double
    public var mid: Double
    public var high: Double
    public var silence: Bool

    public init(timestampMs: Double, energy: Double, low: Double, mid: Double, high: Double, silence: Bool) {
        self.timestampMs = timestampMs
        self.energy = energy
        self.low = low
        self.mid = mid
        self.high = high
        self.silence = silence
    }
}

/// An ear level in dBFS, held inside the ear's range (0 and broken values
/// sit on the floor).
private func shiftLevelDbOf(_ level: Double) -> Double {
    let db = earLevelDb(level)
    if db.isNaN { return EarLevelConstants.floorDb }
    return min(EarLevelConstants.ceilingDb, max(EarLevelConstants.floorDb, db))
}

public final class SongShiftWatch {
    private var lastAtMs: Double?
    // The song so far: the time-weighted mean of
    // [low - mid, high - mid, level].
    private var referenceMs: Double = 0
    private var sum: [Double] = [0, 0, 0]
    private var recent: [Double]?
    private var heldMs: Double = 0

    public init() {}

    /// True on the frame a sustained change is established (then it starts
    /// over).
    public func push(_ frame: SongShiftFrame) -> Bool {
        let elapsed = lastAtMs.map { frame.timestampMs - $0 } ?? 0
        let dtMs = elapsed > 0 ? min(elapsed, shiftMaxFrameMs) : 0
        if frame.timestampMs.isFinite { lastAtMs = frame.timestampMs }
        // Silence is neither the song nor a change of song: the watch waits.
        if frame.silence { return false }

        let mid = shiftLevelDbOf(frame.mid)
        let now = [shiftLevelDbOf(frame.low) - mid, shiftLevelDbOf(frame.high) - mid, shiftLevelDbOf(frame.energy)]
        let heard: [Double]
        if let previous = recent {
            let a = 1 - exp(-dtMs / shiftRecentTauMs)
            heard = [
                previous[0] + a * (now[0] - previous[0]),
                previous[1] + a * (now[1] - previous[1]),
                previous[2] + a * (now[2] - previous[2]),
            ]
        } else {
            heard = now
        }
        recent = heard

        if !deviates(heard) {
            heldMs = 0
            // Only what still sounds like the song goes into its reference.
            // The frame itself is judged here, not the follower: the
            // follower lags a change by seconds, and a new sound mixed in
            // during that lag pulls the reference toward itself until the
            // deviation can no longer reach the threshold (a 16 dB step of
            // the level topped out near 11 dB that way).
            if !deviates(now) {
                sum = [sum[0] + now[0] * dtMs, sum[1] + now[1] * dtMs, sum[2] + now[2] * dtMs]
                referenceMs += dtMs
            }
            return false
        }
        heldMs += dtMs
        if heldMs < shiftHoldMs { return false }
        // Established. What is heard now becomes the start of a new
        // reference, so the same change is reported once: if it was a new
        // section of the same song, the watch learns it instead of
        // reporting it again.
        referenceMs = 0
        sum = [0, 0, 0]
        heldMs = 0
        return true
    }

    /// Is `v` off the trusted reference by a threshold or more? Never before
    /// the reference has heard enough.
    private func deviates(_ v: [Double]) -> Bool {
        guard referenceMs >= shiftReferenceMs else { return false }
        return abs(v[0] - sum[0] / referenceMs) >= shiftBalanceDb
            || abs(v[1] - sum[1] / referenceMs) >= shiftBalanceDb
            || abs(v[2] - sum[2] / referenceMs) >= shiftLevelDb
    }

    public func reset() {
        lastAtMs = nil
        referenceMs = 0
        sum = [0, 0, 0]
        recent = nil
        heldMs = 0
    }
}
