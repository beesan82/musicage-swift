import Foundation

// Port of src/visualizer/selectPattern.ts (Expo repo): choosing a song's
// pattern. Once a song is confirmed, the stage watches it until it has heard
// OBSERVE_AUDIBLE_MS of sound (at most OBSERVE_LIMIT_MS from the
// confirmation; failing that the song gets fallbackPattern, the seed's pick
// from the last row, which is not remembered). What it heard is
// reduced to four coarse classes (tempo, energy, low / mid / high balance,
// how steady the beat is), the classes are looked up in PATTERN_TABLE (first
// matching row), and when the row has more than one candidate the song's
// seed (`artist/title`, fnv1a) picks one. The choice is a pure function of
// the summary and the seed: the same summary and seed always give the same
// pattern. Only the chosen key is remembered (PatternStore.swift), with the
// rules' version (PATTERN_RULES_VERSION).
//
// Levels are compared in dBFS (earLevelDb), not on the ear's square-root
// scale: on that scale every audible song sits around 0.45–0.8 and the
// bands' shares crowd toward a third each (revised 2026-11-23).
//
// `bars` is the stand-in while a song is observed and the last resort when a
// pattern cannot be drawn; it is no song's choice (BRIEF25, Expo c6539cd:
// the owner saw build 23 fall to `bars` song after song). Every key but
// `bars` is a candidate of a row that some combination of classes reaches
// first.

public enum PatternRules {
    /// PATTERN_RULES_VERSION: the version of the rules below (thresholds,
    /// classes, table). A pattern remembered under another version is
    /// forgotten and the song observed again. Raise it whenever a change
    /// here could give a song another pattern.
    /// 1: build 15a. 2: levels in dBFS (energy and band balance), 2026-11-23.
    /// 3: `tatewaku` in place of `curtain` in the table (build 15b step 2,
    /// Expo 35e31dd), 2026-12-05.
    /// 4 (BRIEF23, this port's own count from here): the slow, quiet row
    /// split by balance as in Expo's rules 5 and 6 — `lantern` joins it for
    /// bass-led songs, `rain` for the rest; no other row changed.
    /// 5 (BRIEF25): Expo's own 4, the bias fix of c6539cd — fast and steady
    /// is the `landscape` row whatever the loudness (loud narrows it to
    /// `landscape` alone), the last row is `ring` / `ripple` / `wave` /
    /// `bars-bold` without `bars`, and a song that could not be observed
    /// gets fallbackPattern. Expo's 7 and 8 (squeeze, moire, suminagashi,
    /// shadow and their wider rows) are not ported, so the numbers do not
    /// line up with Expo's.
    public static let version = 5

    /// OBSERVE_AUDIBLE_MS: sound the stage hears before it chooses, ms.
    public static let observeAudibleMs: Double = 8000
    /// OBSERVE_LIMIT_MS: the longest it waits from the confirmation, ms;
    /// after that the song gets fallbackPattern.
    public static let observeLimitMs: Double = 20_000
    /// OBSERVE_FRAME_MAX_MS: a gap between ear frames counts at most this
    /// long (a hitch is not sound heard).
    public static let observeFrameMaxMs: Double = 100

    /// TEMPO_FAST_BPM: BPM at or above which the tempo is fast.
    public static let tempoFastBpm: Double = 130
    /// TEMPO_SLOW_BPM: BPM below which the tempo is slow.
    public static let tempoSlowBpm: Double = 90
    /// ENERGY_LOW_DB: mean energy (the beat engine's rms follower), in dBFS,
    /// below which the song is quiet.
    public static let energyLowDb: Double = -58
    /// ENERGY_HIGH_DB: mean energy in dBFS at or above which the song is
    /// loud. It sits near the top of the living-room range the ear expects
    /// (about −60 … −44 dBFS), so few songs read as loud. Since rules
    /// version 5 it only narrows the `landscape` row and is not needed to
    /// reach it; the value is unchanged (no device distribution measured).
    public static let energyHighDb: Double = -46
    /// LOW_LEADS_DB: the low band over the mid band, dB, at or above which
    /// the low end leads.
    public static let lowLeadsDb: Double = 3
    /// HIGH_LEADS_DB: the high band over the mid band, dB, at or above which
    /// the top leads. The high band (above 2 kHz) is usually 8–15 dB under
    /// the mid band; a bright mix closes that gap.
    public static let highLeadsDb: Double = -7
    /// STEADY_CONFIDENCE: mean beat confidence at or above which (with a
    /// tight tempo) the beat is steady.
    public static let steadyConfidence: Double = 0.55
    /// LOOSE_CONFIDENCE: mean beat confidence below which the beat is loose.
    public static let looseConfidence: Double = 0.3
    /// STEADY_SPREAD: tempo spread (median absolute deviation / median) at
    /// or below which the beat is steady.
    public static let steadySpread: Double = 0.03
    /// LOOSE_SPREAD: tempo spread above which the beat is loose.
    public static let looseSpread: Double = 0.08
    /// TEMPO_COVERAGE_MIN: the share of the heard time with a tempo below
    /// which the beat counts as loose.
    public static let tempoCoverageMin: Double = 0.5
}

/// One ear frame and the beat it produced, as the observer reads it.
public struct PatternSample: Equatable, Sendable {
    public var timestampMs: Double
    public var bpm: Double?
    public var confidence: Double
    public var energy: Double
    public var low: Double
    public var mid: Double
    public var high: Double
    public var silence: Bool

    public init(
        timestampMs: Double, bpm: Double?, confidence: Double, energy: Double,
        low: Double, mid: Double, high: Double, silence: Bool
    ) {
        self.timestampMs = timestampMs
        self.bpm = bpm
        self.confidence = confidence
        self.energy = energy
        self.low = low
        self.mid = mid
        self.high = high
        self.silence = silence
    }
}

/// What was heard, as time-weighted means over the audible frames.
public struct AcousticSummary: Equatable, Sendable {
    /// Median tempo over the frames that had one; nil if none did.
    public var bpm: Double?
    /// Median absolute deviation of the tempo over its median; nil without a
    /// tempo.
    public var bpmSpread: Double?
    /// Share of the heard time that had a tempo.
    public var tempoCoverage: Double
    public var confidence: Double
    public var energy: Double
    public var low: Double
    public var mid: Double
    public var high: Double

    public init(
        bpm: Double?, bpmSpread: Double?, tempoCoverage: Double, confidence: Double,
        energy: Double, low: Double, mid: Double, high: Double
    ) {
        self.bpm = bpm
        self.bpmSpread = bpmSpread
        self.tempoCoverage = tempoCoverage
        self.confidence = confidence
        self.energy = energy
        self.low = low
        self.mid = mid
        self.high = high
    }
}

public enum TempoClass: String, CaseIterable, Sendable {
    case slow, mid, fast, unknown
}

public enum EnergyClass: String, CaseIterable, Sendable {
    case low, mid, high
}

public enum BalanceClass: String, CaseIterable, Sendable {
    case low, even, high
}

public enum StabilityClass: String, CaseIterable, Sendable {
    case steady, fair, loose
}

/// The coarse classes of a summary, as one value. (AcousticClass.)
public struct AcousticClass: Equatable, Sendable {
    public var tempo: TempoClass
    public var energy: EnergyClass
    public var balance: BalanceClass
    public var stability: StabilityClass

    public init(tempo: TempoClass, energy: EnergyClass, balance: BalanceClass, stability: StabilityClass) {
        self.tempo = tempo
        self.energy = energy
        self.balance = balance
        self.stability = stability
    }
}

private func finiteOrZero(_ v: Double) -> Double { v.isFinite ? v : 0 }

/// An ear level as dBFS for the rules: a broken value, 0 or less counts as
/// the floor.
public func levelDb(_ level: Double) -> Double {
    let v = finiteOrZero(level)
    return v > 0 ? earLevelDb(v) : EarLevelConstants.floorDb
}

private func median(_ values: [Double]) -> Double {
    let sorted = values.sorted()
    let mid = sorted.count / 2
    return sorted.count % 2 == 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2
}

/// The coarse classes of a summary.
public func quantize(_ summary: AcousticSummary) -> AcousticClass {
    let bpm = summary.bpm
    let tempo: TempoClass
    if let bpm, bpm.isFinite {
        tempo = bpm >= PatternRules.tempoFastBpm ? .fast : bpm < PatternRules.tempoSlowBpm ? .slow : .mid
    } else {
        tempo = .unknown
    }

    let e = levelDb(summary.energy)
    let energy: EnergyClass = e < PatternRules.energyLowDb ? .low : e >= PatternRules.energyHighDb ? .high : .mid

    let low = levelDb(summary.low)
    let mid = levelDb(summary.mid)
    let high = levelDb(summary.high)
    let balance: BalanceClass
    if max(low, mid, high) <= EarLevelConstants.floorDb {
        balance = .even
    } else if low - mid >= PatternRules.lowLeadsDb {
        balance = .low
    } else if high - mid >= PatternRules.highLeadsDb {
        balance = .high
    } else {
        balance = .even
    }

    let confidence = finiteOrZero(summary.confidence)
    let spread = summary.bpmSpread
    let noTempo = tempo == .unknown || spread == nil || summary.tempoCoverage < PatternRules.tempoCoverageMin
    let stability: StabilityClass
    if noTempo || confidence < PatternRules.looseConfidence || (spread ?? 0) > PatternRules.looseSpread {
        stability = .loose
    } else if confidence >= PatternRules.steadyConfidence && (spread ?? .infinity) <= PatternRules.steadySpread {
        stability = .steady
    } else {
        stability = .fair
    }

    return AcousticClass(tempo: tempo, energy: energy, balance: balance, stability: stability)
}

/// One row of PATTERN_TABLE: the first row whose `matches` holds gives the
/// candidates.
public struct PatternRule: Sendable {
    public let matches: @Sendable (AcousticClass) -> Bool
    public let candidates: [VisualizerKey]

    public init(matches: @escaping @Sendable (AcousticClass) -> Bool, candidates: [VisualizerKey]) {
        self.matches = matches
        self.candidates = candidates
    }
}

public enum PatternTable {
    /// FALLBACK_CANDIDATES: the last row's candidates, and what a song that
    /// could not be observed draws from (fallbackPattern). Two back patterns
    /// and two foot patterns that look unlike each other; no `bars`, which
    /// is the stand-in before the choice, not a choice.
    public static let fallbackCandidates: [VisualizerKey] = [.ring, .ripple, .wave, .barsBold]

    /// PATTERN_TABLE: the first table, top to bottom; the first row that
    /// matches gives the candidates. The last row matches everything, so
    /// every summary has a row.
    public static let rows: [PatternRule] = [
        // Fast and steady is the `landscape` row (BRIEF25, Expo's rules 4);
        // loudness only narrows it. Loud and steady at once is rare through
        // the room, so the row that asked for all three was all but never
        // reached.
        PatternRule(
            matches: { c in c.tempo == .fast && c.stability == .steady && c.energy == .high },
            candidates: [.landscape]
        ),
        PatternRule(
            matches: { c in c.tempo == .fast && c.stability == .steady },
            candidates: [.landscape, .ring]
        ),
        PatternRule(
            matches: { c in c.balance == .low && c.stability == .steady },
            candidates: [.ripple, .barsBold]
        ),
        PatternRule(matches: { c in c.balance == .high }, candidates: [.stipple, .ring]),
        PatternRule(matches: { c in c.stability == .loose }, candidates: [.wave, .tatewaku]),
        // The slow, quiet row, split by balance (Expo's rules 5 and 6): the
        // same conditions, candidates and order as PATTERN_TABLE's two rows.
        PatternRule(
            matches: { c in c.tempo == .slow && c.energy == .low && c.balance == .low },
            candidates: [.tatewaku, .wave, .lantern]
        ),
        PatternRule(
            matches: { c in c.tempo == .slow && c.energy == .low },
            candidates: [.tatewaku, .wave, .rain]
        ),
        PatternRule(matches: { _ in true }, candidates: fallbackCandidates),
    ]
}

public func patternCandidates(_ c: AcousticClass) -> [VisualizerKey] {
    // The last row matches everything, so a row always exists.
    PatternTable.rows.first(where: { $0.matches(c) })?.candidates ?? PatternTable.fallbackCandidates
}

/// The song's pattern: its row's candidate picked by the seed
/// (`artist/title`, fnv1a over UTF-16 code units — see fnv1a in
/// DirectionTypes.swift, verified against src/direction/hash.ts).
public func choosePattern(summary: AcousticSummary, seed: String) -> VisualizerKey {
    let candidates = patternCandidates(quantize(summary))
    let index = Int(fnv1a(seed) % UInt32(candidates.count))
    return candidates[index]
}

/// The pattern of a song the observer could not hear enough of within
/// OBSERVE_LIMIT_MS: the seed's pick from the last row. What decided it is
/// the room (quiet, or talk over the music), not the song, so the caller
/// shows it and does not remember it: the song is observed again the next
/// time it is confirmed. (fallbackPattern.)
public func fallbackPattern(seed: String) -> VisualizerKey {
    let candidates = PatternTable.fallbackCandidates
    return candidates[Int(fnv1a(seed) % UInt32(candidates.count))]
}

public enum PatternVerdict: Equatable, Sendable {
    case observing
    case chosen(VisualizerKey)
    /// OBSERVE_LIMIT_MS passed without enough sound: the key is
    /// fallbackPattern's, shown for the song and not remembered.
    case gaveUp(VisualizerKey)
}

/// The observation window of one confirmed song. Frame time is measured from
/// the timestamps (each step capped at OBSERVE_FRAME_MAX_MS); only frames
/// the beat does not call silent count as heard, and only they feed the
/// summary. (createPatternObserver in the original, a class here instead of
/// a closure.)
public final class PatternObserver {
    private let seed: String
    private var previousMs: Double?
    private var elapsedMs: Double = 0
    private var heardMs: Double = 0
    private var tempoMs: Double = 0
    private var sumConfidence: Double = 0
    private var sumEnergy: Double = 0
    private var sumLow: Double = 0
    private var sumMid: Double = 0
    private var sumHigh: Double = 0
    private var tempos: [Double] = []
    private var verdict: PatternVerdict = .observing

    public init(seed: String) {
        self.seed = seed
    }

    /// Sound heard so far and time gone since the confirmation, ms (for
    /// the development overlay, BRIEF15; never stored).
    public var heardSoFarMs: Double { heardMs }
    public var elapsedSoFarMs: Double { elapsedMs }

    /// What has been heard so far (at a verdict: what it was chosen from).
    /// For the settings sheet's development readout only; never stored.
    public func summary() -> AcousticSummary {
        let w = heardMs > 0 ? heardMs : 1
        let bpm = tempos.isEmpty ? nil : median(tempos)
        let bpmSpread: Double?
        if let bpm, bpm > 0 {
            bpmSpread = median(tempos.map { abs($0 - bpm) }) / bpm
        } else {
            bpmSpread = nil
        }
        return AcousticSummary(
            bpm: bpm,
            bpmSpread: bpmSpread,
            tempoCoverage: heardMs > 0 ? tempoMs / heardMs : 0,
            confidence: sumConfidence / w,
            energy: sumEnergy / w,
            low: sumLow / w,
            mid: sumMid / w,
            high: sumHigh / w
        )
    }

    /// One ear frame; the verdict once the window is full (or given up), and
    /// the same verdict after.
    @discardableResult
    public func push(_ sample: PatternSample) -> PatternVerdict {
        if verdict != .observing { return verdict }
        let t = sample.timestampMs
        let raw: Double
        if let previousMs, t.isFinite {
            raw = t - previousMs
        } else {
            raw = 0
        }
        let dt = raw > PatternRules.observeFrameMaxMs ? PatternRules.observeFrameMaxMs : raw > 0 ? raw : 0
        if t.isFinite { previousMs = t }
        elapsedMs += dt
        if !sample.silence && dt > 0 {
            heardMs += dt
            sumConfidence += finiteOrZero(sample.confidence) * dt
            sumEnergy += finiteOrZero(sample.energy) * dt
            sumLow += finiteOrZero(sample.low) * dt
            sumMid += finiteOrZero(sample.mid) * dt
            sumHigh += finiteOrZero(sample.high) * dt
            if let bpm = sample.bpm, bpm.isFinite, bpm > 0 {
                tempoMs += dt
                tempos.append(bpm)
            }
        }
        if heardMs >= PatternRules.observeAudibleMs {
            verdict = .chosen(choosePattern(summary: summary(), seed: seed))
        } else if elapsedMs >= PatternRules.observeLimitMs {
            verdict = .gaveUp(fallbackPattern(seed: seed))
        }
        return verdict
    }
}
