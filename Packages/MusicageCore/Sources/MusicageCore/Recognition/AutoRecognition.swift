import Foundation

// Port of src/recognition/autoRecognition.ts (Expo repo, commit 63e4e68):
// when the room itself asks for a (re-)recognition — sound returning after
// a silence long enough to re-arm, or the song running past its outro.
// This only decides; the caller starts the match.

public let silenceRearmMs: Double = 4_000

public struct AutoRecognitionInput {
    public var nowMs: Double
    public var silence: Bool
    public var pastOutro: Bool
    public var hasResult: Bool
    public var recognizing: Bool
    public var enabled: Bool

    public init(nowMs: Double, silence: Bool, pastOutro: Bool, hasResult: Bool, recognizing: Bool, enabled: Bool) {
        self.nowMs = nowMs
        self.silence = silence
        self.pastOutro = pastOutro
        self.hasResult = hasResult
        self.recognizing = recognizing
        self.enabled = enabled
    }
}

/// How long the app waits before trying again while no song is confirmed
/// and sound is still playing (the button-less design: see the trigger's
/// `retryUnconfirmedAfterMs`).
public let unconfirmedRetryDelayMs: Double = 5_000

/// Which rule of the trigger asked for a recognition.
public enum AutoRecognitionReason: Equatable, Sendable {
    /// Sound after `silenceRearmMs` of silence, or the first sound of all.
    case soundReturned
    /// The song's clock passed its outro while sound continues.
    case outro
    /// The Swift-only rule: the room is unconfirmed and the retry delay
    /// has passed (`retryUnconfirmedAfterMs`).
    case unconfirmedRetry
}

public final class AutoRecognitionTrigger {
    private var previousSilence = true
    private var quietSinceMs: Double?
    private var armed = true
    private var previousPastOutro = false

    /// Nil is the Expo rule set, unchanged: after a failed attempt the
    /// next one waits for the next silence-to-sound edge (the user had a
    /// button for anything sooner). With a delay set, the trigger also
    /// fires on its own whenever the room is unconfirmed — there is no
    /// result, or the song on stage has run past its outro — while sound
    /// is playing and no attempt is running, once that long has passed
    /// since the last attempt started or ended. That is what replaces
    /// the recognize button: an open app with music in the room keeps
    /// trying until it knows the song.
    private let retryUnconfirmedAfterMs: Double?
    private var previousRecognizing = false
    /// When the last attempt was started by this trigger or seen to end,
    /// whichever is later.
    private var lastAttemptAtMs: Double?

    public init(retryUnconfirmedAfterMs: Double? = nil) {
        self.retryUnconfirmedAfterMs = retryUnconfirmedAfterMs
    }

    /// Returns true when this frame should start a recognition.
    public func push(_ input: AutoRecognitionInput) -> Bool {
        pushReason(input) != nil
    }

    /// As `push`, saying which rule fired: the song follower
    /// (SongFollow.swift) names its cue after it. When more than one rule
    /// holds on the same frame the Expo rules come first (sound returning,
    /// then the outro), the retry last.
    public func pushReason(_ input: AutoRecognitionInput) -> AutoRecognitionReason? {
        let nowMs = input.nowMs

        if input.silence {
            if quietSinceMs == nil { quietSinceMs = nowMs }
            if let quietSince = quietSinceMs, nowMs - quietSince >= silenceRearmMs { armed = true }
        } else {
            quietSinceMs = nil
        }
        if !input.hasResult { armed = true }

        // An attempt that just ended (however it ended) starts the wait.
        if previousRecognizing && !input.recognizing { lastAttemptAtMs = nowMs }
        previousRecognizing = input.recognizing

        let soundReturned = armed && previousSilence && !input.silence
        let outroEdge = input.pastOutro && !previousPastOutro && !input.silence
        let unconfirmed = !input.hasResult || input.pastOutro
        var retryDue = false
        if let retryAfterMs = retryUnconfirmedAfterMs, unconfirmed, !input.silence {
            if let last = lastAttemptAtMs {
                retryDue = nowMs - last >= retryAfterMs
            } else {
                retryDue = true
            }
        }
        let fire = input.enabled && !input.recognizing && (soundReturned || outroEdge || retryDue)

        if fire {
            armed = false
            quietSinceMs = nil
            // Also the floor for the next retry: an attempt that fails to
            // start never shows up as `recognizing`.
            lastAttemptAtMs = nowMs
        }
        previousSilence = input.silence
        previousPastOutro = input.pastOutro
        guard fire else { return nil }
        if soundReturned { return .soundReturned }
        if outroEdge { return .outro }
        return .unconfirmedRetry
    }

    public func reset() {
        previousSilence = true
        quietSinceMs = nil
        armed = true
        previousPastOutro = false
        previousRecognizing = false
        lastAttemptAtMs = nil
    }
}

/// The watch's button-less listening rule (its ear is one long continuous
/// matching run — SHManagedSession until BRIEF16, EarListener since — not
/// the phone's attempt-per-trigger): how long to
/// wait before opening the microphone session, or nil when it must not be
/// opened at all. An app that is on screen and not hearing starts at once;
/// after a session that ended on its own (nothing matched in time, or an
/// error) the next one waits `retryAfterMs` from that end, so a room with
/// no recognisable music is retried at a calm pace. `lastEndedAtMs` is
/// nil when there was no such end (first start, or the app itself closed
/// the session when it left the screen).
public func autoListenWaitMs(
    active: Bool,
    hearing: Bool,
    lastEndedAtMs: Double?,
    nowMs: Double,
    retryAfterMs: Double = unconfirmedRetryDelayMs
) -> Double? {
    guard active, !hearing else { return nil }
    guard let endedAtMs = lastEndedAtMs else { return 0 }
    return max(0, retryAfterMs - (nowMs - endedAtMs))
}
