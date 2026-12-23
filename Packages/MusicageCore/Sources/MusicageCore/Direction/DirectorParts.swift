// Second pass of Expo's 15d rule-based director (09002e4).
private let calmEntrances: [Entrance] = [.cut, .fade, .rise, .print, .trace, .slide,
                                         .trackIn, .trackOut, .underLift, .kanjiFirst]
private let kimeEntrances: [Entrance] = [.drop, .gather, .kakejiku, .unroll, .print]
private let sectionHolds: [Hold] = [.still, .pulse, .drift, .breathe, .furin, .notan]
private let placementPool: [Placement] = [.topRight, .bottomLeft, .center, .topLeft, .bottomRight]
private let exitPool: [LineExit] = [.auto, .proofDelete, .condense, .underSink, .keyLast, .toDot]
private let sectionOrnaments: [Ornament] = [.rule, .grid, .numeral, .colophon, .seigaiha]
private let minchoLike: Set<FontKey> = [.mincho, .minchoOld, .brush]
private let songEntrancesMax = 6
private let calmSongEntrancesMax = songEntrancesMax - 2
private let noveltyReach = 6
private let affinity = 1.25
private let noneWeight = 0.8

private func jitter(_ key: String) -> Double {
    let minimum = 0.85
    return minimum + (1 - minimum) * (Double(fnv1a(key)) / Double(UInt32.max))
}

private func heaviest<T>(_ scores: [(T, Double)]) -> T? {
    var best: T?
    var weight = 0.0
    for (candidate, score) in scores where score > weight {
        best = candidate
        weight = score
    }
    return best
}

private func ranked<T>(_ scores: [(T, Double)]) -> [T] {
    scores.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }.map { $0.0 }
}

func novelty<T: Equatable>(_ part: T, _ history: [T]) -> Double {
    for (back, item) in history.suffix(noveltyReach).reversed().enumerated() where item == part {
        return back < 2 ? 0.2 : 0.6
    }
    return 1
}

private func sectionScores<T: RawRepresentable>(
    _ pool: [T], lines: [DirectorLine], key: String, weight: (T, DirectorLine) -> Double
) -> [(T, Double)] where T.RawValue == String {
    pool.map { part in
        let sum = lines.reduce(0.0) { $0 + weight(part, $1) }
        return (part, sum * jitter("\(key):\(part.rawValue)"))
    }
}

private struct DirectorLine {
    let index: Int
    let traits: LineTraits
    let type: LineDirection

    var vertical: Bool { type.orientation == .vertical }
    var kakejikuFits: Bool { vertical || traits.length > longLength }

    private var characterEntrances: [Entrance] {
        if traits.exclaim { return [.drop, .cut, .slide] }
        if traits.latinRatio >= 0.5 { return [.slide, .cut, .rise] }
        if traits.length > longLength { return [.slide, .print, .fade] }
        if traits.hanRatio >= kanjiMinchoRatio { return [.print, .trace, .fade] }
        return []
    }

    func calmWeight(_ entrance: Entrance) -> Double {
        if (entrance == .trackIn || entrance == .trackOut) && traits.length > LineParts.trackMaxGlyphs { return 0 }
        if entrance == .underLift {
            if traits.kime { return 0 }
            let base = traits.latinRatio >= 0.5 ? 0.39 : 0.6
            return base * (vertical ? 1 : affinity)
        }
        if entrance == .kanjiFirst {
            if traits.kime || traits.hanCount < 2 || traits.kanaCount < 2 { return 0 }
            let balanced = (0.3...0.6).contains(traits.hanRatio)
            return 0.5 * (vertical ? affinity : 1) * (balanced ? affinity : 1)
        }
        let rank = characterEntrances.firstIndex(of: entrance)
        var weight = rank.map { 1 - 0.1 * Double($0) } ?? 0.5
        if vertical && [.print, .trace, .trackOut].contains(entrance) { weight *= affinity }
        if !vertical && [.slide, .trackIn].contains(entrance) { weight *= affinity }
        return entrance == .trackIn ? weight * 1.05 : weight
    }

    func kimeWeight(_ entrance: Entrance, minchoMain: Bool) -> Double {
        let weight: Double
        switch entrance {
        case .drop: weight = traits.exclaim ? 1.3 : 1
        case .gather: weight = traits.length > longLength ? 0 : 0.9
        case .unroll: weight = kakejikuFits ? 0 : 1
        case .kakejiku: weight = kakejikuFits ? (minchoMain ? 1.1 : 0.85) : 0
        case .print: weight = 0.8
        default: return 0
        }
        return weight * placementAffinity(entrance, .center)
    }

    func holdWeight(_ hold: Hold, minchoMain: Bool) -> Double {
        switch hold {
        case .breathe: return traits.long ? 1.2 : 1
        case .still, .drift: return 0.75
        case .pulse: return 0.6
        case .notan: return minchoLike.contains(type.font) ? (traits.long ? 1.35 : 1) : 0
        case .furin: return !traits.kime && vertical && traits.length <= 10 ? (minchoMain ? 1.15 : 0.9) : 0
        case .shake: return 0
        }
    }

    func ornamentWeight(_ ornament: Ornament, minchoMain: Bool, placement: Placement?) -> Double {
        switch ornament {
        case .none: return noneWeight
        case .rule: return type.size == .xl ? 1.5 : 0.5
        case .grid: return (type.size == .xl || type.size == .l) && traits.length <= 8 ? 0.9 : 0.6
        case .numeral: return traits.sectionHead ? 1.1 : 0.6
        case .colophon:
            if placement == .center { return 0 }
            return traits.hanRatio >= kanjiMinchoRatio ? 0.95 : 0.7
        case .seigaiha: return minchoMain ? (traits.sectionHead ? 1.1 : 0.7) : 0
        case .frame, .circle, .bouten: return 0
        }
    }

    func exitWeight(_ exit: LineExit, entrance: Entrance? = nil) -> Double {
        switch exit {
        case .auto: return 1
        case .proofDelete:
            return 0.35 * (traits.hanRatio >= kanjiMinchoRatio || traits.long ? 2 : 1) * (traits.sectionTail ? 1.5 : 1)
        case .underSink:
            return 0.75 * (traits.sectionTail ? affinity : 1) * (entrance == .underLift ? 1.3 : 1)
        case .keyLast:
            return keyLastFits(traits.shape.chars, emphasis: type.emphasis)
                ? 0.5 * (traits.kime ? 2.25 : 1) * (traits.shape.returning ? 1.2 : 1) : 0
        case .toDot:
            return traits.length <= toDotMaxLength && !traits.kime ? 1.15 : 0
        case .condense:
            return 0.3 * (vertical ? 1.6 : 1) * (traits.sectionTail ? 2 : 1)
        }
    }
}

private func placementAffinity(_ entrance: Entrance, _ placement: Placement) -> Double {
    let preferred: [Entrance] = placement == .center
        ? [.drop, .gather, .kakejiku, .unroll, .trackOut] : [.fade, .rise, .trackIn, .underLift]
    return preferred.contains(entrance) ? affinity : 1
}

private struct SectionPalette {
    let entrances: [Entrance]
    let exits: [LineExit]
    let hold: Hold
    let ornaments: [Ornament]
    let placements: [Placement]
    let camera: Camera
    var colophons = 0
}

private struct DirectorParts {
    let seed: String
    let mode: RepeatMode
    let minchoMain: Bool
    var usedEntrances: Set<Entrance> = []
    var history: [LineDirection] = []

    mutating func sectionPalette(
        _ section: Int, members: [DirectorLine], previousHold: Hold?
    ) -> SectionPalette {
        let key = "\(seed):section\(section)"
        let ordinary = members.filter { !$0.traits.kime && !(mode == .replay && $0.traits.shape.returning) }
        let deciding = ordinary.isEmpty ? members : ordinary
        var entrances: [Entrance] = []
        let entranceScores = sectionScores(calmEntrances, lines: deciding, key: "\(key):entrance") {
            $1.calmWeight($0)
        }
        for entrance in ranked(entranceScores) {
            if entrances.count == 3 { break }
            if !fitsSong(entrance, max: calmSongEntrancesMax) { continue }
            entrances.append(entrance)
            usedEntrances.insert(entrance)
        }

        let exits = sectionExitPalette(sectionScores(exitPool, lines: deciding, key: "\(key):exit") {
            $1.exitWeight($0)
        })
        let holdScores = sectionScores(sectionHolds, lines: deciding, key: "\(key):hold") { hold, line in
            line.holdWeight(hold, minchoMain: minchoMain)
        }.filter { hold, _ in
            hold != previousHold && ((hold != .furin && hold != .notan) ||
                members.allSatisfy { $0.holdWeight(hold, minchoMain: minchoMain) > 0 })
        }
        let ornaments = ranked(sectionScores(sectionOrnaments, lines: deciding, key: "\(key):ornament") {
            $1.ornamentWeight($0, minchoMain: minchoMain, placement: nil)
        })
        let placements = ranked(placementPool.map { ($0, jitter("\(key):placement:\($0.rawValue)")) })
        return SectionPalette(
            entrances: entrances, exits: exits, hold: heaviest(holdScores) ?? .still,
            ornaments: Array(ornaments.prefix(2)), placements: Array(placements.prefix(3)),
            camera: members.allSatisfy { $0.traits.shape.repeated } ? .beatBreath : .none
        )
    }

    private func fitsSong(_ entrance: Entrance, max: Int) -> Bool {
        usedEntrances.contains(entrance) || usedEntrances.count < max
    }

    func direction(for line: DirectorLine, palette: inout SectionPalette) -> LineDirection {
        let t = line.traits
        let key = "\(seed):\(line.index)"
        let recent = history.suffix(entranceMemory).map(\.entrance)
        let far = history.suffix(noveltyReach).map(\.entrance)
        let previousOrnaments = history.suffix(noveltyReach).map(\.ornament)
        func calmScore(_ entrance: Entrance, _ placement: Placement) -> Double {
            line.calmWeight(entrance) * placementAffinity(entrance, placement) *
                (far.contains(entrance) ? 0.6 : 1) * jitter("\(key):entrance:\(entrance.rawValue)")
        }
        func fallback(_ placement: Placement, _ ornament: Ornament = .none) -> Entrance {
            let candidates = calmEntrances.filter {
                !recent.contains($0) && fitsSong($0, max: songEntrancesMax) &&
                    ($0 != .underLift || ornament == .none)
            }
            return heaviest(candidates.map { ($0, calmScore($0, placement)) }) ?? .fade
        }

        var direction = line.type
        if t.kime {
            direction.placement = .center
            if !t.kimeFollows {
                let wobble = mode == .promote && t.shape.returning ? "\(seed):\(t.shape.text)" : key
                let candidates = kimeEntrances.filter { !recent.contains($0) && fitsSong($0, max: songEntrancesMax) }
                direction.entrance = heaviest(candidates.map { entrance in
                    (entrance, line.kimeWeight(entrance, minchoMain: minchoMain) *
                        (far.contains(entrance) ? 0.6 : 1) * jitter("\(wobble):kime:\(entrance.rawValue)"))
                }) ?? fallback(.center)
            } else {
                direction.entrance = fallback(.center)
            }

            if mode == .promote && t.shape.returning {
                direction.hold = .pulse
                direction.ornament = returningMark(t.shape.text, boutenFits:
                    minchoMain && minchoLike.contains(line.type.font) && !line.type.emphasis.isEmpty)
            } else {
                let mayShake = !t.kimeFollows && t.exclaim && !(mode == .replay && t.shape.repeated)
                direction.hold = mayShake && jitter("\(key):shake") > jitter("\(key):hold")
                    ? .shake : (palette.hold == .furin ? .breathe : palette.hold)
                var scores: [(Ornament, Double)] = [
                    (.none, noneWeight * jitter("\(key):ornament:none")),
                    (.rule, (line.type.size == .xl ? 1.5 : 0) * jitter("\(key):ornament:rule")),
                    (.seigaiha, (minchoMain ? 1 : 0) * novelty(.seigaiha, previousOrnaments) * jitter("\(key):ornament:seigaiha")),
                ]
                if mode == .replay {
                    let mark = returningMark(t.shape.text, boutenFits: false)
                    scores.append((mark, 0.9 * novelty(mark, previousOrnaments) * jitter("\(key):ornament:mark")))
                }
                direction.ornament = heaviest(scores) ?? .none
            }
        } else {
            let lastPlacement = history.last?.placement
            let placement = heaviest(palette.placements.filter { $0 != lastPlacement }.map {
                ($0, jitter("\(key):placement:\($0.rawValue)"))
            }) ?? palette.placements.first ?? .center
            direction.placement = placement
            let ornaments = ([Ornament.none] + palette.ornaments).filter { $0 != .colophon || palette.colophons < 2 }
            direction.ornament = heaviest(ornaments.map {
                ($0, line.ornamentWeight($0, minchoMain: minchoMain, placement: placement) *
                    ($0 == .none ? 1 : novelty($0, previousOrnaments)) * jitter("\(key):ornament:\($0.rawValue)"))
            }) ?? .none
            let available = palette.entrances.filter { !recent.contains($0) && line.calmWeight($0) > 0 }
            if available == [.underLift] { direction.ornament = .none }
            if direction.ornament == .colophon { palette.colophons += 1 }
            direction.entrance = heaviest(available.filter {
                $0 != .underLift || direction.ornament == .none
            }.map { ($0, calmScore($0, placement)) }) ?? fallback(placement, direction.ornament)
            direction.hold = palette.hold
        }

        let previousExits = history.suffix(noveltyReach).map(\.exit)
        let exits: [LineExit] = t.kime ? [.auto, .keyLast] : palette.exits
        direction.exit = heaviest(exits.map { exit in
            (exit, line.exitWeight(exit, entrance: direction.entrance) *
                (exit == .auto ? 1 : novelty(exit, previousExits)) * jitter("\(key):exit:\(exit.rawValue)"))
        }) ?? .auto
        direction.camera = palette.camera
        return direction
    }
}

func directLineParts(types: [LineDirection], traits: [LineTraits?], seed: String, mode: RepeatMode) -> [LineDirection] {
    let lines = traits.enumerated().compactMap { i, trait in
        trait.map { DirectorLine(index: i, traits: $0, type: types[i]) }
    }
    var fontCount: [FontKey: Int] = [:]
    for line in lines { fontCount[line.type.font, default: 0] += 1 }
    // A tie goes to the face shown first, as in Expo's insertion-ordered Map.
    let mainFont = heaviest(lines.map { ($0.type.font, Double(fontCount[$0.type.font, default: 0])) })
    var parts = DirectorParts(seed: seed, mode: mode, minchoMain: mainFont.map { minchoLike.contains($0) } ?? false)
    let sections = Dictionary(grouping: lines) { $0.traits.section }
    var activeSection: Int?
    var palette: SectionPalette?
    var first: [String: LineDirection] = [:]
    var result = types

    for line in lines {
        let t = line.traits
        if mode == .replay, let original = first[t.shape.text] {
            result[line.index] = original
            parts.history.append(original)
            continue
        }
        if activeSection != t.section {
            palette = parts.sectionPalette(t.section, members: sections[t.section, default: [line]], previousHold: palette?.hold)
            activeSection = t.section
        }
        guard var sectionPalette = palette else { continue }
        let direction = parts.direction(for: line, palette: &sectionPalette)
        palette = sectionPalette
        parts.usedEntrances.insert(direction.entrance)
        parts.history.append(direction)
        result[line.index] = direction
        if first[t.shape.text] == nil { first[t.shape.text] = direction }
    }
    return result
}
