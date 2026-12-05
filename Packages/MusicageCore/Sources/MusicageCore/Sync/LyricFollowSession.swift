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
// A song whose record carries only plain (untimed) text cannot be
// followed at all: there is no line the clock could point at. Its text is
// held apart from the timed lines (`plainText`) and `face(nowMs:)` hands
// it out as `.unsynced`, never as a window. The first version put the
// first two lines of such a text into the current/next slots; that reads
// exactly like a followed song stuck on its first line (device report,
// build 9), so the two are kept apart by type.
//
// All times are MonotonicClock milliseconds.

/// What a small screen shows for the song being followed.
public enum LyricFace: Equatable, Sendable {
    /// Nothing to show under the nameplate: no song, the lookup has not
    /// landed, no lyrics, or the song has run past its outro.
    case none
    /// Timed lyrics, followed by the clock: the window at the position.
    case followed(window: LyricWindow, positionMs: Double)
    /// Plain text with no timing. It does not move with the song and
    /// must not be drawn as if it did.
    case unsynced(text: String)
}

/// A song position as the small print shows it: minutes and two-digit
/// seconds, rounded down; a position before the start reads 0:00.
public func songPositionLabel(positionMs: Double) -> String {
    guard positionMs.isFinite, positionMs > 0 else { return "0:00" }
    let totalSeconds = Int(positionMs / 1_000)
    let seconds = totalSeconds % 60
    return "\(totalSeconds / 60):\(seconds < 10 ? "0" : "")\(seconds)"
}

public final class LyricFollowSession {
    public private(set) var track: Track?
    public private(set) var lines: [LyricLine] = []
    /// The text of a song with plain (untimed) lyrics only, else nil.
    public private(set) var plainText: String?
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
            plainText = nil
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
        plainText = nil
        return true
    }

    /// Hands over the plain (untimed) text of `trackId`; the timed lines
    /// are dropped, a song has one or the other. Returns false, changing
    /// nothing, when that is no longer the track being followed.
    @discardableResult
    public func setPlainText(_ text: String, forTrackId trackId: String) -> Bool {
        guard follower.trackId == trackId else { return false }
        lines = []
        plainText = text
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

    /// What the screen shows right now: the followed window (with the
    /// position it was computed at), the plain text, or nothing. Like
    /// `window(nowMs:)` it is computed when asked and keeps no state.
    public func face(nowMs: Double) -> LyricFace {
        if !lines.isEmpty {
            guard let position = follower.positionMs(nowMs: nowMs),
                  !isPastOutro(lines: lines, positionMs: position)
            else { return .none }
            return .followed(
                window: lyricWindow(lines: lines, positionMs: position),
                positionMs: position
            )
        }
        if let plainText, !plainText.isEmpty, follower.trackId != nil {
            return .unsynced(text: plainText)
        }
        return .none
    }

    public func reset() {
        follower.reset()
        track = nil
        lines = []
        plainText = nil
    }
}
