import Foundation

// Port of src/direction/ruleBasedDirector.ts (Expo repo, commit 09002e4):
// the deterministic rule-based director. Everything follows from the lines'
// text, their order and the song's seed; nothing is random and nothing
// listens to the room, so the same song with the same lyrics always gets
// the same directions. Volume never sets a size.

public let entrancePool: [Entrance] = [.cut, .drop, .rise, .scatter, .trace, .fade, .print, .gather, .slide,
                                       .kakejiku, .unroll, .underLift, .kanjiFirst, .trackIn, .trackOut]

private let maxFonts = 2
private let maxXlLines = 3
/// How many times a line must recur to count as chorus-like (`accent`).
public let minAccentRepeats = 2
private let xlShortLength = 4
private let xlPeakLength = 8
let longLength = 20
private let flipLength = 14
/// How many shown lines back an entrance is not repeated.
public let entranceMemory = 2
private let contrastUpLimit: [DirectionSize: Int] = [.s: 32, .m: 22, .l: 14]
// The brief says 0.5, but its own example line (4 kanji in 10 chars) must come out mincho.
let kanjiMinchoRatio: Double = 0.4

private let hanRegex = try! NSRegularExpression(pattern: "\\p{Script=Han}")
private let whitespaceRegex = try! NSRegularExpression(pattern: "\\s")

private func matches(_ regex: NSRegularExpression, _ text: String) -> Bool {
    regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
}

/// A line as the director counts it: code points (`[...text]` in the original).
public typealias DirectionChar = Unicode.Scalar

private func ratio(_ chars: [DirectionChar], _ test: (DirectionChar) -> Bool) -> Double {
    if chars.isEmpty { return 0 }
    return Double(chars.filter(test).count) / Double(chars.count)
}

func isHan(_ c: DirectionChar) -> Bool { matches(hanRegex, String(c)) }
func isAsciiAlnum(_ c: DirectionChar) -> Bool {
    switch c.value {
    case 0x41...0x5A, 0x61...0x7A, 0x30...0x39: return true
    default: return false
    }
}
func isExclaim(_ text: String) -> Bool { text.contains("！") || text.contains("!") }

/// The size by length alone, before xl, returns and contrast.
private func baseSize(_ length: Int) -> DirectionSize {
    if length <= 12 { return .l }
    if length <= 20 { return .m }
    if length <= 30 { return .s }
    return .xs
}

/// One step up for a returning line; xl only comes from the budget.
private func stepUp(_ size: DirectionSize) -> DirectionSize {
    DirectionSize.order[min(size.orderIndex + 1, DirectionSize.l.orderIndex)]
}

/// An ordinary line the same size as the line before: one step up if it is
/// short enough, else one down (not below s).
private func contrast(_ size: DirectionSize, length: Int) -> DirectionSize {
    let at = size.orderIndex
    let up: DirectionSize? = at + 1 < DirectionSize.order.count ? DirectionSize.order[at + 1] : nil
    if let up, up != .xl, let upLimit = contrastUpLimit[up], length <= upLimit { return up }
    if at - 1 >= DirectionSize.s.orderIndex { return DirectionSize.order[at - 1] }
    return size
}

/// The font limiter with insertion order kept (the original's Set iterates
/// in insertion order; Swift's Set does not).
private struct FontLimiter {
    private(set) var usedInOrder: [FontKey] = []

    mutating func limit(_ wanted: FontKey) -> FontKey {
        if usedInOrder.contains(wanted) || usedInOrder.count < maxFonts {
            if !usedInOrder.contains(wanted) { usedInOrder.append(wanted) }
            return wanted
        }
        let fallback = usedInOrder.contains(.gothic) ? FontKey.gothic : (usedInOrder.first ?? .gothic)
        if !usedInOrder.contains(fallback) { usedInOrder.append(fallback) }
        return fallback
    }
}

/// A returning line's emphasis: its first, middle and last kanji, or its
/// first and last glyph.
private func peakEmphasis(chars: [DirectionChar]) -> [Int] {
    let han = chars.enumerated().compactMap { isHan($0.element) ? $0.offset : nil }
    let visible = chars.enumerated().compactMap { matches(whitespaceRegex, String($0.element)) ? nil : $0.offset }
    let picks: [Int?]
    if !han.isEmpty {
        picks = [han[0], han[(han.count - 1) / 2], han[han.count - 1]]
    } else {
        picks = [visible.first, visible.last]
    }
    return Array(Set(picks.compactMap { $0 })).sorted()
}

/// Which lines are set xl (at most maxXlLines): returning lines short
/// enough first, the ones opening a chorus before the rest, then in song
/// order; what is left goes to the short lines in song order.
private func xlLines(shapes: [Shape?], mode: RepeatMode) -> Set<Int> {
    var xl: Set<Int> = []
    if mode == .replay {
        let appearances = Dictionary(grouping: shapes.indices.compactMap { i in
            shapes[i].map { (index: i, text: $0.text) }
        }, by: { $0.text })
        func take(_ shape: Shape) {
            let indices = appearances[shape.text, default: []].map { $0.index }
            if xl.count + indices.count <= maxXlLines, xl.isDisjoint(with: indices) {
                xl.formUnion(indices)
            }
        }
        for shape in shapes.compactMap({ $0 }) where shape.chorusHead && !shape.returning && shape.chars.count <= xlPeakLength {
            take(shape)
        }
        for shape in shapes.compactMap({ $0 }) where !shape.returning && shape.chars.count <= xlShortLength {
            take(shape)
        }
        return xl
    }
    let peaks = shapes.enumerated()
        .compactMap { (i, shape) -> (i: Int, head: Bool)? in
            guard let shape, shape.returning, shape.chars.count <= xlPeakLength else { return nil }
            return (i, shape.chorusHead)
        }
        .sorted { a, b in (a.head ? 0 : 1, a.i) < (b.head ? 0 : 1, b.i) }
    for peak in peaks where xl.count < maxXlLines { xl.insert(peak.i) }
    for (i, shape) in shapes.enumerated() {
        if let shape, !shape.returning, shape.chars.count <= xlShortLength, xl.count < maxXlLines {
            xl.insert(i)
        }
    }
    return xl
}


/// The first pass sets typography, including an xl budget shared by replays.
private func typeLines(_ shapes: [Shape?], mode: RepeatMode) -> [LineDirection] {
    let xl = xlLines(shapes: shapes, mode: mode)
    var fonts = FontLimiter()
    var shown: [LineDirection] = []
    var firstType: [String: LineDirection] = [:]

    return shapes.enumerated().map { i, shape in
        guard let shape else {
            return LineDirection(
                font: fonts.limit(.gothic), weight: .regular, size: .xs, orientation: .vertical,
                entrance: .fade, hold: .still, emphasis: [], accent: false, ornament: .none
            )
        }
        if mode == .replay, let first = firstType[shape.text] {
            shown.append(first)
            return first
        }
        let chars = shape.chars
        let length = chars.count
        let promoted = mode == .promote && shape.returning
        let wanted: FontKey
        if ratio(chars, isHan) >= kanjiMinchoRatio { wanted = .mincho }
        else if isExclaim(shape.text) || shape.repeated { wanted = .gothicHeavy }
        else { wanted = .gothic }
        let font = fonts.limit(wanted)

        var size = baseSize(length)
        if xl.contains(i) { size = .xl }
        else if promoted { size = stepUp(size) }
        else if !shape.repeated, shown.last?.size == size { size = contrast(size, length: length) }

        let lastTwo = shown.suffix(2)
        let flip = length <= flipLength && lastTwo.count == 2 && lastTwo.allSatisfy { $0.orientation == .vertical }
        let horizontal = ratio(chars, isAsciiAlnum) >= 0.5 || length > longLength || flip
        let type = LineDirection(
            font: font, weight: font == .gothicHeavy || (promoted && font == .gothic) ? .bold : .regular,
            size: size, orientation: horizontal ? .horizontal : .vertical,
            entrance: .fade, hold: .still,
            emphasis: promoted ? peakEmphasis(chars: chars) : (chars.firstIndex(where: isHan).map { [$0] } ?? []),
            accent: shape.repeated, ornament: .none
        )
        firstType[shape.text] = type
        shown.append(type)
        return type
    }
}

/// Deterministic fallback direction used when no authored/AI direction exists.
public func directSongByRules(lines: [String], seed: String) -> SongDirection {
    let mode = repeatModeFor(seed)
    let shapes = shapesOf(lines: lines)
    let types = typeLines(shapes, mode: mode)
    let traits = lineTraitsOf(shapes, mode: mode)
    let directed = directLineParts(types: types, traits: traits, seed: seed, mode: mode)
    let family = paletteFamilyFor(lines: lines, seed: seed)
    return SongDirection(
        palette: family.palette, texture: family.texture, tempoFeel: .sway,
        idleGlyphs: SongDirection.defaultIdleGlyphs, lines: directed, repeatMode: mode
    )
}
