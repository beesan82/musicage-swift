import Foundation

// The wrist's lyric stage (BRIEF24): the line being sung fills the face,
// and the way it is set changes line by line.
//
// - pillar:  a vertical column at the right, one glyph set very large.
// - stairs:  horizontal rows that slide in from the left, climbing.
// - scatter: one glyph rules the face, the others float up small around it.
//
// Everything here is a pure function of the lyric lines and the song's
// seed, so a song always gets the same settings. Geometry is in "stage
// widths": x runs 0...1 across the stage, y runs 0...aspect down it
// (aspect = height / width), sizes are em boxes in the same unit. Nothing
// knows a watch's point size.

public enum WatchSetting: String, CaseIterable, Sendable {
    case pillar, stairs, scatter
}

/// How much of the entrance a line's time allows (the fitGuard idea).
public enum WatchPace: String, CaseIterable, Sendable {
    /// Glyph by glyph, at the setting's own stagger.
    case full
    /// Glyph by glyph, the stagger squeezed into the line's time.
    case tight
    /// The whole line in one short move.
    case simple
    /// No entrance: the finished line at once.
    case cut
}

public enum WatchTypeConstants {
    /// An entrance never runs past this share of the line's time.
    public static let timeBudget = 0.92
    /// A staggered entrance is over by this share, so the line stands
    /// finished for the rest.
    public static let settleShare = 0.5
    /// The shortest entrance worth showing, ms.
    public static let shortestMs = 220.0
    /// The longest entrance, ms.
    public static let longestMs = 1_400.0
    public static let scatterMaxTokens = 10
    public static let pillarMaxTokens = 14
    /// The strip kept free at the foot for the next line, stage widths.
    public static let nextStrip = 0.12
    /// The next line's width when it stands beside a narrow pillar.
    public static let nextWidthBesidePillar = 0.42
    /// The largest glyph, stage widths.
    public static let heroCap = 0.5
    public static let scatterHeroCap = 0.54
}

/// One drawn unit of a line: a grapheme, or a whole Latin word.
public struct WatchToken: Equatable, Sendable {
    public let text: String
    /// MicroType's size multiplier (particles smaller, the head larger).
    public let scale: Double
    /// Advance along a horizontal row, em of the token's size.
    public let advanceEm: Double
    public let isWord: Bool
    public let isSpace: Bool
}

public struct WatchTiming: Equatable, Sendable {
    public let pace: WatchPace
    /// One glyph's own move, ms.
    public let glyphMs: Double
    /// The delay from one glyph to the next, ms.
    public let staggerMs: Double
    /// The whole entrance, ms.
    public let entranceMs: Double
}

/// What is decided once per line of a song, before any screen is known.
public struct WatchLinePlan: Equatable, Sendable {
    public let setting: WatchSetting
    public let tokens: [WatchToken]
    /// Index into `tokens` of the glyph set very large.
    public let hero: Int
    public let timing: WatchTiming
    /// The director's peak line (kime).
    public let strong: Bool
    /// Seeds the scatter's jitter; fixed by the song, the line and its place.
    public let key: UInt32

    public var visibleCount: Int { tokens.filter { !$0.isSpace }.count }
}

public struct WatchGlyph: Equatable, Sendable {
    public var text: String
    /// Centre at rest, stage widths.
    public var x: Double
    public var y: Double
    /// Em box, stage widths.
    public var size: Double
    /// Rotation at rest (90 for a long-vowel mark or a word in a column).
    public var rotateDeg: Double
    public var hero: Bool
    public var delayMs: Double
    public var durationMs: Double
    /// Where the glyph starts, relative to rest: dx / dy in stage widths,
    /// scale and opacity absolute, rotateDeg added to the rest rotation.
    public var from: GlyphTransform
    /// Half extents of the box the layout kept free for the glyph.
    public var halfWidth: Double
    public var halfHeight: Double
}

public enum WatchNextCorner: String, Sendable {
    case bottomLeading, bottomTrailing
}

public struct WatchComposition: Equatable, Sendable {
    public var setting: WatchSetting
    public var glyphs: [WatchGlyph]
    public var entranceMs: Double
    /// Where the next line is added, small.
    public var nextCorner: WatchNextCorner
    /// The next line's widest, stage widths.
    public var nextWidth: Double
    /// False when even the smallest size ran past the stage (a very long
    /// line); the glyphs are then cut by the screen's edge.
    public var fits: Bool
}

// MARK: - Tokens

private let wordJoiners: Set<Character> = ["'", "’", "-"]

private func isWordCharacter(_ character: Character) -> Bool {
    character.unicodeScalars.allSatisfy { scalar in
        glyphKind(scalar) == .latin || (scalar.value >= 0x30 && scalar.value <= 0x39)
    }
}

private struct TokenSpan {
    var token: WatchToken
    /// Code point range in the trimmed line.
    var scalars: Range<Int>
}

private func tokenSpans(_ line: String) -> [TokenSpan] {
    let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
    let scalars = Array(text.unicodeScalars)
    let micro = microTypeset(scalars, emphasized: { _ in false })
    var spans: [TokenSpan] = []
    var word = ""
    var wordStart = 0
    var index = 0

    func flushWord(end: Int) {
        guard !word.isEmpty else { return }
        spans.append(TokenSpan(
            token: WatchToken(text: word, scale: 1, advanceEm: 0.58 * Double(word.count),
                              isWord: word.count > 1, isSpace: false),
            scalars: wordStart..<end
        ))
        word = ""
    }

    for character in text {
        let count = character.unicodeScalars.count
        let first = scalars[index]
        if isWordCharacter(character) || (!word.isEmpty && wordJoiners.contains(character)) {
            if word.isEmpty { wordStart = index }
            word.append(character)
        } else {
            flushWord(end: index)
            if glyphKind(first) == .space {
                // A run of spaces is one gap.
                if let last = spans.last, !last.token.isSpace {
                    spans.append(TokenSpan(
                        token: WatchToken(text: " ", scale: 1, advanceEm: first.value == 0x3000 ? 0.7 : 0.4,
                                          isWord: false, isSpace: true),
                        scalars: index..<(index + count)
                    ))
                }
            } else {
                let narrow = count == 1 && first.value < 0x7F
                spans.append(TokenSpan(
                    token: WatchToken(text: String(character), scale: micro[index].scale,
                                      advanceEm: narrow ? 0.45 : micro[index].track,
                                      isWord: false, isSpace: false),
                    scalars: index..<(index + count)
                ))
            }
        }
        index += count
    }
    flushWord(end: index)
    return spans
}

/// A line as the wrist draws it: graphemes, with Latin words kept whole.
public func watchTokens(_ line: String) -> [WatchToken] {
    tokenSpans(line).map(\.token)
}

/// The glyph set very large: one of the director's emphasized glyphs,
/// else the first kanji, else the first letter or kana, else the first glyph.
private func heroIndex(_ spans: [TokenSpan], emphasis: [Int], key: UInt32) -> Int {
    let emphasized = emphasis.compactMap { point in
        spans.firstIndex { !$0.token.isSpace && $0.scalars.contains(point) }
    }
    if !emphasized.isEmpty {
        return emphasized[Int(key % UInt32(emphasized.count))]
    }
    func firstKind(_ span: TokenSpan) -> GlyphKind {
        span.token.text.unicodeScalars.first.map(glyphKind) ?? .other
    }
    if let kanji = spans.firstIndex(where: { !$0.token.isSpace && firstKind($0) == .kanji }) { return kanji }
    if let lettered = spans.firstIndex(where: { !$0.token.isSpace && firstKind($0) != .other }) { return lettered }
    return spans.firstIndex { !$0.token.isSpace } ?? 0
}

// MARK: - Which setting

/// The setting of one line, from what the director already decided:
///
/// 1. a peak line (kime), or one the director brings in glyph by glyph
///    from all sides (scatter / gather), is scattered when short enough;
/// 2. a line the director set vertically stands as a pillar when short enough;
/// 3. every other line climbs as stairs.
///
/// A third line in a row with the same setting turns to the next one
/// that can hold it (pillar → stairs → scatter → pillar).
/// `count` is the number of drawn tokens; `recent` the settings of the
/// lines shown before, oldest first.
public func watchSetting(
    orientation: LineOrientationX, entrance: Entrance, kime: Bool, count: Int, recent: [WatchSetting]
) -> WatchSetting {
    func holds(_ setting: WatchSetting) -> Bool {
        switch setting {
        case .scatter: return count <= WatchTypeConstants.scatterMaxTokens
        case .pillar: return count <= WatchTypeConstants.pillarMaxTokens
        case .stairs: return true
        }
    }
    let pick: WatchSetting
    if holds(.scatter), kime || entrance == .scatter || entrance == .gather || count <= 1 {
        pick = .scatter
    } else if orientation == .vertical, holds(.pillar) {
        pick = .pillar
    } else {
        pick = .stairs
    }
    guard recent.count >= 2, recent.suffix(2).allSatisfy({ $0 == pick }) else { return pick }
    let order = WatchSetting.allCases
    let at = order.firstIndex(of: pick) ?? 0
    for step in 1..<order.count {
        let other = order[(at + step) % order.count]
        if holds(other) { return other }
    }
    return pick
}

// MARK: - Timing

private func entranceProfile(_ setting: WatchSetting) -> (glyphMs: Double, staggerMs: Double) {
    switch setting {
    case .pillar: return (340, 70)
    case .stairs: return (480, 38)
    case .scatter: return (560, 55)
    }
}

/// The entrance a line's time allows. `displayMs` is the time until the
/// next timestamp. The entrance always ends within `timeBudget` of it.
public func watchTiming(setting: WatchSetting, count: Int, displayMs: Double) -> WatchTiming {
    let profile = entranceProfile(setting)
    let hard = WatchTypeConstants.timeBudget * max(0, displayMs)
    guard count > 0, hard >= WatchTypeConstants.shortestMs else {
        return WatchTiming(pace: .cut, glyphMs: 0, staggerMs: 0, entranceMs: 0)
    }
    let steps = Double(count - 1)
    var stagger = profile.staggerMs
    if profile.glyphMs + stagger * steps > WatchTypeConstants.longestMs, steps > 0 {
        stagger = (WatchTypeConstants.longestMs - profile.glyphMs) / steps
    }
    let nominal = profile.glyphMs + stagger * steps
    let settle = WatchTypeConstants.settleShare * displayMs
    if nominal <= settle {
        return WatchTiming(pace: .full, glyphMs: profile.glyphMs, staggerMs: stagger, entranceMs: nominal)
    }
    if settle >= profile.glyphMs, steps > 0 {
        return WatchTiming(pace: .tight, glyphMs: profile.glyphMs,
                           staggerMs: (settle - profile.glyphMs) / steps, entranceMs: settle)
    }
    let single = min(profile.glyphMs, max(WatchTypeConstants.shortestMs, settle))
    return WatchTiming(pace: .simple, glyphMs: single, staggerMs: 0, entranceMs: single)
}

// MARK: - The song

/// One plan per timed line (nil for a line without text), keeping the
/// record's indices. Resolved once when the lyrics land.
public func watchLinePlans(lines: [LyricLine], seed: String) -> [WatchLinePlan?] {
    let texts = lines.map(\.text)
    let direction = directSongByRules(lines: texts, seed: seed)
    let shapes = shapesOf(lines: texts)
    var recent: [WatchSetting] = []
    return lines.indices.map { index -> WatchLinePlan? in
        let spans = tokenSpans(texts[index])
        let count = spans.filter { !$0.token.isSpace }.count
        guard count > 0, let shape = shapes[index] else { return nil }
        let selected = direction.lines[index]
        let strong = Kime.contains(shape, mode: direction.repeatMode)
            || (direction.repeatMode == .replay && shape.returning)
        let setting = watchSetting(
            orientation: selected.orientation, entrance: selected.entrance, kime: strong,
            count: count, recent: recent
        )
        recent.append(setting)
        let displayMs = index + 1 < lines.count ? lines[index + 1].startMs - lines[index].startMs : outroMs
        let key = fnv1a("\(seed):watch:\(index):\(shape.text)")
        return WatchLinePlan(
            setting: setting,
            tokens: spans.map(\.token),
            hero: heroIndex(spans, emphasis: selected.emphasis, key: key),
            timing: watchTiming(setting: setting, count: count, displayMs: displayMs),
            strong: strong,
            key: key
        )
    }
}

// MARK: - Layout

private struct Box {
    var x0: Double
    var x1: Double
    var y0: Double
    var y1: Double
    var width: Double { x1 - x0 }
    var height: Double { y1 - y0 }
}

private struct Slot {
    var token: Int
    var x: Double
    var y: Double
    var size: Double
    var rotateDeg: Double = 0
    var halfWidth: Double
    var halfHeight: Double
}

private struct Layout {
    var slots: [Slot]
    var fits: Bool
    var scale: Double
}

private let noLineStart: Set<Character> = Set("、。，．,.!?！？」』）)]］】〉》ー…・")
private let rotatedInColumn: Set<Character> = Set("ー（）「」『』【】()[]<>〈〉《》…‐–—〜～")
private let shiftedInColumn: Set<Character> = Set("、。，．")

private func firstCharacter(_ token: WatchToken) -> Character {
    token.text.first ?? " "
}

/// Signed noise in -1...1, fixed by the line's key and two small integers.
private func jitter(_ key: UInt32, _ a: Int, _ b: Int) -> Double {
    Double(fnv1a("\(key):\(a):\(b)") % 2_001) / 1_000 - 1
}

/// Greedy lines of `advances` under `capacity`. A space never starts or
/// ends a line; a glyph that may not start a line stays on the one before.
private func breakLines(_ advances: [Double], tokens: [WatchToken], capacity: Double) -> [[Int]] {
    var lines: [[Int]] = []
    var current: [Int] = []
    var used = 0.0
    for index in advances.indices {
        let token = tokens[index]
        if token.isSpace {
            if !current.isEmpty {
                current.append(index)
                used += advances[index]
            }
            continue
        }
        if !current.isEmpty, used + advances[index] > capacity + 1e-9,
           !noLineStart.contains(firstCharacter(token)) {
            lines.append(current)
            current = []
            used = 0
        }
        current.append(index)
        used += advances[index]
    }
    if !current.isEmpty { lines.append(current) }
    return lines.compactMap { line -> [Int]? in
        var trimmed = line
        while let last = trimmed.last, tokens[last].isSpace { trimmed.removeLast() }
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// The same number of lines as the greedy break, at the narrowest measure
/// that still gives it: no last line of one glyph.
private func balancedLines(_ advances: [Double], tokens: [WatchToken], capacity: Double) -> [[Int]] {
    let greedy = breakLines(advances, tokens: tokens, capacity: capacity)
    guard greedy.count > 1 else { return greedy }
    for step in 0..<10 {
        let narrower = breakLines(advances, tokens: tokens, capacity: capacity * (0.5 + 0.05 * Double(step)))
        if narrower.count <= greedy.count { return narrower }
    }
    return greedy
}

private func heroSize(_ token: WatchToken, base: Double, ratio: Double, cap: Double) -> Double {
    if token.isWord { return base * 1.3 }
    return max(base * 1.25, min(cap, base * ratio))
}

private func fitted(from largest: Double, to smallest: Double, _ layout: (Double) -> Layout) -> Layout {
    var scale = largest
    var result = layout(scale)
    while !result.fits, scale * 0.94 >= smallest {
        scale *= 0.94
        result = layout(scale)
    }
    return result
}

/// Rows left to right, every glyph a little higher than the one before.
private func stairsLayout(_ plan: WatchLinePlan, base: Double, box: Box) -> Layout {
    let tokens = plan.tokens
    let rise = 0.22
    let sizes = tokens.indices.map { index -> Double in
        index == plan.hero
            ? heroSize(tokens[index], base: base, ratio: 1.7, cap: WatchTypeConstants.heroCap)
            : base * tokens[index].scale
    }
    let advances = tokens.indices.map { sizes[$0] * tokens[$0].advanceEm }
    let rows = balancedLines(advances, tokens: tokens, capacity: box.width)
    var slots: [Slot] = []
    var bottom = 0.0
    var widest = 0.0
    for row in rows {
        let tallest = row.filter { !tokens[$0].isSpace }.map { sizes[$0] }.max() ?? base
        bottom += tallest * 1.1
        var x = 0.0
        for index in row {
            let advance = advances[index]
            if !tokens[index].isSpace {
                let centre = x + advance / 2
                slots.append(Slot(
                    token: index, x: centre, y: bottom - sizes[index] / 2 - centre * rise, size: sizes[index],
                    halfWidth: advance / 2, halfHeight: sizes[index] / 2
                ))
            }
            x += advance
        }
        widest = max(widest, x)
    }
    let top = slots.map { $0.y - $0.halfHeight }.min() ?? 0
    let foot = slots.map { $0.y + $0.halfHeight }.max() ?? 0
    let height = foot - top
    let fits = height <= box.height + 1e-9 && widest <= box.width + 1e-9
    let shiftY = box.y0 + max(0, box.height - height) / 2 - top
    for index in slots.indices {
        slots[index].x += box.x0
        slots[index].y += shiftY
    }
    return Layout(slots: slots, fits: fits, scale: base)
}

/// Columns top to bottom, right to left, their right edges on one line.
private func pillarLayout(_ plan: WatchLinePlan, base: Double, box: Box) -> Layout {
    let tokens = plan.tokens
    let sizes = tokens.indices.map { index -> Double in
        index == plan.hero
            ? heroSize(tokens[index], base: base, ratio: 2.3, cap: WatchTypeConstants.heroCap)
            : base * tokens[index].scale
    }
    // The advance down the column.
    let advances = tokens.indices.map { index -> Double in
        let token = tokens[index]
        if token.isSpace { return base * 0.4 }
        if token.isWord { return sizes[index] * token.advanceEm }
        let character = firstCharacter(token)
        if shiftedInColumn.contains(character) { return sizes[index] * 0.6 }
        if token.advanceEm < 0.5 { return sizes[index] * 0.8 }
        return sizes[index] * token.advanceEm
    }
    let columns = balancedLines(advances, tokens: tokens, capacity: box.height)
    let gap = base * 0.1
    var slots: [Slot] = []
    var right = box.x1
    var tallest = 0.0
    for column in columns {
        let drawn = column.filter { !tokens[$0].isSpace }
        let width = drawn.map { sizes[$0] }.max() ?? base
        let ordinary = drawn.filter { $0 != plan.hero }.map { sizes[$0] }.max() ?? width
        var y = 0.0
        for index in column {
            let advance = advances[index]
            let token = tokens[index]
            if !token.isSpace {
                let size = sizes[index]
                let character = firstCharacter(token)
                var slot = Slot(
                    token: index,
                    x: index == plan.hero ? right - size / 2 : right - ordinary / 2,
                    y: y + advance / 2, size: size,
                    halfWidth: size / 2, halfHeight: advance / 2
                )
                if token.isWord || (token.text.count == 1 && rotatedInColumn.contains(character))
                    || (token.advanceEm < 0.5 && isWordCharacter(character)) {
                    slot.rotateDeg = 90
                } else if shiftedInColumn.contains(character) {
                    // The ink of 、。 sits low and left; a column wants it high and right.
                    slot.x += size * 0.5
                    slot.y -= size * 0.35
                } else if token.text.unicodeScalars.count == 1,
                          let scalar = token.text.unicodeScalars.first, smallKana.contains(scalar) {
                    slot.x += size * 0.1
                    slot.y -= size * 0.08
                }
                slots.append(slot)
            }
            y += advance
        }
        tallest = max(tallest, y)
        right -= width + gap
    }
    let used = box.x1 - (right + gap)
    let fits = tallest <= box.height + 1e-9 && used <= box.width + 1e-9
    let shiftY = box.y0 + max(0, box.height - tallest) * 0.2
    for index in slots.indices { slots[index].y += shiftY }
    return Layout(slots: slots, fits: fits, scale: base)
}

/// One glyph rules the stage; the glyphs before it stand in small rows
/// above, the ones after it below, each a little off its place.
private func scatterLayout(_ plan: WatchLinePlan, factor: Double, box: Box) -> Layout {
    let tokens = plan.tokens
    let heroToken = tokens[plan.hero]
    let cap = min(WatchTypeConstants.scatterHeroCap, box.height * 0.62, box.width)
    let small = cap * 0.3 * factor
    let hero = heroToken.isWord ? small * 1.6 : cap * factor
    let heroHalfWidth = (heroToken.isWord ? hero * heroToken.advanceEm : hero) / 2
    let sizes = tokens.indices.map { index -> Double in
        index == plan.hero ? hero : small * tokens[index].scale * (1 + 0.1 * jitter(plan.key, index, 0))
    }
    let advances = tokens.indices.map { index -> Double in
        tokens[index].isSpace ? small * 0.4 : sizes[index] * tokens[index].advanceEm
    }
    let side: Double = plan.key % 2 == 0 ? 1 : -1
    let rowHeight = small * 1.3
    let heroHeight = hero * 0.9

    func rows(_ range: Range<Int>) -> [[Int]] {
        guard !range.isEmpty else { return [] }
        let part = Array(range)
        let broken = balancedLines(part.map { advances[$0] }, tokens: part.map { tokens[$0] }, capacity: box.width)
        return broken.map { row in row.map { part[$0] } }
    }
    let before = rows(0..<plan.hero)
    let after = rows((plan.hero + 1)..<tokens.count)
    let total = Double(before.count + after.count) * rowHeight + heroHeight
    var widest = heroHalfWidth * 2
    var slots: [Slot] = []
    var top = box.y0 + max(0, box.height - total) / 2

    func place(_ rows: [[Int]], leading: Bool) {
        for row in rows {
            let width = row.reduce(0.0) { $0 + advances[$1] }
            widest = max(widest, width)
            var x = leading ? box.x0 : box.x1 - width
            for index in row {
                let advance = advances[index]
                if !tokens[index].isSpace {
                    slots.append(Slot(
                        token: index, x: x + advance / 2,
                        y: top + rowHeight / 2 + small * 0.15 * jitter(plan.key, index, 1),
                        size: sizes[index], rotateDeg: 7 * jitter(plan.key, index, 2),
                        halfWidth: advance / 2, halfHeight: sizes[index] / 2
                    ))
                }
                x += advance
            }
            top += rowHeight
        }
    }

    place(before, leading: side > 0)
    let heroX = min(max(box.x0 + box.width / 2 + side * 0.13, box.x0 + heroHalfWidth), box.x1 - heroHalfWidth)
    slots.append(Slot(
        token: plan.hero, x: heroX, y: top + heroHeight / 2, size: hero,
        halfWidth: heroHalfWidth, halfHeight: heroHeight / 2
    ))
    top += heroHeight
    place(after, leading: side < 0)
    slots.sort { $0.token < $1.token }
    let fits = total <= box.height + 1e-9 && widest <= box.width + 1e-9
    return Layout(slots: slots, fits: fits, scale: factor)
}

// MARK: - Composition

/// Where a glyph starts, by setting. Offsets are stage widths.
private func entranceStart(_ plan: WatchLinePlan, token: Int, hero: Bool) -> GlyphTransform {
    switch plan.setting {
    case .pillar:
        return hero
            ? GlyphTransform(dx: 0, dy: -0.2, scale: 1.7, opacity: 0)
            : GlyphTransform(dx: 0, dy: -0.45, scale: 1, opacity: 0)
    case .stairs:
        return GlyphTransform(dx: -0.8, dy: 0.12, scale: hero ? 0.7 : 1, opacity: 0)
    case .scatter:
        return hero
            ? GlyphTransform(dx: 0, dy: 0.25, scale: 0.45, opacity: 0)
            : GlyphTransform(
                dx: 0.35 * jitter(plan.key, token, 3), dy: 0.3 + 0.12 * jitter(plan.key, token, 4),
                scale: 0.6, opacity: 0, rotateDeg: 35 * jitter(plan.key, token, 5)
            )
    }
}

/// The line set on a stage `aspect` (height / width) tall. The size is
/// the largest at which the whole line stands inside the stage, with the
/// foot (or, beside a narrow pillar, the left) kept free for the next line.
public func watchCompose(_ plan: WatchLinePlan, aspect: Double) -> WatchComposition {
    let tall = min(1.6, max(0.5, aspect))
    let strip = WatchTypeConstants.nextStrip
    let wide = Box(x0: 0.04, x1: 0.97, y0: 0.02, y1: tall - strip)
    var corner = WatchNextCorner.bottomLeading
    var nextWidth = 0.92
    let layout: Layout

    switch plan.setting {
    case .pillar:
        // Beside the next line (full height, right half) or above it (full width).
        let beside = Box(x0: 0.48, x1: 0.96, y0: 0.02, y1: tall - 0.02)
        let narrow = fitted(from: 0.24, to: 0.06) { pillarLayout(plan, base: $0, box: beside) }
        let broad = fitted(from: 0.24, to: 0.06) { pillarLayout(plan, base: $0, box: wide) }
        if narrow.fits, narrow.scale >= broad.scale || !broad.fits {
            layout = narrow
            nextWidth = WatchTypeConstants.nextWidthBesidePillar
        } else {
            layout = broad
        }
    case .stairs:
        layout = fitted(from: 0.3, to: 0.05) { stairsLayout(plan, base: $0, box: wide) }
        corner = .bottomTrailing
    case .scatter:
        layout = fitted(from: 1, to: 0.4) { scatterLayout(plan, factor: $0, box: wide) }
        // The next line goes under the side the large glyph leans away from.
        corner = plan.key % 2 == 0 ? .bottomLeading : .bottomTrailing
    }

    let timing = plan.timing
    let travel: Double = timing.pace == .simple ? 0.5 : 1
    var order = 0
    let glyphs = layout.slots.map { slot -> WatchGlyph in
        let hero = slot.token == plan.hero
        var from = GlyphTransform()
        var delay = 0.0
        if timing.pace != .cut {
            let start = entranceStart(plan, token: slot.token, hero: hero)
            from = GlyphTransform(
                dx: start.dx * travel, dy: start.dy * travel, scale: 1 + (start.scale - 1) * travel,
                opacity: start.opacity, rotateDeg: start.rotateDeg * travel
            )
            // The scatter's large glyph comes first; the others follow in reading order.
            if plan.setting == .scatter {
                if !hero {
                    order += 1
                    delay = Double(order) * timing.staggerMs
                }
            } else {
                delay = Double(order) * timing.staggerMs
                order += 1
            }
        }
        return WatchGlyph(
            text: plan.tokens[slot.token].text, x: slot.x, y: slot.y, size: slot.size,
            rotateDeg: slot.rotateDeg, hero: hero, delayMs: delay, durationMs: timing.glyphMs,
            from: from, halfWidth: slot.halfWidth, halfHeight: slot.halfHeight
        )
    }
    return WatchComposition(
        setting: plan.setting, glyphs: glyphs, entranceMs: timing.entranceMs,
        nextCorner: corner, nextWidth: nextWidth, fits: layout.fits
    )
}

/// A glyph `elapsedMs` into its line: dx / dy to add to its place (stage
/// widths), its scale, opacity and whole rotation. Past the entrance (or
/// with an infinite `elapsedMs`, the still face) it is the finished glyph.
public func watchGlyphTransform(_ glyph: WatchGlyph, elapsedMs: Double) -> GlyphTransform {
    guard glyph.durationMs > 0 else { return GlyphTransform(rotateDeg: glyph.rotateDeg) }
    let t = min(1, max(0, (elapsedMs - glyph.delayMs) / glyph.durationMs))
    let rest = 1 - t
    let remaining = rest * rest * rest
    return GlyphTransform(
        dx: glyph.from.dx * remaining,
        dy: glyph.from.dy * remaining,
        scale: 1 + (glyph.from.scale - 1) * remaining,
        // Seen early, so the eye follows the move rather than a fade.
        opacity: glyph.from.opacity + (1 - glyph.from.opacity) * min(1, t * 3),
        rotateDeg: glyph.rotateDeg + glyph.from.rotateDeg * remaining
    )
}
