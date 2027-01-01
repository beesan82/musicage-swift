import Foundation
import MusicageCore
import MusicageEar
import Observation
import UIKit

/// The stage's wiring, ported from src/app/useStageSource.ts +
/// src/recognition/useEarRecognition.ts + the MusicageApp glue (Expo repo,
/// commit 63e4e68): one ear feeding one beat engine, the recognition
/// controller, the 50 ms line scheduler, the surge, the song follower
/// (songFollow.ts / songShift.ts from feat/auto-follow-sync), and the
/// watch companion's now-playing (with the current lyric line, which the
/// spike never sent).
///
/// Clocks: everything runs on MonotonicClock (MusicageCore) in ms — the
/// continuous monotonic clock, which keeps counting while the device
/// sleeps. EarMatch.matchedAtNativeMs is stamped on it and the ear moves
/// its frame stamps onto it (EarListener), so anchors, beat heads and
/// the scheduler's "now" are all one basis. The song position is never
/// accumulated tick by tick: every tick and every drawn frame computes it
/// from the anchor and this clock, so a pause of any length (a stalled
/// main thread, a backgrounded app, a slept device) lands on the right
/// line when it ends.
@MainActor
@Observable
final class StageModel {
    // MARK: Published (tab-level state)

    private(set) var listening = false
    /// Expo's ListeningStatus 'requesting' (useNativeEar.ts): a start has
    /// been asked for and the ear has not delivered a frame yet (the
    /// permission prompt is up, or the engine is starting). The status
    /// word is not LISTENING yet, the screen is not held awake yet, and
    /// nothing asks ShazamKit. `listening` is already true, so a second
    /// start is a no-op; `hearing` is Expo's 'listening'.
    private(set) var micRequesting = false
    var hearing: Bool { listening && !micRequesting }
    private(set) var recognition: RecognitionViewState = .idle
    /// The beat, published on a new pulse head or at most every 60 ms.
    private(set) var beat: BeatState = .quiet
    private(set) var direction: SongDirection?
    /// Development only (the settings sheet's development block, not
    /// saved): the build 15c line parts tried over the recognized song's
    /// lines in turn (LinePartsSampler.swift), as Expo shows them through
    /// its fixture song. The rule director never picks them.
    var linePartsSampler = false {
        didSet { applyDirection() }
    }
    /// The rules' direction and the lines it was made for, before the
    /// sampler.
    @ObservationIgnored private var rulesDirection: SongDirection?
    @ObservationIgnored private var directionLines: [String] = []

    // MARK: Development tools (BRIEF15; the settings sheet's development
    // block, off by default, never saved)

    /// Shows the diagnostic overlay (StageDiagnosticOverlay): the ear's
    /// levels, the beat, the surge, the pattern and the stage, as numbers.
    var diagnosticsOverlay = false
    /// Draws this pattern on every stage instead of the planned one
    /// (planStageVisualizer(…, override:)); nil is the automatic choice.
    var patternOverride: VisualizerKey? = nil

    private func applyDirection() {
        direction = linePartsSampler
            ? rulesDirection.map { sampleLineParts($0, lines: directionLines) }
            : rulesDirection
    }
    private(set) var schedule: ScheduledLine?
    /// The synced song goes on (useStageSource.ts `goesOn`, decision 5):
    /// neither a room quiet for silenceRearmMs nor past the outro. With an
    /// empty scheduled line (an interlude, a blank line, the intro before
    /// the first line) the stage is the song's interlude, not the clock.
    private(set) var scheduleGoesOn = false
    private(set) var pastOutro = false
    private(set) var roomQuiet = false
    /// When the recognition drop fired (monotonic ms) and the beat as it
    /// was then, for the drop's beat-head landing.
    private(set) var dropAtMs: Double?
    private(set) var dropBeat: (nextBeatAtMs: Double, periodMs: Double, confidence: Double)?
    /// The track the drop has been seen for; the nameplate waits for it.
    private(set) var confirmedTrackId: String?
    private(set) var lastError: String?
    /// The mic was refused (Expo's ListeningStatus 'denied'): the status
    /// word reads MIC OFF until a start is tried again.
    private(set) var micDenied = false
    /// A mic failure that is not a refusal (Expo's 'error' status).
    var micError: Bool { !listening && lastError != nil && !micDenied }
    /// How the last match attempt ended, in plain diagnostic detail (the
    /// ShazamKit error's domain and code, a timeout, a dead engine). The
    /// user-facing words stay the Expo copy in `recognition.message`; this
    /// line exists so a device report can tell a refused session from a
    /// song that was not found. Kept while the automatic retry runs and
    /// cleared by a match (like `failureMessage`).
    private(set) var matchDiagnostic: String?
    /// The words of the last failed attempt (the Expo copy from
    /// `recognition.message`), kept while the automatic retry runs: the
    /// controller clears its own message when an attempt starts, and
    /// without a button the next attempt starts by itself. Cleared by a
    /// match.
    private(set) var failureMessage: String?
    /// The name of the follower's cue that started the last attempt, for
    /// the settings sheet's development block, so a device report can say
    /// which rule asked ShazamKit again.
    private(set) var lastFollowCue: String?
    /// The latest raw ear frame, for the ear tab's meters.
    private(set) var frame: EarFrame?
    /// The visualizer pattern chosen for the current song (the pattern
    /// selection's verdict, the pattern book's memory of the track, or the
    /// fallback of a song that could not be observed). Nil until a song's
    /// pattern is known; the stage draws `bars` meanwhile
    /// (selectPattern.ts / patternStore.ts).
    private(set) var songPattern: VisualizerKey?
    /// The acoustic summary the current song's pattern was chosen from;
    /// nil when the pattern came from the book. For the settings sheet's
    /// pattern reading (patternReading.ts).
    private(set) var patternSummary: AcousticSummary?
    /// The pattern reading for the settings sheet's development block.
    var patternReading: PatternReading? {
        songPattern.map {
            PatternReading(
                key: $0, version: PatternRules.version, summary: patternSummary, fallback: patternGaveUp
            )
        }
    }

    // MARK: Per-frame values (read by the stage's TimelineView, not observed)

    @ObservationIgnored private(set) var latestBeat: BeatState = .quiet
    @ObservationIgnored private(set) var lastOnsetAtMs: Double = 0
    @ObservationIgnored private(set) var surgeValue: Double = 0
    @ObservationIgnored private(set) var envelopeLow: Double = 0
    @ObservationIgnored private(set) var envelopeMid: Double = 0
    @ObservationIgnored private(set) var envelopeHigh: Double = 0
    /// The latest raw ear frame, unobserved (the diagnostic overlay reads
    /// it on its own clock; `frame` above is observed by the ear's meters).
    @ObservationIgnored private(set) var latestFrame: EarFrame?
    /// The current song's observer ran out of time (OBSERVE_LIMIT_MS)
    /// without enough sound: the song shows fallbackPattern's key, which is
    /// not remembered (BRIEF25, Expo c6539cd). For the overlay and the
    /// pattern reading. Set in the same turn as `songPattern`, whose change
    /// is what the views observe.
    @ObservationIgnored private var patternGaveUp = false

    /// Where the current song's pattern stands, for the overlay.
    var patternSource: PatternSourceState {
        if let observer = patternObserver {
            return .observing(heardMs: observer.heardSoFarMs, elapsedMs: observer.elapsedSoFarMs)
        }
        if patternGaveUp { return .gaveUp }
        if songPattern != nil { return patternSummary == nil ? .recalled : .chosen }
        return .none
    }

    // MARK: Machinery

    @ObservationIgnored private let settingsModel: SettingsModel
    @ObservationIgnored private let listener = EarListener()
    @ObservationIgnored private let controller = RecognitionController()
    @ObservationIgnored private let engine = BeatEngine()
    @ObservationIgnored private let profile = EnergyProfile()
    /// The song follower (songFollow.ts, Expo design spec §10.1) with the
    /// button-less retry rule on. Sure reasons: sound returning, the
    /// outro, and an unconfirmed room with sound in it after
    /// `unconfirmedRetryDelayMs`. Guesses, rate-limited per song: a short
    /// gap, a sustained change of the sound, sound going on after the
    /// outro. The patrol: `followPatrolMs` after the last match ended
    /// with a song confirmed and sound going on (the phone's SHSession
    /// matches once per attempt, so nothing else would notice a track
    /// that follows another with no gap). It only decides when to ask ShazamKit again; the stage
    /// keeps its song until a new answer is confirmed.
    @ObservationIgnored private let follower = SongFollower(
        retryUnconfirmedAfterMs: unconfirmedRetryDelayMs
    )
    /// The shift watch (songShift.ts): fed by the ear while a recognized
    /// song is on stage, it counts the sustained changes of the sound
    /// the follower reads. Starts over with each new track.
    @ObservationIgnored private let shiftWatch = SongShiftWatch()
    @ObservationIgnored private var shiftTrackId: String?
    @ObservationIgnored private var shiftCount = 0
    /// The track that was on stage when the running (or last) attempt was
    /// started by a guess or the patrol; nil when it was started by a sure
    /// reason. A guess or a patrol that fails leaves its song confirmed
    /// (Expo §10.1: a wrong guess costs one match request and nothing
    /// else), so the retry rule must not read that failure as an
    /// unconfirmed room. For the patrol this also keeps its back-off: an
    /// unanswered patrol doubles the next wait instead of turning the room
    /// into an unconfirmed one that is retried every few seconds.
    @ObservationIgnored private var guessTrackId: String?

    @ObservationIgnored private var heardSound = false
    @ObservationIgnored private var frozenBar = 0
    @ObservationIgnored private var silentSinceMs: Double?
    @ObservationIgnored private var previousPulse: Double = 0
    @ObservationIgnored private var lastPublishedTs: Double?
    @ObservationIgnored private var surgeLastTs: Double?
    @ObservationIgnored private var accentLine = false
    @ObservationIgnored private var lastEnvelopeTs: Double?

    /// The pattern book: patterns remembered per track, in the documents
    /// directory beside the settings file (patternStore.ts).
    @ObservationIgnored private let patternBook = PatternBook(store: FilePatternStore(
        directory: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
    ))
    /// The pattern observer hearing the current song, and the track it
    /// hears (selectPattern.ts's usePatternSelection).
    @ObservationIgnored private var patternObserver: PatternObserver?
    @ObservationIgnored private var patternWatchTrackId: String?

    @ObservationIgnored private var previousSchedule: ScheduledLine?
    @ObservationIgnored private var scheduleLinesToken: [LyricLine]?
    @ObservationIgnored private var lastRecognizedTrackId: String?
    @ObservationIgnored private var directionKey: String?
    @ObservationIgnored private var schedulerTask: Task<Void, Never>?

    static func nowMs() -> Double {
        MonotonicClock.nowMs()
    }

    init(settingsModel: SettingsModel) {
        self.settingsModel = settingsModel
        controller.onStateChange = { [weak self] state in
            guard let self else { return }
            self.recognition = state
            if let message = state.message { self.failureMessage = message }
            self.handleResultChange()
            // A finished attempt may have moved the anchor: the schedule
            // is brought up to date at once instead of on the next 50 ms
            // tick (useStageSource.ts runs one immediate tick too).
            // Not while the mic is going down: that change comes from
            // the controller's cancel, which must not start an attempt.
            if state.phase == .idle, self.listening { self.tick() }
        }
        controller.startMatchHandler = { [weak self] in self?.beginNativeMatch() }
        controller.cancelMatchHandler = { [weak self] in self?.listener.cancelMatching() }
        schedulerTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 50_000_000)
                guard let self else { return }
                self.tick()
            }
        }
    }

    // MARK: - Listening

    /// Starts the mic. Called by the stage whenever it is on screen and
    /// the app is active (StageView): listening is not something the user
    /// switches on, it is what an open app does. A no-op while listening.
    func start() {
        guard !listening else { return }
        listening = true
        micRequesting = true
        lastError = nil
        micDenied = false
        heardSound = false
        controller.setListening(true)
        PhoneWatchBridge.shared.sendNowPlaying(WatchNowPlaying(state: "listening"))
        listener.start(
            onFrame: { [weak self] frame in self?.receive(frame) },
            onError: { [weak self] code in
                guard let self else { return }
                switch code {
                case .interrupted:
                    break // the engine restarts itself when the interruption ends
                case .microphoneDenied:
                    self.lastError = "マイクの使用が許可されていません。設定アプリで許可してください。"
                    self.micDenied = true
                    self.listeningDidFail()
                case .audioSetupFailed:
                    // The Expo ear's words for this failure (useNativeEar.ts).
                    self.lastError = "マイクを開始できませんでした。もう一度試してください。"
                    self.listeningDidFail()
                case .matchTimeout, .matchFailed, .invalidMatch:
                    break // match errors arrive through the match callbacks
                }
            }
        )
    }

    /// The mic was refused or could not start: listening is over, so the
    /// screen may sleep again (useKeepScreenOn.ts releases the moment
    /// listening stops, whatever stopped it) and the beat state that
    /// belonged to the dead session is dropped.
    private func listeningDidFail() {
        // Whatever the ear kept of a half-started engine goes with the
        // error state, so the retry starts from nothing (useNativeEar.ts
        // stops the native side on every error).
        listener.stop()
        listening = false
        micRequesting = false
        controller.setListening(false)
        UIApplication.shared.isIdleTimerDisabled = false
        engine.reset()
        profile.reset()
        follower.reset()
        shiftWatch.reset()
        shiftCount = 0
        latestBeat = .quiet
        beat = .quiet
    }

    /// The lifecycle's stop (Expo design spec §10.2: there is no stop
    /// control, but the ear stops when the app goes to the background and
    /// starts again when it comes back; StageView calls both). The song
    /// on stage and its anchor are kept: the clock keeps counting, and
    /// the first sound after the return asks ShazamKit again.
    func stop() {
        guard listening else { return }
        listener.stop()
        listening = false
        micRequesting = false
        // The pattern observer is kept (useStageSource.ts keeps its watch
        // across a stop): a song that was still being observed when the
        // app left the screen goes on being observed when it returns.
        controller.setListening(false)
        engine.reset()
        profile.reset()
        follower.reset()
        shiftWatch.reset()
        shiftCount = 0
        latestBeat = .quiet
        beat = .quiet
        surgeValue = 0
        surgeLastTs = nil
        // The Expo stage writes a zero frame when listening stops: the
        // envelopes and the pulse memory do not survive into the next
        // session.
        envelopeLow = 0
        envelopeMid = 0
        envelopeHigh = 0
        lastEnvelopeTs = nil
        previousPulse = 0
        silentSinceMs = nil
        frozenBar = 0
        roomQuiet = false
        UIApplication.shared.isIdleTimerDisabled = false
        PhoneWatchBridge.shared.sendNowPlaying(WatchNowPlaying(state: "idle"))
    }

    // There is no recognize() / cancel for the UI any more (the owner's
    // design, 2026-12-02: an open app is already listening, so an
    // unconfirmed room is read on its own and there is no button). Every
    // attempt is started by the song follower in tick().

    private func beginNativeMatch() {
        // The last failure's words and diagnostic stay up while the next
        // attempt runs (attempts restart on their own now, and clearing
        // them here would erase the reason seconds after it appeared).
        // A match clears them.
        listener.startMatching(
            timeoutMs: 20_000,
            onMatch: { [weak self] match in
                self?.matchDiagnostic = nil
                self?.failureMessage = nil
                self?.controller.handleMatch(RecognitionMatchInfo(
                    trackId: match.trackId,
                    title: match.title,
                    artist: match.artist,
                    artworkUrl: match.artworkURL?.absoluteString,
                    currentOffsetMs: match.currentOffsetMs,
                    matchedAtMonotonicMs: match.matchedAtNativeMs
                ))
            },
            onMatchError: { [weak self] code in
                guard let self else { return }
                // No engine to match on: the Expo module's rejected promise,
                // which its catch turns into the match_failed copy.
                if code == .audioSetupFailed {
                    self.controller.handleMatchStartFailure()
                } else {
                    self.controller.handleMatchError(code: code.rawValue)
                }
            },
            onMatchDiagnostic: { [weak self] detail in
                self?.matchDiagnostic = detail
            }
        )
    }

    // MARK: - Ear frames -> beat engine, surge, publish

    private func receive(_ frame: EarFrame) {
        // A frame after stop() (already queued on the main queue) is not
        // the ear running again.
        guard listening else { return }
        if micRequesting {
            // The ear is running: Expo's 'requesting' -> 'listening'. The
            // screen is held awake from here (useKeepScreenOn.ts).
            micRequesting = false
            UIApplication.shared.isIdleTimerDisabled = true
        }
        self.frame = frame
        latestFrame = frame
        PhoneWatchBridge.shared.sendFeatures(WatchFeatures(
            rms: Double(frame.rms), low: Double(frame.low),
            mid: Double(frame.mid), high: Double(frame.high)
        ))

        let ts = frame.hostTimeSeconds * 1_000
        let pushed = engine.push(BeatFeatures(
            timestampMs: ts,
            rms: Double(frame.rms), low: Double(frame.low),
            mid: Double(frame.mid), high: Double(frame.high)
        ))
        heardSound = heardSound || Double(frame.rms) >= BeatConstants.silenceRms
        var raw = pushed
        if !heardSound { raw.silence = true }

        if !raw.silence {
            silentSinceMs = nil
            frozenBar = raw.bar
        } else if silentSinceMs == nil {
            silentSinceMs = Self.nowMs()
        }
        let quiet = silentSinceMs.map { Self.nowMs() - $0 >= silenceRearmMs } ?? false
        if quiet != roomQuiet { roomQuiet = quiet }

        var next = raw
        if raw.silence { next.bar = frozenBar }
        latestBeat = next

        // Band envelopes for the stage's meter: attack 20 ms, release 150 ms.
        let dt = lastEnvelopeTs.map { ts - $0 } ?? 20
        lastEnvelopeTs = ts
        envelopeLow = Self.follow(envelopeLow, toward: Double(frame.low), dtMs: dt)
        envelopeMid = Self.follow(envelopeMid, toward: Double(frame.mid), dtMs: dt)
        envelopeHigh = Self.follow(envelopeHigh, toward: Double(frame.high), dtMs: dt)

        // The pattern observer hears the confirmed song (its samples are
        // the beat's, as in usePatternSelection): a verdict is remembered
        // in the book and becomes the stage's pattern.
        if let observer = patternObserver, let watchId = patternWatchTrackId {
            let verdict = observer.push(PatternSample(
                timestampMs: ts, bpm: next.bpm, confidence: next.confidence,
                energy: next.energy, low: Double(frame.low), mid: Double(frame.mid),
                high: Double(frame.high), silence: next.silence
            ))
            switch verdict {
            case .chosen(let key):
                patternBook.remember(watchId, key)
                songPattern = key
                patternSummary = observer.summary()
                patternObserver = nil
            case .gaveUp(let key):
                // Not enough sound in time: the last row's pick is shown
                // for the song and not put in the book, so the song is
                // observed again the next time it is confirmed.
                patternGaveUp = true
                patternSummary = nil
                songPattern = key
                patternObserver = nil
            case .observing:
                break
            }
        }

        // The shift watch listens to the recognized song only.
        if shiftTrackId != nil, shiftWatch.push(SongShiftFrame(
            timestampMs: ts, energy: next.energy, low: Double(frame.low),
            mid: Double(frame.mid), high: Double(frame.high), silence: next.silence
        )) {
            shiftCount += 1
        }

        // The surge: the acoustic profile OR the accent line on stage.
        let acoustic = profile.push(EnergySample(
            timestampMs: ts, energy: next.energy, low: Double(frame.low),
            confidence: next.confidence, silence: next.silence, periodMs: next.periodMs
        ))
        let target = max(acoustic.strength, accentLine ? 1 : 0)
        surgeValue = SurgeMath.smoothSurge(
            current: surgeValue, target: target,
            dtMs: surgeLastTs.map { ts - $0 } ?? 0
        )
        surgeLastTs = ts

        if next.pulse > previousPulse { lastOnsetAtMs = ts }
        let newPulseHead = next.pulse > previousPulse
        previousPulse = next.pulse
        if newPulseHead || lastPublishedTs == nil || ts - (lastPublishedTs ?? 0) >= 60 {
            lastPublishedTs = ts
            beat = next
        }
    }

    private static func follow(_ current: Double, toward target: Double, dtMs: Double) -> Double {
        let tau = target > current ? 20.0 : 150.0
        if dtMs <= 0 { return current }
        return current + (target - current) * (1 - exp(-dtMs / tau))
    }

    // MARK: - Result changes: direction, drop, watch

    private func handleResultChange() {
        let result = recognition.result
        let track = result?.track
        confirmedTrackId = track?.trackId
        // The shift watch starts over with each new song (a re-anchor of
        // the same song keeps what it has learned).
        if track?.trackId != shiftTrackId {
            shiftTrackId = track?.trackId
            shiftWatch.reset()
            shiftCount = 0
        }
        if track == nil {
            // No song: no pattern, no observer (the stage draws `bars`).
            songPattern = nil
            patternSummary = nil
            patternObserver = nil
            patternWatchTrackId = nil
            patternGaveUp = false
        }

        // The direction of the recognized song. Without lines the rules
        // still give it a palette and texture, drawn from the seed.
        var lines: [String] = []
        if case .timestamped(_, let timedLines, _) = result {
            lines = timedLines.map(\.text)
        }
        let newDirectionKey: String?
        if let track {
            newDirectionKey = track.trackId + "|" + lines.joined(separator: "\u{1}")
        } else {
            newDirectionKey = nil
        }
        if newDirectionKey != directionKey {
            directionKey = newDirectionKey
            rulesDirection = track.map { directSongByRules(lines: lines, seed: "\($0.artist)/\($0.title)") }
            directionLines = lines
            applyDirection()
        }

        // The recognition drop: once per new trackId. A re-anchor of the
        // same track does not fire; neither does a result -> idle.
        if let track, track.trackId != lastRecognizedTrackId {
            lastRecognizedTrackId = track.trackId
            let now = Self.nowMs()
            dropAtMs = now
            dropBeat = (latestBeat.nextBeatAtMs ?? 0, latestBeat.periodMs ?? 0, latestBeat.confidence)
            profile.reset()
            // The song's visualizer pattern: the book's memory if it has
            // one, otherwise an observer hears the song and chooses
            // (selectPattern.ts). A re-anchor of the same track does not
            // restart either.
            patternSummary = nil
            patternGaveUp = false
            if let recalled = patternBook.recall(track.trackId) {
                songPattern = recalled
                patternObserver = nil
                patternWatchTrackId = track.trackId
            } else {
                songPattern = nil
                patternObserver = PatternObserver(seed: "\(track.artist)/\(track.title)")
                patternWatchTrackId = track.trackId
            }
            PhoneWatchBridge.shared.sendNowPlaying(WatchNowPlaying(
                state: "matched", title: track.title, artist: track.artist,
                lyricLine: currentLineText()
            ))
        }
    }

    private func currentLineText() -> String? {
        guard let schedule, schedule.index >= 0, !schedule.isEmpty,
              case .timestamped(_, let lines, _) = recognition.result,
              schedule.index < lines.count
        else { return nil }
        return lines[schedule.index].text
    }

    // MARK: - The 50 ms scheduler tick

    private func tick() {
        let now = Self.nowMs()
        var outroNow = false
        // The lyrics are over (the last line has had its tail): told to
        // the follower, never shown.
        var afterLyrics = false

        if case .timestamped(_, let lines, let anchor) = recognition.result {
            if scheduleLinesToken != lines {
                // A different song (or its lines) starts the schedule over;
                // a new anchor for the same lines keeps the previous line.
                scheduleLinesToken = lines
                previousSchedule = nil
            }
            let positionMs = songPositionMs(anchor: anchor, nowMonotonicMs: now)
            let outro = isPastOutro(lines: lines, positionMs: positionMs)
            outroNow = outro
            afterLyrics = isPastLastLine(lines: lines, positionMs: positionMs)
            let quiet = silentSinceMs.map { now - $0 >= silenceRearmMs } ?? false
            let goesOn = !(outro || quiet)
            if goesOn != scheduleGoesOn { scheduleGoesOn = goesOn }
            let next: ScheduledLine
            if outro || quiet {
                if let previous = previousSchedule, previous.index == -1, previous.isEmpty {
                    next = previous
                } else {
                    next = ScheduledLine(index: -1, startedAtMs: now, isEmpty: true)
                }
            } else {
                next = scheduleLine(
                    lines: lines, positionMs: positionMs, beat: latestBeat,
                    nowMonotonicMs: now, previous: previousSchedule
                )
            }
            let lineChanged = next != previousSchedule
            if lineChanged || outro != pastOutro {
                previousSchedule = next
                schedule = next
                pastOutro = outro
                if lineChanged { lineDidChange(next, lines: lines) }
            }
        } else {
            if schedule != nil {
                schedule = nil
                previousSchedule = nil
                scheduleLinesToken = nil
            }
            if scheduleGoesOn { scheduleGoesOn = false }
            if pastOutro { pastOutro = false }
        }

        // The room asks for a (re-)recognition.
        let recognizing = recognition.phase == .listening || recognition.phase == .resolvingLyrics
        let cue = follower.push(SongFollowInput(
            nowMs: now,
            silence: latestBeat.silence,
            pastOutro: outroNow,
            afterLyrics: afterLyrics,
            shiftCount: shiftCount,
            trackId: followTrackId(),
            // The patrol's "was the last match answered" (acc7be9).
            answers: controller.answers,
            recognizing: recognizing,
            // Always on while the mic is: with no recognize button the
            // old 曲の自動読み取り switch could only turn the app off, so
            // it is gone from the sheet and its stored value is ignored.
            // Only a running ear can be matched (not one still starting).
            enabled: hearing
        ))
        if let cue {
            guessTrackId = cue.asksAboutTheSongOnStage ? recognition.result?.track?.trackId : nil
            lastFollowCue = cue.rawValue
            controller.recognize()
        }
    }

    /// The confirmed song as the follower sees it. A result whose last
    /// attempt failed in a way the old button offered to retry (the
    /// lyrics lookup failed, a re-recognition missed) is not a confirmed
    /// room: the retry rule takes the button's place. The exception is a
    /// failed guess about the song that is still on stage, which stays
    /// confirmed (see `guessTrackId`).
    private func followTrackId() -> String? {
        guard let trackId = recognition.result?.track?.trackId else { return nil }
        if recognition.retryable && trackId != guessTrackId { return nil }
        return trackId
    }

    private func lineDidChange(_ line: ScheduledLine, lines: [LyricLine]) {
        accentLine = false
        if line.index >= 0, !line.isEmpty, let direction, line.index < direction.lines.count {
            accentLine = direction.lines[line.index].accent
        }
        if line.index >= 0, !line.isEmpty, line.index < lines.count,
           let track = recognition.result?.track {
            PhoneWatchBridge.shared.sendNowPlaying(WatchNowPlaying(
                state: "matched", title: track.title, artist: track.artist,
                lyricLine: lines[line.index].text
            ))
        }
    }
}
