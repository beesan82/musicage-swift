#if os(iOS)
import AVFoundation
import Foundation

/// The microphone side of the Expo app's ExpoMusicageEarModule.swift
/// (commit 63e4e68) as a plain class, for the phase-1 spike.
///
/// Kept from the Expo module: the graph (inputNode -> analysisMixer at 48 kHz
/// mono -> mainMixerNode with outputVolume 0), the single tap that feeds the
/// analyzer, the audio-session handling, interruption handling, and the
/// threading (all state on `controlQueue`; the tap thread touches only the
/// analyzer it captured).
///
/// Removed: ExpoModulesCore (Module, definition(), sendEvent, Promise) in favour
/// of callbacks; ShazamKit matching (listenForMatch / cancelMatch, SHSession,
/// MatchSink) which is out of the spike's scope; `now()`.
///
/// Callbacks run on `callbackQueue` (main by default). As in the Expo module,
/// no audio samples leave this class: only EarFrame values and error codes.
public final class EarListener {
  public enum ErrorCode: String {
    case microphoneDenied = "microphone_denied"
    case audioSetupFailed = "audio_setup_failed"
    case interrupted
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

  // MARK: - controlQueue only

  private func emit(_ code: ErrorCode) {
    guard let onError else { return }
    callbackQueue.async { onError(code) }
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

      // Assign before installing the tap so a setup failure can clean up.
      self.engine = engine
      self.analysisMixer = analysisMixer
      self.analyzer = analyzer

      analysisMixer.installTap(onBus: 0, bufferSize: 1024, format: monoFormat) { pcm, when in
        guard let channels = pcm.floatChannelData else { return }
        let frameCount = Int(pcm.frameLength)
        let hostTime = when.isHostTimeValid ? when.hostTime : mach_absolute_time()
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
}

private enum EarSetupError: Error {
  case noInput
  case badFormat
  /// `EarAnalyzer.init` returned nil (vDSP could not build the FFT setup).
  case analyzerUnavailable
}
#endif
