import XCTest
@testable import MusicageCore

// BRIEF24: the wrist's lyric stage. Every text here is made up.
final class WatchCompositionTests: XCTestCase {
    private let sample = "試片の歯車箱"
    private let aspects = [0.8, 1.0, 1.22]

    private func plan(
        _ text: String, _ setting: WatchSetting, hero: Int = 0, displayMs: Double = 4_000, key: UInt32 = 2
    ) -> WatchLinePlan {
        let tokens = watchTokens(text)
        let count = tokens.filter { !$0.isSpace }.count
        return WatchLinePlan(
            setting: setting, tokens: tokens, hero: hero,
            timing: watchTiming(setting: setting, count: count, displayMs: displayMs),
            strong: false, key: key
        )
    }

    // MARK: - Tokens

    func testTokensKeepLatinWordsWholeAndCarryMicroType() {
        let tokens = watchTokens("  試片のGear箱 ")
        XCTAssertEqual(tokens.map(\.text), ["試", "片", "の", "Gear", "箱"])
        XCTAssertEqual(tokens.map(\.isWord), [false, false, false, true, false])
        XCTAssertEqual(tokens[0].scale, MicroTypeConstants.headScale)
        XCTAssertEqual(tokens[2].scale, MicroTypeConstants.particleScale)
        XCTAssertEqual(tokens[2].advanceEm, MicroTypeConstants.kanaTrack)
        XCTAssertEqual(tokens[3].advanceEm, 0.58 * 4, accuracy: 1e-9)
    }

    func testTokensFoldSpacesJoinApostrophesAndKeepGraphemes() {
        let spaced = watchTokens("仮 符号  送信")
        XCTAssertEqual(spaced.map(\.text), ["仮", " ", "符", "号", " ", "送", "信"])
        XCTAssertEqual(spaced.filter(\.isSpace).count, 2)

        XCTAssertEqual(watchTokens("don't stop").map(\.text), ["don't", " ", "stop"])

        let emoji = watchTokens("箱👩‍🔧")
        XCTAssertEqual(emoji.count, 2)
        XCTAssertEqual(emoji[1].text, "👩‍🔧")
        XCTAssertTrue(watchTokens("   ").isEmpty)
    }

    // MARK: - Which setting

    func testSettingFollowsTheDirector() {
        func setting(_ orientation: LineOrientationX, _ entrance: Entrance, kime: Bool, _ count: Int) -> WatchSetting {
            watchSetting(orientation: orientation, entrance: entrance, kime: kime, count: count, recent: [])
        }
        // A peak line, or one that comes in from all sides, is scattered when short.
        XCTAssertEqual(setting(.horizontal, .drop, kime: true, 5), .scatter)
        XCTAssertEqual(setting(.vertical, .gather, kime: false, 10), .scatter)
        XCTAssertEqual(setting(.horizontal, .scatter, kime: false, 10), .scatter)
        XCTAssertEqual(setting(.horizontal, .drop, kime: false, 1), .scatter)
        // Too long to scatter: the orientation decides.
        XCTAssertEqual(setting(.horizontal, .drop, kime: true, 11), .stairs)
        XCTAssertEqual(setting(.vertical, .drop, kime: true, 11), .pillar)
        // A vertical line is a pillar while it is short enough.
        XCTAssertEqual(setting(.vertical, .drop, kime: false, 14), .pillar)
        XCTAssertEqual(setting(.vertical, .drop, kime: false, 15), .stairs)
        XCTAssertEqual(setting(.horizontal, .drop, kime: false, 6), .stairs)
    }

    func testThirdLineInARowTurnsToTheNextSettingThatHoldsIt() {
        func after(_ recent: [WatchSetting], kime: Bool = false, _ count: Int) -> WatchSetting {
            watchSetting(orientation: .horizontal, entrance: .drop, kime: kime, count: count, recent: recent)
        }
        XCTAssertEqual(after([.stairs, .stairs], 6), .scatter)
        XCTAssertEqual(after([.stairs, .stairs], 12), .pillar)
        XCTAssertEqual(after([.stairs, .stairs], 20), .stairs)
        XCTAssertEqual(after([.scatter, .scatter], kime: true, 5), .pillar)
        XCTAssertEqual(after([.pillar, .stairs], 6), .stairs)
        XCTAssertEqual(after([.scatter, .stairs, .stairs], 6), .scatter)
    }

    // MARK: - Timing

    func testTimingSimplifiesAsTheLineGetsShorter() {
        // stairs: 480 ms a glyph, 38 ms apart.
        let full = watchTiming(setting: .stairs, count: 5, displayMs: 3_000)
        XCTAssertEqual(full.pace, .full)
        XCTAssertEqual(full.entranceMs, 632, accuracy: 1e-9)

        let tight = watchTiming(setting: .stairs, count: 5, displayMs: 1_000)
        XCTAssertEqual(tight.pace, .tight)
        XCTAssertEqual(tight.staggerMs, 5, accuracy: 1e-9)
        XCTAssertEqual(tight.entranceMs, 500, accuracy: 1e-9)

        let simple = watchTiming(setting: .stairs, count: 5, displayMs: 800)
        XCTAssertEqual(simple.pace, .simple)
        XCTAssertEqual(simple.staggerMs, 0)
        XCTAssertEqual(simple.entranceMs, 400, accuracy: 1e-9)

        let shortest = watchTiming(setting: .stairs, count: 5, displayMs: 300)
        XCTAssertEqual(shortest.pace, .simple)
        XCTAssertEqual(shortest.entranceMs, WatchTypeConstants.shortestMs)

        XCTAssertEqual(watchTiming(setting: .stairs, count: 5, displayMs: 240).pace, .simple)
        XCTAssertEqual(watchTiming(setting: .stairs, count: 5, displayMs: 239).pace, .cut)
        XCTAssertEqual(watchTiming(setting: .stairs, count: 0, displayMs: 3_000).pace, .cut)
    }

    func testEntranceStaysInsideTheLinesTimeAndUnderTheLongest() {
        let long = watchTiming(setting: .stairs, count: 40, displayMs: 10_000)
        XCTAssertEqual(long.pace, .full)
        XCTAssertEqual(long.entranceMs, WatchTypeConstants.longestMs, accuracy: 1e-6)

        for setting in WatchSetting.allCases {
            for count in [1, 2, 5, 10, 14, 40] {
                for displayMs in stride(from: 0.0, through: 6_000, by: 125) {
                    let timing = watchTiming(setting: setting, count: count, displayMs: displayMs)
                    XCTAssertLessThanOrEqual(
                        timing.entranceMs, WatchTypeConstants.timeBudget * displayMs + 1e-6,
                        "\(setting) \(count) \(displayMs)"
                    )
                    XCTAssertLessThanOrEqual(timing.entranceMs, WatchTypeConstants.longestMs + 1e-6)
                    if timing.pace != .cut {
                        XCTAssertGreaterThanOrEqual(timing.entranceMs, WatchTypeConstants.shortestMs)
                    }
                }
            }
        }
    }

    // MARK: - The song

    func testPlansKeepIndicesAndAreTheSameForTheSameSong() {
        let texts = ["試片のギャ箱", "", "仮符号を送信", "試片のギャ箱"]
        let lines = texts.enumerated().map {
            LyricLine(startMs: Double($0.offset) * 1_000, text: $0.element)
        }
        for seed in ["watch-fixture-a", "watch-fixture-b"] {
            let plans = watchLinePlans(lines: lines, seed: seed)
            XCTAssertEqual(plans, watchLinePlans(lines: lines, seed: seed))
            XCTAssertEqual(plans.count, lines.count)
            XCTAssertNil(plans[1])
            XCTAssertEqual(plans.map { $0?.strong }, [true, nil, false, true])

            // The peak line is scattered; its return too, unless that
            // would be the third scatter in a row.
            XCTAssertEqual(plans[0]?.setting, .scatter)
            XCTAssertEqual(plans[3]?.setting, plans[2]?.setting == .scatter ? .pillar : .scatter)

            let direction = directSongByRules(lines: texts, seed: seed)
            for index in [0, 2, 3] {
                guard let plan = plans[index] else { return XCTFail("no plan at \(index)") }
                XCTAssertEqual(plan.visibleCount, 6)
                // One code point a token here, so emphasis indexes are token indexes.
                let emphasis = direction.lines[index].emphasis
                if emphasis.isEmpty {
                    XCTAssertEqual(plan.hero, 0)
                } else {
                    XCTAssertTrue(emphasis.contains(plan.hero), "\(seed) \(index)")
                }
                let displayMs = index == 3 ? outroMs : 1_000
                XCTAssertEqual(plan.timing, watchTiming(setting: plan.setting, count: 6, displayMs: displayMs))
            }
            // The same words in another place: another key.
            XCTAssertNotEqual(plans[0]?.key, plans[3]?.key)
        }
    }

    func testSettingsChangeLineByLine() {
        let texts = [
            "試片の歯車箱", "仮符号を送信", "灰色の端子列", "架空の測定窓", "試作の導線束", "無名の基板群",
            "仮置きの治具", "模擬の信号灯", "空欄の記録紙", "予備の刻印機", "仮設の配電盤", "試験の終端器",
            "仮符号の列を端子へ送る試作の基板群と導線束",
        ]
        let lines = texts.enumerated().map {
            LyricLine(startMs: Double($0.offset) * 2_500, text: $0.element)
        }
        for seed in ["watch-run-a", "watch-run-b", "watch-run-c", "watch-run-d"] {
            let plans = watchLinePlans(lines: lines, seed: seed).compactMap { $0 }
            XCTAssertEqual(plans.count, texts.count)
            let settings = plans.map(\.setting)
            // Every short line can take any setting, so none stands three times running.
            for index in 2..<12 {
                XCTAssertFalse(
                    settings[index] == settings[index - 1] && settings[index] == settings[index - 2],
                    "\(seed) \(index) \(settings)"
                )
            }
            for plan in plans {
                switch plan.setting {
                case .scatter: XCTAssertLessThanOrEqual(plan.visibleCount, WatchTypeConstants.scatterMaxTokens)
                case .pillar: XCTAssertLessThanOrEqual(plan.visibleCount, WatchTypeConstants.pillarMaxTokens)
                case .stairs: break
                }
                XCTAssertTrue(plan.tokens.indices.contains(plan.hero))
                XCTAssertFalse(plan.tokens[plan.hero].isSpace)
            }
            XCTAssertEqual(plans[12].setting, .stairs)
        }
    }

    // MARK: - Composition

    func testEveryGlyphStandsInsideTheStageAndOneIsVeryLarge() {
        for setting in WatchSetting.allCases {
            for aspect in aspects {
                let linePlan = plan(sample, setting)
                let composition = watchCompose(linePlan, aspect: aspect)
                let label = "\(setting) \(aspect)"
                XCTAssertEqual(composition.setting, setting)
                XCTAssertTrue(composition.fits, label)
                XCTAssertEqual(composition.glyphs.count, linePlan.visibleCount, label)
                XCTAssertEqual(composition.glyphs.map(\.text), ["試", "片", "の", "歯", "車", "箱"], label)

                for glyph in composition.glyphs {
                    XCTAssertGreaterThanOrEqual(glyph.x - glyph.halfWidth, -1e-6, label)
                    XCTAssertLessThanOrEqual(glyph.x + glyph.halfWidth, 1 + 1e-6, label)
                    XCTAssertGreaterThanOrEqual(glyph.y - glyph.halfHeight, -1e-6, label)
                    XCTAssertLessThanOrEqual(glyph.y + glyph.halfHeight, aspect + 1e-6, label)
                }

                let heroes = composition.glyphs.filter(\.hero)
                XCTAssertEqual(heroes.count, 1, label)
                guard let hero = heroes.first else { continue }
                XCTAssertEqual(hero.text, "試", label)
                // Around half the stage's width; the others clearly smaller.
                XCTAssertGreaterThanOrEqual(hero.size, 0.3, label)
                XCTAssertLessThanOrEqual(hero.size, WatchTypeConstants.scatterHeroCap + 1e-9, label)
                for glyph in composition.glyphs where !glyph.hero {
                    XCTAssertLessThan(glyph.size, hero.size * 0.75, label)
                }
            }
        }
    }

    func testCompositionIsRelativeAndDeterministic() {
        for setting in WatchSetting.allCases {
            let linePlan = plan(sample, setting)
            XCTAssertEqual(watchCompose(linePlan, aspect: 1.1), watchCompose(linePlan, aspect: 1.1))
            // Outside 0.5...1.6 the stage is taken as the nearest one.
            XCTAssertEqual(watchCompose(linePlan, aspect: 0.1), watchCompose(linePlan, aspect: 0.5))
            XCTAssertEqual(watchCompose(linePlan, aspect: 3), watchCompose(linePlan, aspect: 1.6))
        }
    }

    func testEntranceMovesAcrossTheStageAndEndsWithItsTiming() {
        for setting in WatchSetting.allCases {
            let linePlan = plan(sample, setting)
            XCTAssertEqual(linePlan.timing.pace, .full)
            let composition = watchCompose(linePlan, aspect: 1)
            XCTAssertEqual(composition.entranceMs, linePlan.timing.entranceMs)

            let travel = composition.glyphs.map { ($0.from.dx * $0.from.dx + $0.from.dy * $0.from.dy).squareRoot() }
            XCTAssertGreaterThanOrEqual(travel.max() ?? 0, 0.2, "\(setting)")
            XCTAssertTrue(composition.glyphs.allSatisfy { $0.from.opacity == 0 })

            let ends = composition.glyphs.map { $0.delayMs + $0.durationMs }
            XCTAssertEqual(ends.max() ?? 0, composition.entranceMs, accuracy: 1e-6, "\(setting)")
            XCTAssertEqual(Set(composition.glyphs.map(\.delayMs)).count, composition.glyphs.count, "\(setting)")
        }
    }

    func testStairsSlideInFromTheLeftAndClimb() {
        let composition = watchCompose(plan(sample, .stairs), aspect: 1)
        XCTAssertEqual(composition.nextCorner, .bottomTrailing)
        XCTAssertTrue(composition.glyphs.allSatisfy { $0.from.dx == -0.8 })
        // Along a row every glyph's foot is higher than the one before.
        var steps = 0
        for (before, after) in zip(composition.glyphs, composition.glyphs.dropFirst()) where after.x > before.x {
            XCTAssertLessThan(after.y + after.halfHeight, before.y + before.halfHeight)
            steps += 1
        }
        XCTAssertGreaterThanOrEqual(steps, 1)
        // Reading order is entrance order.
        XCTAssertEqual(composition.glyphs.map(\.delayMs), composition.glyphs.map(\.delayMs).sorted())
    }

    func testPillarStandsAtTheRightAndTurnsWhatAColumnTurns() {
        let composition = watchCompose(plan(sample, .pillar), aspect: 1)
        XCTAssertEqual(composition.nextCorner, .bottomLeading)
        XCTAssertTrue([0.92, WatchTypeConstants.nextWidthBesidePillar].contains(composition.nextWidth))
        let rightEdge = composition.glyphs.map { $0.x + $0.halfWidth }.max() ?? 0
        XCTAssertGreaterThanOrEqual(rightEdge, 0.95)
        // The glyphs come down from above.
        XCTAssertTrue(composition.glyphs.allSatisfy { $0.from.dx == 0 && $0.from.dy < 0 })

        let mark = watchCompose(plan("ギヤーの箱", .pillar, hero: 4), aspect: 1)
        XCTAssertEqual(mark.glyphs.first { $0.text == "ー" }?.rotateDeg, 90)
        XCTAssertEqual(mark.glyphs.first { $0.text == "箱" }?.rotateDeg, 0)

        let word = watchCompose(plan("仮Gear箱", .pillar), aspect: 1)
        guard let gear = word.glyphs.first(where: { $0.text == "Gear" }) else { return XCTFail("no word") }
        XCTAssertEqual(gear.rotateDeg, 90)
        XCTAssertEqual(watchGlyphTransform(gear, elapsedMs: .infinity).rotateDeg, 90)
    }

    func testScatterBringsTheLargeGlyphFirstAndLeansByTheKey() {
        let even = watchCompose(plan(sample, .scatter, hero: 2, key: 2), aspect: 1)
        let odd = watchCompose(plan(sample, .scatter, hero: 2, key: 3), aspect: 1)
        XCTAssertEqual(even.nextCorner, .bottomLeading)
        XCTAssertEqual(odd.nextCorner, .bottomTrailing)
        for composition in [even, odd] {
            XCTAssertTrue(composition.fits)
            guard let hero = composition.glyphs.first(where: \.hero) else { return XCTFail("no hero") }
            XCTAssertEqual(hero.text, "の")
            XCTAssertEqual(hero.delayMs, 0)
            XCTAssertTrue(composition.glyphs.filter { !$0.hero }.allSatisfy { $0.delayMs > 0 })
            // The glyphs before the large one stand above it, the ones after below.
            XCTAssertLessThan(composition.glyphs[0].y, hero.y)
            XCTAssertGreaterThan(composition.glyphs[5].y, hero.y)
        }
        XCTAssertGreaterThan(even.glyphs[2].x, odd.glyphs[2].x)
    }

    func testFastLinesGetASimplerEntrance() {
        let tight = watchCompose(plan(sample, .stairs, displayMs: 1_000), aspect: 1)
        XCTAssertEqual(tight.entranceMs, 500, accuracy: 1e-9)
        XCTAssertEqual(tight.glyphs[1].delayMs, 4, accuracy: 1e-9)

        let simple = watchCompose(plan(sample, .stairs, displayMs: 800), aspect: 1)
        XCTAssertEqual(simple.entranceMs, 400, accuracy: 1e-9)
        XCTAssertTrue(simple.glyphs.allSatisfy { $0.delayMs == 0 && $0.durationMs == 400 })
        // Half the way of the full entrance.
        XCTAssertEqual(simple.glyphs[1].from.dx, -0.4, accuracy: 1e-9)
        XCTAssertEqual(simple.glyphs[0].from.scale, 0.85, accuracy: 1e-9)

        let cut = watchCompose(plan(sample, .stairs, displayMs: 200), aspect: 1)
        XCTAssertEqual(cut.entranceMs, 0)
        for glyph in cut.glyphs {
            XCTAssertEqual(glyph.from, GlyphTransform())
            XCTAssertEqual(watchGlyphTransform(glyph, elapsedMs: 0), GlyphTransform(rotateDeg: glyph.rotateDeg))
        }
        // The places are the same whatever the pace.
        XCTAssertEqual(cut.glyphs.map(\.x), tight.glyphs.map(\.x))
        XCTAssertEqual(cut.glyphs.map(\.y), tight.glyphs.map(\.y))
    }

    func testGlyphTransformRunsFromItsStartToRest() {
        let composition = watchCompose(plan(sample, .stairs), aspect: 1)
        let glyph = composition.glyphs[1]
        XCTAssertEqual(glyph.delayMs, 38, accuracy: 1e-9)
        XCTAssertEqual(glyph.durationMs, 480, accuracy: 1e-9)

        for elapsed in [0, glyph.delayMs] {
            let start = watchGlyphTransform(glyph, elapsedMs: elapsed)
            XCTAssertEqual(start.dx, -0.8, accuracy: 1e-9)
            XCTAssertEqual(start.dy, 0.12, accuracy: 1e-9)
            XCTAssertEqual(start.opacity, 0, accuracy: 1e-9)
        }
        // Fully seen a third of the way, still well off its place.
        let third = watchGlyphTransform(glyph, elapsedMs: glyph.delayMs + glyph.durationMs / 3)
        XCTAssertEqual(third.opacity, 1, accuracy: 1e-6)
        XCTAssertEqual(third.dx, -0.8 * 8 / 27, accuracy: 1e-6)

        for elapsed in [glyph.delayMs + glyph.durationMs, 60_000, Double.infinity] {
            let rest = watchGlyphTransform(glyph, elapsedMs: elapsed)
            XCTAssertEqual(rest, GlyphTransform(rotateDeg: glyph.rotateDeg))
        }
    }

    func testAVeryLongLineStillComposes() {
        let text = String(repeating: "仮符号の列", count: 8)
        for setting in WatchSetting.allCases {
            let linePlan = plan(text, setting, hero: 0, displayMs: 6_000)
            let composition = watchCompose(linePlan, aspect: 1)
            XCTAssertEqual(composition.glyphs.count, 40)
            XCTAssertLessThanOrEqual(composition.entranceMs, WatchTypeConstants.longestMs + 1e-6)
            for glyph in composition.glyphs {
                XCTAssertTrue(glyph.x.isFinite && glyph.y.isFinite && glyph.size.isFinite && glyph.size > 0)
            }
        }
    }
}
