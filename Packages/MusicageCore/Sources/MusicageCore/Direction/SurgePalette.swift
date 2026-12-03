import Foundation

// Port of src/direction/surge.ts + src/typesetting/surgeColors.ts (Expo
// repo, commit 63e4e68): the palette's continuous change across a surge,
// and the beat-head glow's amount. Only the ink and the accent move; the
// background keeps its black base.

/// How far the ink moves towards the high accent at full surge.
public let inkTintMax: Double = 0.15

/// The colour the accent heads for in a surge: the second accent, or the accent itself.
public func surgeHighHex(_ palette: Palette) -> String {
    palette.accentHigh ?? palette.accent
}

// Every mix below is surgeColors.ts's interpolateColor: gamma 2.2
// (ColorMix.swift), not the palette's sRGB mixHex.

/// The ink at surge strength `surge`: the palette's ink, with at most
/// inkTintMax of the high accent mixed in. Outside a surge the palette's
/// own string, untouched.
public func surgeInk(_ palette: Palette, surge: Double) -> String {
    if surge <= 0 { return palette.ink }
    return interpolateColorGamma(BeatEngine.clamp01(surge) * inkTintMax, from: palette.ink, to: surgeHighHex(palette))
}

/// The accent at surge strength `surge`: from the accent to the high accent.
public func surgeAccent(_ palette: Palette, surge: Double) -> String {
    if surge <= 0 { return palette.accent }
    return interpolateColorGamma(BeatEngine.clamp01(surge), from: palette.accent, to: surgeHighHex(palette))
}

/// The ink of a context line: the ink mixed toward the lamp colour (its
/// half-shadow). CONTEXT_INK_LIGHT in surgeColors.ts.
public let contextInkLight: Double = 0.3

public func contextInk(ink: String, light: String) -> String {
    interpolateColorGamma(contextInkLight, from: ink, to: light)
}

/// Blur radius of the beat-head glow at full surge on a fresh beat head.
public let glowRadiusMaxPx: Double = 8
/// Opacity of the glow twin at full surge on a fresh beat head.
public let glowOpacityMax: Double = 0.9
/// The glow is for the emphasized glyphs only, at most three.
public let glowMaxGlyphs = 3

/// How much the glow shows, 0..1: the beat pulse scaled by the surge
/// strength (0 outside a surge) and quartered while the beat is not trusted.
public func glowAmount(pulse: Double, surge: Double, confidence: Double) -> Double {
    let damp = confidence < 0.5 ? 0.25 : 1
    return BeatEngine.clamp01(pulse) * BeatEngine.clamp01(surge) * damp
}

public func glowRadiusPx(_ amount: Double) -> Double {
    glowRadiusMaxPx * BeatEngine.clamp01(amount)
}

public func glowOpacity(_ amount: Double) -> Double {
    glowOpacityMax * BeatEngine.clamp01(amount)
}
