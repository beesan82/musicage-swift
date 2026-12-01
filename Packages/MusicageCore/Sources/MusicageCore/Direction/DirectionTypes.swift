import Foundation

// Port of src/direction/types.ts (Expo repo, commit 63e4e68) plus the font
// vocabulary of src/typesetting/fonts.ts. Entrance / Hold live in
// Motion.swift (the motion port) and are reused here.

public enum FontKey: String, CaseIterable, Sendable {
    case mincho
    case minchoOld = "mincho-old"
    case gothic
    case gothicHeavy = "gothic-heavy"
    case gothicRound = "gothic-round"
    case brush
}

public enum FontWeight: String, CaseIterable, Sendable {
    case light
    case regular
    case bold
}

public enum DirectionSize: String, CaseIterable, Sendable {
    case xs, s, m, l, xl

    /// SIZE_ORDER in ruleBasedDirector.ts / layout.ts.
    public static let order: [DirectionSize] = [.xs, .s, .m, .l, .xl]
    public var orderIndex: Int { Self.order.firstIndex(of: self) ?? 0 }
    /// SIZE_RATIO in layout.ts: the size as a share of the stage width.
    public var ratio: Double {
        switch self {
        case .xs: return 0.045
        case .s: return 0.06
        case .m: return 0.08
        case .l: return 0.11
        case .xl: return 0.16
        }
    }
}

public enum LineOrientationX: String, CaseIterable, Sendable {
    case vertical
    case horizontal
}

public enum Placement: String, CaseIterable, Sendable {
    case center
    case topLeft = "top-left"
    case topRight = "top-right"
    case bottomLeft = "bottom-left"
    case bottomRight = "bottom-right"
}

public enum Ornament: String, CaseIterable, Sendable {
    case none, rule, frame, grid, circle, numeral
}

public enum TextureKind: String, CaseIterable, Sendable {
    case paper, grain, void, scan
}

public enum TempoFeel: String, CaseIterable, Sendable {
    case still, sway, march, drive

    /// TEMPO_FEEL_FACTOR in motion.ts.
    public var factor: Double {
        switch self {
        case .still: return 0.5
        case .sway: return 1.0
        case .march: return 1.3
        case .drive: return 1.6
        }
    }
}

/// Colours are "#RRGGBB" strings end to end, as in the original.
public struct Palette: Equatable, Sendable {
    public var background: String
    public var ink: String
    public var accent: String
    public var accentHigh: String?
    public var light: String?

    public init(background: String, ink: String, accent: String, accentHigh: String? = nil, light: String? = nil) {
        self.background = background
        self.ink = ink
        self.accent = accent
        self.accentHigh = accentHigh
        self.light = light
    }

    /// DEFAULT_PALETTE in direction/types.ts.
    public static let defaultPalette = Palette(
        background: "#0B0B0C", ink: "#F2EFE6", accent: "#D7263D", accentHigh: "#FF4D5E"
    )
}

public struct LineDirection: Equatable, Sendable {
    public var font: FontKey
    public var weight: FontWeight
    public var size: DirectionSize
    public var orientation: LineOrientationX
    public var entrance: Entrance
    public var hold: Hold
    /// Code-point indexes into the line's text, at most 3.
    public var emphasis: [Int]
    public var accent: Bool
    public var ornament: Ornament
    public var placement: Placement?

    public init(
        font: FontKey, weight: FontWeight, size: DirectionSize, orientation: LineOrientationX,
        entrance: Entrance, hold: Hold, emphasis: [Int], accent: Bool, ornament: Ornament,
        placement: Placement? = nil
    ) {
        self.font = font
        self.weight = weight
        self.size = size
        self.orientation = orientation
        self.entrance = entrance
        self.hold = hold
        self.emphasis = emphasis
        self.accent = accent
        self.ornament = ornament
        self.placement = placement
    }
}

public struct SongDirection: Equatable, Sendable {
    public var palette: Palette
    public var texture: TextureKind
    public var tempoFeel: TempoFeel
    public var idleGlyphs: String
    public var lines: [LineDirection]

    public init(palette: Palette, texture: TextureKind, tempoFeel: TempoFeel, idleGlyphs: String, lines: [LineDirection]) {
        self.palette = palette
        self.texture = texture
        self.tempoFeel = tempoFeel
        self.idleGlyphs = idleGlyphs
        self.lines = lines
    }

    /// DEFAULT_IDLE_GLYPHS in direction/types.ts.
    public static let defaultIdleGlyphs = "0123456789○△□＝ー"
}

/// FNV-1a 32-bit over UTF-16 code units (src/direction/hash.ts). Swift
/// Strings are grapheme-based, so the loop runs over `utf16` explicitly:
/// the same text must hash to the same value as in the TypeScript.
public func fnv1a(_ text: String) -> UInt32 {
    var h: UInt32 = 0x811c9dc5
    for unit in text.utf16 {
        h ^= UInt32(unit)
        h = h &* 0x01000193
    }
    return h
}

/// `pool` rotated to start at a hash of `key`: a deterministic order per line.
public func rotated<T>(_ pool: [T], key: String) -> [T] {
    if pool.isEmpty { return [] }
    let start = Int(fnv1a(key) % UInt32(pool.count))
    return Array(pool[start...]) + Array(pool[..<start])
}
