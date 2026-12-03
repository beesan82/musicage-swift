import Foundation

// Port of src/sync/lyricClock.ts (Expo repo, commit 63e4e68): the lyric
// clock is an anchor (a song position at a monotonic instant) plus elapsed
// time. Nothing corrects the drift between recognitions; a re-recognition
// is the only re-anchor, exactly as in the original.
//
// Every stamp fed into this math is a MonotonicClock millisecond (see
// MonotonicClock.swift): the continuous monotonic clock, which keeps
// counting while the device sleeps. Stamping from systemUptime instead
// freezes the elapsed time at every sleep and the position falls behind
// for good. Repeated observations are folded into an anchor by
// LyricFollower, which owns the re-anchor rules.

public struct LyricAnchor: Equatable, Sendable {
    public var offsetMs: Double
    public var anchoredAtMonotonicMs: Double

    public init(offsetMs: Double, anchoredAtMonotonicMs: Double) {
        self.offsetMs = offsetMs
        self.anchoredAtMonotonicMs = anchoredAtMonotonicMs
    }
}

public func songPositionMs(anchor: LyricAnchor, nowMonotonicMs: Double) -> Double {
    anchor.offsetMs + (nowMonotonicMs - anchor.anchoredAtMonotonicMs)
}

/// The anchor a recognition hands over (EarMatch's offset and matched-at).
public func anchorFromMatch(currentOffsetMs: Double, matchedAtMonotonicMs: Double) -> LyricAnchor {
    LyricAnchor(offsetMs: currentOffsetMs, anchoredAtMonotonicMs: matchedAtMonotonicMs)
}
