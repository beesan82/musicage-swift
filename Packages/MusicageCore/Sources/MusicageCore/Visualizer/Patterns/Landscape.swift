import Foundation

// Port of src/visualizer/patterns/landscape.ts (Expo repo, build 15b: the
// skeleton da8a87c, the ridges and rocks 35e31dd / 2b9a2cb, the nameplate's
// look b537212): `landscape` 音の景色 (design spec §9.1, back pattern). The
// ground (the horizon, the static rays from the vanishing point, and the
// contours that are born at the horizon and rush toward the viewer,
// spreading by perspective), three layers of ridges over the horizon
// drifting sideways by parallax (far 1 : mid 2.5 : near 6), and rocks that
// are born small near the middle of the horizon, grow as they come and
// leave by the sides. Nothing is filled: a ridge behind a nearer one is
// hidden by geometry (its segments are left out).
//
// The whole scene is a function of one number, `travel` (passes run so far;
// one pass = a contour going from the horizon to the foot), and `travel` is
// the integral of the speed. So as long as there is speed, everything moves:
// a still painting is not possible by construction.
//
// Speed (§9.1 "速度"): its base follows the energy (τ LANDSCAPE_SPEED_TAU_MS)
// between one pass in 3 s and one in 0.7 s; a kick adds a push (+60 %, gone
// in 400 ms); with sound it never drops under the slowest; in silence it
// slows to a stop over about 1.5 s and the land stays where it is.
//
// Not ported (build 15d-3): a surge's reach widening the push and the kime
// push. Without them the push is always LANDSCAPE_KICK_BOOST, as in 15b.

public enum LandscapeConstants {
    /// LANDSCAPE_SPEED_MIN: passes per second with sound at the least
    /// energy: a contour reaches the foot in 3 s.
    public static let speedMin: Double = 1.0 / 3.0
    /// LANDSCAPE_SPEED_MAX: passes per second at full energy: about 0.7 s.
    public static let speedMax: Double = 1.0 / 0.7
    /// LANDSCAPE_SPEED_TAU_MS: the speed follows its base with this.
    public static let speedTauMs: Double = 300
    /// LANDSCAPE_STOP_TAU_MS: in silence it slows with this one.
    public static let stopTauMs: Double = 375
    /// LANDSCAPE_STOP_SPEED: under this a slowing land has stopped.
    public static let stopSpeed: Double = 0.03
    /// LANDSCAPE_KICK_BOOST: a kick's push on top of the speed (+60 %).
    public static let kickBoost: Double = 0.6
    /// LANDSCAPE_BOOST_TAU_MS: the push decays with this (5 % after 400 ms).
    public static let boostTauMs: Double = 133
    /// LANDSCAPE_HORIZON: the horizon's height over the foot of the print
    /// area, as a share of its height.
    public static let horizon: Double = 1.0 / 3.0
    /// LANDSCAPE_CONTOURS: contours on the ground at once.
    public static let contours = 7
    /// LANDSCAPE_PERSPECTIVE: depth p lies at p^this between the horizon
    /// and the foot.
    public static let perspective: Double = 2.2
    /// LANDSCAPE_RAYS: rays from the vanishing point to the foot.
    public static let rays = 9
    /// LANDSCAPE_FAN: the rays' spread at the foot, in print-area widths.
    public static let fan: Double = 1.6
    public static let contourOpacityMin: Double = 0.1
    public static let contourOpacityMax: Double = VizDiscipline.backOpacityMax
    public static let rayOpacity: Double = 0.12
    public static let horizonOpacity: Double = 0.15
    public static let stroke: Double = 1
    /// LANDSCAPE_RIDGE_LAYERS: ridge layers over the horizon: 0 far, 1 mid,
    /// 2 near.
    public static let ridgeLayers = 3
    /// LANDSCAPE_RIDGE_SAMPLES: segments a ridge is drawn in.
    public static let ridgeSamples = 40
    /// LANDSCAPE_RIDGE_HEIGHTS: a layer's greatest height over the horizon,
    /// as a share of the print area's height.
    public static let ridgeHeights: [Double] = [0.11, 0.08, 0.05]
    /// LANDSCAPE_RIDGE_WAVELENGTHS: one cell of a layer's profile, in
    /// print-area widths.
    public static let ridgeWavelengths: [Double] = [0.9, 0.6, 0.4]
    /// LANDSCAPE_RIDGE_FLOOR: a ridge never sinks under this share of its
    /// layer's height.
    public static let ridgeFloor: Double = 0.25
    /// LANDSCAPE_RIDGE_OPACITIES: far → near (§9.1 "奥ほど薄く").
    public static let ridgeOpacities: [Double] = [0.15, 0.3, VizDiscipline.backOpacityMax]
    /// LANDSCAPE_PLATE_RIDGE_OPACITIES: the nameplate's.
    public static let plateRidgeOpacities: [Double] = [0.2, 0.4, VizDiscipline.plateBackOpacityMax]
    /// LANDSCAPE_RIDGE_RATIOS / SCROLL: the ridges' sideways drift, in
    /// print-area widths per pass. Every layer drifts to the left.
    public static let ridgeRatios: [Double] = [1, 2.5, 6]
    public static let ridgeScroll: Double = 0.035
    /// LANDSCAPE_ROCK_SLOTS: rocks on the ground at once at most.
    public static let rockSlots = 3
    /// LANDSCAPE_ROCK_SHARE: the share of a slot's passes that bear a rock.
    public static let rockShare: Double = 0.65
    public static let rockSizeMin: Double = 4
    public static let rockSizeMax: Double = 40
    /// Where a rock runs, in print-area widths from the centre.
    public static let rockNear: Double = 0.03
    public static let rockNearSpread: Double = 0.05
    public static let rockFar: Double = 0.58
    public static let rockFarSpread: Double = 0.3
    /// LANDSCAPE_ROCK_ASPECT: a rock's height over its width.
    public static let rockAspect: Double = 0.75
    /// LANDSCAPE_ROCK_SHAPES: open, angular outlines, x, y pairs in a unit
    /// box (x −0.5 … 0.5, y 0 at the ground … 1 at the top).
    public static let rockShapes: [[Double]] = [
        [-0.5, 0, -0.32, 0.55, -0.05, 1, 0.28, 0.7, 0.5, 0],
        [-0.5, 0, -0.38, 0.4, -0.1, 0.62, 0.12, 1, 0.4, 0.5, 0.5, 0],
        [-0.5, 0, -0.2, 0.8, 0.1, 0.66, 0.3, 1, 0.5, 0],
    ]
}

/// How the land is drawn at a presence. (LandscapeLook.)
public struct LandscapeLook: Equatable, Sendable {
    public var stroke: Double
    public var contourOpacityMin: Double
    public var contourOpacityMax: Double
    public var rayOpacity: Double
    public var horizonOpacity: Double
    /// The ridges', far → near. The rocks take the contours' (by depth).
    public var ridgeOpacities: [Double]
}

/// `standard` is the land as on the synced stage. On the nameplate every
/// line is twice as thick, the contours reach the nameplate's cap, and the
/// rays and the horizon are darker in proportion.
public func landscapeLook(_ presence: VisualizerPresence = .standard) -> LandscapeLook {
    presence == .plate
        ? LandscapeLook(
            stroke: 2, contourOpacityMin: 0.14, contourOpacityMax: VizDiscipline.plateBackOpacityMax,
            rayOpacity: 0.18, horizonOpacity: 0.25, ridgeOpacities: LandscapeConstants.plateRidgeOpacities
        )
        : LandscapeLook(
            stroke: LandscapeConstants.stroke,
            contourOpacityMin: LandscapeConstants.contourOpacityMin,
            contourOpacityMax: LandscapeConstants.contourOpacityMax,
            rayOpacity: LandscapeConstants.rayOpacity,
            horizonOpacity: LandscapeConstants.horizonOpacity,
            ridgeOpacities: LandscapeConstants.ridgeOpacities
        )
}

/// The speed's base for an energy reading: LANDSCAPE_SPEED_MIN … MAX.
public func landscapeBaseSpeed(_ energyReading: Double) -> Double {
    LandscapeConstants.speedMin + (LandscapeConstants.speedMax - LandscapeConstants.speedMin) * vizClamp01(energyReading)
}

/// The land's running values. (LandscapeState / landscapeFrame's state.)
public struct LandscapeState: Equatable, Sendable {
    /// Passes per second.
    public var speed: Double
    /// The kick's push, 0..LANDSCAPE_KICK_BOOST.
    public var boost: Double
    /// How far the land has run, in passes.
    public var travel: Double
    public var onsetSeenAtMs: Double
    public var lastKickAtMs: Double
    /// Whether the first frame with sound has set the speed.
    public var started: Bool

    public init(
        speed: Double = 0, boost: Double = 0, travel: Double = 0,
        onsetSeenAtMs: Double = 0, lastKickAtMs: Double = 0, started: Bool = false
    ) {
        self.speed = speed
        self.boost = boost
        self.travel = travel
        self.onsetSeenAtMs = onsetSeenAtMs
        self.lastKickAtMs = lastKickAtMs
        self.started = started
    }
}

public struct LandscapeInput: Sendable {
    public var energy: Double
    public var low: Double
    public var onsetAtMs: Double
    public var silence: Double
    public var gain: Double

    public init(energy: Double = 0, low: Double = 0, onsetAtMs: Double = 0, silence: Double = 0, gain: Double = VizDiscipline.gain) {
        self.energy = energy
        self.low = low
        self.onsetAtMs = onsetAtMs
        self.silence = silence
        self.gain = gain
    }
}

public struct LandscapeFrame: Equatable, Sendable {
    public var state: LandscapeState
    /// Silent, stopped, no push: the frame changed nothing.
    public var settled: Bool
}

/// One frame of the land. With sound: the first frame (`started` false)
/// puts the speed straight on its base, and coming back from a stop puts it
/// on the slowest at once; then it follows its base, never under the
/// slowest. In silence it follows 0 and stops under LANDSCAPE_STOP_SPEED. A
/// kick sets the push; the push decays. `travel` grows by speed × (1 +
/// push) × the frame's time (capped).
public func landscapeFrame(_ state: LandscapeState, _ input: LandscapeInput, dtMs: Double) -> LandscapeFrame {
    let dt = frameDt(dtMs)
    let silent = input.silence >= 0.5
    let travel0 = state.travel.isFinite ? state.travel : 0
    var speed = state.speed.isFinite && state.speed > 0 ? state.speed : 0
    var started = state.started
    if silent {
        speed = followTo(speed, 0, dtMs: dt, tauMs: LandscapeConstants.stopTauMs, lo: 0, hi: LandscapeConstants.speedMax)
        if speed < LandscapeConstants.stopSpeed { speed = 0 }
    } else {
        let base = landscapeBaseSpeed(bandTarget(input.energy, silence: input.silence, gain: input.gain))
        if !started {
            speed = base
            started = true
        } else {
            if speed < LandscapeConstants.speedMin { speed = LandscapeConstants.speedMin }
            speed = followTo(
                speed, base, dtMs: dt, tauMs: LandscapeConstants.speedTauMs,
                lo: LandscapeConstants.speedMin, hi: LandscapeConstants.speedMax
            )
        }
    }
    let low = bandTarget(input.low, silence: input.silence, gain: input.gain)
    let kick = kickAt(
        previousOnsetAtMs: state.onsetSeenAtMs, onsetAtMs: input.onsetAtMs, lowReading: low,
        silence: input.silence, lastKickAtMs: state.lastKickAtMs
    )
    var boost = state.boost.isFinite && state.boost > 0 ? state.boost : 0
    if boost > LandscapeConstants.kickBoost { boost = LandscapeConstants.kickBoost }
    if kick {
        boost = LandscapeConstants.kickBoost
    } else if dt > 0 {
        boost *= exp(-dt / LandscapeConstants.boostTauMs)
        if boost < 1e-4 { boost = 0 }
    }
    let travel = travel0 + (speed * (1 + boost) * dt) / 1000
    let onsetSeenAtMs = input.onsetAtMs.isFinite && input.onsetAtMs > state.onsetSeenAtMs
        ? input.onsetAtMs : state.onsetSeenAtMs
    return LandscapeFrame(
        state: LandscapeState(
            speed: speed, boost: boost, travel: travel, onsetSeenAtMs: onsetSeenAtMs,
            lastKickAtMs: kick ? input.onsetAtMs : state.lastKickAtMs, started: started
        ),
        settled: silent && speed == 0 && boost == 0 && travel == travel0
    )
}

/// The horizon's y in the print area.
public func landscapeHorizonY(_ area: VizArea) -> Double {
    area.bottom - (area.bottom - area.top) * LandscapeConstants.horizon
}

/// Contour `n`'s depth at `travel`: 0 at the horizon … 1 at the foot (it is
/// born again at 0).
public func landscapeContourDepth(travel: Double, n: Int) -> Double {
    let t = (travel.isFinite ? travel : 0) + Double(n) / Double(LandscapeConstants.contours)
    let f = t - floor(t)
    return f < 0 ? 0 : f >= 1 ? 0 : f
}

/// A depth's y on the ground (perspective: the spacing opens toward the
/// viewer).
public func landscapeDepthY(_ depth: Double, area: VizArea) -> Double {
    let yH = landscapeHorizonY(area)
    return yH + (area.bottom - yH) * pow(vizClamp01(depth), LandscapeConstants.perspective)
}

/// A contour drawn as a rule: where it lies, how wide, how dark.
public struct LandscapeContour: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var opacity: Double
}

/// A contour at `depth` as a rule `stroke` px thick: where it lies, how wide
/// (between the outer rays, kept in the area), how dark (opacityMin at the
/// horizon … opacityMax at the foot).
public func landscapeContour(
    depth: Double,
    area: VizArea,
    stroke: Double = LandscapeConstants.stroke,
    opacityMin: Double = LandscapeConstants.contourOpacityMin,
    opacityMax: Double = LandscapeConstants.contourOpacityMax
) -> LandscapeContour {
    let d = vizClamp01(depth)
    let yH = landscapeHorizonY(area)
    let y = landscapeDepthY(d, area: area)
    let width = area.right - area.left
    let t = area.bottom > yH ? (y - yH) / (area.bottom - yH) : 0
    let half = min(width / 2, ((t * LandscapeConstants.fan) / 2) * width)
    let cx = (area.left + area.right) / 2
    let opacity = opacityMin + (opacityMax - opacityMin) * d
    // The rule's top stays inside the area at the foot.
    let top = y > area.bottom - stroke ? area.bottom - stroke : y
    return LandscapeContour(x: cx - half, y: top, width: half * 2, opacity: opacity)
}

/// The static rays, as `lines` points (pairs), cut where they leave the
/// area by its sides.
public func landscapeRays(_ area: VizArea) -> [VizPoint] {
    let yH = landscapeHorizonY(area)
    let cx = (area.left + area.right) / 2
    let width = area.right - area.left
    var points: [VizPoint] = []
    for k in 0..<LandscapeConstants.rays {
        let u = LandscapeConstants.rays <= 1 ? 0 : Double(k) / Double(LandscapeConstants.rays - 1) - 0.5
        let bx = cx + u * LandscapeConstants.fan * width
        var ex = bx
        var ey = area.bottom
        if bx < area.left || bx > area.right {
            let edge = bx < area.left ? area.left : area.right
            let s = (edge - cx) / (bx - cx)
            ex = edge
            ey = yH + s * (area.bottom - yH)
        }
        points.append(VizPoint(x: cx, y: yH))
        points.append(VizPoint(x: ex, y: ey))
    }
    return points
}

private func landscapeValue(_ values: [Double], _ index: Int, _ fallback: Double) -> Double {
    index >= 0 && index < values.count ? values[index] : fallback
}

/// How far ridge layer `layer` has drifted at `travel`, px (to the left:
/// negative).
public func landscapeRidgeOffset(travel: Double, layer: Int, areaWidth: Double) -> Double {
    let ratio = landscapeValue(LandscapeConstants.ridgeRatios, layer, 1)
    return -(travel.isFinite ? travel : 0) * LandscapeConstants.ridgeScroll * ratio * areaWidth
}

/// A deterministic 0..1 from two integers (the meter's sine hash): no
/// randomness, no clock.
public func landscapeHash(_ a: Double, _ b: Double) -> Double {
    let x = sin(a * 12.9898 + b * 78.233 + 1.2345) * 43758.5453
    return x - floor(x)
}

/// A ridge layer's profile at `at` (in cells of its wavelength):
/// LANDSCAPE_RIDGE_FLOOR … 1 of the layer's height, a value noise (a hash
/// at each cell's edge, eased between).
public func landscapeRidgeProfile(layer: Int, at: Double) -> Double {
    let x = at.isFinite ? at : 0
    let cell = floor(x)
    let t = x - cell
    let eased = t * t * (3 - 2 * t)
    let key = Double(layer * 7 + 3)
    let a = landscapeHash(cell, key)
    let b = landscapeHash(cell + 1, key)
    return LandscapeConstants.ridgeFloor + (1 - LandscapeConstants.ridgeFloor) * (a + (b - a) * eased)
}

/// Ridge `layer`'s y at screen `x` when the land has run `travel`: over the
/// horizon by its profile.
public func landscapeRidgeY(layer: Int, x: Double, travel: Double, area: VizArea) -> Double {
    let width = area.right - area.left
    let yH = landscapeHorizonY(area)
    let wavelength = landscapeValue(LandscapeConstants.ridgeWavelengths, layer, 1) * width
    if !(wavelength > 0) { return yH }
    let at = (x - area.left - landscapeRidgeOffset(travel: travel, layer: layer, areaWidth: width)) / wavelength
    let rise = (area.bottom - area.top) * landscapeValue(LandscapeConstants.ridgeHeights, layer, 0)
        * landscapeRidgeProfile(layer: layer, at: at)
    return yH - rise
}

/// Ridge `layer` as `lines` points (pairs): LANDSCAPE_RIDGE_SAMPLES segments
/// across the area, less those hidden behind a nearer ridge. A segment is
/// drawn only when both its ends stand over every nearer layer's outline.
public func landscapeRidgePoints(layer: Int, travel: Double, area: VizArea) -> [VizPoint] {
    var points: [VizPoint] = []
    let width = area.right - area.left
    var px = 0.0
    var py = 0.0
    var pSeen = false
    for s in 0...LandscapeConstants.ridgeSamples {
        let x = area.left + (width * Double(s)) / Double(LandscapeConstants.ridgeSamples)
        let y = landscapeRidgeY(layer: layer, x: x, travel: travel, area: area)
        var seen = true
        var near = layer + 1
        while near < LandscapeConstants.ridgeLayers {
            if !(y < landscapeRidgeY(layer: near, x: x, travel: travel, area: area)) {
                seen = false
                break
            }
            near += 1
        }
        if s > 0 && seen && pSeen {
            points.append(VizPoint(x: px, y: py))
            points.append(VizPoint(x: x, y: y))
        }
        px = x
        py = y
        pSeen = seen
    }
    return points
}

public struct LandscapeRock: Equatable, Sendable {
    /// This pass of the slot bears a rock and it is (at least partly)
    /// inside the area's sides.
    public var shown: Bool
    /// 0 at the horizon … 1 at the foot.
    public var depth: Double
    /// The middle of its base on the ground.
    public var x: Double
    public var y: Double
    /// Its width, px.
    public var size: Double
    /// Which outline (LANDSCAPE_ROCK_SHAPES).
    public var shape: Int
}

/// The rock of slot `slot` at `travel`. A slot's depth runs with the ground
/// (one pass from the horizon to the foot, the slots a third of a pass
/// apart), so the rocks come as often as the land is fast. Each pass is its
/// own rock: whether there is one at all, which side it passes, how wide and
/// which outline are hashed from the pass and the slot.
public func landscapeRock(slot: Int, travel: Double, area: VizArea) -> LandscapeRock {
    let run = (travel.isFinite ? travel : 0) + Double(slot) / Double(LandscapeConstants.rockSlots)
    let pass = floor(run)
    let depth = run - pass
    let key = pass * Double(LandscapeConstants.rockSlots) + Double(slot)
    let width = area.right - area.left
    let cx = (area.left + area.right) / 2
    let t = pow(vizClamp01(depth), LandscapeConstants.perspective)
    let lateral = landscapeHash(key, 23)
    let side: Double = landscapeHash(key, 31) < 0.5 ? -1 : 1
    let near = LandscapeConstants.rockNear + LandscapeConstants.rockNearSpread * lateral
    let far = LandscapeConstants.rockFar + LandscapeConstants.rockFarSpread * lateral
    let size = LandscapeConstants.rockSizeMin + (LandscapeConstants.rockSizeMax - LandscapeConstants.rockSizeMin) * t
    let x = cx + side * (near + (far - near) * t) * width
    let y = landscapeDepthY(depth, area: area)
    let shapes = LandscapeConstants.rockShapes.count
    let picked = Int(floor(landscapeHash(key, 41) * Double(shapes)))
    let shape = picked >= shapes ? shapes - 1 : picked
    let inside = x + size / 2 > area.left && x - size / 2 < area.right
    return LandscapeRock(
        shown: landscapeHash(key, 11) < LandscapeConstants.rockShare && inside,
        depth: depth, x: x, y: y, size: size, shape: shape
    )
}

/// The rock's outline as polyline points (an open line), empty when the
/// slot shows none. A rock leaving by the side has points past the area's
/// edge; the renderer clips the land to the area.
public func landscapeRockPoints(slot: Int, travel: Double, area: VizArea) -> [VizPoint] {
    let rock = landscapeRock(slot: slot, travel: travel, area: area)
    if !rock.shown { return [] }
    let outline = LandscapeConstants.rockShapes[rock.shape]
    var points: [VizPoint] = []
    var i = 0
    while i + 1 < outline.count {
        points.append(VizPoint(
            x: rock.x + outline[i] * rock.size,
            y: rock.y - outline[i + 1] * rock.size * LandscapeConstants.rockAspect
        ))
        i += 2
    }
    return points
}

/// The rock's opacity: the contours' at its depth, 0 when the slot shows
/// none.
public func landscapeRockOpacity(
    slot: Int,
    travel: Double,
    area: VizArea,
    opacityMin: Double = LandscapeConstants.contourOpacityMin,
    opacityMax: Double = LandscapeConstants.contourOpacityMax
) -> Double {
    let rock = landscapeRock(slot: slot, travel: travel, area: area)
    if !rock.shown { return 0 }
    return opacityMin + (opacityMax - opacityMin) * vizClamp01(rock.depth)
}

/// The worst case (Discipline.swift) on a print area up to `width` ×
/// `height`. No flash. Each part is bounded by how it is built: the horizon
/// and every ray at its longest; the contours by their spacing in depth;
/// the ridges by their profile's steepest ease (1.5 × the swing per cell);
/// the rocks by the same spacing argument, each with the longest outline.
public func landscapeBudget(
    _ width: Double = 430, _ height: Double = 932, _ presence: VisualizerPresence = .standard
) -> VisualizerBudget {
    let look = landscapeLook(presence)
    let area = VizArea(left: 0, right: width, top: 0, bottom: height)
    let horizon = width * look.stroke * look.horizonOpacity
    let ray = hypot((LandscapeConstants.fan * width) / 2, height * LandscapeConstants.horizon)
    let rays = Double(LandscapeConstants.rays) * ray * look.stroke * look.rayOpacity
    var contours = 0.0
    for k in 1...LandscapeConstants.contours {
        let c = landscapeContour(
            depth: Double(k) / Double(LandscapeConstants.contours), area: area, stroke: look.stroke,
            opacityMin: look.contourOpacityMin, opacityMax: look.contourOpacityMax
        )
        contours += c.width * look.stroke * c.opacity
    }
    var ridges = 0.0
    for layer in 0..<LandscapeConstants.ridgeLayers {
        let swing = (1 - LandscapeConstants.ridgeFloor) * LandscapeConstants.ridgeHeights[layer] * height
        let cell = LandscapeConstants.ridgeWavelengths[layer] * width
        let steepest = cell > 0 ? (1.5 * swing) / cell : 0
        ridges += width * hypot(1, steepest) * look.stroke * landscapeValue(look.ridgeOpacities, layer, 0)
    }
    var outline = 0.0
    for shape in LandscapeConstants.rockShapes {
        var length = 0.0
        var i = 2
        while i + 1 < shape.count {
            length += hypot(shape[i] - shape[i - 2], (shape[i + 1] - shape[i - 1]) * LandscapeConstants.rockAspect)
            i += 2
        }
        if length > outline { outline = length }
    }
    var rocks = 0.0
    for k in 1...LandscapeConstants.rockSlots {
        let depth = Double(k) / Double(LandscapeConstants.rockSlots)
        let size = LandscapeConstants.rockSizeMin
            + (LandscapeConstants.rockSizeMax - LandscapeConstants.rockSizeMin) * pow(depth, LandscapeConstants.perspective)
        let opacity = look.contourOpacityMin + (look.contourOpacityMax - look.contourOpacityMin) * depth
        rocks += outline * size * look.stroke * opacity
    }
    return VisualizerBudget(steadyInk: horizon + rays + contours + ridges + rocks, flashArea: 0, flashInk: 0)
}
