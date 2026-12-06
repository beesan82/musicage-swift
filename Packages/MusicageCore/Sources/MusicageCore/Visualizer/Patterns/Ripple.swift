import Foundation

// Port of src/visualizer/patterns/ripple.ts (Expo repo, build 15b da8a87c,
// the nameplate's look from b537212): `ripple` 波紋 (design spec §9.1, back
// pattern). On each kick a thin ring is born at the lamp's centre (on the
// synced stage, the centre of the line on stage), spreads, and fades out
// over RIPPLE_LIFE_MS; at most RIPPLE_MAX_RINGS at once. How fast it spreads
// follows the energy when it is born, and stays (a ring that changed speed
// mid-way would tremble). A ring keeps the centre it was born at.
//
// On the synced stage the ring is born inside the line's cut-out
// (Cutout.swift), so it shows first as it seeps out through the cut-out's
// soft edge.
//
// Not ported (build 15d-3, out of this brief's scope): a surge's reach on
// the speed and the kime landing that bears a ring. With them absent the
// Expo functions reduce to what is here.

public enum RippleConstants {
    public static let maxRings = 4
    /// RIPPLE_LIFE_MS: a ring's life, ms: it fades to nothing linearly.
    public static let lifeMs: Double = 1600
    /// RIPPLE_R0: a ring's radius at birth, px.
    public static let r0: Double = 6
    /// RIPPLE_SPEED_MIN / MAX: how fast a ring spreads, px/s, from a quiet
    /// song to a loud one.
    public static let speedMin: Double = 60
    public static let speedMax: Double = 140
    /// RIPPLE_OPACITY: a ring's opacity at birth (the back patterns' cap).
    public static let opacity: Double = VizDiscipline.backOpacityMax
    public static let stroke: Double = 1
    /// RIPPLE_FLASH_MS: the newborn ring's accent twin is drawn this long at
    /// most, ms (the beat flash's decay, 3 τ).
    public static let flashMs: Double = 360
    /// RIPPLE_STILL_RADII / OPACITY: under reduced motion, two still rings
    /// at the lamp, printed rather than moving.
    public static let stillRadii: [Double] = [48, 96]
    public static let stillOpacity: Double = 0.2
    /// On the nameplate: a ring twice as thick, born darker; the still
    /// rings darker too.
    public static let plateStroke: Double = 2
    public static let plateOpacity: Double = VizDiscipline.plateBackOpacityMax
    public static let plateStillOpacity: Double = 0.3
    /// RIPPLE_FIELDS: fields per ring in the flat table
    /// ([bornAtMs, cx, cy, speed]).
    public static let fields = 4
}

/// How the rings are drawn at a presence. (RippleLook.)
public struct RippleLook: Equatable, Sendable {
    public var stroke: Double
    /// A ring's opacity at birth.
    public var opacity: Double
    public var stillOpacity: Double
}

public func rippleLook(_ presence: VisualizerPresence = .standard) -> RippleLook {
    presence == .plate
        ? RippleLook(
            stroke: RippleConstants.plateStroke, opacity: RippleConstants.plateOpacity,
            stillOpacity: RippleConstants.plateStillOpacity
        )
        : RippleLook(
            stroke: RippleConstants.stroke, opacity: RippleConstants.opacity,
            stillOpacity: RippleConstants.stillOpacity
        )
}

/// An empty ring table: RIPPLE_MAX_RINGS slots, bornAtMs < 0 is an empty
/// slot. (patternState.ts emptyRings.)
public func emptyRings() -> [Double] {
    (0..<(RippleConstants.maxRings * RippleConstants.fields)).map { $0 % RippleConstants.fields == 0 ? -1 : 0 }
}

/// How fast a ring born now spreads, px/s: the energy's reading over
/// MIN..MAX.
public func rippleSpeed(energy: Double, silence: Double, gain: Double) -> Double {
    let reading = bandTarget(energy, silence: silence, gain: gain)
    return RippleConstants.speedMin + (RippleConstants.speedMax - RippleConstants.speedMin) * (reading > 1 ? 1 : reading)
}

/// A ring's radius `ageMs` after its birth at `speed` px/s.
public func rippleRadius(ageMs: Double, speed: Double) -> Double {
    let a = ageMs > 0 ? (ageMs > RippleConstants.lifeMs ? RippleConstants.lifeMs : ageMs) : 0
    let s = speed.isFinite ? (speed < 0 ? 0 : speed > RippleConstants.speedMax ? RippleConstants.speedMax : speed) : 0
    return RippleConstants.r0 + (s * a) / 1000
}

/// A ring's opacity `ageMs` after its birth: `max` fading linearly to 0
/// over its life.
public func rippleOpacity(ageMs: Double, max: Double = RippleConstants.opacity) -> Double {
    if !(ageMs >= 0) || ageMs >= RippleConstants.lifeMs { return 0 }
    return max * (1 - ageMs / RippleConstants.lifeMs)
}

/// The newborn ring's accent flash `ageMs` after its birth, from `max` (0
/// after RIPPLE_FLASH_MS).
public func rippleFlashOpacity(ageMs: Double, max: Double = RippleConstants.opacity) -> Double {
    if !(ageMs >= 0) || ageMs >= RippleConstants.flashMs { return 0 }
    return max * flashAt(ageMs)
}

private func ringField(_ rings: [Double], _ index: Int, _ fallback: Double) -> Double {
    index >= 0 && index < rings.count ? rings[index] : fallback
}

/// Whether slot `i` holds a ring alive at `now`.
public func rippleAlive(_ rings: [Double], slot i: Int, now: Double) -> Bool {
    let born = ringField(rings, i * RippleConstants.fields, -1)
    return born >= 0 && now - born < RippleConstants.lifeMs
}

/// Whether any ring is alive at `now`.
public func rippleAnyAlive(_ rings: [Double], now: Double) -> Bool {
    (0..<RippleConstants.maxRings).contains { rippleAlive(rings, slot: $0, now: now) }
}

/// The table with a ring born at `now`: in an empty (or expired) slot, or
/// else in the oldest ring's (it is near the end of its life and all but
/// gone; a dropped kick would be the more visible loss).
public func rippleBirth(_ rings: [Double], now: Double, cx: Double, cy: Double, speed: Double) -> [Double] {
    var slot = -1
    var oldest = 0
    var oldestBorn = Double.infinity
    for i in 0..<RippleConstants.maxRings {
        if !rippleAlive(rings, slot: i, now: now) {
            slot = i
            break
        }
        let born = ringField(rings, i * RippleConstants.fields, 0)
        if born < oldestBorn {
            oldestBorn = born
            oldest = i
        }
    }
    if slot < 0 { slot = oldest }
    let size = RippleConstants.maxRings * RippleConstants.fields
    var next = Array(rings.prefix(size))
    while next.count < size { next.append(next.count % RippleConstants.fields == 0 ? -1 : 0) }
    next[slot * RippleConstants.fields] = now
    next[slot * RippleConstants.fields + 1] = cx
    next[slot * RippleConstants.fields + 2] = cy
    next[slot * RippleConstants.fields + 3] = speed
    return next
}

/// The slot of the youngest ring alive at `now`, or −1.
public func rippleYoungest(_ rings: [Double], now: Double) -> Int {
    var best = -1
    var bestBorn = -Double.infinity
    for i in 0..<RippleConstants.maxRings where rippleAlive(rings, slot: i, now: now) {
        let born = rings[i * RippleConstants.fields]
        if born > bestBorn {
            bestBorn = born
            best = i
        }
    }
    return best
}

/// The lamp's centre in px (focus is in uv over the viewport), kept inside
/// the print area so a ring never starts outside it.
public func rippleCentre(focus: UvPoint, viewportWidth: Double, viewportHeight: Double, area: VizArea?) -> VizPoint {
    var x = (focus.x.isFinite ? focus.x : 0.5) * viewportWidth
    var y = (focus.y.isFinite ? focus.y : 0.5) * viewportHeight
    if let area {
        x = x < area.left ? area.left : x > area.right ? area.right : x
        y = y < area.top ? area.top : y > area.bottom ? area.bottom : y
    }
    return VizPoint(x: x, y: y)
}

public struct RippleFrame: Equatable, Sendable {
    /// The ripple's clock after this frame.
    public var clock: Double
    /// A ring is born this frame (at `clock`).
    public var kick: Bool
    /// The onset this frame saw (the next frame's `onsetSeenAtMs`).
    public var onsetSeenAtMs: Double
    /// The kick's onset time, or the previous one.
    public var lastKickAtMs: Double
    /// Nothing alive and no kick: the frame changed nothing.
    public var settled: Bool
}

/// One frame of the ripple: a kick (kickAt) bears a ring; the clock moves
/// by the frame's time while a ring is alive or one is born. In silence no
/// ring is born, and those alive spread out and fade to the end of their
/// life (a ring frozen mid-way would look broken); then nothing moves.
public func rippleFrame(
    clock: Double,
    rings: [Double],
    onsetSeenAtMs: Double,
    lastKickAtMs: Double,
    onsetAtMs: Double,
    low: Double,
    silence: Double,
    gain: Double,
    dtMs: Double
) -> RippleFrame {
    let lowReading = bandTarget(low, silence: silence, gain: gain)
    let kick = kickAt(
        previousOnsetAtMs: onsetSeenAtMs, onsetAtMs: onsetAtMs, lowReading: lowReading,
        silence: silence, lastKickAtMs: lastKickAtMs
    )
    let alive = rippleAnyAlive(rings, now: clock)
    let dt = frameDt(dtMs)
    let next = alive ? clock + dt : clock
    let onset = onsetAtMs.isFinite && onsetAtMs > onsetSeenAtMs ? onsetAtMs : onsetSeenAtMs
    return RippleFrame(
        clock: next,
        kick: kick,
        onsetSeenAtMs: onset,
        lastKickAtMs: kick ? onsetAtMs : lastKickAtMs,
        settled: !alive && !kick
    )
}

/// The worst case (Discipline.swift): every ring at the age where its
/// circumference × opacity peaks, all RIPPLE_MAX_RINGS at once (more than
/// the refractory time allows); the flash is the newborn ring's accent
/// twin, its stroke at the largest radius it can reach while it is drawn.
public func rippleBudget(_ presence: VisualizerPresence = .standard) -> VisualizerBudget {
    let look = rippleLook(presence)
    var peak = 0.0
    var a = 0.0
    while a <= RippleConstants.lifeMs {
        let ink = 2 * Double.pi * rippleRadius(ageMs: a, speed: RippleConstants.speedMax) * look.stroke
            * rippleOpacity(ageMs: a, max: look.opacity)
        if ink > peak { peak = ink }
        a += 10
    }
    let flashArea = 2 * Double.pi * rippleRadius(ageMs: RippleConstants.flashMs, speed: RippleConstants.speedMax) * look.stroke
    return VisualizerBudget(
        steadyInk: peak * Double(RippleConstants.maxRings), flashArea: flashArea, flashInk: flashArea * look.opacity
    )
}
