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
//   opacity and never within LINE_CLEARANCE_PX of the line on stage;
// - the synced song's interlude or blank line (§9.4 decision 5,
//   2026-12-03; Expo da8a87c): the song's pattern still. A back pattern
//   stays in the print area as on the synced stage (and the clock is not
//   shown); a foot pattern stays at the foot under the clock the stage puts
//   in the empty print area. A room quiet for 4 s still gives way to the
//   clock and its `bars`.
// Until a song's pattern is chosen (SelectPattern.swift) it is `bars`. A
// pattern without a renderer is drawn as `bars` (PatternRegistry.swift).
//
// The nameplate (design spec §9.6, 2026-12-05; Expo b537212) differs in two
// ways: its pattern is drawn at the `plate` presence (Discipline.swift:
// darker, thicker, a taller foot band), and a song's pattern without a
// renderer yet is drawn as its stand-in (NAMEPLATE_STAND_IN) rather than as
// `bars`.

/// Where a pattern draws: the band at the foot of the print area, or behind
/// the type. (VISUALIZER_PLACE in the original.)
public enum VisualizerPlace: String, CaseIterable, Sendable {
    case foot
    case back
}

/// Every pattern of the first set, the default first. (VISUALIZER_KEYS.)
/// `tatewaku` (立涌, the rising-steam stripes) took the place of `curtain`
/// in build 15b step 2 (Expo 35e31dd): the curtain's 32 full-height rules
/// could not be seen under the light cap (design spec §9.1 "縦罫のカーテンの
/// 見送り"). `curtain` is no key any more; a stored `curtain` is dropped on
/// reading (PatternStore.swift) and the song observed again.
public enum VisualizerKey: String, CaseIterable, Sendable {
    case bars
    case barsBold = "bars-bold"
    case wave
    case ripple
    /// 雨 and 灯り (BRIEF23), in VISUALIZER_KEYS' order. Expo's later keys
    /// (squeeze, moire, suminagashi, shadow) are not ported.
    case rain
    case lantern
    case stipple
    case tatewaku
    case ring
    case landscape

    /// VISUALIZER_PLACE for this key.
    public var place: VisualizerPlace {
        switch self {
        case .bars, .barsBold, .wave: return .foot
        case .ripple, .rain, .lantern, .stipple, .tatewaku, .ring, .landscape: return .back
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
    /// NAMEPLATE_STAND_IN: on the nameplate, what is drawn for a pattern
    /// that has no renderer: the drawn pattern nearest to it. `stipple` →
    /// `bars-bold` is the only entry left since build 15b step 2 drew `ring`
    /// and `tatewaku` themselves. `stipple` has its own renderer since
    /// BRIEF25 (Expo c6539cd), so the entry is a provision for a registry
    /// without it (and keeps the mechanism under test), as in Expo. An entry
    /// is used only while its key has no renderer and its stand-in has one.
    public static let nameplateStandIn: [VisualizerKey: VisualizerKey] = [.stipple: .barsBold]
}

/// The stages a visualizer stands on. `interlude` is the synced song
/// between lines (an interlude or a blank line) while it goes on
/// (decision 5).
public enum VisualizerStage: String, CaseIterable, Sendable {
    case clock
    case nameplate
    case sheet
    case synced
    case interlude
}

/// The pattern a stage asks for, before any fallback for a pattern not drawn
/// yet.
public func stagePatternKey(stage: VisualizerStage, songPattern: VisualizerKey?) -> VisualizerKey {
    switch stage {
    case .clock:
        return VisualizerPatterns.defaultPattern
    case .sheet:
        return VisualizerPatterns.sheetPattern
    case .nameplate, .synced, .interlude:
        return songPattern ?? VisualizerPatterns.defaultPattern
    }
}

public struct StageVisualizerPlan: Equatable, Sendable {
    /// The pattern the stage asks for (what a song's choice says).
    public var requested: VisualizerKey
    /// The pattern drawn: `requested`, or while it has no renderer `bars`
    /// (on the nameplate, its stand-in).
    public var key: VisualizerKey
    public var place: VisualizerPlace
    /// How strongly it is drawn: `plate` on the nameplate, `standard`
    /// elsewhere.
    public var presence: VisualizerPresence
    /// Multiplies the pattern's own opacity (never above 1).
    public var opacityScale: Double
    /// The pattern keeps clear of the line on stage (LINE_CLEARANCE_PX
    /// around its bounds).
    public var clearsLine: Bool

    public init(
        requested: VisualizerKey, key: VisualizerKey, place: VisualizerPlace,
        presence: VisualizerPresence = .standard, opacityScale: Double, clearsLine: Bool
    ) {
        self.requested = requested
        self.key = key
        self.place = place
        self.presence = presence
        self.opacityScale = opacityScale
        self.clearsLine = clearsLine
    }
}

/// What a stage draws: the stage's pattern (stagePatternKey), `bars` in its
/// place while it has no renderer (`drawable`), and on the synced stage (and
/// between its lines) a back pattern dimmed and cut away around the line.
/// Foot patterns everywhere keep their own opacity and their place in the
/// band. The nameplate draws a pattern without a renderer as its stand-in,
/// and whatever it draws at the `plate` presence.
public func planStageVisualizer(
    stage: VisualizerStage,
    songPattern: VisualizerKey?,
    drawable: (VisualizerKey) -> Bool
) -> StageVisualizerPlan {
    let requested = stagePatternKey(stage: stage, songPattern: songPattern)
    let standIn = stage == .nameplate ? VisualizerPatterns.nameplateStandIn[requested] : nil
    let key: VisualizerKey
    if drawable(requested) {
        key = requested
    } else if let standIn, drawable(standIn) {
        key = standIn
    } else {
        key = VisualizerPatterns.defaultPattern
    }
    let place = key.place
    // Between lines the back pattern keeps the synced stage's dimming (no
    // jump in brightness at each blank line) and its cut-out, which then
    // only closes the leaving line's hole.
    let behindLine = (stage == .synced || stage == .interlude) && place == .back
    return StageVisualizerPlan(
        requested: requested,
        key: key,
        place: place,
        presence: stage == .nameplate ? .plate : .standard,
        opacityScale: behindLine ? VisualizerPatterns.syncedBackOpacityScale : 1,
        clearsLine: behindLine
    )
}

/// Whether the synced song's interlude puts the clock in the empty print
/// area (decision 5): yes under a foot pattern (and `bars` before the song's
/// is chosen), no under a back pattern, which keeps the print area.
public func interludeShowsClock(songPattern: VisualizerKey?, drawable: (VisualizerKey) -> Bool) -> Bool {
    planStageVisualizer(stage: .interlude, songPattern: songPattern, drawable: drawable).place == .foot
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
