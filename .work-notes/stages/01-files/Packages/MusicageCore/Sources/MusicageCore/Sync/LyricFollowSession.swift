import Foundation

// One song being followed on a small screen (the watch's standalone ear):
// the track, its timed lines, and the LyricFollower that owns the anchor.
// It exists so the display never keeps a position of its own. The window
// is computed from the anchor and the clock at the moment it is asked
// for (`window(nowMs:)`), so however long the screen was not drawn — a
// dropped wrist, a suspended app, a slept device — the next draw lands
// on the line the song has actually reached. Nothing here advances with
// a timer, and nothing accumulates.
//
// Match observations come in through `observe`; the follower's rules
// decide what they do (first anchor / re-anchor at or over the
// threshold / ignore under it / replace on a different track). The
// lyrics lookup is asynchronous and can finish after the room has
// moved on to another song, so `setLines` only accepts lines for the
// track currently followed.
//
// All times are MonotonicClock milliseconds.

public final class LyricFollowSession {
    public private(set) var track: Track?
    public private(set) var lines: [LyricLine] = []
    private let follower = LyricFollower()

    public init() {}

    public var trackId: String? { follower.trackId }
    public var anchor: LyricAnchor? { follower.anchor }

    /// Feeds one match observation to the follower. A first observation
    /// or a different track starts a new song here: the track is
    /// replaced and the previous song's lines are dropped (the caller
    /// looks the new ones up). The same track only ever moves the anchor.
    @discardableResult
    public func observe(track observed: Track, offsetMs: Double, observedAtMs: Double) -> LyricFollowOutcome {
        let outcome = follower.observe(
            trackId: observed.trackId, offsetMs: offsetMs, observedAtMs: observedAtMs
        )
        switch outcome {
        case .anchored, .trackChanged:
            track = observed
            lines = []
        case .reanchored, .ignored:
            break
        }
        return outcome
    }

    /// Hands over the timed lines of `trackId`. Returns false, changing
    /// nothing, when that is no longer the track being followed (a
    /// lookup that finished after a song change).
    @discardableResult
    public func setLines(_ newLines: [LyricLine], forTrackId trackId: String) -> Bool {
        guard follower.trackId == trackId else { return false }
        lines = newLines
        return true
    }

    /// The song position right now, or nil before the first observation.
    public func positionMs(nowMs: Double) -> Double? {
        follower.positionMs(nowMs: nowMs)
    }

    /// True once the position has run past the last line's outro
    /// (lineScheduler's rule: last line + outroMs). False without lines.
    public func pastOutro(nowMs: Double) -> Bool {
        guard let position = follower.positionMs(nowMs: nowMs) else { return false }
        return isPastOutro(lines: lines, positionMs: position)
    }

    /// The current and next line right now. Empty without timed lines,
    /// before the first observation, and past the outro (the song is
    /// over; the face goes back to the nameplate alone, as the stage
    /// goes back to idle).
    public func window(nowMs: Double) -> LyricWindow {
        guard !lines.isEmpty, let position = follower.positionMs(nowMs: nowMs) else { return .empty }
        if isPastOutro(lines: lines, positionMs: position) { return .empty }
        return lyricWindow(lines: lines, positionMs: position)
    }

    public func reset() {
        follower.reset()
        track = nil
        lines = []
    }
}
