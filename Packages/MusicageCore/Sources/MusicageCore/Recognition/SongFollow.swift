import Foundation

// Port of src/recognition/songFollow.ts (Expo repo, branch
// feat/auto-follow-sync, working tree of 2026-12-02; design spec §10.1):
// following a song change without a touch. The follower decides WHEN to ask
// ShazamKit again; it never changes what is on stage. The stage keeps the
// song it has until a new answer is confirmed (a different trackId with its
// lyrics resolved), so a wrong guess here costs one match request and
// nothing visible.
//
// Two kinds of reasons:
//  - sure ones (AutoRecognition.swift): sound returning after
//    silenceRearmMs of silence, and the song's clock passing its outro;
//  - guesses: a short gap between tracks, a sustained change of the sound
//    (SongShift.swift), and sound going on after the outro. Guesses are
//    rate-limited per song: none for followSettleMs after a confirmation,
//    then one per interval, the interval doubling from
//    followBaseIntervalMs to followMaxIntervalMs for as long as the same
//    song stays confirmed (at most 5 guesses in a song's first 10 minutes,
//    then one per 8 minutes);
//  - the patrol (Expo commit acc7be9, 2026-12-05, after the first device
//    report): one track following another with no gap, a similar sound and
//    the old song's clock still inside its lyrics gives none of the signs
//    above, so the song on stage stayed until someone asked. While a song
//    is confirmed and sound goes on, the follower asks once followPatrolMs
//    has passed since the last match of any kind ended. The patrol does
//    not back off while its matches are answered (that is the state in
//    which detection must not stop); it backs off, doubling up to
//    followMaxIntervalMs, only while matches end without an answer
//    (ShazamKit does not know what is playing, so asking often buys
//    nothing).
// All numbers are first values, to be tuned on the device.
//
// The one Swift addition: the follower's trigger can carry the button-less
// retry rule (`retryUnconfirmedAfterMs`, AutoRecognition.swift). With it an
// unconfirmed room (no result, or a song past its outro) is asked about on
// its own after the delay; such a fire is a sure reason here, named
// `unconfirmedRetry`. Without it (the default) this is the Expo follower
// exactly, and the Expo tests' expectations hold as they are.

/// Shortest silence (as the beat engine reports it, i.e. after its own
/// 500 ms hold) that counts as a gap between tracks. Longer than
/// silenceRearmMs it is the "sound returned" case instead.
public let followGapMinMs: Double = 500
/// No guess this soon after a song is confirmed.
public let followSettleMs: Double = 20_000
/// The first interval between guesses for one song; doubles with each guess.
public let followBaseIntervalMs: Double = 30_000
/// The interval between guesses never grows past this.
public let followMaxIntervalMs: Double = 480_000
/// A gap or a shift that could not be acted on within this is forgotten.
public let followPendingMs: Double = 30_000
/// The patrol (Expo FOLLOW_PATROL_MS): with a song confirmed and sound
/// going on, this long after the last match ended the follower asks again
/// without any sign of a change. It doubles (up to followMaxIntervalMs)
/// while matches end unanswered.
public let followPatrolMs: Double = 45_000

public enum FollowCue: String, Equatable, Sendable {
    /// Sound after silenceRearmMs of silence, or the first sound of all.
    case soundReturned = "sound_returned"
    /// The song's clock passed its outro while sound continues.
    case outro
    /// The first short gap after the last lyric line: acted on at once.
    case tailGap = "tail_gap"
    /// A short gap anywhere else.
    case gap
    /// The sound changed and stayed changed.
    case shift
    /// Sound still going on past the outro, the song on stage unchanged.
    case outroRetry = "outro_retry"
    /// No sign of a change, but nothing has been asked for a patrol
    /// interval.
    case patrol
    /// Swift only: the unconfirmed room's timed retry (see the header).
    case unconfirmedRetry = "unconfirmed_retry"

    /// A guess (rate-limited, about the song on stage), as opposed to a
    /// sure reason. The patrol is neither: it has its own pace and is not
    /// held back by the guesses' limits.
    public var isGuess: Bool {
        switch self {
        case .tailGap, .gap, .shift, .outroRetry: return true
        case .soundReturned, .outro, .patrol, .unconfirmedRetry: return false
        }
    }

    /// The cue asks about the song on stage (a guess or the patrol): if
    /// its match ends without an answer, that song stays confirmed (Expo
    /// §10.1: a wrong guess costs one match request and nothing else).
    public var asksAboutTheSongOnStage: Bool {
        isGuess || self == .patrol
    }
}

public struct SongFollowInput: Equatable, Sendable {
    public var nowMs: Double
    public var silence: Bool
    /// The recognized song's clock is past its outro (outroMs).
    public var pastOutro: Bool
    /// The recognized song's clock is past its last line's tail
    /// (lastLineTailMs).
    public var afterLyrics: Bool
    /// How many sustained changes the shift watch has reported for this
    /// song.
    public var shiftCount: Int
    /// The confirmed song, or nil while nothing is recognized.
    public var trackId: String?
    /// How many matches have been answered so far (a song confirmed, the
    /// same one or another). A match that ends without this moving ended
    /// unanswered (timeout, failure, cancel). The phone app reads
    /// RecognitionController.answers.
    public var answers: Int
    public var recognizing: Bool
    public var enabled: Bool

    public init(
        nowMs: Double, silence: Bool, pastOutro: Bool, afterLyrics: Bool,
        shiftCount: Int, trackId: String?, answers: Int = 0, recognizing: Bool, enabled: Bool
    ) {
        self.nowMs = nowMs
        self.silence = silence
        self.pastOutro = pastOutro
        self.afterLyrics = afterLyrics
        self.shiftCount = shiftCount
        self.trackId = trackId
        self.answers = answers
        self.recognizing = recognizing
        self.enabled = enabled
    }
}

public final class SongFollower {
    private enum PendingCue {
        case gap
        case shift
    }

    private let sure: AutoRecognitionTrigger
    private var trackId: String?
    private var previousPastOutro = false
    private var previousAfterLyrics = false
    private var quietSinceMs: Double?
    private var seenShiftCount = 0
    private var pending: (cue: PendingCue, atMs: Double)?
    private var tailGapUsed = false
    private var intervalMs = followBaseIntervalMs
    private var nextGuessAtMs: Double = 0
    // The patrol: when a match was last asked for or ended, how long to
    // wait after it, and what the previous push saw of the matching.
    private var lastMatchAtMs: Double = 0
    private var patrolMs = followPatrolMs
    private var wasRecognizing = false
    private var seenAnswers = 0

    /// `retryUnconfirmedAfterMs` nil is the Expo follower; a delay adds
    /// the Swift app's button-less retry to its sure reasons.
    public init(retryUnconfirmedAfterMs: Double? = nil) {
        sure = AutoRecognitionTrigger(retryUnconfirmedAfterMs: retryUnconfirmedAfterMs)
    }

    private func startOver(nowMs: Double) {
        pending = nil
        tailGapUsed = false
        intervalMs = followBaseIntervalMs
        nextGuessAtMs = nowMs + followSettleMs
        lastMatchAtMs = nowMs
        patrolMs = followPatrolMs
    }

    private func guess(_ cue: FollowCue, nowMs: Double) -> FollowCue {
        pending = nil
        lastMatchAtMs = nowMs
        nextGuessAtMs = nowMs + intervalMs
        intervalMs = min(intervalMs * 2, followMaxIntervalMs)
        return cue
    }

    /// The reason to ask ShazamKit now, or nil.
    public func push(_ input: SongFollowInput) -> FollowCue? {
        let nowMs = input.nowMs

        // A new confirmation: another song, or the same one found again at
        // an earlier place (its clock came back from past the last line).
        if input.trackId != trackId || (previousAfterLyrics && !input.afterLyrics) {
            trackId = input.trackId
            startOver(nowMs: nowMs)
        }
        previousAfterLyrics = input.afterLyrics
        let hasResult = trackId != nil

        let outroEdge = input.pastOutro && !previousPastOutro
        previousPastOutro = input.pastOutro
        let sureReason = sure.pushReason(AutoRecognitionInput(
            nowMs: nowMs, silence: input.silence, pastOutro: input.pastOutro,
            hasResult: hasResult, recognizing: input.recognizing, enabled: input.enabled
        ))

        var gapEnded = false
        if input.silence {
            if quietSinceMs == nil { quietSinceMs = nowMs }
        } else if let quietSince = quietSinceMs {
            let quietMs = nowMs - quietSince
            gapEnded = quietMs >= followGapMinMs && quietMs < silenceRearmMs
            quietSinceMs = nil
        }
        let shifted = input.shiftCount > seenShiftCount
        seenShiftCount = input.shiftCount

        // The patrol counts from the end of the last match, whoever asked
        // for it (a cue of any kind). Answered, the next patrol comes at
        // the base interval; unanswered, the interval doubles.
        let matchEnded = wasRecognizing && !input.recognizing
        if input.recognizing || matchEnded { lastMatchAtMs = nowMs }
        if matchEnded && input.enabled && hasResult {
            patrolMs = input.answers != seenAnswers
                ? followPatrolMs
                : min(patrolMs * 2, followMaxIntervalMs)
        }
        wasRecognizing = input.recognizing
        seenAnswers = input.answers

        if let sureReason {
            pending = nil
            lastMatchAtMs = nowMs
            nextGuessAtMs = max(nextGuessAtMs, nowMs + followSettleMs)
            if sureReason == .unconfirmedRetry { return .unconfirmedRetry }
            return outroEdge ? .outro : .soundReturned
        }
        // Guesses are about the song on stage; a match under way answers
        // them.
        if !input.enabled || !hasResult || input.recognizing {
            pending = nil
            return nil
        }

        if gapEnded {
            if input.afterLyrics && !tailGapUsed {
                tailGapUsed = true
                return guess(.tailGap, nowMs: nowMs)
            }
            pending = (cue: .gap, atMs: nowMs)
        } else if shifted {
            pending = (cue: .shift, atMs: nowMs)
        }
        if let waiting = pending, nowMs - waiting.atMs > followPendingMs { pending = nil }

        if input.silence { return nil }
        if nowMs >= nextGuessAtMs {
            if let waiting = pending {
                return guess(waiting.cue == .gap ? .gap : .shift, nowMs: nowMs)
            }
            if input.pastOutro { return guess(.outroRetry, nowMs: nowMs) }
        }
        // Nothing points at a change, which is also what a change with no
        // gap and a similar sound looks like: ask anyway, at the patrol's
        // pace.
        if nowMs - lastMatchAtMs >= patrolMs {
            pending = nil
            lastMatchAtMs = nowMs
            return .patrol
        }
        return nil
    }

    public func reset() {
        sure.reset()
        trackId = nil
        previousPastOutro = false
        previousAfterLyrics = false
        quietSinceMs = nil
        seenShiftCount = 0
        pending = nil
        tailGapUsed = false
        intervalMs = followBaseIntervalMs
        nextGuessAtMs = 0
        lastMatchAtMs = 0
        patrolMs = followPatrolMs
        wasRecognizing = false
        seenAnswers = 0
    }
}
