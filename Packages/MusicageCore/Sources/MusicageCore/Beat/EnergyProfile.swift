import Foundation

// Port of src/beat/energyProfile.ts (Expo repo, commit 63e4e68): surge
// ("盛り上がり") detection. A passage is a surge when the moving average of
// energy and low over 8 bars sits in the top 30% of the song's own
// cumulative distribution. Pure helpers first, then the per-song tracker.

public struct EnergySample: Equatable, Sendable {
    public var timestampMs: Double
    public var energy: Double
    public var low: Double
    public var confidence: Double
    public var silence: Bool
    public var periodMs: Double?

    public init(timestampMs: Double, energy: Double, low: Double, confidence: Double, silence: Bool, periodMs: Double?) {
        self.timestampMs = timestampMs
        self.energy = energy
        self.low = low
        self.confidence = confidence
        self.silence = silence
        self.periodMs = periodMs
    }
}

public struct Surge: Equatable, Sendable {
    public var active: Bool
    public var strength: Double

    public init(active: Bool, strength: Double) {
        self.active = active
        self.strength = strength
    }

    public static let none = Surge(active: false, strength: 0)
}

public enum SurgeConstants {
    public static let profileHopMs: Double = 100
    public static let profileWindowBars: Double = 8
    public static let profileDefaultPeriodMs: Double = 500
    public static let profileMinWindowMs: Double = 8_000
    public static let profileMaxWindowMs: Double = 32_000
    public static let profileBins = 64
    public static let surgeTopFraction: Double = 0.3
    public static let surgeMinConfidence: Double = 0.5
    public static let surgeSilenceHoldoffMs: Double = 8_000
    public static let surgeMinHistoryMs: Double = 16_000
    public static let surgeMinSpread: Double = 0.08
    public static let surgeAttackMs: Double = 600
    public static let surgeReleaseMs: Double = 1_500
}

public enum SurgeMath {
    public static func levelOf(energy: Double, low: Double) -> Double {
        BeatEngine.clamp01((BeatEngine.clamp01(energy) + BeatEngine.clamp01(low)) / 2)
    }

    public static func profileWindowMs(periodMs: Double?) -> Double {
        let period = (periodMs ?? 0) > 0 ? periodMs! : SurgeConstants.profileDefaultPeriodMs
        let window = SurgeConstants.profileWindowBars * 4 * period
        return min(SurgeConstants.profileMaxWindowMs, max(SurgeConstants.profileMinWindowMs, window))
    }

    public static func movingAverage(levels: [Double], windowSamples: Double) -> Double {
        let count = min(levels.count, max(1, Int(floor(windowSamples))))
        if count <= 0 || levels.isEmpty { return 0 }
        var sum: Double = 0
        for i in (levels.count - count)..<levels.count { sum += levels[i] }
        return sum / Double(count)
    }

    public static func binOf(value: Double) -> Int {
        min(SurgeConstants.profileBins - 1, Int(floor(BeatEngine.clamp01(value) * Double(SurgeConstants.profileBins))))
    }

    public static func percentile(histogram: [Int], total: Int, q: Double) -> Double {
        if total <= 0 { return 0 }
        let target = q * Double(total)
        var cumulative = 0
        for bin in histogram.indices {
            cumulative += histogram[bin]
            if Double(cumulative) >= target { return Double(bin + 1) / Double(histogram.count) }
        }
        return 1
    }

    public static func surgeStrength(current: Double, lowQuantile: Double, highQuantile: Double) -> Double {
        let spread = max(highQuantile - lowQuantile, SurgeConstants.surgeMinSpread)
        return BeatEngine.clamp01((current - lowQuantile) / spread)
    }

    public static func surgeAllowed(confidence: Double, sinceSilenceMs: Double, historyMs: Double) -> Bool {
        confidence >= SurgeConstants.surgeMinConfidence
            && sinceSilenceMs >= SurgeConstants.surgeSilenceHoldoffMs
            && historyMs >= SurgeConstants.surgeMinHistoryMs
    }

    /// One step of the smoothed surge the stage reads (fast in, slow out).
    public static func smoothSurge(current: Double, target: Double, dtMs: Double) -> Double {
        if !(dtMs > 0) { return current }
        let tau = target > current ? SurgeConstants.surgeAttackMs : SurgeConstants.surgeReleaseMs
        return current + (target - current) * (1 - exp(-dtMs / tau))
    }
}

/// The per-song tracker. Levels are decimated to 100 ms hops, averaged over
/// the window, and the averages enter the song's histogram one window late:
/// the passage being judged never counts against itself.
public final class EnergyProfile {
    private static let maxGapMs: Double = 1_000
    private static let maxWindowSamples = SurgeConstants.profileMaxWindowMs / SurgeConstants.profileHopMs

    private var levels: [Double] = []
    private var pending: [Double] = []
    private var histogram: [Int] = Array(repeating: 0, count: SurgeConstants.profileBins)
    private var total = 0
    private var lastSampleMs: Double = .nan
    private var nextHopMs: Double = .nan
    private var lastSilentMs: Double = .nan
    private var rawStrength: Double = 0

    public init() {}

    public func reset() {
        levels = []
        pending = []
        histogram = Array(repeating: 0, count: SurgeConstants.profileBins)
        total = 0
        lastSampleMs = .nan
        nextHopMs = .nan
        lastSilentMs = .nan
        rawStrength = 0
    }

    public func push(_ sample: EnergySample) -> Surge {
        let t = sample.timestampMs
        if lastSampleMs.isNaN || t < lastSampleMs || t - lastSampleMs > Self.maxGapMs {
            reset()
            lastSilentMs = t
            nextHopMs = t
        }
        lastSampleMs = t
        if sample.silence {
            lastSilentMs = t
            nextHopMs = t + SurgeConstants.profileHopMs
            return .none
        }
        let windowMs = SurgeMath.profileWindowMs(periodMs: sample.periodMs)
        let windowSamples = (windowMs / SurgeConstants.profileHopMs).rounded()
        if t >= nextHopMs {
            nextHopMs = t + SurgeConstants.profileHopMs
            levels.append(SurgeMath.levelOf(energy: sample.energy, low: sample.low))
            if Double(levels.count) > Self.maxWindowSamples { levels.removeFirst() }
            let average = SurgeMath.movingAverage(levels: levels, windowSamples: windowSamples)
            pending.append(average)
            while Double(pending.count) > windowSamples {
                let aged = pending.removeFirst()
                histogram[SurgeMath.binOf(value: aged)] += 1
                total += 1
            }
            let lowQuantile = SurgeMath.percentile(histogram: histogram, total: total, q: 1 - SurgeConstants.surgeTopFraction)
            let highQuantile = SurgeMath.percentile(histogram: histogram, total: total, q: 0.95)
            rawStrength = SurgeMath.surgeStrength(current: average, lowQuantile: lowQuantile, highQuantile: highQuantile)
        }
        let allowed = SurgeMath.surgeAllowed(
            confidence: sample.confidence,
            sinceSilenceMs: t - lastSilentMs,
            historyMs: Double(total) * SurgeConstants.profileHopMs
        )
        let strength = allowed ? rawStrength : 0
        return Surge(active: strength > 0, strength: strength)
    }
}
