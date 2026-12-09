import Foundation

// Development tools for the device (BRIEF15, Swift-only; nothing in the Expo
// repo): the pattern override and the numbers the diagnostic overlay shows.
// Neither is saved and neither changes what the stage does while it is off:
// with no override the plan is planStageVisualizer's, unchanged.
//
// Why they exist: build 14 on the device showed the lyrics following but no
// visualizer and no motion, while the logic's tests all pass. The overlay
// shows, as numbers only, whether the ear is alive (the four levels, also in
// dBFS against the pattern rules' thresholds), what the beat and the surge
// read, which pattern is asked for and drawn, on which stage, and whether
// the system's Reduce Motion is in force (it stops every pattern's frame,
// every beat-driven hold, the glow and the beat-breath camera). The override
// draws any pattern on every stage, so the drawing side can be checked apart
// from the selection.

/// The pattern a stage draws with the development override: with `override`
/// nil, exactly planStageVisualizer; otherwise the override is asked for on
/// every stage (the clock and the lyric sheet included, so it can be seen
/// anywhere) and goes through the same fallbacks (`bars` without a renderer,
/// the nameplate's stand-in), the same presence and the same dimming and
/// cut-out behind the synced line.
public func planStageVisualizer(
    stage: VisualizerStage,
    songPattern: VisualizerKey?,
    drawable: (VisualizerKey) -> Bool,
    override: VisualizerKey?
) -> StageVisualizerPlan {
    guard let override else {
        return planStageVisualizer(stage: stage, songPattern: songPattern, drawable: drawable)
    }
    let standIn = stage == .nameplate ? VisualizerPatterns.nameplateStandIn[override] : nil
    let key: VisualizerKey
    if drawable(override) {
        key = override
    } else if let standIn, drawable(standIn) {
        key = standIn
    } else {
        key = VisualizerPatterns.defaultPattern
    }
    let place = key.place
    let behindLine = (stage == .synced || stage == .interlude) && place == .back
    return StageVisualizerPlan(
        requested: override,
        key: key,
        place: place,
        presence: stage == .nameplate ? .plate : .standard,
        opacityScale: behindLine ? VisualizerPatterns.syncedBackOpacityScale : 1,
        clearsLine: behindLine
    )
}

/// Where the current song's pattern stands (for the overlay).
public enum PatternSourceState: Equatable, Sendable {
    /// No song confirmed: the stage draws `bars`.
    case none
    /// The observer is listening; `heardMs` of OBSERVE_AUDIBLE_MS heard,
    /// `elapsedMs` of OBSERVE_LIMIT_MS gone. The stage draws `bars` meanwhile.
    case observing(heardMs: Double, elapsedMs: Double)
    /// Chosen by the observer this session.
    case chosen
    /// Recalled from the pattern book.
    case recalled
    /// OBSERVE_LIMIT_MS passed without enough sound: `bars` for the song.
    case gaveUp

    public var label: String {
        switch self {
        case .none: return "曲なし"
        case let .observing(heard, elapsed):
            return String(
                format: "観測中 %.1f/%.0fs（経過 %.1f/%.0fs）",
                heard / 1000, PatternRules.observeAudibleMs / 1000,
                elapsed / 1000, PatternRules.observeLimitMs / 1000
            )
        case .chosen: return "観測で決定"
        case .recalled: return "記憶から"
        case .gaveUp: return "観測打ち切り（bars のまま）"
        }
    }
}

/// One frame of the numbers the overlay shows. Levels are the ear's 0..1.
public struct StageDiagnosticReadout: Equatable, Sendable {
    public var rms: Double
    public var low: Double
    public var mid: Double
    public var high: Double
    /// The beat engine's energy follower (0..1, the ear's scale).
    public var energy: Double
    public var surge: Double
    public var confidence: Double
    public var bpm: Double?
    public var silence: Bool
    /// The beat pulse as the stage derives it now (0..1).
    public var pulse: Double
    /// How old the last ear frame's stamp is at drawing time, ms (nil: no
    /// frame yet). Tells a dead ear and a clock-basis mismatch apart.
    public var frameAgeMs: Double?
    /// The stage kind (StageSourceKind, as a word).
    public var stage: String
    /// The pattern asked for and the one drawn (they differ for `stipple`).
    public var requested: VisualizerKey
    public var drawn: VisualizerKey
    public var source: PatternSourceState
    public var overridden: Bool
    /// The system's Reduce Motion as the stage applies it.
    public var reduceMotion: Bool

    public init(
        rms: Double, low: Double, mid: Double, high: Double, energy: Double, surge: Double,
        confidence: Double, bpm: Double?, silence: Bool, pulse: Double, frameAgeMs: Double?,
        stage: String, requested: VisualizerKey, drawn: VisualizerKey,
        source: PatternSourceState, overridden: Bool, reduceMotion: Bool
    ) {
        self.rms = rms
        self.low = low
        self.mid = mid
        self.high = high
        self.energy = energy
        self.surge = surge
        self.confidence = confidence
        self.bpm = bpm
        self.silence = silence
        self.pulse = pulse
        self.frameAgeMs = frameAgeMs
        self.stage = stage
        self.requested = requested
        self.drawn = drawn
        self.source = source
        self.overridden = overridden
        self.reduceMotion = reduceMotion
    }
}

/// A level as the overlay prints it: the ear's value and its dBFS
/// (earLevelDb; "-inf" at or under the floor). E.g. "0.61(-49.7)".
public func diagnosticLevel(_ level: Double) -> String {
    let v = level.isFinite ? level : 0
    let db = levelDb(v)
    let dbText = db <= EarLevelConstants.floorDb ? "-inf" : String(format: "%.1f", db)
    return String(format: "%.2f", v) + "(\(dbText))"
}

/// The overlay's lines, numbers only (no audio, no lyric text).
public func stageDiagnosticLines(_ r: StageDiagnosticReadout) -> [String] {
    let bpm = r.bpm.map { String(format: "%.0f", $0) } ?? "-"
    let age = r.frameAgeMs.map { String(format: "%.0fms", $0) } ?? "なし"
    let pattern = r.requested == r.drawn ? r.drawn.rawValue : "\(r.requested.rawValue)→\(r.drawn.rawValue)"
    return [
        "rms \(diagnosticLevel(r.rms))  low \(diagnosticLevel(r.low))",
        "mid \(diagnosticLevel(r.mid))  high \(diagnosticLevel(r.high))",
        "energy \(diagnosticLevel(r.energy))  surge " + String(format: "%.2f", r.surge),
        "bpm \(bpm)  conf " + String(format: "%.2f", r.confidence)
            + "  pulse " + String(format: "%.2f", r.pulse) + (r.silence ? "  無音" : ""),
        "frame \(age)  stage \(r.stage)",
        "pattern \(pattern)" + (r.overridden ? "（上書き）" : "  \(r.source.label)"),
        "視差効果を減らす " + (r.reduceMotion ? "ON（動き停止中）" : "OFF"),
    ]
}
