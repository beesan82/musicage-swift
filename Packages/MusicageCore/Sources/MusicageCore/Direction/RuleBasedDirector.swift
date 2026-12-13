import Foundation

// Port of src/direction/ruleBasedDirector.ts (Expo repo, commit 63e4e68):
// the deterministic rule-based director. Everything follows from the lines'
// text, their order and the song's seed; nothing is random and nothing
// listens to the room, so the same song with the same lyrics always gets
// the same directions. Volume never sets a size.

public let entrancePool: [Entrance] = [.cut, .drop, .rise, .scatter, .trace, .fade, .print, .gather, .slide]
private let holdPool: [Hold] = [.still, .pulse, .drift, .shake, .breathe]
private let placementPool: [Placement] = [.topRight, .bottomLeft, .center, .topLeft, .bottomRight]
/// Supported entrances offered first to a 決め at the start of a run.
private let peakEntrances: [Entrance] = [.drop, .gather, .kakejiku, .print]
private let calmEntrances: [Entrance] = [.cut, .fade, .rise, .print, .trace, .slide, .trackIn, .trackOut]
/// A returning line's mark; the same text always draws the same one.
private let signatureOrnaments: [Ornament] = [.frame, .circle]

private let maxFonts = 2
private let maxXlLines = 3
/// How many times a line must recur to count as chorus-like (`accent`).
public let minAccentRepeats = 2
private let xlShortLength = 4
private let xlPeakLength = 8
private let longLength = 20
private let trackMaxLength = 14
private let flipLength = 14
/// How many shown lines back an entrance is not repeated.
public let entranceMemory = 2
private let contrastUpLimit: [DirectionSize: Int] = [.s: 32, .m: 22, .l: 14]
// The brief says 0.5, but its own example line (4 kanji in 10 chars) must come out mincho.
private let kanjiMinchoRatio: Double = 0.4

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

private func isHan(_ c: DirectionChar) -> Bool { matches(hanRegex, String(c)) }
private func isAsciiAlnum(_ c: DirectionChar) -> Bool {
    switch c.value {
    case 0x41...0x5A, 0x61...0x7A, 0x30...0x39: return true
    default: return false
    }
}
private func isExclaim(_ text: String) -> Bool { text.contains("！") || text.contains("!") }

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

/// The entrances a line's character asks for first.
private func characterEntrances(chars: [DirectionChar], text: String) -> [Entrance] {
    if isExclaim(text) { return [.drop, .cut, .slide] }
    if ratio(chars, isAsciiAlnum) >= 0.5 { return [.slide, .cut, .rise] }
    if chars.count > longLength { return [.slide, .print, .fade] }
    if ratio(chars, isHan) >= kanjiMinchoRatio { return [.print, .trace, .fade] }
    return []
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

private struct Shape {
    var text: String
    var chars: [DirectionChar]
    var repeated: Bool
    var returning: Bool
    var chorusHead: Bool
}

private struct Shown {
    var entrance: Entrance
    var hold: Hold
    var size: DirectionSize
    var orientation: LineOrientationX
    var placement: Placement
}

private func shapesOf(lines: [String]) -> [Shape?] {
    var counts: [String: Int] = [:]
    for line in lines {
        let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { counts[t, default: 0] += 1 }
    }
    var seen: [String: Int] = [:]
    var previousRepeated = false
    return lines.map { line in
        let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            // A blank line ends a section: what follows may open a new peak.
            previousRepeated = false
            return nil
        }
        let appearance = (seen[text] ?? 0) + 1
        seen[text] = appearance
        let repeated = (counts[text] ?? 0) >= minAccentRepeats
        let chorusHead = repeated && !previousRepeated
        previousRepeated = repeated
        return Shape(
            text: text,
            chars: Array(text.unicodeScalars),
            repeated: repeated,
            returning: repeated && appearance >= 2,
            chorusHead: chorusHead
        )
    }
}

/// Which lines are set xl (at most maxXlLines): returning lines short
/// enough first, the ones opening a chorus before the rest, then in song
/// order; what is left goes to the short lines in song order.
private func xlLines(shapes: [Shape?]) -> Set<Int> {
    var xl: Set<Int> = []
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

/// Deterministic fallback direction used when no authored/AI direction exists.
public func directSongByRules(lines: [String], seed: String) -> SongDirection {
    let shapes = shapesOf(lines: lines)
    let xl = xlLines(shapes: shapes)
    var fonts = FontLimiter()
    var shown: [Shown] = []
    var previousKime = false

    let result: [LineDirection] = shapes.enumerated().map { i, shape in
        guard let shape else {
            previousKime = false
            let emptyFont = fonts.limit(.gothic)
            return LineDirection(
                font: emptyFont, weight: .regular, size: .xs, orientation: .vertical,
                entrance: .fade, hold: .still, emphasis: [], accent: false, ornament: .none
            )
        }

        let text = shape.text
        let chars = shape.chars
        let repeated = shape.repeated
        let returning = shape.returning
        let length = chars.count
        let previous = shown.last

        let wanted: FontKey
        if ratio(chars, isHan) >= kanjiMinchoRatio { wanted = .mincho }
        else if isExclaim(text) || repeated { wanted = .gothicHeavy }
        else { wanted = .gothic }
        let font = fonts.limit(wanted)

        // Size: the xl budget, a returning line one step up, an ordinary
        // line stepped away from the size of the line before it.
        let size: DirectionSize
        if xl.contains(i) {
            size = .xl
        } else if returning {
            size = stepUp(baseSize(length))
        } else {
            var s = baseSize(length)
            if !repeated, previous?.size == s { s = contrast(s, length: length) }
            size = s
        }

        // Orientation: Latin and long lines lie down; the rest stand, except
        // that a third standing line in a row (short enough) lies down.
        let orientation: LineOrientationX
        if ratio(chars, isAsciiAlnum) >= 0.5 || length > longLength {
            orientation = .horizontal
        } else {
            let lastTwo = shown.suffix(2)
            let run = lastTwo.count == 2 && lastTwo.allSatisfy { $0.orientation == .vertical }
            orientation = run && length <= flipLength ? .horizontal : .vertical
        }

        // Use the promote-mode kime gates for the supported entrances.
        let kime = shape.chorusHead || returning || text.hasSuffix("!") || text.hasSuffix("！")
        let recent = shown.suffix(entranceMemory).map(\.entrance)
        let peaks = peakEntrances.filter { e in
            if e == .gather { return length <= longLength }
            if e == .kakejiku { return orientation == .vertical || length > longLength }
            return true
        }
        let calm = calmEntrances.filter { length <= trackMaxLength || ($0 != .trackIn && $0 != .trackOut) }
        let preferred = characterEntrances(chars: chars, text: text).filter { calm.contains($0) }
        let candidates = (kime && !previousKime ? rotated(peaks, key: "\(text):peak") : [])
            + rotated(preferred, key: "\(seed):\(i):prefer")
            + rotated(calm, key: "\(seed):\(i):entrance")
        let entrance = candidates.first { !recent.contains($0) } ?? .fade
        previousKime = kime

        let hold: Hold = returning
            ? .pulse
            : (rotated(holdPool, key: "\(seed):\(i):hold").first { $0 != previous?.hold } ?? .still)

        let placement: Placement = returning
            ? .center
            : (rotated(placementPool, key: "\(seed):\(i):placement").first { $0 != previous?.placement } ?? .center)

        shown.append(Shown(entrance: entrance, hold: hold, size: size, orientation: orientation, placement: placement))

        let firstHan = chars.firstIndex(where: isHan)
        let ornament: Ornament = returning
            ? signatureOrnaments[Int(fnv1a(text) % UInt32(signatureOrnaments.count))]
            : (size == .xl ? .rule : .none)

        return LineDirection(
            font: font,
            weight: font == .gothicHeavy || (returning && font == .gothic) ? .bold : .regular,
            size: size,
            orientation: orientation,
            entrance: entrance,
            hold: hold,
            emphasis: returning ? peakEmphasis(chars: chars) : (firstHan.map { [$0] } ?? []),
            // A line sung twice or more is "chorus-like": it takes the
            // accent and joins the surge passages, every time.
            accent: repeated,
            ornament: ornament,
            placement: placement
        )
    }

    // Colour and material come from the family the lyrics point to.
    let family = paletteFamilyFor(lines: lines, seed: seed)

    return SongDirection(
        palette: family.palette,
        texture: family.texture,
        tempoFeel: .sway,
        idleGlyphs: SongDirection.defaultIdleGlyphs,
        lines: result
    )
}
