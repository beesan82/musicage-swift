import Foundation

public struct WatchEntrance: Equatable, Sendable {
    public let style: Entrance
    public let durationMs: Double
    public let initial: GlyphTransform
    /// Maximum ink difference between three broad groups of the line.
    public let groupContrast: Double

    public static let widthBudget = 0.92

    /// Full single-line width required, including allowance for the motion.
    public func requiredWidth(textWidth: Double) -> Double {
        (textWidth * max(1, initial.scaleX * initial.scale) + 2 * abs(initial.dx)) / Self.widthBudget
    }

    public func progress(elapsedMs: Double) -> Double {
        guard durationMs > 0 else { return 1 }
        let remaining = 1 - min(1, max(0, elapsedMs / durationMs))
        return 1 - remaining * remaining
    }
}

public func watchEntrance(_ style: Entrance, displayMs: Double, fitsWidth: Bool = true) -> WatchEntrance {
    let motion = watchEntranceProfile(style)
    let limit = WatchEntrance.widthBudget * max(0, displayMs)
    if (fitsWidth || style == .cut || style == .fade), motion.durationMs <= limit { return motion }
    let fade = watchEntranceProfile(.fade)
    return fade.durationMs <= limit ? fade : watchEntranceProfile(.cut)
}

private func watchEntranceProfile(_ style: Entrance) -> WatchEntrance {
    func profile(_ ms: Double, x: Double = 0, y: Double = 0, scale: Double = 1,
                 width: Double = 1, opacity: Double = 0.84, contrast: Double = 0) -> WatchEntrance {
        WatchEntrance(style: style, durationMs: ms,
                      initial: GlyphTransform(dx: x, dy: y, scale: scale, opacity: opacity, scaleX: width),
                      groupContrast: contrast)
    }
    switch style {
    case .cut: return profile(0, opacity: 1)
    case .fade: return profile(130, opacity: 0.76)
    case .drop: return profile(260, y: -4)
    case .rise: return profile(240, y: 4)
    case .scatter: return profile(280, x: -2, width: 1.04, contrast: 0.08)
    case .trace: return profile(260, x: -3, contrast: 0.09)
    case .print: return profile(230, y: 2, scale: 0.97, contrast: 0.07)
    case .gather: return profile(290, width: 1.05)
    case .slide: return profile(260, x: 5)
    case .kakejiku: return profile(300, y: -3, scale: 0.97)
    case .unroll: return profile(290, width: 0.95)
    case .underLift: return profile(270, y: 5, scale: 0.98)
    case .kanjiFirst: return profile(250, y: 2, contrast: 0.07)
    case .trackIn: return profile(250, width: 1.03)
    case .trackOut: return profile(250, width: 0.97)
    }
}

public struct WatchLyricType: Equatable, Sendable {
    public let entrance: WatchEntrance
    public let fallback: WatchEntrance
    public let strong: Bool
    /// One size per grapheme cluster, preserving the original text's boundaries.
    public let pointSizes: [Double]
}

/// Resolve the director once per timed lyric record, preserving its line indices.
public func watchLyricTypes(lines: [LyricLine], seed: String) -> [WatchLyricType] {
    let texts = lines.map(\.text)
    let direction = directSongByRules(lines: texts, seed: seed)
    let shapes = shapesOf(lines: texts)
    return lines.indices.map { index in
        let selected = direction.lines[index]
        let shape = shapes[index]
        let strong = shape.map {
            Kime.contains($0, mode: direction.repeatMode) || (direction.repeatMode == .replay && $0.returning)
        } ?? false
        let displayMs = index + 1 < lines.count ? lines[index + 1].startMs - lines[index].startMs : outroMs
        return WatchLyricType(
            entrance: watchEntrance(selected.entrance, displayMs: displayMs),
            fallback: watchEntrance(selected.entrance, displayMs: displayMs, fitsWidth: false),
            strong: strong,
            pointSizes: watchPointSizes(texts[index], emphasis: selected.emphasis, strong: strong)
        )
    }
}

private func watchPointSizes(_ text: String, emphasis: [Int], strong: Bool) -> [Double] {
    let scalars = Array(text.unicodeScalars)
    let micro = microTypeset(scalars, emphasized: { _ in false })
    let first = scalars.firstIndex { glyphKind($0) != .space } ?? 0
    let emphasized = Set(emphasis.map { first + $0 })
    let base: Double = strong ? 17 : 15
    var index = 0
    return text.map { character in
        let size: Double
        if smallKana.contains(scalars[index]) {
            size = base - 1
        } else if micro[index].scale == MicroTypeConstants.particleScale {
            size = base - 2
        } else if micro[index].scale == MicroTypeConstants.headScale {
            size = base + 2
        } else if micro[index].scale == MicroTypeConstants.latinScale || emphasized.contains(index) {
            size = base + 1
        } else {
            size = base
        }
        index += character.unicodeScalars.count
        return size
    }
}
