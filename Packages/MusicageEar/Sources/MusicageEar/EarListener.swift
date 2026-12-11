#if os(iOS) || os(watchOS)
import AVFoundation
import Foundation
import MusicageCore
import ShazamKit

/// The microphone side of the Expo app's ExpoMusicageEarModule.swift
/// (commit 63e4e68) as a plain class, for the phase-1 spike.
///
/// Kept from the Expo module: the graph (inputNode -> analysisMixer at 48 kHz
/// mono -> mainMixerNode with outputVolume 0), the single tap that feeds both
/// the analyzer and, while a match is requested, ShazamKit (SHSession via the
/// MatchSink in EarMatcher.swift — the same SHSession + matchStreamingBuffer
/// approach as the Expo module; SHManagedSession would run its own recording
/// and fight this engine for the audio session), the audio-session handling,
/// interruption handling, and the threading (all state on `controlQueue`;
/// the tap thread touches only the analyzer and the sink it captured).
///
/// Removed: ExpoModulesCore (Module, definition(), sendEvent, Promise) in
/// favour of callbacks; `now()`.
///
/// Changed from the Expo module: the clock. The module stamped matches
/// with ProcessInfo.systemUptime and frames with the buffer's hostTime
/// (both mach_absolute_time, which stops while the device sleeps). Here
/// both are on MonotonicClock (MusicageCore), the continuous clock the
/// lyric anchor math runs on: matches are stamped from it directly and
/// frame stamps are shifted onto it in the tap.
///
/// Callbacks run on `callbackQueue` (main by default). As in the Expo module,
/// no audio samples leave this class: only EarFrame / EarMatch values and
/// error codes. Matching sends only the ShazamKit fingerprint to Apple,
/// exactly as the Expo app does.
///
/// The watch (BRIEF16, 2026-12-11) uses this class too, in place of
/// SHManagedSession: the managed session records on its own and exposes no
/// levels, so a meter beside it would need a second recorder on the same
/// microphone. Here one tap feeds both. The watch matches with
/// `startContinuousMatching` (the session keeps streaming after a match, as
/// the managed session's `results` did); the phone's `startMatching` is
/// unchanged.
public final class EarListener {
  public enum ErrorCode: String {
    case microphoneDenied = "microphone_denied"
    case audioSetupFailed = "audio_setup_failed"
    case interrupted
    case matchTimeout = "match_timeout"
    case matchFailed = "match_failed"
    case invalidMatch = "invalid_match"
  }

  private let controlQueue = DispatchQueue(label: "musicage.ear.control")
  private let callbackQueue: DispatchQueue

  private var engine: AVAudioEngine?
  private var analysisMixer: AVAudioMixerNode?
  private var analyzer: EarAnalyzer?
  private var interruptionObserver: NSObjectProtocol?
  private var sessionActive = false
  /// Bumped by every stop, so a permission answer that arrives after a stop
  /// knows it was cancelled and does not start the engine.
  private var listenGeneration: UInt64 = 0

  private var onFrame: ((EarFrame) -> Void)?
  private var onError: ((ErrorCode) -> Void)?

  // Matching state (controlQueue only, as in the Expo module).
  private let matchSink = MatchSink()
  private var matching = false
  /// The watch's mode: a match does not end the matching, and an
  /// unreadable match is reported without ending it either.
  private var continuous = false
  private var shazamSession: SHSession?
  private var sessionDelegate: EarSessionDelegate?
  private var matchTimer: DispatchWorkItem?
  private var onMatch: ((EarMatch) -> Void)?
  private var onMatchError: ((ErrorCode) -> Void)?
  /// Plain-text detail about how the last match ended (the ShazamKit
  /// error's domain and code, a timeout, a refusal to start), for the
  /// stage's diagnostic line. The Expo module collapsed all of this into
  /// its error codes, which left a refused session indistinguishable from
  /// a network failure on the device; the detail is diagnostic only and
  /// never leaves the device.
  private var onMatchDiagnostic: ((String) -> Void)?

  public init(callbackQueue: DispatchQueue = .main) {
    self.callbackQueue = callbackQueue
  }

  deinit {
    // Same job as the Expo module's OnDestroy, but called directly: every block
    // queued on controlQueue holds `self`, so none can be pending here, and the
    // last release may itself happen on controlQueue (a sync would deadlock).
    stopLocked()
  }

  /// Asks for the microphone if needed, then starts the engine.
  public func start(onFrame: @escaping (EarFrame) -> Void, onError: @escaping (ErrorCode) -> Void) {
    controlQueue.async {
      self.onFrame = onFrame
      self.onError = onError
      let generation = self.listenGeneration
      AVAudioApplication.requestRecordPermission { granted in
        self.controlQueue.async {
          guard generation == self.listenGeneration else { return } // stopped while the prompt was up
          if granted {
            self.startEngine()
          } else {
            self.emit(.microphoneDenied)
          }
        }
      }
    }
  }

  public func stop() {
    controlQueue.async { self.stopLocked() }
  }

  /// Starts matching the running tap's audio against the Shazam catalog
  /// (the Expo module's listenForMatch). The engine must already be running
  /// via `start`; without it the match fails with .audioSetupFailed.
  /// A no-match miss is not an error: matching continues until a match, the
  /// timeout, or `cancelMatching`.
  public func startMatching(
    timeoutMs: Double,
    onMatch: @escaping (EarMatch) -> Void,
    onMatchError: @escaping (ErrorCode) -> Void,
    onMatchDiagnostic: ((String) -> Void)? = nil
  ) {
    controlQueue.async {
      self.onMatch = onMatch
      self.onMatchError = onMatchError
      self.onMatchDiagnostic = onMatchDiagnostic
      self.beginMatch(timeoutMs: timeoutMs, continuous: false)
    }
  }

  /// The watch's matching (it replaces SHManagedSession's `results`):
  /// the session keeps streaming after a match and reports every later
  /// one, so a held song can be re-anchored. `firstMatchTimeoutMs` caps
  /// the wait for the first match only (`.matchTimeout`, matching ends);
  /// nil means no cap. A match whose song or position cannot be read is
  /// reported as `.invalidMatch` and matching goes on. A real ShazamKit
  /// error ends it with `.matchFailed`, as in `startMatching`. The engine
  /// must already be running via `start` (else `.audioSetupFailed`).
  public func startContinuousMatching(
    firstMatchTimeoutMs: Double?,
    onMatch: @escaping (EarMatch) -> Void,
    onMatchError: @escaping (ErrorCode) -> Void,
    onMatchDiagnostic: ((String) -> Void)? = nil
  ) {
    controlQueue.async {
      self.onMatch = onMatch
      self.onMatchError = onMatchError
      self.onMatchDiagnostic = onMatchDiagnostic
      self.beginMatch(timeoutMs: firstMatchTimeoutMs, continuous: true)
    }
  }

  public func cancelMatching() {
    controlQueue.async { self.endMatch() }
  }

  // MARK: - controlQueue only

  private func emit(_ code: ErrorCode) {
    guard let onError else { return }
    callbackQueue.async { onError(code) }
  }

  private func emitMatchError(_ code: ErrorCode) {
    guard let onMatchError else { return }
    callbackQueue.async { onMatchError(code) }
  }

  private func emitMatchDiagnostic(_ detail: String) {
    guard let onMatchDiagnostic else { return }
    callbackQueue.async { onMatchDiagnostic(detail) }
  }

  /// "domain code" of a ShazamKit failure, e.g. "com.apple.ShazamKit 202"
  /// (the App Service / entitlement is missing) — the one fact that tells
  /// a refused session apart from a song that simply was not found.
  private static func diagnostic(of error: Error) -> String {
    let ns = error as NSError
    return "\(ns.domain) \(ns.code)"
  }

  private func startEngine() {
    if let engine {
      // Already set up. Restart only if an interruption left it stopped.
      if !engine.isRunning {
        do {
          try activateAudioSession()
          try engine.start()
        } catch {
          stopLocked()
          emit(.audioSetupFailed)
        }
      }
      return
    }

    do {
      let audioSession = AVAudioSession.sharedInstance()
      try audioSession.setCategory(.playAndRecord, mode: .measurement, options: [.mixWithOthers])
      try activateAudioSession()

      let engine = AVAudioEngine()
      let inputNode = engine.inputNode
      let inputFormat = inputNode.inputFormat(forBus: 0)
      guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
        throw EarSetupError.noInput
      }
      guard let monoFormat = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1) else {
        throw EarSetupError.badFormat
      }

      let analysisMixer = AVAudioMixerNode()
      engine.attach(analysisMixer)
      engine.connect(inputNode, to: analysisMixer, format: inputFormat)
      engine.connect(analysisMixer, to: engine.mainMixerNode, format: monoFormat)
      // Never play the mic back. The tap below is on analysisMixer, before this mute.
      engine.mainMixerNode.outputVolume = 0

      guard let analyzer = EarAnalyzer(sampleRate: 48_000) else {
        throw EarSetupError.analyzerUnavailable
      }
      let callbackQueue = self.callbackQueue
      let onFrame = self.onFrame
      let sink = matchSink

      // Assign before installing the tap so a setup failure can clean up.
      self.engine = engine
      self.analysisMixer = analysisMixer
      self.analyzer = analyzer

      analysisMixer.installTap(onBus: 0, bufferSize: 1024, format: monoFormat) { pcm, when in
        if let shazam = sink.current() {
          shazam.matchStreamingBuffer(pcm, at: when)
        }
        guard let channels = pcm.floatChannelData else { return }
        let frameCount = Int(pcm.frameLength)
        // The buffer's hostTime is mach_absolute_time, which stops while
        // the device sleeps. Every stamp the app compares (anchors, the
        // scheduler's now, beat heads) is on MonotonicClock, so the frame
        // stamps are moved onto that basis here, before the analyzer
        // turns them into seconds.
        let absoluteHostTime = when.isHostTimeValid ? when.hostTime : mach_absolute_time()
        let hostTime = MonotonicClock.continuousTicks(fromAbsoluteTicks: absoluteHostTime)
        analyzer.push(channels[0], count: frameCount, bufferStartHostTime: hostTime) { frame in
          guard let onFrame else { return }
          callbackQueue.async { onFrame(frame) }
        }
      }

      engine.prepare()
      try engine.start()
      observeInterruptions()
    } catch {
      stopLocked()
      emit(.audioSetupFailed)
    }
  }

  private func stopLocked() {
    listenGeneration &+= 1
    endMatch()
    if let observer = interruptionObserver {
      NotificationCenter.default.removeObserver(observer)
      interruptionObserver = nil
    }
    if let engine {
      analysisMixer?.removeTap(onBus: 0)
      engine.stop()
      self.engine = nil
      analysisMixer = nil
      analyzer = nil
    }
    deactivateAudioSession()
  }

  private func activateAudioSession() throws {
    try AVAudioSession.sharedInstance().setActive(true)
    sessionActive = true
  }

  private func deactivateAudioSession() {
    guard sessionActive else { return }
    sessionActive = false
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }

  private func observeInterruptions() {
    guard interruptionObserver == nil else { return }
    interruptionObserver = NotificationCenter.default.addObserver(
      forName: AVAudioSession.interruptionNotification,
      object: AVAudioSession.sharedInstance(),
      queue: nil
    ) { [weak self] notification in
      guard let info = notification.userInfo,
        let typeRaw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
        let type = AVAudioSession.InterruptionType(rawValue: typeRaw)
      else { return }
      let optionsRaw = info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
      let shouldResume = AVAudioSession.InterruptionOptions(rawValue: optionsRaw).contains(.shouldResume)
      let began = type == .began
      self?.controlQueue.async {
        self?.handleInterruption(began: began, shouldResume: shouldResume)
      }
    }
  }

  private func handleInterruption(began: Bool, shouldResume: Bool) {
    guard let engine else { return }
    if began {
      emit(.interrupted)
      return
    }
    guard shouldResume, !engine.isRunning else { return }
    do {
      try activateAudioSession()
      try engine.start()
    } catch {
      emit(.audioSetupFailed)
    }
  }

  // MARK: - Matching (controlQueue only, ported from the Expo module)

  /// `timeoutMs` nil: no timer (continuous matching with a song already
  /// held). A non-nil value behaves exactly as it always did.
  private func beginMatch(timeoutMs: Double?, continuous: Bool) {
    guard !matching else { return }
    guard let engine, engine.isRunning else {
      emitMatchDiagnostic("照合を開始できませんでした（エンジン停止中）")
      emitMatchError(.audioSetupFailed)
      return
    }

    let shazam = SHSession()
    let delegate = EarSessionDelegate(listener: self)
    shazam.delegate = delegate
    shazamSession = shazam
    sessionDelegate = delegate
    matching = true
    self.continuous = continuous
    matchSink.set(shazam)

    guard let timeoutMs else { return }
    let timer = DispatchWorkItem { [weak self] in
      guard let self, self.matching else { return }
      self.endMatch()
      self.emitMatchDiagnostic("制限時間内に照合が終わりませんでした")
      self.emitMatchError(.matchTimeout)
    }
    matchTimer = timer
    let seconds = timeoutMs.isFinite ? max(0, timeoutMs) / 1_000 : 0
    controlQueue.asyncAfter(deadline: .now() + seconds, execute: timer)
  }

  private func endMatch() {
    matchTimer?.cancel()
    matchTimer = nil
    matching = false
    continuous = false
    matchSink.set(nil)
    shazamSession?.delegate = nil
    shazamSession = nil
    sessionDelegate = nil
  }

  /// Called on ShazamKit's callback thread (via EarSessionDelegate). Reads
  /// the match there, then hops to controlQueue, as in the Expo module.
  func sessionDidFind(_ match: SHMatch, in shazam: SHSession) {
    let sessionId = ObjectIdentifier(shazam)
    let matchedAtNativeMs = MonotonicClock.nowMs()

    guard let item = match.mediaItems.first else {
      controlQueue.async { self.finishInvalidMatch(sessionId: sessionId) }
      return
    }
    guard let trackId = item.shazamID, !trackId.isEmpty else {
      controlQueue.async { self.finishInvalidMatch(sessionId: sessionId) }
      return
    }
    let predicted = item.predictedCurrentMatchOffset
    let offsetSeconds = predicted.isFinite ? predicted : item.matchOffset
    guard offsetSeconds.isFinite, offsetSeconds >= 0 else {
      controlQueue.async { self.finishInvalidMatch(sessionId: sessionId) }
      return
    }

    let result = EarMatch(
      trackId: trackId,
      title: item.title ?? "",
      artist: item.artist ?? "",
      artworkURL: item.artworkURL,
      matchedAtNativeMs: matchedAtNativeMs,
      currentOffsetMs: offsetSeconds * 1_000
    )

    controlQueue.async {
      guard self.matching, let current = self.shazamSession, ObjectIdentifier(current) == sessionId else { return }
      if self.continuous {
        // The watch: the first match lifts the cap, and the session goes
        // on streaming so that later matches can re-anchor the song.
        self.matchTimer?.cancel()
        self.matchTimer = nil
      } else {
        self.endMatch()
      }
      guard let onMatch = self.onMatch else { return }
      self.callbackQueue.async { onMatch(result) }
    }
  }

  /// Called on ShazamKit's callback thread. `error == nil` is a
  /// transient miss: keep streaming, as in the Expo module. A real error
  /// ends the match, and its domain and code go to the diagnostic line
  /// before the (Expo-shaped) error code does.
  func sessionDidNotFind(in shazam: SHSession, error: Error?) {
    guard let error else { return }
    let sessionId = ObjectIdentifier(shazam)
    let detail = Self.diagnostic(of: error)
    controlQueue.async {
      guard self.matching, let current = self.shazamSession, ObjectIdentifier(current) == sessionId else { return }
      self.endMatch()
      self.emitMatchDiagnostic("照合エラー: \(detail)")
      self.emitMatchError(.matchFailed)
    }
  }

  private func finishInvalidMatch(sessionId: ObjectIdentifier) {
    guard matching, let current = shazamSession, ObjectIdentifier(current) == sessionId else { return }
    // Continuous (the watch): one unreadable answer is a miss, not the
    // end — SHManagedSession's loop skipped such a match and listened on.
    if !continuous { endMatch() }
    emitMatchDiagnostic("照合結果の位置を読めませんでした")
    emitMatchError(.invalidMatch)
  }
}

private enum EarSetupError: Error {
  case noInput
  case badFormat
  /// `EarAnalyzer.init` returned nil (vDSP could not build the FFT setup).
  case analyzerUnavailable
}
#endif
