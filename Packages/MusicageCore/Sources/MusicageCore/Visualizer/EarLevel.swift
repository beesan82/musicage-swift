import Foundation

// Port of src/audio/earLevel.ts (Expo repo): the ear's level scale. An RMS
// in dBFS, floor EAR_FLOOR_DB and ceiling EAR_CEILING_DB linearised to 0..1,
// then the square root. Every level the ear sends (`rms`, `low`, `mid`,
// `high`) and the beat engine's `energy` follower are on this scale. The
// square root crowds the musical range together, so anything that needs to
// tell levels apart (the visualizer's reach, the pattern rules) turns the
// value back into dBFS first with earLevelDb.

public enum EarLevelConstants {
    /// EAR_FLOOR_DB: the dBFS the ear maps to 0.
    public static let floorDb: Double = -72
    /// EAR_CEILING_DB: the dBFS the ear maps to 1.
    public static let ceilingDb: Double = -12
}

/// An ear level (0..1) back in dBFS. 0, a negative or broken value is
/// -Infinity (at or under the floor); a value over 1 extrapolates.
public func earLevelDb(_ level: Double) -> Double {
    if !(level > 0) { return -.infinity }
    if level == .infinity { return .infinity }
    return EarLevelConstants.floorDb
        + (EarLevelConstants.ceilingDb - EarLevelConstants.floorDb) * level * level
}

/// A dBFS value as the ear would send it (0..1); the inverse of earLevelDb.
public func earLevelFromDb(_ db: Double) -> Double {
    if db.isNaN || db <= EarLevelConstants.floorDb { return 0 }
    if db >= EarLevelConstants.ceilingDb { return 1 }
    return sqrt((db - EarLevelConstants.floorDb) / (EarLevelConstants.ceilingDb - EarLevelConstants.floorDb))
}
