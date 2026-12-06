import Foundation

// Port of src/typesetting/microType.ts (Expo repo): micro typesetting
// (design spec §9.3 rule 6; JIZURA's typesetLine, re-implemented). A static
// rule of the typesetting engine, not a line part and not a director rule:
// what it does to a glyph follows from the line's text and the director's
// emphasis alone, never from volume, beat or time.
//
// - Kana are set tighter: their advance (the vertical pitch in a column) is
//   cut to 0.86 (small kana), 0.94 (chōonpu ー) or 0.90 (other kana).
// - A one-glyph particle (は が を に で と の へ も), told from the kinds of
//   glyph around it, is set at 0.78 of its size.
// - The head glyph of a line of three glyphs or more, if kanji or kana, is
//   set at 1.18.
// - Latin letters are set at 1.08, with 0.2em of space where they meet
//   Japanese.
// - An emphasized glyph keeps the size its emphasis gives it: no particle
//   shrink, no head or Latin enlargement. Tightening and the Latin/Japanese
//   space still apply to it.

public enum MicroTypeConstants {
    public static let smallKanaTrack: Double = 0.86
    public static let choonpuTrack: Double = 0.94
    public static let kanaTrack: Double = 0.9
    public static let particleScale: Double = 0.78
    public static let headScale: Double = 1.18
    public static let headMinGlyphs = 3
    public static let latinScale: Double = 1.08
    /// Space where Latin meets Japanese, in em of the line's size.
    public static let latinBoundaryEm: Double = 0.2
}

/// What micro typesetting does to one glyph of a line.
public struct MicroGlyph: Equatable, Sendable {
    /// Size multiplier (1 = unchanged).
    public var scale: Double
    /// Advance multiplier, along the way the line runs (1 = unchanged).
    public var track: Double
    /// Extra space before the glyph, em of the line's size (0 = none).
    public var leadEm: Double

    public init(scale: Double, track: Double, leadEm: Double) {
        self.scale = scale
        self.track = track
        self.leadEm = leadEm
    }

    public static let plain = MicroGlyph(scale: 1, track: 1, leadEm: 0)
}

public enum GlyphKind: String, Sendable {
    case kanji, hiragana, katakana, choonpu, latin, space, other
}

private let particles: Set<Unicode.Scalar> = Set("はがをにでとのへも".unicodeScalars)
private let smallKana: Set<Unicode.Scalar> = Set(
    "ぁぃぅぇぉっゃゅょゎゕゖァィゥェォッャュョヮヵㇰㇱㇲㇳㇴㇵㇶㇷㇸㇹㇺㇻㇼㇽㇾㇿ".unicodeScalars
)
private let closingBrackets: Set<Unicode.Scalar> = Set("」』）)】〉》".unicodeScalars)

public func glyphKind(_ char: Unicode.Scalar) -> GlyphKind {
    if CharacterSet.whitespacesAndNewlines.contains(char) { return .space }
    if char == "ー" { return .choonpu }
    let cp = char.value
    // /^[A-Za-zÀ-ÖØ-öø-ɏ]$/
    switch cp {
    case 0x41...0x5A, 0x61...0x7A, 0xC0...0xD6, 0xD8...0xF6, 0xF8...0x24F:
        return .latin
    default:
        break
    }
    if cp >= 0x3041 && cp <= 0x309F { return .hiragana }
    if (cp >= 0x30A1 && cp <= 0x30FF) || (cp >= 0x31F0 && cp <= 0x31FF) {
        // ヶ is read as a counter (三ヶ月), not as kana.
        return char == "ヶ" ? .kanji : .katakana
    }
    if (cp >= 0x4E00 && cp <= 0x9FFF)
        || (cp >= 0x3400 && cp <= 0x4DBF)
        || (cp >= 0xF900 && cp <= 0xFAFF)
        || (cp >= 0x20000 && cp <= 0x3134F)
        || char == "々"
        || char == "〆" {
        return .kanji
    }
    return .other
}

private func isKana(_ kind: GlyphKind) -> Bool { kind == .hiragana || kind == .katakana }
private func isJapanese(_ kind: GlyphKind) -> Bool { kind == .kanji || isKana(kind) || kind == .choonpu }

/// Whether the glyph at `i` reads as a one-glyph particle: one of the
/// nine, right after a kanji, katakana word (ー included) or closing
/// bracket. で must also not run on into hiragana (撫でる).
private func isParticle(_ chars: [Unicode.Scalar], _ i: Int) -> Bool {
    let char = chars[i]
    if !particles.contains(char) || i == 0 { return false }
    let prev = chars[i - 1]
    let prevKind = glyphKind(prev)
    if !(prevKind == .kanji || prevKind == .katakana || prevKind == .choonpu || closingBrackets.contains(prev)) {
        return false
    }
    if char == "で", i + 1 < chars.count, glyphKind(chars[i + 1]) == .hiragana { return false }
    return true
}

private func trackOf(_ char: Unicode.Scalar, _ kind: GlyphKind) -> Double {
    if kind == .choonpu { return MicroTypeConstants.choonpuTrack }
    if !isKana(kind) { return 1 }
    return smallKana.contains(char) ? MicroTypeConstants.smallKanaTrack : MicroTypeConstants.kanaTrack
}

/// Micro typesetting for every glyph of `chars` (a line split by code
/// point, as layoutLine splits it). `emphasized(i)` is the director's emphasis.
public func microTypeset(_ chars: [Unicode.Scalar], emphasized: (Int) -> Bool) -> [MicroGlyph] {
    let kinds = chars.map(glyphKind)
    let head = kinds.firstIndex { $0 != .space } ?? -1
    let glyphCount = kinds.filter { $0 != .space }.count
    return chars.enumerated().map { i, char in
        let kind = kinds[i]
        if kind == .space { return .plain }
        let emphatic = emphasized(i)
        var scale: Double = 1
        if !emphatic {
            if kind == .latin {
                scale = MicroTypeConstants.latinScale
            } else if i == head, glyphCount >= MicroTypeConstants.headMinGlyphs, kind == .kanji || isKana(kind) {
                scale = MicroTypeConstants.headScale
            } else if isParticle(chars, i) {
                scale = MicroTypeConstants.particleScale
            }
        }
        let prevKind: GlyphKind = i > 0 ? kinds[i - 1] : .space
        let boundary = (kind == .latin && isJapanese(prevKind)) || (isJapanese(kind) && prevKind == .latin)
        return MicroGlyph(
            scale: scale, track: trackOf(char, kind),
            leadEm: boundary ? MicroTypeConstants.latinBoundaryEm : 0
        )
    }
}
