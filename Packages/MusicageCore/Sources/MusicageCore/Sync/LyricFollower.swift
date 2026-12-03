import Foundation

// Following one song across repeated match observations (the watch's
// standalone ear hears SHManagedSession's continuous results; the phone
// re-recognizes through its auto trigger). The first observation
// anchors the lyric clock. A later observation of the same track
// re-anchors it when the position it implies disagrees with the clock's
// estimate by at least `lyricReanchorThresholdMs` — that is the only
// correction a follower ever gets, so it is also what recovers the
// position after the device slept, the app was suspended, or the first
// match's predicted offset was simply off. Smaller disagreements are
// ignored: re-anchoring to every observation would make the displayed
// line jitter with the matcher's own noise. An observation of a
// different track replaces the anchor outright (a song change).
//
// All times are MonotonicClock milliseconds; offsets are song
// positions in milliseconds (the match's predicted current offset).

/// How far an observation may disagree with the running estimate
/// before the clock is re-anchored to it. A first value, to be tuned
/// on the device: well above the matcher's frame-to-frame noise, well
/// below a line's typical length.
public let lyricReanchorThresholdMs: Double = 1_000

public enum LyricFollowOutcome: Equatable, Sendable {
    /// First observation: the clock is anchored.
    case anchored
    /// Same track, disagreement at or over the threshold: the clock
    /// moved by `deltaMs` (negative when the song was heard earlier
    /// than the clock believed).
    case reanchored(deltaMs: Double)
    /// Same track, disagreement under the threshold: nothing moved.
    case ignored
    /// A different track: the anchor now belongs to the new song.
    case trackChanged
}

public final class LyricFollower {
    public private(set) var trackId: String?
    public private(set) var anchor: LyricAnchor?

    public init() {}

    @discardableResult
    public func observe(trackId observedTrackId: String, offsetMs: Double, observedAtMs: Double) -> LyricFollowOutcome {
        guard let currentTrackId = trackId, let currentAnchor = anchor else {
            trackId = observedTrackId
            anchor = LyricAnchor(offsetMs: offsetMs, anchoredAtMonotonicMs: observedAtMs)
            return .anchored
        }
        guard observedTrackId == currentTrackId else {
            trackId = observedTrackId
            anchor = LyricAnchor(offsetMs: offsetMs, anchoredAtMonotonicMs: observedAtMs)
            return .trackChanged
        }
        let estimated = songPositionMs(anchor: currentAnchor, nowMonotonicMs: observedAtMs)
        let delta = offsetMs - estimated
        guard abs(delta) >= lyricReanchorThresholdMs else { return .ignored }
        anchor = LyricAnchor(offsetMs: offsetMs, anchoredAtMonotonicMs: observedAtMs)
        return .reanchored(deltaMs: delta)
    }

    /// The song position right now, or nil before the first observation.
    public func positionMs(nowMs: Double) -> Double? {
        anchor.map { songPositionMs(anchor: $0, nowMonotonicMs: nowMs) }
    }

    public func reset() {
        trackId = nil
        anchor = nil
    }
}
