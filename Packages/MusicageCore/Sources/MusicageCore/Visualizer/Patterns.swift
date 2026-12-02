import Foundation

// Port of src/visualizer/patterns.ts (Expo repo): the visualizer patterns,
// what answers the music on a stage, one pattern per stage at a time. A
// pattern is either a foot pattern, drawn in the band at the foot of the
// print area where the band meter has always stood, or a back pattern, a
// line drawing inside the print area above the texture and below the type.
//
// Which pattern a stage shows (decided 2026-11-16):
// - the clock: always `bars`, the quiet default;
// - the nameplate: the song's pattern;
// - the lyric sheet: always `bars-bold` (no back pattern behind the body);
// - the synced stage: the song's pattern; a back pattern at 0.6 × its
//   opacity and never within LINE_CLEARANCE_PX of the line on stage.
// Until a song's pattern is chosen (SelectPattern.swift) it is `bars`.

/// Where a pattern draws: the band at the foot of the print area, or behind
/// the type. (VISUALIZER_PLACE in the original.)
public enum VisualizerPlace: String, CaseIterable, Sendable {
    case foot
    case back
}

/// Every pattern of the first set, the default first. (VISUALIZER_KEYS.)
public enum VisualizerKey: String, CaseIterable, Sendable {
    case bars
    case barsBold = "bars-bold"
    case wave
    case ripple
    case stipple
    case curtain
    case ring
    case landscape

    /// VISUALIZER_PLACE for this key.
    public var place: VisualizerPlace {
        switch self {
        case .bars, .barsBold, .wave: return .foot
        case .ripple, .stipple, .curtain, .ring, .landscape: return .back
        }
    }

    /// isVisualizerKey: whether a stored string names a known pattern.
    public static func isVisualizerKey(_ value: String?) -> Bool {
        guard let value else { return false }
        return VisualizerKey(rawValue: value) != nil
    }
}

public enum VisualizerPatterns {
    /// DEFAULT_PATTERN: the clock's pattern, and every song's until its own
    /// is chosen.
    public static let defaultPattern: VisualizerKey = .bars
    /// SHEET_PATTERN: the lyric sheet's pattern, whatever the song's.
    public static let sheetPattern: VisualizerKey = .barsBold
    /// SYNCED_BACK_OPACITY_SCALE: a back pattern on the synced stage is
    /// drawn at this share of its opacity.
    public static let syncedBackOpacityScale: Double = 0.6
    /// LINE_CLEARANCE_PX: a back pattern on the synced stage keeps this far
    /// outside the line's bounds, px.
    public static let lineClearancePx: Double = 16
    /// PATTERN_CROSSFADE_MS: the one crossfade from `bars` to the song's
    /// pattern, ms.
    public static let crossfadeMs: Double = 1200
}

/// The stages a visualizer stands on.
public enum VisualizerStage: String, CaseIterable, Sendable {
    case clock
    case nameplate
    case sheet
    case synced
}

/// The pattern a stage asks for, before any fallback for a pattern not drawn
/// yet.
public func stagePatternKey(stage: VisualizerStage, songPattern: VisualizerKey?) -> VisualizerKey {
    switch stage {
    case .clock:
        return VisualizerPatterns.defaultPattern
    case .sheet:
        return VisualizerPatterns.sheetPattern
    case .nameplate, .synced:
        return songPattern ?? VisualizerPatterns.defaultPattern
    }
}

public struct StageVisualizerPlan: Equatable, Sendable {
    /// The pattern the stage asks for (what a song's choice says).
    public var requested: VisualizerKey
    /// The pattern drawn: `requested`, or `bars` while it has no renderer.
    public var key: VisualizerKey
    public var place: VisualizerPlace
    /// Multiplies the pattern's own opacity (never above 1).
    public var opacityScale: Double
    /// The pattern keeps clear of the line on stage (LINE_CLEARANCE_PX
    /// around its bounds).
    public var clearsLine: Bool

    public init(requested: VisualizerKey, key: VisualizerKey, place: VisualizerPlace, opacityScale: Double, clearsLine: Bool) {
        self.requested = requested
        self.key = key
        self.place = place
        self.opacityScale = opacityScale
        self.clearsLine = clearsLine
    }
}

/// What a stage draws: the stage's pattern (stagePatternKey), `bars` in its
/// place while it has no renderer (`drawable`), and on the synced stage a
/// back pattern dimmed and cut away around the line. Foot patterns everywhere
/// keep their own opacity and their place in the band.
public func planStageVisualizer(
    stage: VisualizerStage,
    songPattern: VisualizerKey?,
    drawable: (VisualizerKey) -> Bool
) -> StageVisualizerPlan {
    let requested = stagePatternKey(stage: stage, songPattern: songPattern)
    let key = drawable(requested) ? requested : VisualizerPatterns.defaultPattern
    let place = key.place
    let behindLine = stage == .synced && place == .back
    return StageVisualizerPlan(
        requested: requested,
        key: key,
        place: place,
        opacityScale: behindLine ? VisualizerPatterns.syncedBackOpacityScale : 1,
        clearsLine: behindLine
    )
}

/// A rectangle in stage coordinates, px. (Box in the original.)
public struct VizBox: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

/// The line's bounds grown by LINE_CLEARANCE_PX on every side: a back
/// pattern draws nothing inside.
public func lineClearance(_ bounds: VizBox, margin: Double = VisualizerPatterns.lineClearancePx) -> VizBox {
    VizBox(
        x: bounds.x - margin,
        y: bounds.y - margin,
        width: bounds.width + margin * 2,
        height: bounds.height + margin * 2
    )
}

/// Whether a point of a back pattern may be drawn: outside the clearance
/// (always, without one).
public func clearOfLine(_ clearance: VizBox?, x: Double, y: Double) -> Bool {
    guard let clearance else { return true }
    return x < clearance.x
        || x > clearance.x + clearance.width
        || y < clearance.y
        || y > clearance.y + clearance.height
}

/// The incoming pattern's opacity share `elapsedMs` into the crossfade
/// (0..1, linear).
public func crossfadeIn(_ elapsedMs: Double) -> Double {
    if !(elapsedMs > 0) { return 0 }
    return elapsedMs >= VisualizerPatterns.crossfadeMs ? 1 : elapsedMs / VisualizerPatterns.crossfadeMs
}
