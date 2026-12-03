import Foundation

// Port of the ink's body in src/typesetting/surgeColors.ts (Expo repo;
// visual overhaul spec §3c.1): each glyph is filled with a slight
// top-to-bottom gradient, lit on top and shaded at the foot, like ink taken
// up by paper under one lamp. The stage derives the two gradients once per
// frame from the surge's ink and accent (LyricStage.tsx inkBodyNow /
// accentBodyNow); every glyph of a layer that takes the body shares them.

/// How far the top of an ink glyph leans toward the lamp colour.
public let inkBodyLight: Double = 0.12
/// How far the foot of an ink glyph leans toward the background.
public let inkBodyShade: Double = 0.1
/// How far the top of an accent glyph leans toward the high accent.
public let accentBodyHigh: Double = 0.3

/// The gradient's start (glyph top) and end (glyph foot), in glyph sizes
/// from the baseline (y grows downward): the gradient runs from
/// (x, y + sizePx * bodyTop) to (x, y + sizePx * bodyFoot) in the glyph's
/// own coordinates, so it turns and scales with the glyph.
public let bodyTop: Double = -0.88
public let bodyFoot: Double = 0.12

/// The ink body's gradient colours, top then foot.
public func inkBody(ink: String, light: String, background: String) -> [String] {
    [
        interpolateColorGamma(inkBodyLight, from: ink, to: light),
        interpolateColorGamma(inkBodyShade, from: ink, to: background),
    ]
}

/// The accent body's gradient colours, top then foot.
public func accentBody(accent: String, accentHigh: String) -> [String] {
    [interpolateColorGamma(accentBodyHigh, from: accent, to: accentHigh), accent]
}

/// What one glyph is filled with: its colour, and when the layer takes the
/// ink's body, the body gradient (top, foot) that replaces the flat colour
/// (Skia's shader child takes the fill's colour over).
public struct GlyphFill: Equatable, Sendable {
    public var color: String
    public var body: [String]?

    public init(color: String, body: [String]?) {
        self.color = color
        self.body = body
    }
}

/// The stage's colours for one frame (LyricStage.tsx inkNow / accentNow /
/// inkBodyNow / accentBodyNow): the surge's ink and accent and the two
/// body gradients derived from them.
public struct StageInks: Equatable, Sendable {
    public var ink: String
    public var accent: String
    public var inkBody: [String]
    public var accentBody: [String]

    public init(ink: String, accent: String, inkBody: [String], accentBody: [String]) {
        self.ink = ink
        self.accent = accent
        self.inkBody = inkBody
        self.accentBody = accentBody
    }

    public init(palette: Palette, surge: Double) {
        let ink = surgeInk(palette, surge: surge)
        let accent = surgeAccent(palette, surge: surge)
        self.init(
            ink: ink,
            accent: accent,
            inkBody: MusicageCore.inkBody(ink: ink, light: lightHexFor(palette), background: palette.background),
            accentBody: MusicageCore.accentBody(accent: accent, accentHigh: surgeHighHex(palette))
        )
    }
}
