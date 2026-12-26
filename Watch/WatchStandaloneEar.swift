import Foundation
import MusicageCore
import MusicageEar
import Observation
import WidgetKit

/// The watch's own ear (standalone spike, SPIKE.md §8.9): the wrist is no
/// longer only a display for the phone. The watch records and matches on
/// its own, LRCLIB is fetched over the watch's own connection, and the
/// current lyric line is followed locally.
///
/// The microphone (BRIEF16, 2026-12-11): the phone's EarListener, the same
/// class and the same DSP. One AVAudioEngine tap feeds both the Shazam
/// signature (SHSession, `startContinuousMatching`) and the analyzer
/// (EarAnalyzer: 20 ms RMS + 3 bands), whose frames drive the listening
/// meter. Until then the ear was SHManagedSession, which records by itself
/// and exposes no levels: a meter beside it would have needed a second
/// recorder on the one microphone, which nothing documents as supported.
/// What the managed session did is kept, rule for rule:
/// - The microphone permission is asked on first use with the app's
///   NSMicrophoneUsageDescription (now by EarListener, through
///   AVAudioApplication, instead of by the session).
/// - Matching is continuous. A miss (a nil-error didNotFind) is not an
///   error and listening goes on; an unreadable match is skipped. The
///   20 s cap applies to the first match of a run, and only while no song
///   is held; when it fires the run ends and lands on `.noMatch`.
/// - The match is read the way EarListener always read it (shazamID /
///   title / artist / predictedCurrentMatchOffset, falling back to
///   matchOffset), stamped on MonotonicClock.
/// - Matching starts with the run's first analysis frame: frames only
///   flow once the engine runs, and matching needs a running engine.
///
/// Following the line (SPIKE.md §8.10, the "line stops advancing" report):
/// - The session is NOT cancelled at the first match. It stays in
///   continuous mode and every later match is one more observation for
///   the LyricFollower rules (LyricFollowSession in MusicageCore): the
///   same track re-anchors the clock when the heard position disagrees
///   with the estimate by the threshold or more (forwards or backwards),
///   smaller disagreements are ignored, and a different track replaces
///   the song (new nameplate, new lyrics lookup).
/// - The position is never advanced by a timer. `face(nowMs:)` computes
///   it from the anchor and MonotonicClock at the moment the face is
///   drawn (the view's TimelineView asks), so time the app did not run —
///   a dropped wrist, a suspended app, a slept device — is simply part of
///   the elapsed time and the face lands on the right line when it is
///   drawn again. MonotonicClock is the continuous clock: it counts the
///   slept time, which ProcessInfo.systemUptime (the previous basis) did
///   not.
///
/// No button (the owner's design, 2026-12-02: an open app is already
/// listening). The view reports the scene's phase through `setPresence`;
/// while the app is on screen and no session is running, one is opened —
/// at once the first time, and `unconfirmedRetryDelayMs` after a session
/// that ended on its own (nothing matched within the cap, or an error).
/// The rule is `autoListenWaitMs` in MusicageCore. Leaving the screen
/// closes the session and keeps the held song, which goes on being
/// followed by the clock; coming back opens a new session whose first
/// match re-anchors it by the follower's rules. There is no stop control.
///
/// "Leaving the screen" (the Digital Crown report, 2026-12-03: the
/// microphone indicator stayed on over the watch face) is decided by
/// ListenPresenceGate in MusicageCore, not by `.background` alone: the
/// background closes the session at once, and a scene that is merely
/// inactive (wrist down, something over the app, on its way out) closes
/// it `inactiveListenGraceMs` after it stopped being active.
///
/// The watch-face complication (2026-12-06): the face shows the title
/// and the current line of the song held here. It is another process, so
/// this object writes a snapshot of the followed song into the App
/// Group's UserDefaults and tells WidgetKit to reload (`publishFace`).
/// That happens when the song changes, when its lyrics land, on a
/// re-anchor and when the song is over — never for a line going by: the
/// complication's timeline carries the lines (ComplicationSnapshot.swift
/// in MusicageCore has the rules). Only strings and times are shared.
///
/// The listening meter (BRIEF16): while the wrist reads and holds no song,
/// the face shows a row of bars that answers the room. The ear frames go
/// into WatchListenMeter (MusicageCore), and the view's TimelineView asks
/// for a reading each time it draws (`meterReading(nowMs:)`). Only the
/// 0..1 levels are kept; no audio leaves EarListener.
@MainActor
@Observable
final class WatchStandaloneEar {
    enum Phase: Equatable {
        /// Before the app has been on screen for the first time.
        case idle
        /// Listening with no song held yet.
        case listening
        /// Matched; the lyrics lookup is in flight.
        case resolving
        case matched
        case noMatch
        case failed
    }

    private(set) var phase: Phase = .idle
    private(set) var track: Track?
    /// Failure detail for the small print (ShazamKit domain/code, or the
    /// LRCLIB error kind when only the lyrics fetch failed). The headline
    /// copy stays plain; this is the §8.8-style diagnostic, on the wrist.
    private(set) var diagnostic: String?
    /// True while the microphone session is running (before and after the
    /// first match).
    private(set) var hearing = false

    /// The microphone: one engine, one tap, matching and levels.
    @ObservationIgnored private let listener = EarListener()
    /// Bumped whenever a run starts or ends: a callback of an earlier run
    /// (queued before the stop reached the listener) is dropped.
    @ObservationIgnored private var runId: UInt64 = 0
    /// Whether this run's matching has been started (at its first frame).
    @ObservationIgnored private var matchStarted = false
    /// The last detail EarListener gave about how matching went, shown
    /// only if the run then fails (a timeout's note is not a failure).
    @ObservationIgnored private var pendingMatchDetail: String?
    /// The listening meter's state; fed per ear frame, read per draw.
    @ObservationIgnored private var meter = WatchListenMeter()
    @ObservationIgnored private var currentLanternSeed: UInt32?
    @ObservationIgnored private var lanternEnvelopeLevel = 0.0
    @ObservationIgnored private var lanternTimeMs = 0.0
    @ObservationIgnored private var lastLanternStepMs: Double?
    @ObservationIgnored private var lookupTask: Task<Void, Never>?
    /// The song being followed: track, timed lines, and the anchor rules.
    private let follow = LyricFollowSession()
    /// How each timed line is set on the face (BRIEF24), by line index;
    /// nil for a line without text. Empty until timed lyrics land.
    private var linePlans: [WatchLinePlan?] = []
    /// The last line set, for the stage it was set on: a line is composed
    /// once, not once per frame.
    @ObservationIgnored private var composed: (index: Int, aspect: Double, composition: WatchComposition)?
    private(set) var lyricEntranceFrames: [Double] = []
    private(set) var lyricEntranceAnchor: LyricAnchor?

    /// LRCLIB's answers by track for this run of the app (LRU, 64).
    private let lyricsCache = LyricsCache()

    /// Whether the app is on screen (the view's scene phase).
    @ObservationIgnored private var active = false
    /// When the last session ended on its own; nil when there was no such
    /// end (first start, or the session was closed by `setActive(false)`).
    @ObservationIgnored private var lastEndedAtMs: Double?
    @ObservationIgnored private var retryTask: Task<Void, Never>?
    /// The scene's reports, turned into "may the microphone be open".
    @ObservationIgnored private var gate = ListenPresenceGate()
    /// Asks the gate again when the grace of an inactive scene runs out.
    @ObservationIgnored private var graceTask: Task<Void, Never>?

    /// The complication's snapshot, in the App Group both targets share.
    private let faceStore = ComplicationSnapshotStore()
    /// What the store holds, as far as this object knows: read once,
    /// then kept in step with every write (this app is the only writer).
    @ObservationIgnored private var storedFace: ComplicationSnapshot?
    @ObservationIgnored private var storedFaceRead = false
    /// Writes "nothing playing" when the followed song's outro runs out.
    @ObservationIgnored private var songEndTask: Task<Void, Never>?

    /// The cap on a run's first match, ms (the phone's match timeout).
    private static let matchTimeoutMs: Double = 20_000

    // MARK: - On screen / off screen

    /// Called by the view with the scene's state, every time it changes
    /// (and once when the view appears). The rule is ListenPresenceGate
    /// in MusicageCore: active listens, the background stops at once, and
    /// an inactive scene stops `inactiveListenGraceMs` after it stopped
    /// being active — the timer for that runs here.
    func setPresence(_ presence: AppPresence) {
        gate.note(presence, nowMs: MonotonicClock.nowMs())
        applyGate(becameActive: presence == .active)
    }

    private func applyGate(becameActive: Bool) {
        graceTask?.cancel()
        graceTask = nil
        let nowMs = MonotonicClock.nowMs()
        guard gate.mayListen(nowMs: nowMs) else {
            setActive(false)
            return
        }
        if becameActive { setActive(true) }
        // Inactive within its grace: whatever is running goes on, and the
        // gate is asked again when the grace ends. The answer comes from
        // the clock, so a sleep that returns late still closes the session.
        guard let waitMs = gate.waitUntilStopMs(nowMs: nowMs) else { return }
        let sleepMs = Int(waitMs.rounded(.up)) + 20
        graceTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(sleepMs))
            guard !Task.isCancelled else { return }
            self?.applyGate(becameActive: false)
        }
    }

    /// On screen: listen (now, or after the retry wait). Off screen:
    /// close the session and keep what is held.
    private func setActive(_ nowActive: Bool) {
        active = nowActive
        if nowActive {
            // A lyrics lookup that died with a suspended app is asked again.
            if phase == .resolving, lookupTask == nil, let held = track {
                startLookup(for: held)
            }
            // The song may have ended while the app was not running.
            publishFace()
            scheduleListening()
        } else {
            retryTask?.cancel()
            retryTask = nil
            closeSession()
            lastEndedAtMs = nil
        }
    }

    /// Opens the session when the rule says so, or waits and asks again.
    private func scheduleListening() {
        retryTask?.cancel()
        retryTask = nil
        let wait = autoListenWaitMs(
            active: active,
            hearing: hearing,
            lastEndedAtMs: lastEndedAtMs,
            nowMs: MonotonicClock.nowMs()
        )
        guard let waitMs = wait else { return }
        if waitMs <= 0 {
            beginSession()
            return
        }
        let sleepMs = Int(waitMs.rounded(.up))
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(sleepMs))
            guard !Task.isCancelled else { return }
            self?.scheduleListening()
        }
    }

    private func beginSession() {
        // The last door before the microphone: never off screen, whatever
        // asked.
        guard !hearing, gate.mayListen(nowMs: MonotonicClock.nowMs()) else { return }
        // With a song held the face keeps following it; without one the
        // face says it is listening (the last failure's small print stays
        // until a match clears it).
        if follow.track == nil { phase = .listening }
        runId &+= 1
        let run = runId
        matchStarted = false
        pendingMatchDetail = nil
        meter.reset()
        hearing = true
        listener.start(
            onFrame: { [weak self] frame in self?.received(frame, run: run) },
            onError: { [weak self] code in self?.listenerFailed(code, run: run) }
        )
    }

    /// Stops the microphone (engine, tap, matching; the audio session is
    /// let go, so the indicator goes). The held song, its lines and a
    /// lyrics lookup in flight are left alone.
    private func closeSession() {
        runId &+= 1
        matchStarted = false
        pendingMatchDetail = nil
        listener.stop()
        hearing = false
        meter.reset()
    }

    /// The run ended on its own (nothing matched in time, or it failed):
    /// the microphone closes, and the next run waits `autoListenWaitMs`.
    private func endRun() {
        closeSession()
        if phase == .listening { phase = .noMatch }
        lastEndedAtMs = MonotonicClock.nowMs()
        scheduleListening()
    }

    // MARK: - The listening meter

    /// The meter at `nowMs` (MonotonicClock), stepped once: the view's
    /// TimelineView calls this each time it draws the row.
    func meterReading(nowMs: Double) -> WatchMeterReading {
        meter.step(nowMs: nowMs)
    }

    /// The lantern follows the same RMS and silence gate as the meter row,
    /// with its own clock and envelope.
    func lanternReading(seed: UInt32, nowMs: Double) -> Double {
        if seed != currentLanternSeed {
            currentLanternSeed = seed
            lanternEnvelopeLevel = 0
            lanternTimeMs = 0
            lastLanternStepMs = nil
        }

        let dt = frameDt(nowMs - (lastLanternStepMs ?? nowMs))
        lastLanternStepMs = nowMs
        lanternEnvelopeLevel = lanternEnvelope(
            lanternEnvelopeLevel,
            energy: meter.envelopeRms,
            silence: meter.silent(nowMs: nowMs) ? 1 : 0,
            gain: meter.gain,
            dtMs: dt
        )
        if lanternEnvelopeLevel > 0 { lanternTimeMs += dt }
        return lanternLight(seed: seed, timeMs: lanternTimeMs, envelope: lanternEnvelopeLevel)
    }

    func pauseLantern() {
        lastLanternStepMs = nil
    }

    /// Whether the face shows the listening meter: the wrist is reading
    /// and holds no song yet. Not `.noMatch` (the microphone is closed
    /// while the retry waits) and not `.resolving` (the song is settled;
    /// the lyrics are on their way).
    var showsListeningMeter: Bool {
        phase == .listening && hearing
    }

    // MARK: - The face's lines

    // Nothing here is advanced by a timer and nothing depends on the
    // microphone session: the view asks from a TimelineView, and each
    // answer is computed from the anchor and the clock at that moment.

    /// What the face shows under the nameplate at `nowMs`: the followed
    /// lines (with the song position they were computed at), the plain
    /// text of a song that has no timing, or nothing. Decided by
    /// LyricFollowSession; plain text is never handed out as lines.
    func face(nowMs: Double) -> LyricFace {
        guard phase == .matched else { return .none }
        return follow.face(nowMs: nowMs)
    }

    /// The face right now, on the app's one clock.
    func currentFace() -> LyricFace {
        face(nowMs: MonotonicClock.nowMs())
    }

    /// Whether the held song has timed lyrics (the face is then the stage).
    var hasTimedLyrics: Bool { !linePlans.isEmpty }

    /// The line in the current slot at `positionMs`, set on a stage
    /// `aspect` (height / width) tall, and how far into the line the song is.
    func lyricStage(
        at positionMs: Double, aspect: Double
    ) -> (plan: WatchLinePlan, composition: WatchComposition, elapsedMs: Double)? {
        guard let index = sungLyricIndex(lines: follow.lines, positionMs: positionMs),
              linePlans.indices.contains(index), let plan = linePlans[index] else { return nil }
        let composition: WatchComposition
        if let composed, composed.index == index, abs(composed.aspect - aspect) < 0.001 {
            composition = composed.composition
        } else {
            composition = watchCompose(plan, aspect: aspect)
            composed = (index, aspect, composition)
        }
        return (plan, composition, positionMs - follow.lines[index].startMs)
    }

    /// The whole text of a held song whose lyrics carry no timing, else
    /// nil. It does not change with the clock, so the view draws it
    /// outside its TimelineView. (Read through `phase`, which is what
    /// the view observes: the text only ever changes together with it.)
    var plainLyrics: String? {
        guard phase == .matched else { return nil }
        return follow.plainText
    }

    // MARK: - The run

    // Every callback below runs on the main queue (EarListener's default
    // callback queue) and carries the run it belongs to: a run that was
    // closed in the meantime is over, whatever its queued callbacks say.

    /// One 20 ms analysis frame of `run`.
    private func received(_ frame: EarFrame, run: UInt64) {
        guard run == runId, hearing else { return }
        let nowMs = MonotonicClock.nowMs()
        meter.push(
            WatchMeterFrame(
                timestampMs: frame.hostTimeSeconds * 1_000,
                rms: Double(frame.rms),
                low: Double(frame.low),
                mid: Double(frame.mid),
                high: Double(frame.high)
            ),
            receivedAtMs: nowMs
        )
        // The engine runs (frames flow), so matching can start. The cap
        // is for a run that holds no song; with one held the run listens
        // without a cap, and its matches re-anchor.
        guard !matchStarted else { return }
        matchStarted = true
        listener.startContinuousMatching(
            firstMatchTimeoutMs: follow.track == nil ? Self.matchTimeoutMs : nil,
            onMatch: { [weak self] match in self?.matched(match, run: run) },
            onMatchError: { [weak self] code in self?.matchEnded(code, run: run) },
            onMatchDiagnostic: { [weak self] detail in self?.noted(detail, run: run) }
        )
    }

    /// The microphone could not be had, or the engine stopped.
    private func listenerFailed(_ code: EarListener.ErrorCode, run: UInt64) {
        guard run == runId, hearing else { return }
        switch code {
        case .interrupted:
            // As on the phone: the engine restarts itself when the
            // interruption ends, and leaving the screen closes it anyway.
            return
        case .microphoneDenied:
            failRun(detail: "マイクの使用が許可されていません")
        case .audioSetupFailed:
            failRun(detail: "マイクを開始できませんでした")
        case .matchTimeout, .matchFailed, .invalidMatch:
            // Match errors arrive through the match callbacks.
            return
        }
    }

    private func noted(_ detail: String, run: UInt64) {
        guard run == runId else { return }
        pendingMatchDetail = detail
    }

    /// Matching reported a problem. Only a real error (or no engine to
    /// match on) fails the run; a timeout ends it as "nothing matched";
    /// an unreadable match is skipped and matching goes on.
    private func matchEnded(_ code: EarListener.ErrorCode, run: UInt64) {
        guard run == runId, hearing else { return }
        switch code {
        case .invalidMatch:
            if follow.track == nil {
                diagnostic = "照合結果に曲情報がありませんでした"
            }
            pendingMatchDetail = nil
        case .matchTimeout:
            // Nothing matched within the cap: the run lands on .noMatch,
            // and the last failure's small print is left as it was.
            pendingMatchDetail = nil
            endRun()
        case .matchFailed, .audioSetupFailed, .microphoneDenied, .interrupted:
            failRun(detail: pendingMatchDetail ?? code.rawValue)
        }
    }

    /// The run failed. With no song held the face says so (with the
    /// detail in the small print); with one held the face keeps following
    /// it by the clock, and only the re-anchoring ends with the run.
    private func failRun(detail: String) {
        if follow.track == nil {
            diagnostic = detail
            phase = .failed
        }
        pendingMatchDetail = nil
        endRun()
    }

    /// One match of `run`, as EarListener read it (first media item, its
    /// Shazam ID, the predicted current offset with matchOffset as the
    /// fallback, stamped on MonotonicClock — the basis of every anchor).
    private func matched(_ match: EarMatch, run: UInt64) {
        guard run == runId, hearing else { return }
        pendingMatchDetail = nil
        let track = Track(trackId: match.trackId, title: match.title, artist: match.artist)
        handle(HeardMatch(track: track, offsetMs: match.currentOffsetMs, observedAtMs: match.matchedAtNativeMs))
    }

    /// One match as plain values. (Not named "Observation": that is the
    /// module the @Observable macro's expansion refers to.)
    private struct HeardMatch {
        var track: Track
        var offsetMs: Double
        var observedAtMs: Double
    }

    /// One heard match, through the follower's rules.
    private func handle(_ heard: HeardMatch) {
        let outcome = follow.observe(
            track: heard.track,
            offsetMs: heard.offsetMs,
            observedAtMs: heard.observedAtMs
        )
        switch outcome {
        case .anchored, .trackChanged:
            // A new song: its nameplate now, its lyrics when they land.
            track = heard.track
            linePlans = []
            composed = nil
            lyricEntranceFrames = []
            lyricEntranceAnchor = nil
            diagnostic = nil
            phase = .resolving
            startLookup(for: heard.track)
        case .reanchored:
            lyricEntranceAnchor = follow.anchor
        case .ignored:
            break
        }
        // Every outcome is offered to the complication; the snapshot's
        // own rule keeps a match that changed nothing from being written.
        publishFace()
    }

    // MARK: - The complication

    /// Brings the complication's snapshot in step with the song held
    /// here. Called where the snapshot can stop being true (a match, the
    /// lyrics landing, the song's end, the app coming back on screen);
    /// whether anything is written is decided by
    /// `ComplicationSnapshot.needsWrite`, and the timelines are reloaded
    /// only after a write.
    private func publishFace() {
        if !storedFaceRead {
            storedFace = faceStore.read()
            storedFaceRead = true
        }
        // The two clocks are read together: the position is true at
        // `savedAt`.
        let snapshot = follow.complicationSnapshot(nowMs: MonotonicClock.nowMs(), savedAt: Date())
        scheduleSongEnd(for: snapshot)
        guard snapshot.needsWrite(over: storedFace) else { return }
        // Without the App Group nothing can be stored; the complication
        // then stays the launcher.
        guard faceStore.write(snapshot) else { return }
        storedFace = snapshot
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// While a song with timed lines is followed, comes back when its
    /// outro has run out, so that "nothing playing" is written. The
    /// complication does not depend on it — its timeline already ends
    /// with the launcher — and a suspended app simply runs this late.
    private func scheduleSongEnd(for snapshot: ComplicationSnapshot) {
        songEndTask?.cancel()
        songEndTask = nil
        guard snapshot.state == .following, let endsAt = snapshot.endsAt else { return }
        let waitMs = Int((endsAt.timeIntervalSince(snapshot.savedAt) * 1_000).rounded(.up)) + 50
        songEndTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(waitMs))
            guard !Task.isCancelled else { return }
            self?.publishFace()
        }
    }

    // MARK: - Lyrics

    private func startLookup(for track: Track) {
        lookupTask?.cancel()
        lookupTask = nil
        // What LRCLIB already answered for this track this session (the
        // phone's rule, lyricsCache.ts): a song that comes round again is
        // not fetched again. A failed fetch is never stored.
        let known = lyricsCache.get(track.trackId)
        if known.known {
            finishLookup(track: track, record: known.record, note: nil)
            return
        }
        lookupTask = Task { [weak self] in
            var record: LrclibLyricsRecord?
            var note: String?
            do {
                record = try await LrclibClient().lookup(track: track)
                self?.lyricsCache.set(track.trackId, record: record)
            } catch let error as LrclibRequestError {
                note = "歌詞取得: \(error.kind.rawValue)"
            } catch {
                note = "歌詞取得: network"
            }
            guard !Task.isCancelled else { return }
            self?.finishLookup(track: track, record: record, note: note)
        }
    }

    private func finishLookup(track: Track, record: LrclibLyricsRecord?, note: String?) {
        // The room may have moved on to another song while this was out
        // (that song's own lookup is then the one in `lookupTask`).
        guard follow.trackId == track.trackId, let anchor = follow.anchor else { return }
        lookupTask = nil
        diagnostic = note
        switch resolveLyrics(track: track, record: record, anchor: anchor) {
        case .timestamped(_, let syncedLines, _):
            // The anchor stays the follower's; only the lines are taken.
            follow.setLines(syncedLines, forTrackId: track.trackId)
            linePlans = watchLinePlans(lines: syncedLines, seed: "\(track.artist)/\(track.title)")
            composed = nil
            let frames = zip(syncedLines, linePlans).flatMap { line, plan -> [Double] in
                guard let plan else { return [] }
                let duration = plan.timing.entranceMs
                let frames = Int(ceil(duration / (1_000.0 / 30)))
                guard frames > 0 else { return [line.startMs] }
                return (0...frames).map { frame in
                    line.startMs + duration * Double(frame) / Double(frames)
                }
            }
            lyricEntranceFrames = Set(frames).sorted()
            lyricEntranceAnchor = anchor
        case .plain(_, let text):
            // No timing: nothing to follow. The face shows the text as
            // what it is, with a note, instead of two "lines" that never
            // move (the build 9 report).
            follow.setPlainText(text, forTrackId: track.trackId)
        case .instrumental, .lyricsUnavailable, .notRecognized:
            break
        }
        phase = .matched
        // The lines (or the lack of them) are known now.
        publishFace()
    }
}
