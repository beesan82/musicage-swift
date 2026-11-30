import CoreGraphics
import CoreText
import Foundation
import MusicageCore

/// Loads a font file with Core Text without registering it by name, so the
/// measured face is exactly the bundled file (no fallback to a system face).
public enum FontFile {
    /// The first face in the file, or nil if the file is missing or unreadable.
    public static func descriptor(at url: URL) -> CTFontDescriptor? {
        guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor] else {
            return nil
        }
        return descriptors.first
    }

    public static func font(_ descriptor: CTFontDescriptor, size: Double) -> CTFont {
        CTFontCreateWithFontDescriptor(descriptor, CGFloat(size), nil)
    }
}

/// Core Text counterpart of Expo's advanceMeasure (src/typesetting/fontMeasure.ts):
/// for one character (one Unicode scalar, as JS `[...text]` yields), the
/// advance is the horizontal advance of its glyph, not the ink's box.
///
/// Mapping from Skia (swift-migration-study §2.1):
/// - getGlyphIDs(char)        -> CTFontGetGlyphsForCharacters (UTF-16; a scalar
///                               outside the BMP is a surrogate pair -> 2 units)
/// - sum of getGlyphWidths    -> CTFontGetAdvancesForGlyphs(.horizontal)
/// - getMetrics().ascent (<0) -> -CTFontGetAscent (Core Text's is positive)
/// - getMetrics().descent     -> CTFontGetDescent
///
/// Skia returns one glyph id per code point and, for an unmapped character,
/// glyph 0 (.notdef) whose width it still adds. This does the same: it uses the
/// first glyph Core Text returns for the scalar, 0 included, and reports
/// whether the character was mapped.
public struct CoreTextMeasure {
    public struct Result: Equatable {
        public var metrics: GlyphMetrics
        public var glyph: CGGlyph
        public var mapped: Bool
    }

    private let descriptor: CTFontDescriptor
    private var fonts: [Double: CTFont] = [:]

    public init(descriptor: CTFontDescriptor) {
        self.descriptor = descriptor
    }

    public mutating func font(size: Double) -> CTFont {
        if let cached = fonts[size] { return cached }
        let font = FontFile.font(descriptor, size: size)
        fonts[size] = font
        return font
    }

    public mutating func measure(_ scalar: Unicode.Scalar, size: Double) -> Result {
        let font = font(size: size)
        return CoreTextMeasure.measure(scalar, font: font)
    }

    public static func measure(_ scalar: Unicode.Scalar, font: CTFont) -> Result {
        var units = Array(String(scalar).utf16)
        var glyphs = [CGGlyph](repeating: 0, count: units.count)
        let mapped = CTFontGetGlyphsForCharacters(font, &units, &glyphs, units.count)
        var glyph = glyphs[0]
        var advance = CGSize.zero
        _ = CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, &advance, 1)
        return Result(
            metrics: GlyphMetrics(
                advance: Double(advance.width),
                ascent: -Double(CTFontGetAscent(font)),
                descent: Double(CTFontGetDescent(font))
            ),
            glyph: glyph,
            mapped: mapped
        )
    }

    /// The measurement of a whole fixture string in the golden file's shape.
    public mutating func measureLine(_ text: String, size: Double) -> (expected: AdvanceGoldenFile.Expected, unmapped: [Unicode.Scalar]) {
        var advances: [Double] = []
        var unmapped: [Unicode.Scalar] = []
        var ascent: Double = 0
        var descent: Double = 0
        for scalar in text.unicodeScalars {
            let r = measure(scalar, size: size)
            advances.append(r.metrics.advance)
            ascent = r.metrics.ascent
            descent = r.metrics.descent
            if !r.mapped { unmapped.append(scalar) }
        }
        if text.unicodeScalars.isEmpty {
            let f = font(size: size)
            ascent = -Double(CTFontGetAscent(f))
            descent = Double(CTFontGetDescent(f))
        }
        return (AdvanceGoldenFile.Expected(advances: advances, ascent: ascent, descent: descent), unmapped)
    }

    /// A GlyphMeasure (MusicageCore) over this font, for SpikeLayout.
    public func glyphMeasure() -> GlyphMeasure {
        var copy = self
        return { scalar, size in copy.measure(scalar, size: size).metrics }
    }
}

/// Glyph outlines from Core Text, flipped into the canvas convention
/// (y down, origin on the baseline at the glyph's left edge).
public enum GlyphOutline {
    public static func path(for glyph: CGGlyph, font: CTFont) -> CGPath? {
        var flip = CGAffineTransform(scaleX: 1, y: -1)
        return CTFontCreatePathForGlyph(font, glyph, &flip)
    }
}
