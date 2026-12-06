import Foundation

// Port of src/visualizer/discipline.ts (Expo repo): the rules every
// visualizer pattern keeps — how strongly it answers the bands, and how much
// light it may put on the screen. Each pattern states its inked area as a
// VisualizerBudget (its worst case) and lightBudgetOf turns it into the
// screen-average contribution the caps bound, so the caps are checked by the
// tests rather than by eye.

public enum VizDiscipline {
    /// VIZ_GAIN: the reaction strength on the scale of the approved mock's
    /// "反応" slider. Every pattern reads the bands through vizReading at
    /// this gain, the clock's `bars` included (decided 2026-11-16).
    public static let gain: Double = 1.15
    /// VIZ_FLOOR_DB: at VIZ_GAIN a band at this dBFS stands at the base.
    /// 4 dB over the beat's silence level (SILENCE_RMS ≈ −72 dBFS).
    public static let floorDb: Double = -68
    /// VIZ_SPAN_DB: the dB the travel spans at VIZ_GAIN; a band at
    /// floorDb + spanDb stands at full reach, linear in dB between.
    public static let spanDb: Double = 30
    /// FOOT_OPACITY_MAX: opacity cap of a foot pattern's elements.
    public static let footOpacityMax: Double = 0.7
    /// BACK_OPACITY_MAX: opacity cap of a back pattern's elements.
    public static let backOpacityMax: Double = 0.45
    /// STEADY_LIGHT_MAX_255: what a pattern may add to the screen's mean
    /// level at all times, in 1/255.
    public static let steadyLightMax255: Double = 3
    /// FLASH_LIGHT_MAX_255: what a beat's flash may add on top, in 1/255.
    public static let flashLightMax255: Double = 2
    /// FLASH_AREA_MAX_FRACTION: the share of the screen one flash may touch.
    public static let flashAreaMaxFraction: Double = 0.1
    /// PLATE_FOOT_OPACITY_MAX: opacity cap of a foot pattern's elements on
    /// the nameplate (design spec §9.6, 2026-12-05).
    public static let plateFootOpacityMax: Double = 0.85
    /// PLATE_BACK_OPACITY_MAX: opacity cap of a back pattern's elements on
    /// the nameplate (it passes behind the title).
    public static let plateBackOpacityMax: Double = 0.6
    /// PLATE_STEADY_LIGHT_MAX_255: what a pattern may add to the screen's
    /// mean level on the nameplate, in 1/255 (twice the standard).
    public static let plateSteadyLightMax255: Double = 6
}

/// How strongly a stage shows its pattern (design spec §9.6, 2026-12-05).
/// `standard` is every stage's as before. `plate` is the nameplate's: the
/// song's title is the only type on the stage and there are no lyrics for
/// the pattern to compete with, so it is drawn darker, thicker and with a
/// longer travel, under caps of its own. The flash caps are the same for
/// both. (VisualizerPresence.)
public enum VisualizerPresence: String, CaseIterable, Sendable {
    case standard
    case plate
}

/// The steady cap of a presence, in 1/255. (steadyLightMax.)
public func steadyLightMax(_ presence: VisualizerPresence = .standard) -> Double {
    presence == .plate ? VizDiscipline.plateSteadyLightMax255 : VizDiscipline.steadyLightMax255
}

/// How steep a gain makes the reach against VIZ_GAIN's (1 at VIZ_GAIN; the
/// slider scales the dB slope from the floor). A broken gain answers nothing.
public func vizGainScale(_ gain: Double) -> Double {
    if !gain.isFinite || gain <= 0 { return 0 }
    return gain / VizDiscipline.gain
}

/// A band reading (the ear's 0..1, earLevelDb) as a pattern answers it at
/// `gain`: back to dBFS, then (dB − VIZ_FLOOR_DB) / VIZ_SPAN_DB × the gain's
/// scale, clamped to 0..1, so a loud band saturates instead of overshooting.
/// The same mapping for every pattern and every stage. A reading that is not
/// a number answers nothing; +∞ is full.
public func vizReading(band: Double, gain: Double = VizDiscipline.gain) -> Double {
    let scale = vizGainScale(gain)
    if scale <= 0 { return 0 }
    if band == .infinity { return 1 }
    if !(band > 0) { return 0 }
    let v = ((earLevelDb(band) - VizDiscipline.floorDb) / VizDiscipline.spanDb) * scale
    if !v.isFinite { return v == .infinity ? 1 : 0 }
    return v < 0 ? 0 : v > 1 ? 1 : v
}

/// A pattern's worst case on one stage, in px² of ink × opacity: what it
/// always may show (every element at its full reach) and what one beat's
/// flash adds (with the flash's own area, for the 10% rule).
public struct VisualizerBudget: Equatable, Sendable {
    /// Σ area × opacity of everything drawn, at full reach.
    public var steadyInk: Double
    /// Area a flash lights, px².
    public var flashArea: Double
    /// Σ area × opacity a flash adds, at its peak.
    public var flashInk: Double

    public init(steadyInk: Double, flashArea: Double, flashInk: Double) {
        self.steadyInk = steadyInk
        self.flashArea = flashArea
        self.flashInk = flashInk
    }
}

public struct LightBudget: Equatable, Sendable {
    /// Contribution to the screen's mean level, in 1/255, if the ink were
    /// white on black.
    public var steady255: Double
    public var flash255: Double
    /// Share of the screen one flash touches.
    public var flashFraction: Double
    /// Within every cap above.
    public var ok: Bool

    public init(steady255: Double, flash255: Double, flashFraction: Double, ok: Bool) {
        self.steady255 = steady255
        self.flash255 = flash255
        self.flashFraction = flashFraction
        self.ok = ok
    }
}

/// A budget against the screen: the contribution assumes white ink on a black
/// ground (an upper bound for any palette, the ink is never brighter). The
/// steady cap is the presence's (the nameplate's is higher); the flash caps
/// are the same everywhere.
public func lightBudgetOf(
    _ budget: VisualizerBudget,
    screenWidth: Double,
    screenHeight: Double,
    presence: VisualizerPresence = .standard
) -> LightBudget {
    let screen = max(1, screenWidth * screenHeight)
    let steady255 = (255 * budget.steadyInk) / screen
    let flash255 = (255 * budget.flashInk) / screen
    let flashFraction = budget.flashArea / screen
    return LightBudget(
        steady255: steady255,
        flash255: flash255,
        flashFraction: flashFraction,
        ok: steady255 <= steadyLightMax(presence)
            && flash255 <= VizDiscipline.flashLightMax255
            && flashFraction <= VizDiscipline.flashAreaMaxFraction
    )
}
