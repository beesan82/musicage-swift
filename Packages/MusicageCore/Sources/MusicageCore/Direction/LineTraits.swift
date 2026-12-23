import Foundation

struct Shape {
    var text: String
    var chars: [DirectionChar]
    var repeated: Bool
    var returning: Bool
    var chorusHead: Bool
}

func shapesOf(lines: [String]) -> [Shape?] {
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

enum Kime {
    static func contains(_ shape: Shape, mode: RepeatMode) -> Bool {
        if mode == .replay && shape.returning { return false }
        return shape.chorusHead || shape.returning || shape.text.hasSuffix("!") || shape.text.hasSuffix("！")
    }
}

func repeatModeFor(_ seed: String) -> RepeatMode {
    fnv1a("\(seed):repeat") % 2 == 0 ? .promote : .replay
}

struct LineTraits {
    let shape: Shape
    let hanCount: Int
    let kanaCount: Int
    let latinRatio: Double
    let section: Int
    let sectionHead: Bool
    let sectionTail: Bool
    let kime: Bool
    let kimeFollows: Bool

    var length: Int { shape.chars.count }
    var hanRatio: Double { Double(hanCount) / Double(length) }
    var long: Bool { length >= 12 }
    var exclaim: Bool { isExclaim(shape.text) }
}

func lineTraitsOf(_ lines: [String], mode: RepeatMode) -> [LineTraits?] {
    lineTraitsOf(shapesOf(lines: lines), mode: mode)
}

func lineTraitsOf(_ shapes: [Shape?], mode: RepeatMode) -> [LineTraits?] {
    let shown = shapes.indices.filter { shapes[$0] != nil }
    let hasBlank = zip(shown, shown.dropFirst()).contains { pair in pair.1 - pair.0 > 1 }
    var sections: [[Int]] = []
    var current: [Int] = []
    for i in shown {
        if let previous = current.last,
           (hasBlank && i - previous > 1) ||
           shapes[previous]?.repeated != shapes[i]?.repeated ||
           (!hasBlank && current.count >= 8) {
            sections.append(current)
            current = []
        }
        current.append(i)
    }
    if !current.isEmpty { sections.append(current) }

    var traits = [LineTraits?](repeating: nil, count: shapes.count)
    for (section, members) in sections.enumerated() {
        for i in members {
            guard let shape = shapes[i] else { continue }
            let kinds = shape.chars.map(glyphKind)
            let kime = Kime.contains(shape, mode: mode)
            traits[i] = LineTraits(
                shape: shape,
                hanCount: kinds.filter { $0 == .kanji }.count,
                kanaCount: kinds.filter { $0 == .hiragana || $0 == .katakana }.count,
                latinRatio: Double(shape.chars.filter(isAsciiAlnum).count) / Double(shape.chars.count),
                section: section, sectionHead: members.first == i, sectionTail: members.last == i,
                kime: kime, kimeFollows: kime && i > 0 && traits[i - 1]?.kime == true
            )
        }
    }
    return traits
}

/// TO_DOT_MAX_LENGTH: `to-dot` suits lines of at most this many code points.
let toDotMaxLength = 6

func keyLastFits(_ chars: [DirectionChar], emphasis: [Int]) -> Bool {
    chars.count >= 4 && emphasis.contains { chars.indices.contains($0) && isHan(chars[$0]) }
}
