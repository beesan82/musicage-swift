import Foundation

// Port of the glyph colour rules in src/typesetting/GlyphLayer.tsx (Expo
// repo): which colour and which body gradient each glyph of a layer is
// filled with, and how an accent line's emphasized glyphs take the accent
// one after another across the line ("emphasis migrates").

/// How far an emphasized glyph has migrated to the accent, 0...1: the
/// line's progress, sliced so the emphasized glyphs take the accent one
/// after another (GlyphLayer.tsx emphasisMigration). Each glyph ramps over
/// its own 1/emphasisCount of the line. This states where inside the line
/// the stage is, in line units only — never a guess at which word is sung.
public func emphasisMigration(
    timeMs: Double,
    lineStartedAtMs: Double,
    lineEndsAtMs: Double,
    emphasisOrder: Int,
    emphasisCount: Int
) -> Double {
    let progress = BeatEngine.clamp01((timeMs - lineStartedAtMs) / (lineEndsAtMs - lineStartedAtMs))
    return BeatEngine.clamp01(progress * Double(emphasisCount) - Double(emphasisOrder))
}

/// Each glyph's rank among the layer's emphasized glyphs (-1 for a glyph
/// that is not emphasized), and how many are emphasized (GlyphLayer's
/// emphasisSeen / emphasisCount, in the layer's glyph order).
public func emphasisOrders(_ emphasized: [Bool]) -> (orders: [Int], count: Int) {
    var seen = 0
    let orders = emphasized.map { isEmphasized -> Int in
        guard isEmphasized else { return -1 }
        defer { seen += 1 }
        return seen
    }
    return (orders, seen)
}

/// The colour and the body of one glyph (AnimatedGlyph's `color` and
/// `fill` in GlyphLayer.tsx):
/// - a glyph marked accent (the idle clock's weekday) is the accent and
///   the accent body, whatever the layer;
/// - on a layer that is not an accent line, and for a glyph that is not
///   emphasized, the ink and the ink body;
/// - an emphasized glyph of an accent line without a line end (no next
///   line, or a leaving line) is the accent, statically;
/// - otherwise it migrates: colour and each body stop go from the ink
///   (body) to the accent (body) by emphasisMigration.
/// `withBody` false (context lines, artist rows, the caption) leaves the
/// glyph flat in its colour.
public func glyphFill(
    inks: StageInks,
    withBody: Bool,
    glyphAccent: Bool,
    lineAccent: Bool,
    emphasisOrder: Int,
    emphasisCount: Int,
    timeMs: Double,
    lineStartedAtMs: Double,
    lineEndsAtMs: Double?
) -> GlyphFill {
    if glyphAccent {
        return GlyphFill(color: inks.accent, body: withBody ? inks.accentBody : nil)
    }
    if !lineAccent || emphasisOrder < 0 {
        return GlyphFill(color: inks.ink, body: withBody ? inks.inkBody : nil)
    }
    guard let lineEndsAtMs, lineEndsAtMs > lineStartedAtMs else {
        return GlyphFill(color: inks.accent, body: withBody ? inks.accentBody : nil)
    }
    let local = emphasisMigration(
        timeMs: timeMs, lineStartedAtMs: lineStartedAtMs, lineEndsAtMs: lineEndsAtMs,
        emphasisOrder: emphasisOrder, emphasisCount: emphasisCount
    )
    let color = interpolateColorGamma(local, from: inks.ink, to: inks.accent)
    guard withBody else { return GlyphFill(color: color, body: nil) }
    let body = zip(inks.inkBody, inks.accentBody).map { pair in
        interpolateColorGamma(local, from: pair.0, to: pair.1)
    }
    return GlyphFill(color: color, body: body)
}
