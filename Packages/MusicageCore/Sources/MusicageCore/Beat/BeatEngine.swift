import Foundation

// Port of src/beat/types.ts + src/beat/beatEngine.ts (Expo repo, commit
// 63e4e68): the beat engine. Pure logic on a monotonic millisecond clock;
// the app feeds it the ear's 20 ms frames (resampled onto the engine's own
// 20 ms grid internally, exactly as the original).

/// One ear frame as the beat engine reads it (EarFeatures in the Expo app;
/// only timestampMs / rms / low are used, mid / high ride along for parity).
public struct BeatFeatures: Equatable, Sendable {
    public var timestampMs: Double
    public var rms: Double
    public var low: Double
    public var mid: Double
    public var high: Double

    public init(timestampMs: Double, rms: Double, low: Double, mid: Double = 0, high: Double = 0) {
        self.timestampMs = timestampMs
        self.rms = rms
        self.low = low
        self.mid = mid
        self.high = high
    }
}

public struct BeatState: Equatable, Sendable {
    public var bpm: Double?
    public var confidence: Double
    /// Position inside the current beat, 0 at a beat head. The engine keeps
    /// it in [-0.5, 1) internally; this is the [0, 1) reading.
    public var phase: Double
    public var pulse: Double
    /// Bar count (4/4 assumed). Never decreases and never jumps.
    public var bar: Int
    public var barConfidence: Double
    public var nextBeatAtMs: Double?
    public var energy: Double
    public var silence: Bool

    public init(
        bpm: Double? = nil, confidence: Double = 0, phase: Double = 0, pulse: Double = 0,
        bar: Int = 0, barConfidence: Double = 0, nextBeatAtMs: Double? = nil,
        energy: Double = 0, silence: Bool = false
    ) {
        self.bpm = bpm
        self.confidence = confidence
        self.phase = phase
        self.pulse = pulse
        self.bar = bar
        self.barConfidence = barConfidence
        self.nextBeatAtMs = nextBeatAtMs
        self.energy = energy
        self.silence = silence
    }

    /// The stage's quiet state while the ear is not listening (QUIET_BEAT).
    public static let quiet = BeatState(silence: true)

    /// Beat period in ms, or nil while there is no grid.
    public var periodMs: Double? { bpm.map { 60_000 / $0 } }
}

public enum BeatConstants {
    public static let silenceRms: Double = 0.018
    public static let defaultWindowMs: Double = 8_000
    public static let defaultMinBpm: Double = 60
    public static let defaultMaxBpm: Double = 180
}

public final class BeatEngine {
    private static let gridMs: Double = 20
    private static let lowAverageSamples = 100.0 / gridMs
    private static let tempoUpdateSamples = 500.0 / gridMs
    private static let onsetHistorySamples = 2000.0 / gridMs
    private static let minOnsetHistorySamples = 500.0 / gridMs
    private static let onsetSigmas: Double = 2
    private static let minOnsetStrength: Double = 0.02
    private static let onsetRefractoryMs: Double = 100
    private static let phasePull: Double = 0.3
    private static let pulseDecay = exp(-gridMs / 120)
    private static let energyAlpha = 1 - exp(-gridMs / 400)
    private static let silenceHoldMs: Double = 500
    private static let maxGapMs: Double = 1_000
    private static let silenceConfidenceDecay = exp(-gridMs / 1_000)
    private static let octaveTolerance: Double = 0.7
    private static let beatsPerBar = 4
    private static let barHistogramDecay = exp(-1 / (8 * Double(beatsPerBar)))
    private static let barLockMargin: Double = 0.4
    private static let barUnlockMargin: Double = 0.2
    private static let barMinBeats = 2 * beatsPerBar
    private static let barMinSlotOnsets = 2
    private static let barTempoResetRatio: Double = 0.1
    private static let smoothingKernel: [Double] = [1, 2, 3, 2, 1].map { $0 / 9 }

    private let windowSamples: Int
    private let minLag: Double
    private let maxLag: Double

    private var previousSample: BeatFeatures?
    private var nextGridMs: Double = 0
    private var previousRms: Double = 0
    private var recentLows: [Double] = []
    private var onsets: [Double] = []
    private var samplesSinceTempo: Double = 0
    private var periodMs: Double?
    private var confidence: Double = 0
    private var phase: Double = 0
    private var beats: Int = 0
    private var pulse: Double = 0
    private var energy: Double = 0
    private var quietSinceMs: Double?
    private var silence = false
    private var lastOnsetMs: Double?
    private var lastGridMs: Double = 0
    private var barHistogram: [Double] = [0, 0, 0, 0]
    private var barSlotOnsets: [Double] = [0, 0, 0, 0]
    private var barHistogramBeats: Int = 0
    private var downbeatSlot: Int?
    private var barConfidence: Double = 0
    private var barOrigin: Int = 0

    public init(windowMs: Double = BeatConstants.defaultWindowMs,
                minBpm: Double = BeatConstants.defaultMinBpm,
                maxBpm: Double = BeatConstants.defaultMaxBpm) {
        windowSamples = Int(((windowMs) / Self.gridMs).rounded())
        minLag = 60_000 / maxBpm / Self.gridMs
        maxLag = 60_000 / minBpm / Self.gridMs
    }

    private func rawBar() -> Int {
        Int(floor(Double(beats - (downbeatSlot ?? 0)) / Double(Self.beatsPerBar)))
    }

    private func barCount() -> Int { max(0, barOrigin + rawBar()) }

    private func state() -> BeatState {
        BeatState(
            bpm: periodMs.map { 60_000 / $0 },
            confidence: confidence,
            phase: phase < 0 ? phase + 1 : phase,
            pulse: pulse,
            bar: barCount(),
            barConfidence: barConfidence,
            nextBeatAtMs: periodMs.map { lastGridMs - phase * $0 + $0 },
            energy: energy,
            silence: silence
        )
    }

    private func slotMargin(_ slot: Int) -> Double {
        let top = barHistogram[slot]
        if top <= 0 { return 0 }
        var other: Double = 0
        for k in 0..<Self.beatsPerBar where k != slot {
            if barHistogram[k] > other { other = barHistogram[k] }
        }
        return Self.clamp01((top - other) / top)
    }

    private func realignBars(_ slot: Int?) {
        let current = barCount()
        downbeatSlot = slot
        barOrigin = current - rawBar()
    }

    private func clearBarHistogram() {
        barHistogram = [0, 0, 0, 0]
        barSlotOnsets = [0, 0, 0, 0]
        barHistogramBeats = 0
        if downbeatSlot != nil { realignBars(nil) }
        barConfidence = 0
    }

    private func advanceBeat() {
        beats += 1
        barHistogramBeats += 1
        for k in 0..<Self.beatsPerBar {
            barHistogram[k] *= Self.barHistogramDecay
        }
    }

    private func accumulateBarHead(lowOnset: Double) {
        let slot = beats % Self.beatsPerBar
        barHistogram[slot] += lowOnset
        barSlotOnsets[slot] += 1

        if let current = downbeatSlot {
            let margin = slotMargin(current)
            if margin >= Self.barUnlockMargin {
                barConfidence = margin
                return
            }
        }
        var best = 0
        for k in 1..<Self.beatsPerBar where barHistogram[k] > barHistogram[best] {
            best = k
        }
        let ready = barHistogramBeats >= Self.barMinBeats && barSlotOnsets[best] >= Double(Self.barMinSlotOnsets)
        let margin = slotMargin(best)
        if ready && margin >= Self.barLockMargin {
            if best != downbeatSlot { realignBars(best) }
            barConfidence = margin
        } else {
            if downbeatSlot != nil { realignBars(nil) }
            barConfidence = 0
        }
    }

    private func detectOnset(strength: Double) -> Bool {
        if Double(onsets.count) < Self.minOnsetHistorySamples { return false }
        let tail = Array(onsets.suffix(Int(Self.onsetHistorySamples)))
        let (mean, deviation) = Self.meanAndDeviation(tail)
        return strength > max(Self.minOnsetStrength, mean + Self.onsetSigmas * deviation)
    }

    private func step(timeMs: Double, rms: Double, low: Double) {
        lastGridMs = timeMs
        let lowAverage = recentLows.isEmpty ? low : recentLows.reduce(0, +) / Double(recentLows.count)
        let lowOnset = max(0, low - lowAverage)
        let strength = 0.7 * lowOnset + 0.3 * max(0, rms - previousRms)
        recentLows = Array((recentLows + [low]).suffix(Int(Self.lowAverageSamples)))
        previousRms = rms

        energy += (rms - energy) * Self.energyAlpha
        if rms < BeatConstants.silenceRms {
            if quietSinceMs == nil { quietSinceMs = timeMs }
        } else {
            quietSinceMs = nil
        }
        silence = quietSinceMs.map { timeMs - $0 >= Self.silenceHoldMs } ?? false

        pulse *= Self.pulseDecay
        if let period = periodMs {
            phase += Self.gridMs / period
            while phase >= 1 {
                phase -= 1
                advanceBeat()
            }
        }

        let isOnset = detectOnset(strength: strength)
            && (lastOnsetMs.map { timeMs - $0 >= Self.onsetRefractoryMs } ?? true)
        onsets.append(strength)
        if onsets.count > windowSamples { onsets.removeFirst() }

        if silence {
            pulse = 0
            confidence *= Self.silenceConfidenceDecay
            return
        }

        if isOnset {
            lastOnsetMs = timeMs
            pulse = 1
            if periodMs != nil {
                if phase < 0.5 {
                    phase *= 1 - Self.phasePull
                } else {
                    advanceBeat()
                    phase = (phase - 1) * (1 - Self.phasePull)
                }
                accumulateBarHead(lowOnset: lowOnset)
            }
        }

        samplesSinceTempo += 1
        if onsets.count >= windowSamples && samplesSinceTempo >= Self.tempoUpdateSamples {
            samplesSinceTempo = 0
            if let tempo = Self.estimateTempo(onsets, minLag: minLag, maxLag: maxLag) {
                if periodMs == nil {
                    phase = lastOnsetMs.map { ((timeMs - $0) / tempo.periodMs).truncatingRemainder(dividingBy: 1) } ?? 0
                } else if let period = periodMs, abs(tempo.periodMs - period) > Self.barTempoResetRatio * period {
                    clearBarHistogram()
                }
                periodMs = tempo.periodMs
                confidence = tempo.confidence
            }
        }
    }

    public func reset() {
        previousSample = nil
        nextGridMs = 0
        previousRms = 0
        recentLows = []
        onsets = []
        samplesSinceTempo = 0
        periodMs = nil
        confidence = 0
        phase = 0
        beats = 0
        pulse = 0
        energy = 0
        quietSinceMs = nil
        silence = false
        lastOnsetMs = nil
        lastGridMs = 0
        barHistogram = [0, 0, 0, 0]
        barSlotOnsets = [0, 0, 0, 0]
        barHistogramBeats = 0
        downbeatSlot = nil
        barConfidence = 0
        barOrigin = 0
    }

    public func push(_ features: BeatFeatures) -> BeatState {
        if let previous = previousSample {
            let elapsed = features.timestampMs - previous.timestampMs
            if elapsed == 0 { return state() }
            if elapsed < 0 || elapsed > Self.maxGapMs { reset() }
        }
        if previousSample == nil {
            previousRms = features.rms
            energy = features.rms
            step(timeMs: features.timestampMs, rms: features.rms, low: features.low)
            nextGridMs = features.timestampMs + Self.gridMs
        } else if let previous = previousSample {
            let span = features.timestampMs - previous.timestampMs
            while nextGridMs <= features.timestampMs {
                let t = (nextGridMs - previous.timestampMs) / span
                step(
                    timeMs: nextGridMs,
                    rms: previous.rms + (features.rms - previous.rms) * t,
                    low: previous.low + (features.low - previous.low) * t
                )
                nextGridMs += Self.gridMs
            }
        }
        previousSample = features
        return state()
    }

    // MARK: - Tempo estimation (estimateTempo in beatEngine.ts)

    private struct Tempo {
        var periodMs: Double
        var confidence: Double
    }

    private static func autocorrelate(_ onsets: [Double], lag: Int) -> Double {
        var sum: Double = 0
        var i = lag
        while i < onsets.count {
            sum += onsets[i] * onsets[i - lag]
            i += 1
        }
        return sum / Double(onsets.count - lag)
    }

    private static func smooth(_ values: [Double]) -> [Double] {
        let reach = (smoothingKernel.count - 1) / 2
        return values.indices.map { index in
            var sum: Double = 0
            for (k, weight) in smoothingKernel.enumerated() {
                let j = index + k - reach
                sum += weight * (j >= 0 && j < values.count ? values[j] : 0)
            }
            return sum
        }
    }

    private static func estimateTempo(_ rawOnsets: [Double], minLag: Double, maxLag: Double) -> Tempo? {
        let onsets = smooth(rawOnsets)
        let firstLag = Int(ceil(minLag))
        let lastLag = Int(floor(maxLag))
        var scores: [Int: Double] = [:]
        for lag in (firstLag - 1)...(lastLag + 1) {
            scores[lag] = autocorrelate(onsets, lag: lag)
        }
        let score = { (lag: Int) in scores[lag] ?? 0 }

        var best = -Double.infinity
        var bestLag = firstLag
        var sum: Double = 0
        var peaks: [Int] = []
        for lag in firstLag...lastLag {
            let value = score(lag)
            sum += value
            if value > best {
                best = value
                bestLag = lag
            }
            let risesFromLeft = lag == firstLag || value >= score(lag - 1)
            if risesFromLeft && value > score(lag + 1) { peaks.append(lag) }
        }
        if best <= 0 { return nil }
        let mean = sum / Double(lastLag - firstLag + 1)

        let bestPeak = peaks.reduce(0.0) { max($0, score($1)) }
        let chosen = peaks.first { score($0) >= bestPeak * octaveTolerance } ?? bestLag

        let before = score(chosen - 1)
        let peak = score(chosen)
        let after = score(chosen + 1)
        let curvature = before - 2 * peak + after
        let offset = curvature < 0 ? max(-0.5, min(0.5, (0.5 * (before - after)) / curvature)) : 0

        return Tempo(
            periodMs: min(maxLag, max(minLag, Double(chosen) + offset)) * gridMs,
            confidence: clamp01((peak - mean) / (peak + 1e-6))
        )
    }

    private static func meanAndDeviation(_ values: [Double]) -> (mean: Double, deviation: Double) {
        let mean = values.reduce(0, +) / Double(values.count)
        let variance = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)
        return (mean, sqrt(variance))
    }

    static func clamp01(_ v: Double) -> Double { v < 0 ? 0 : (v > 1 ? 1 : v) }
}
