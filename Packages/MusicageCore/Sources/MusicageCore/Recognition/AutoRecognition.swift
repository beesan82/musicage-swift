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

public final class AutoRecognitionTrigger {
    private var previousSilence = true
    private var quietSinceMs: Double?
    private var armed = true
    private var previousPastOutro = false

    public init() {}

    /// Returns true when this frame should start a recognition.
    public func push(_ input: AutoRecognitionInput) -> Bool {
        let nowMs = input.nowMs

        if input.silence {
            if quietSinceMs == nil { quietSinceMs = nowMs }
            if let quietSince = quietSinceMs, nowMs - quietSince >= silenceRearmMs { armed = true }
        } else {
            quietSinceMs = nil
        }
        if !input.hasResult { armed = true }

        let soundReturned = armed && previousSilence && !input.silence
        let outroEdge = input.pastOutro && !previousPastOutro && !input.silence
        let fire = input.enabled && !input.recognizing && (soundReturned || outroEdge)

        if fire {
            armed = false
            quietSinceMs = nil
        }
        previousSilence = input.silence
        previousPastOutro = input.pastOutro
        return fire
    }

    public func reset() {
        previousSilence = true
        quietSinceMs = nil
        armed = true
        previousPastOutro = false
    }
}
