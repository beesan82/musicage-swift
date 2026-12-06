import Foundation

// Port of src/recognition/useEarRecognition.ts (Expo repo, commit 63e4e68):
// the recognition state machine, minus the React plumbing. The app wires
// the native ear to it:
//
// - `startMatchHandler` / `cancelMatchHandler` drive EarListener matching.
// - The ear's match goes to `handleMatch`, its match errors to
//   `handleMatchError`, and a failure to even start matching (the Expo
//   module's rejected listenForMatch promise) to `handleMatchStartFailure`.
// - `setListening` mirrors the ear status; leaving "listening" cancels.
//
// Attempts are generations: a late answer for a dead attempt never lands,
// and an attempt's LRCLIB lookup is cancelled with it. All entry points
// are main-actor, like the hook's renders.

/// A finished match as plain values (EarMatch in MusicageEar, decoupled).
public struct RecognitionMatchInfo: Equatable, Sendable {
    public var trackId: String
    public var title: String
    public var artist: String
    public var album: String?
    public var artworkUrl: String?
    public var currentOffsetMs: Double
    public var matchedAtMonotonicMs: Double

    public init(
        trackId: String, title: String, artist: String, album: String? = nil,
        artworkUrl: String? = nil, currentOffsetMs: Double, matchedAtMonotonicMs: Double
    ) {
        self.trackId = trackId
        self.title = title
        self.artist = artist
        self.album = album
        self.artworkUrl = artworkUrl
        self.currentOffsetMs = currentOffsetMs
        self.matchedAtMonotonicMs = matchedAtMonotonicMs
    }

    public var track: Track {
        Track(trackId: trackId, title: title, artist: artist, album: album, artworkUrl: artworkUrl)
    }

    public var anchor: LyricAnchor {
        anchorFromMatch(currentOffsetMs: currentOffsetMs, matchedAtMonotonicMs: matchedAtMonotonicMs)
    }
}

@MainActor
public final class RecognitionController {
    public private(set) var state: RecognitionViewState = .idle
    /// How many matches have been answered: each time a match puts a new
    /// result into the state (another song, its lyrics or their absence
    /// resolved, or the same song re-anchored), before the state change is
    /// reported. A timeout, a failure, a cancel or a lookup that was
    /// aborted leave it as it is. The song follower's patrol reads it
    /// (SongFollowInput.answers); it is Expo MusicageApp.tsx's count of new
    /// `result` objects, counted where the result is made instead of by
    /// object identity (LyricResult is a value).
    public private(set) var answers = 0
    public var onStateChange: ((RecognitionViewState) -> Void)?

    public var startMatchHandler: (() -> Void)?
    public var cancelMatchHandler: (() -> Void)?

    private let client: LrclibClient
    private let cache = LyricsCache()
    private var nextAttemptId = 0
    private var activeAttemptId: Int?
    private var lookupTask: Task<Void, Never>?
    private var listening = false

    public init(client: LrclibClient = LrclibClient()) {
        self.client = client
    }

    private func setState(_ newState: RecognitionViewState) {
        state = newState
        onStateChange?(newState)
    }

    private func endAttempt() {
        activeAttemptId = nil
        lookupTask?.cancel()
        lookupTask = nil
    }

    private func isLive(_ attemptId: Int?) -> Bool {
        attemptId != nil && activeAttemptId == attemptId && listening
    }

    public func recognize() {
        guard activeAttemptId == nil else { return }
        nextAttemptId += 1
        activeAttemptId = nextAttemptId
        setState(RecognitionViewState(phase: .listening, result: state.result, message: nil, retryable: false))
        startMatchHandler?()
    }

    public func cancel() {
        let active = activeAttemptId
        endAttempt()
        if active != nil, state.phase == .listening || state.phase == .resolvingLyrics {
            setState(RecognitionViewState(phase: .idle, result: state.result, message: state.message, retryable: state.retryable))
        }
        cancelMatchHandler?()
    }

    public func setListening(_ on: Bool) {
        let was = listening
        listening = on
        if was && !on { cancel() }
    }

    /// The native side could not start matching at all (Expo: the
    /// listenForMatch promise rejected).
    public func handleMatchStartFailure() {
        guard isLive(activeAttemptId) else { return }
        endAttempt()
        setState(RecognitionViewState(
            phase: .idle, result: state.result, message: RecognitionCopy.matchFailed, retryable: true
        ))
    }

    public func handleMatch(_ info: RecognitionMatchInfo) {
        let attempt = activeAttemptId
        guard isLive(attempt) else { return }

        let anchor = info.anchor
        if case .timestamped(let currentTrack, let lines, _) = state.result, currentTrack.trackId == info.trackId {
            // The same song, heard again: only the anchor moves.
            endAttempt()
            answers += 1
            setState(RecognitionViewState(
                phase: .idle,
                result: .timestamped(track: currentTrack, lines: lines, anchor: anchor),
                message: nil, retryable: false
            ))
            return
        }

        let track = info.track
        let known = cache.get(track.trackId)
        if known.known {
            endAttempt()
            answers += 1
            setState(RecognitionViewState(
                phase: .idle,
                result: resolveLyrics(track: track, record: known.record, anchor: anchor),
                message: nil, retryable: false
            ))
            return
        }

        setState(RecognitionViewState(phase: .resolvingLyrics, result: state.result, message: nil, retryable: false))
        let attemptId = attempt!
        let client = self.client
        lookupTask = Task { [weak self] in
            let outcome: Result<LrclibLyricsRecord?, Error>
            do {
                outcome = .success(try await client.lookup(track: track))
            } catch {
                outcome = .failure(error)
            }
            guard let self, self.activeAttemptId == attemptId else { return }
            self.endAttempt()
            switch outcome {
            case .success(let record):
                self.cache.set(track.trackId, record: record)
                self.answers += 1
                self.setState(RecognitionViewState(
                    phase: .idle,
                    result: resolveLyrics(track: track, record: record, anchor: anchor),
                    message: nil, retryable: false
                ))
            case .failure(let error):
                if let lrclibError = error as? LrclibRequestError, lrclibError.kind != .aborted {
                    // The song is confirmed, without lyrics: an answer.
                    self.answers += 1
                    self.setState(RecognitionViewState(
                        phase: .idle,
                        result: .lyricsUnavailable(track: track),
                        message: RecognitionCopy.lyricsFailed,
                        retryable: true
                    ))
                } else {
                    self.setState(RecognitionViewState(
                        phase: .idle, result: self.state.result, message: self.state.message, retryable: self.state.retryable
                    ))
                }
            }
        }
    }

    public func handleMatchError(code: String) {
        guard let copy = RecognitionCopy.forMatchError(code: code) else { return }
        guard isLive(activeAttemptId) else { return }
        // The error ends the attempt: a LRCLIB lookup still running for it
        // is cancelled too, so its result cannot land on top of the copy.
        endAttempt()
        setState(RecognitionViewState(
            phase: .idle, result: state.result, message: copy, retryable: true
        ))
    }
}
