import Foundation

// Port of src/direction/palettes.ts (Expo repo, commit 63e4e68): the eight
// hand-tuned colour families the rule-based director picks from, the
// selection rule, and the colour arithmetic the stage shares with it.

public enum PaletteFamilyKey: String, CaseIterable, Sendable {
    case sumi, ai, sabi, umi, kohaku, hana, koori, midori
}

public struct PaletteFamily: Sendable {
    public var key: PaletteFamilyKey
    public var name: String
    public var words: [String]
    public var palette: Palette
    public var texture: TextureKind
}

public let paletteFamilies: [PaletteFamily] = [
    PaletteFamily(
        key: .sumi, name: "墨と朱", words: [],
        palette: Palette(background: "#0E0D0C", ink: "#F2EFE6", accent: "#D7263D", accentHigh: "#FF4D5E", light: "#F0E6D2"),
        texture: .paper
    ),
    PaletteFamily(
        key: .ai, name: "藍と月", words: ["夜", "月", "星", "闇", "眠", "夢", "影", "窓", "静"],
        palette: Palette(background: "#0A0C14", ink: "#E8ECF4", accent: "#7FA6FF", accentHigh: "#A9C4FF", light: "#C9D6F2"),
        texture: .void
    ),
    PaletteFamily(
        key: .sabi, name: "鉄錆", words: ["街", "鉄", "錆", "機械", "駅", "煙", "線路", "工場", "ビル", "車"],
        palette: Palette(background: "#100D0B", ink: "#EFE4D6", accent: "#E0783C", accentHigh: "#FF9A55", light: "#E3B38A"),
        texture: .scan
    ),
    PaletteFamily(
        key: .umi, name: "深海", words: ["海", "雨", "水", "波", "涙", "青", "川", "潮", "泳"],
        palette: Palette(background: "#080F10", ink: "#E4F1EE", accent: "#3FC8B4", accentHigh: "#6FE6D4", light: "#A8E0DA"),
        texture: .grain
    ),
    PaletteFamily(
        key: .kohaku, name: "琥珀", words: ["光", "朝", "夜明け", "太陽", "金", "炎", "火", "燃", "暁"],
        palette: Palette(background: "#110E08", ink: "#F5EEDC", accent: "#F0B429", accentHigh: "#FFD15C", light: "#F2CC7A"),
        texture: .paper
    ),
    PaletteFamily(
        key: .hana, name: "緋と花", words: ["花", "桜", "春", "恋", "唇", "甘", "薔薇", "色"],
        palette: Palette(background: "#120A0E", ink: "#F6E9EE", accent: "#F06292", accentHigh: "#FF8FB5", light: "#F0B8C8"),
        texture: .grain
    ),
    PaletteFamily(
        key: .koori, name: "氷", words: ["雪", "白", "冬", "氷", "透", "凍", "息", "銀"],
        palette: Palette(background: "#0B0D0F", ink: "#F4F7FA", accent: "#6EC6E8", accentHigh: "#9ADCF4", light: "#DCE6EE"),
        texture: .void
    ),
    PaletteFamily(
        key: .midori, name: "翠", words: ["森", "木", "草", "風", "緑", "土", "山", "葉", "野"],
        palette: Palette(background: "#0A0F0B", ink: "#ECF2E6", accent: "#7CC46A", accentHigh: "#A3E08E", light: "#BFDDB0"),
        texture: .paper
    ),
]

/// Picks the colour family for a song: one hit per distinct dictionary word
/// per line; most hits wins, ties go to the family whose first hit came in
/// an earlier line (then table order). With no hits at all, the seed draws
/// one of the eight. Deterministic for the same lines and seed.
public func paletteFamilyFor(lines: [String], seed: String) -> PaletteFamily {
    var best: PaletteFamily?
    var bestHits = 0
    var bestFirstLine = Int.max

    for family in paletteFamilies {
        var hits = 0
        var firstLine = Int.max
        for (i, line) in lines.enumerated() {
            for word in family.words where line.contains(word) {
                hits += 1
                if i < firstLine { firstLine = i }
            }
        }
        if hits > bestHits || (hits > 0 && hits == bestHits && firstLine < bestFirstLine) {
            best = family
            bestHits = hits
            bestFirstLine = firstLine
        }
    }

    return best ?? paletteFamilies[Int(fnv1a(seed) % UInt32(paletteFamilies.count))]
}

/// The key of the family whose palette this is (by colour values), or nil.
public func paletteFamilyKeyFor(_ palette: Palette) -> PaletteFamilyKey? {
    func same(_ a: String?, _ b: String?) -> Bool {
        (a ?? "").uppercased() == (b ?? "").uppercased()
    }
    return paletteFamilies.first { family in
        let p = family.palette
        return same(p.background, palette.background) && same(p.ink, palette.ink)
            && same(p.accent, palette.accent) && same(p.accentHigh, palette.accentHigh)
            && same(p.light, palette.light)
    }?.key
}

func hexToRgb255(_ hex: String) -> (Int, Int, Int) {
    let n = Int(hex.dropFirst().prefix(6), radix: 16) ?? 0
    return ((n >> 16) & 0xff, (n >> 8) & 0xff, n & 0xff)
}

func rgb255ToHex(_ rgb: [Double]) -> String {
    let parts = rgb.map { v -> String in
        let clamped = Int(min(255, max(0, v)).rounded())
        let s = String(clamped, radix: 16)
        return s.count < 2 ? "0" + s : s
    }
    return "#" + parts.joined().uppercased()
}

/// Mixes two #RRGGBB colours in sRGB: t = 0 gives `a`, t = 1 gives `b`.
public func mixHex(_ a: String, _ b: String, _ t: Double) -> String {
    let ca = hexToRgb255(a)
    let cb = hexToRgb255(b)
    let av = [Double(ca.0), Double(ca.1), Double(ca.2)]
    let bv = [Double(cb.0), Double(cb.1), Double(cb.2)]
    return rgb255ToHex(av.enumerated().map { i, v in v + (bv[i] - v) * t })
}

/// '#RRGGBB' -> sRGB 0..1 (hexToRgb01 in textureShader.ts); nil if malformed.
public func hexToRgb01(_ hex: String) -> Rgb01? {
    guard hex.count == 7, hex.hasPrefix("#") else { return nil }
    let ca = hexToRgb255(hex)
    // hexToRgb255 silently maps a malformed value to 0; guard the digits.
    guard hex.dropFirst().allSatisfy({ $0.isHexDigit }) else { return nil }
    return Rgb01(r: Double(ca.0) / 255, g: Double(ca.1) / 255, b: Double(ca.2) / 255)
}

/// How far the derived lamp colour leans from ink toward accent.
public let lightAccentMix: Double = 0.4

/// The lamp colour: `palette.light`, or ink mixed 40% toward accent.
public func lightHexFor(_ palette: Palette) -> String {
    palette.light ?? mixHex(palette.ink, palette.accent, lightAccentMix)
}

private func relativeLuminance(_ hex: String) -> Double {
    let ca = hexToRgb255(hex)
    let parts = [ca.0, ca.1, ca.2].map { v -> Double in
        let c = Double(v) / 255
        return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
}

/// WCAG 2 contrast ratio between two #RRGGBB colours (1 to 21, order-free).
public func contrastRatio(_ a: String, _ b: String) -> Double {
    let la = relativeLuminance(a)
    let lb = relativeLuminance(b)
    return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
}

/// Rank the exits without pairing the two endings that leave a rule.
func sectionExitPalette(_ scores: [(LineExit, Double)]) -> [LineExit] {
    var exits: [LineExit] = []
    for (exit, weight) in scores.sorted(by: { $0.1 > $1.1 }) {
        if exits.count == 2 || weight <= 0 { break }
        if (exit == .underSink && exits.contains(.condense)) ||
           (exit == .condense && exits.contains(.underSink)) { continue }
        exits.append(exit)
    }
    return exits
}

func returningMark(_ text: String, boutenFits: Bool) -> Ornament {
    let marks: [Ornament] = boutenFits ? [.frame, .circle, .bouten] : [.frame, .circle]
    return marks[Int(fnv1a(text) % UInt32(marks.count))]
}
