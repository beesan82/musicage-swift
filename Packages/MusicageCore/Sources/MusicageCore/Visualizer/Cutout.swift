import Foundation

// Port of src/visualizer/cutout.ts (Expo repo, build 15b da8a87c): the
// line's cut-out in a back pattern on the synced stage (design spec §9.1
// "同期歌詞の舞台", §9.4 decision 6, 2026-12-03). Nothing of the pattern is
// drawn within LINE_CLEARANCE_PX of the line on stage.
//
// - Edge E3 (`soft`, the default): the pattern is drawn into one offscreen
//   layer and the hole is erased from it with a blurred rounded rectangle,
//   so the pattern fades out toward the line instead of stopping at a hard
//   edge. The blur is placed outside the clearance: inside it the pattern is
//   gone (≥ 98 %), and it fades back in over CUTOUT_FEATHER_PX beyond it.
// - Motion M3 (with `soft`): a line change does not slide the hole. The
//   leaving line's hole closes along with its exit and the arriving line's
//   opens along with its entrance, each about its own centre.
// - The fallback E2 + M1 (`hard`): a hard rounded clip, no offscreen layer,
//   and the hole jumps to the new line at once. Chosen by LINE_CUTOUT_EDGE if
//   the real device's frame rate falls under 55 fps with `soft`.

public enum CutoutEdge: String, CaseIterable, Sendable {
    case soft
    case hard
}

public enum CutoutConstants {
    /// LINE_CUTOUT_EDGE: the switch (decision 6): `soft` = E3 + M3, `hard`
    /// = E2 + M1. Set to `hard` only if the device's frame rate says so.
    public static let edge: CutoutEdge = .soft
    /// CUTOUT_FEATHER_PX: how far beyond the clearance the soft edge fades
    /// the pattern back in, px (undecided; initial).
    public static let featherPx: Double = 12
    /// CUTOUT_CORNER_PX: the hard cut's corner radius, px.
    public static let cornerPx: Double = 10
    /// CUTOUT_MIN_MOTION_MS: a hole's open / close follows its line's
    /// entrance / exit, but takes at least this long, ms (0 = may be
    /// instant).
    public static let minMotionMs: Double = 0
}

/// `open`: the arriving line's hole; `close`: the leaving line's.
public enum CutoutMotion: String, Sendable {
    case open
    case close
}

/// One hole: the line's bounds, and when (on the stage clock) and how long
/// it opens or closes. (CutoutHole.)
public struct CutoutHole: Equatable, Sendable {
    /// A key of the line it belongs to (a new line is a new hole).
    public var key: String
    public var bounds: VizBox
    public var motion: CutoutMotion
    public var startMs: Double
    public var durationMs: Double

    public init(key: String, bounds: VizBox, motion: CutoutMotion, startMs: Double, durationMs: Double) {
        self.key = key
        self.bounds = bounds
        self.motion = motion
        self.startMs = startMs
        self.durationMs = durationMs
    }
}

/// Smoothstep 0..1.
private func cutoutEase(_ t: Double) -> Double {
    let x = t < 0 ? 0 : t > 1 ? 1 : t
    return x * x * (3 - 2 * x)
}

/// How open a hole is at `nowMs`, 0..1: an opening hole goes 0 → 1 over its
/// duration from its start, a closing one 1 → 0; eased; before the start an
/// opening hole is shut and a closing one open. A zero duration is a step.
public func holeOpenness(_ motion: CutoutMotion, startMs: Double, durationMs: Double, nowMs: Double) -> Double {
    let d = durationMs > CutoutConstants.minMotionMs ? durationMs : CutoutConstants.minMotionMs
    let t: Double
    if !nowMs.isFinite || !startMs.isFinite {
        t = 1
    } else if !(d > 0) {
        t = nowMs >= startMs ? 1 : 0
    } else {
        t = (nowMs - startMs) / d
    }
    let open = cutoutEase(t)
    return motion == .open ? open : 1 - open
}

/// The rounded rectangle a hole erases. (HoleShape.)
public struct HoleShape: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var r: Double

    public init(x: Double, y: Double, width: Double, height: Double, r: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.r = r
    }
}

/// The shape a hole erases at `openness`: the line's clearance (bounds +
/// LINE_CLEARANCE_PX), for the soft edge grown by half the feather (the
/// blur is centred on the shape's edge, so the erased core is the
/// clearance), scaled about its centre by the openness. Shut, it is an
/// empty rectangle at the centre.
public func holeShape(_ bounds: VizBox, openness: Double, edge: CutoutEdge) -> HoleShape {
    let o = !(openness > 0) ? 0 : openness > 1 ? 1 : openness
    let grow = VisualizerPatterns.lineClearancePx + (edge == .soft ? CutoutConstants.featherPx / 2 : 0)
    let width = (bounds.width + grow * 2) * o
    let height = (bounds.height + grow * 2) * o
    let cx = bounds.x + bounds.width / 2
    let cy = bounds.y + bounds.height / 2
    let corner = edge == .soft ? CutoutConstants.featherPx : CutoutConstants.cornerPx
    let r = min(corner, width / 2, height / 2)
    return HoleShape(x: cx - width / 2, y: cy - height / 2, width: width, height: height, r: r > 0 ? r : 0)
}

/// The blur's sigma for the soft edge: the fade from ~2 % to ~98 % spans
/// the feather.
public func cutoutBlurSigma() -> Double {
    CutoutConstants.featherPx / 4
}

/// When every hole has finished moving (on the stage clock); −∞ without
/// holes.
public func holesSettleAtMs(_ holes: [CutoutHole]) -> Double {
    var end = -Double.infinity
    for h in holes {
        let d = max(h.durationMs, CutoutConstants.minMotionMs)
        if h.startMs + d > end { end = h.startMs + d }
    }
    return end
}

/// The holes for the edge: `soft` keeps both the leaving line's (closing)
/// and the arriving line's (opening); `hard` (M1) only the line on stage's,
/// fully open at once, and none while no line is on stage.
public func holesFor(_ edge: CutoutEdge, _ holes: [CutoutHole]) -> [CutoutHole] {
    if edge == .soft {
        return holes.filter { $0.bounds.width >= 0 && $0.bounds.height >= 0 }
    }
    return holes.filter { $0.motion == .open }.map {
        CutoutHole(key: $0.key, bounds: $0.bounds, motion: $0.motion, startMs: -.infinity, durationMs: 0)
    }
}

/// The hard cut's clip rectangle for a hole (E2): the clearance, as a
/// rounded rect's numbers.
public func hardClip(_ bounds: VizBox) -> (rect: VizBox, r: Double) {
    (lineClearance(bounds), CutoutConstants.cornerPx)
}
