import Foundation

// The watch's listening meter (BRIEF16, 2026-12-11; Swift-only, the Expo app
// has no watch). While the wrist is reading a song and has not settled on
// one, the app shows a small row of bars that answers the room, under the
// "聴き取り中" words. It is the phone's foot meter (BandMeter.swift) made
// small: the same band reading across the row (low at the left, mid in the
// centre, high at the right), the same reach mapping and first-order
// follower, the same fixed per-rule shape, and `bars-bold`'s peak ticks so
// the row reads as an instrument on a small screen. Under the row a thin
// line follows the overall level (RMS), on the same follower.
//
// The input is the ear's 20 ms frames (EarAnalyzer: rms, low, mid, high,
// all 0..1 on the ear-level scale). They arrive at 50 Hz on the main queue;
// the face is drawn at its own pace (a TimelineView). So there are two
// steps, as on the phone (StageModel's band envelopes, then PatternRunner's
// meter frame):
// - `push`, per ear frame: the band envelopes (attack 20 ms, release
//   150 ms — the stage's) and the silence rule (the beat engine's: the
//   level under BeatConstants.silenceRms for 500 ms).
// - `step`, per drawn frame: the followers head for the envelopes through
//   `meterTarget` (nothing in silence) and move by `meterFollow`; the
//   peaks move by `meterPeaksFrame`.
// A meter that has heard nothing for `staleAfterMs` (the microphone was
// closed, the app was suspended) counts as silent, so the row settles to
// its base instead of standing at the last level heard.
//
// Only 0..1 levels pass through here; no audio.

public enum WatchMeterConstants {
    /// Rules across the watch's row. Enough for the low→high slope to read
    /// as a slope, few enough that each rule is a bar on a 40 mm screen.
    public static let ruleCount = 16
    /// The band envelope's attack and release, ms (StageModel's envelopes
    /// for the stage's meter).
    public static let attackMs: Double = 20
    public static let releaseMs: Double = 150
    /// The level must stay under BeatConstants.silenceRms this long before
    /// the room counts as silent, ms (the beat engine's silence hold).
    public static let silenceHoldMs: Double = 500
    /// No frame for this long and the meter counts as silent, ms: ten ear
    /// frames.
    public static let staleAfterMs: Double = 200
    /// The longest step one ear frame's envelope takes, ms: a gap in the
    /// frames (the tap stalled) is not one huge step.
    public static let maxEnvelopeDtMs: Double = 100
}

/// One ear frame as the meter takes it. `timestampMs` is the frame's own
/// stamp (EarFrame.hostTimeSeconds × 1000); only differences are used.
public struct WatchMeterFrame: Equatable, Sendable {
    public var timestampMs: Double
    public var rms: Double
    public var low: Double
    public var mid: Double
    public var high: Double

    public init(timestampMs: Double, rms: Double, low: Double, mid: Double, high: Double) {
        self.timestampMs = timestampMs
        self.rms = rms
        self.low = low
        self.mid = mid
        self.high = high
    }
}

/// What the face draws for one frame.
public struct WatchMeterReading: Equatable, Sendable {
    /// Each rule's reach, 0..1 (its band reading × its shape), left to right.
    public var rules: [Double]
    /// Each rule's peak tick, 0..1 in the same reach, never under its rule.
    public var peaks: [Double]
    /// The overall level line, 0..1.
    public var level: Double
    /// True while the room counts as silent (or nothing is being heard).
    public var silent: Bool

    public init(rules: [Double], peaks: [Double], level: Double, silent: Bool) {
        self.rules = rules
        self.peaks = peaks
        self.level = level
        self.silent = silent
    }

    /// The row at rest: every rule at its base, no level.
    public static func rest(count: Int = WatchMeterConstants.ruleCount) -> WatchMeterReading {
        let n = max(0, count)
        return WatchMeterReading(
            rules: [Double](repeating: 0, count: n),
            peaks: [Double](repeating: 0, count: n),
            level: 0,
            silent: true
        )
    }
}

/// One step of a band envelope toward an ear frame's value: attack
/// `attackMs` going up, release `releaseMs` coming down (the stage's
/// envelopes), the step capped at `maxEnvelopeDtMs`. Broken values are
/// no sound; a broken or non-positive step leaves the envelope where it is.
public func watchEnvelopeFollow(_ current: Double, toward target: Double, dtMs: Double) -> Double {
    let from = vizClamp01(current)
    let to = vizClamp01(target)
    guard dtMs > 0, dtMs.isFinite else { return from }
    let dt = min(dtMs, WatchMeterConstants.maxEnvelopeDtMs)
    let tau = to > from ? WatchMeterConstants.attackMs : WatchMeterConstants.releaseMs
    return from + (to - from) * (1 - exp(-dt / tau))
}

/// The watch's listening meter: ear frames in, a drawable reading out.
public struct WatchListenMeter: Equatable, Sendable {
    public let ruleCount: Int
    public let gain: Double
    /// Each rule's fixed shape factor (meterShape).
    public let shapes: [Double]

    // The envelopes (push).
    public private(set) var envelopeLow: Double = 0
    public private(set) var envelopeMid: Double = 0
    public private(set) var envelopeHigh: Double = 0
    public private(set) var envelopeRms: Double = 0
    private var lastFrameStampMs: Double?
    /// When the last frame arrived, on the caller's clock (staleness).
    private var lastFrameReceivedAtMs: Double?
    /// Since when (frame stamps) the level has been under the silence line.
    private var quietSinceMs: Double?
    /// The level has been under the silence line for the hold.
    public private(set) var roomSilent = true

    // The followers (step).
    public private(set) var low: Double = 0
    public private(set) var mid: Double = 0
    public private(set) var high: Double = 0
    public private(set) var level: Double = 0
    /// `ruleCount` peaks, then `ruleCount` held times (meterPeaksFrame).
    public private(set) var peakTable: [Double] = []
    private var lastStepAtMs: Double?

    public init(ruleCount: Int = WatchMeterConstants.ruleCount, gain: Double = VizDiscipline.gain) {
        let n = max(1, ruleCount)
        self.ruleCount = n
        self.gain = gain
        self.shapes = (0..<n).map { meterShape(index: $0, count: n) }
    }

    /// Back to nothing heard: a new listening run starts from the base.
    public mutating func reset() {
        self = WatchListenMeter(ruleCount: ruleCount, gain: gain)
    }

    /// One ear frame, received at `receivedAtMs` on the caller's clock.
    public mutating func push(_ frame: WatchMeterFrame, receivedAtMs: Double) {
        let stamp = frame.timestampMs
        // The first frame, or a stamp that went backwards or is broken,
        // counts as one ear frame's step (20 ms), as the stage does.
        var dt = 20.0
        if let last = lastFrameStampMs, stamp.isFinite, stamp > last {
            dt = stamp - last
        }
        if stamp.isFinite { lastFrameStampMs = stamp }
        lastFrameReceivedAtMs = receivedAtMs

        envelopeLow = watchEnvelopeFollow(envelopeLow, toward: frame.low, dtMs: dt)
        envelopeMid = watchEnvelopeFollow(envelopeMid, toward: frame.mid, dtMs: dt)
        envelopeHigh = watchEnvelopeFollow(envelopeHigh, toward: frame.high, dtMs: dt)
        envelopeRms = watchEnvelopeFollow(envelopeRms, toward: frame.rms, dtMs: dt)

        // The beat engine's rule, on the raw level. A room that has been
        // silent (or not heard yet) stays silent through quiet frames; one
        // that had sound turns silent after the hold.
        let rms = vizClamp01(frame.rms)
        if rms < BeatConstants.silenceRms {
            let now = lastFrameStampMs ?? 0
            let since = quietSinceMs ?? now
            quietSinceMs = since
            if !roomSilent {
                roomSilent = now - since >= WatchMeterConstants.silenceHoldMs
            }
        } else {
            quietSinceMs = nil
            roomSilent = false
        }
    }

    /// Whether the meter counts as silent at `nowMs` (the clock `push` was
    /// given): the room is silent, or no frame has come for a while.
    public func silent(nowMs: Double) -> Bool {
        guard let received = lastFrameReceivedAtMs else { return true }
        if !(nowMs - received <= WatchMeterConstants.staleAfterMs) { return true }
        return roomSilent
    }

    /// One drawn frame at `nowMs` (the clock `push` was given): moves the
    /// followers and the peaks and returns what to draw. The first step
    /// moves nothing (there is no frame time yet).
    public mutating func step(nowMs: Double) -> WatchMeterReading {
        let dt: Double
        if let last = lastStepAtMs, nowMs.isFinite, nowMs > last {
            dt = nowMs - last
        } else {
            dt = 0
        }
        if nowMs.isFinite { lastStepAtMs = nowMs }

        let quiet: Double = silent(nowMs: nowMs) ? 1 : 0
        low = meterFollow(current: low, target: meterTarget(band: envelopeLow, silence: quiet, gain: gain), dtMs: dt)
        mid = meterFollow(current: mid, target: meterTarget(band: envelopeMid, silence: quiet, gain: gain), dtMs: dt)
        high = meterFollow(current: high, target: meterTarget(band: envelopeHigh, silence: quiet, gain: gain), dtMs: dt)
        level = meterFollow(current: level, target: meterTarget(band: envelopeRms, silence: quiet, gain: gain), dtMs: dt)

        let n = ruleCount
        if let next = meterPeaksFrame(
            peakTable, count: n, low: low, mid: mid, high: high, shapes: shapes, dtMs: dt
        ) {
            peakTable = next
        }
        var rules = [Double](repeating: 0, count: n)
        var peaks = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let p = n <= 1 ? 0 : Double(i) / Double(n - 1)
            let reach = vizClamp01(meterBandAt(p, low: low, mid: mid, high: high) * shapes[i])
            rules[i] = reach
            let peak = i < peakTable.count ? vizClamp01(peakTable[i]) : 0
            peaks[i] = max(peak, reach)
        }
        return WatchMeterReading(rules: rules, peaks: peaks, level: vizClamp01(level), silent: quiet >= 0.5)
    }
}
