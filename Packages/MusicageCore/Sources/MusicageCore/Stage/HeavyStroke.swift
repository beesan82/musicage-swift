import Foundation

// Port of the stroke twin in src/typesetting/GlyphLayer.tsx and of the
// heavy test in LyricStage.tsx (Expo repo; groove analysis 4.3): a line set
// in a heavy face draws each glyph twice, a same-colour stroke under its
// fill, and the stroke's width rides the beat's low band so the glyphs
// swell on beat heads. Limited to heavy lines because stroking a mincho
// face crushes its hairlines, and because the extra draw doubles the
// layer's glyph count.

/// The stroke's width at a full pulse and a full low band, in glyph sizes.
public let heavyStrokeRatio: Double = 0.02

/// Whether a line is set in a heavy face: bold weight, or gothic-heavy
/// (LyricStage.tsx lineHeavy / exitHeavy).
public func isHeavyFace(font: FontKey, weight: FontWeight) -> Bool {
    weight == .bold || font == .gothicHeavy
}

/// The stroke twin's width in px: sizePx * 0.02 * pulse * low, quartered
/// while the beat is not trusted (confidence < 0.5), like every
/// beat-derived motion. `pulse` is Motion.derivePulse at the frame's time.
/// 0 before the first beat; the Expo layer still draws the twin then, and
/// Skia draws a 0-width stroke as a hairline (one device pixel), so the
/// app draws a hairline for 0 too.
public func heavyStrokeWidth(sizePx: Double, pulse: Double, low: Double, confidence: Double) -> Double {
    let damp = confidence < 0.5 ? 0.25 : 1
    return sizePx * heavyStrokeRatio * pulse * low * damp
}
