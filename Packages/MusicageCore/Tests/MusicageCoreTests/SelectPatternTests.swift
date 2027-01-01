import Foundation
import XCTest
@testable import MusicageCore

// Port of src/visualizer/__tests__/selectPattern.test.ts (Expo repo).
// Synthetic feature streams only: no audio, no song. Levels are written in
// dBFS and turned into the ear's 0..1 (earLevelFromDb), as the device sends
// them. Unverified: this VM has no Swift toolchain; these run first on
// Codemagic.

final class SelectPatternTests: XCTestCase {
    private let frameMs: Double = 20

    private func ear(_ db: Double) -> Double { earLevelFromDb(db) }

    /// Levels in dBFS: music at a living-room level, an even spectrum, the
    /// top 12 dB under the mids.
    private func makeSummary(
        bpm: Double? = 110,
        bpmSpread: Double? = 0.05,
        tempoCoverage: Double = 1,
        confidence: Double = 0.45,
        energy: Double? = nil,
        low: Double? = nil,
        mid: Double? = nil,
        high: Double? = nil
    ) -> AcousticSummary {
        AcousticSummary(
            bpm: bpm,
            bpmSpread: bpmSpread,
            tempoCoverage: tempoCoverage,
            confidence: confidence,
            energy: energy ?? ear(-52),
            low: low ?? ear(-55),
            mid: mid ?? ear(-55),
            high: high ?? ear(-67)
        )
    }

    private var fastLoudSteady: AcousticSummary {
        makeSummary(bpm: 140, bpmSpread: 0.01, confidence: 0.8, energy: ear(-42))
    }
    private var lowSteady: AcousticSummary {
        makeSummary(bpm: 110, bpmSpread: 0.01, confidence: 0.8, low: ear(-49), mid: ear(-55))
    }
    private var bright: AcousticSummary {
        makeSummary(mid: ear(-55), high: ear(-60))
    }
    private var loose: AcousticSummary {
        makeSummary(bpmSpread: 0.2, confidence: 0.2)
    }
    private var slowQuiet: AcousticSummary {
        makeSummary(bpm: 80, energy: ear(-62))
    }
    private var plain: AcousticSummary { makeSummary() }

    // MARK: quantize

    func testQuantizeTempoBoundaries() {
        XCTAssertEqual(quantize(makeSummary(bpm: 130)).tempo, .fast)
        XCTAssertEqual(quantize(makeSummary(bpm: 129.9)).tempo, .mid)
        XCTAssertEqual(quantize(makeSummary(bpm: 89.9)).tempo, .slow)
        XCTAssertEqual(quantize(makeSummary(bpm: nil, bpmSpread: nil)).tempo, .unknown)
    }

    func testQuantizeBrokenSummary() {
        let c = quantize(makeSummary(
            confidence: .nan, energy: .nan, low: .infinity, mid: -1, high: .nan
        ))
        // levelDb maps every broken level to the floor: quiet, even, loose.
        XCTAssertEqual(c.energy, .low)
        XCTAssertEqual(c.balance, .even)
        XCTAssertEqual(c.stability, .loose)
    }

    func testQuantizeNoTempoIsLoose() {
        XCTAssertEqual(
            quantize(makeSummary(bpmSpread: 0.01, tempoCoverage: 0.2, confidence: 0.9)).stability,
            .loose
        )
    }

    func testQuantizeEnergyBoundaries() {
        XCTAssertEqual(PatternRules.energyLowDb, -58)
        XCTAssertEqual(PatternRules.energyHighDb, -46)
        XCTAssertEqual(quantize(makeSummary(energy: ear(-58.5))).energy, .low)
        XCTAssertEqual(quantize(makeSummary(energy: ear(-57.5))).energy, .mid)
        XCTAssertEqual(quantize(makeSummary(energy: ear(-46.5))).energy, .mid)
        XCTAssertEqual(quantize(makeSummary(energy: ear(-45.5))).energy, .high)
    }

    func testQuantizeHavingSoundIsNotBeingLoud() {
        XCTAssertEqual(quantize(makeSummary(energy: ear(-70))).energy, .low)
        XCTAssertEqual(quantize(makeSummary(energy: 0.12)).energy, .low)
        XCTAssertEqual(quantize(makeSummary(energy: ear(-62))).energy, .low)
        XCTAssertEqual(quantize(makeSummary(energy: ear(-52))).energy, .mid)
    }

    func testQuantizeBalanceBoundaries() {
        XCTAssertEqual(PatternRules.lowLeadsDb, 3)
        XCTAssertEqual(PatternRules.highLeadsDb, -7)
        XCTAssertEqual(quantize(makeSummary(low: ear(-52.5), mid: ear(-55))).balance, .even)
        XCTAssertEqual(quantize(makeSummary(low: ear(-51.5), mid: ear(-55))).balance, .low)
        XCTAssertEqual(quantize(makeSummary(mid: ear(-55), high: ear(-62.5))).balance, .even)
        XCTAssertEqual(quantize(makeSummary(mid: ear(-55), high: ear(-61.5))).balance, .high)
        // The low end is looked at first.
        XCTAssertEqual(quantize(makeSummary(low: ear(-50), mid: ear(-55), high: ear(-58))).balance, .low)
        // Nothing above the floor is even.
        XCTAssertEqual(quantize(makeSummary(low: 0, mid: 0, high: 0)).balance, .even)
    }

    func testQuantizeBassLedReadsLowInDb() {
        let s = makeSummary(low: ear(-46), mid: ear(-51), high: ear(-63))
        // On the ear's own scale the low share is about 0.40, under the old
        // 0.45 threshold: it used to read as even.
        XCTAssertLessThan(s.low / (s.low + s.mid + s.high), 0.45)
        XCTAssertEqual(quantize(s).balance, .low)
    }

    // MARK: the grid (every row and pattern reachable)

    private var grid: [AcousticSummary] {
        var out: [AcousticSummary] = []
        let balances: [(low: Double, mid: Double, high: Double)] = [
            (-55, -55, -67), // even, the top well under the mids
            (-49, -55, -66), // bass-led
            (-57, -55, -59), // bright
        ]
        let stabilities: [(confidence: Double, spread: Double)] = [
            (0.8, 0.01), // steady
            (0.45, 0.05), // fair
            (0.2, 0.15), // loose
        ]
        for bpm in [80.0, 110.0, 140.0] {
            for energyDb in [-62.0, -52.0, -42.0] {
                for b in balances {
                    for st in stabilities {
                        out.append(makeSummary(
                            bpm: bpm, bpmSpread: st.spread, confidence: st.confidence,
                            energy: ear(energyDb), low: ear(b.low), mid: ear(b.mid), high: ear(b.high)
                        ))
                    }
                }
            }
        }
        return out
    }

    func testEveryRowIsFirstMatchForSomeRealisticSummary() {
        let rows = Set(grid.map { s in
            PatternTable.rows.firstIndex(where: { $0.matches(quantize(s)) })!
        })
        XCTAssertEqual(rows, Set(PatternTable.rows.indices))
    }

    // Rewritten for BRIEF25 (Expo c6539cd): `bars` is the stand-in before
    // the choice and no song's choice, so every key but `bars` is reached
    // and `bars` never is.
    func testEveryPatternButBarsChosenForSomeSummaryAndSeed() {
        var chosen = Set<VisualizerKey>()
        let seeds = (0..<24).map { "架空の人/架空の歌\($0)" }
        for s in grid {
            for seed in seeds {
                chosen.insert(choosePattern(summary: s, seed: seed))
            }
        }
        XCTAssertEqual(chosen, Set(VisualizerKey.allCases.filter { $0 != .bars }))
        XCTAssertFalse(chosen.contains(.bars))
        for row in PatternTable.rows {
            XCTAssertFalse(row.candidates.contains(.bars))
            XCTAssertFalse(row.candidates.isEmpty)
        }
    }

    func testEveryClassValueReached() {
        let classes = grid.map(quantize)
        XCTAssertEqual(Set(classes.map(\.energy)), Set(EnergyClass.allCases))
        XCTAssertEqual(Set(classes.map(\.balance)), Set(BalanceClass.allCases))
        XCTAssertEqual(Set(classes.map(\.stability)), Set(StabilityClass.allCases))
        XCTAssertEqual(
            Set(classes.map(\.tempo)),
            Set([TempoClass.slow, .mid, .fast])
        )
    }

    // MARK: the table

    func testTableRows() {
        XCTAssertEqual(patternCandidates(quantize(fastLoudSteady)), [.landscape])
        XCTAssertEqual(patternCandidates(quantize(lowSteady)), [.ripple, .barsBold])
        XCTAssertEqual(patternCandidates(quantize(bright)), [.stipple, .ring])
        // Rewritten for build 15b step 2 (Expo 35e31dd): `tatewaku` in
        // `curtain`'s place (rules version 3).
        XCTAssertEqual(patternCandidates(quantize(loose)), [.wave, .tatewaku])
        // Rewritten for BRIEF25 (Expo c6539cd, rules version 5 here): the
        // last row has four patterns that look unlike each other, no `bars`.
        XCTAssertEqual(patternCandidates(quantize(plain)), [.ring, .ripple, .wave, .barsBold])
        XCTAssertEqual(PatternTable.fallbackCandidates, [.ring, .ripple, .wave, .barsBold])
        XCTAssertEqual(PatternTable.rows.count, 8)
    }

    // MARK: the bias fix (BRIEF25, Expo c6539cd)

    /// Before: fast, steady and loud were all needed for `landscape`, so a
    /// fast, steady song at a living-room level fell to the last row (a
    /// third of them to `bars`). Now it is the `landscape` row.
    func testFastSteadySongAtAnOrdinaryLevelReachesTheLandscapeRow() {
        let ordinary = makeSummary(bpm: 140, bpmSpread: 0.01, confidence: 0.8)
        XCTAssertEqual(quantize(ordinary), AcousticClass(tempo: .fast, energy: .mid, balance: .even, stability: .steady))
        XCTAssertEqual(patternCandidates(quantize(ordinary)), [.landscape, .ring])
        // Quiet too: loudness is not needed to reach the row.
        let quiet = makeSummary(bpm: 140, bpmSpread: 0.01, confidence: 0.8, energy: ear(-62))
        XCTAssertEqual(quantize(quiet).energy, .low)
        XCTAssertEqual(patternCandidates(quantize(quiet)), [.landscape, .ring])
        // Loud narrows it to `landscape` alone, as before.
        XCTAssertEqual(patternCandidates(quantize(fastLoudSteady)), [.landscape])
        let seeds = (0..<24).map { "架空の人/架空の歌\($0)" }
        for seed in seeds {
            XCTAssertEqual(
                choosePattern(summary: ordinary, seed: seed),
                fnv1a(seed) % 2 == 0 ? .landscape : .ring
            )
        }
    }

    /// The row's edges: the tempo at TEMPO_FAST_BPM and the beat steady
    /// (confidence at STEADY_CONFIDENCE, spread at STEADY_SPREAD).
    func testTheLandscapeRowsEdges() {
        let last: [VisualizerKey] = [.ring, .ripple, .wave, .barsBold]
        XCTAssertEqual(patternCandidates(quantize(makeSummary(bpm: 130, bpmSpread: 0.03, confidence: 0.55))), [.landscape, .ring])
        XCTAssertEqual(patternCandidates(quantize(makeSummary(bpm: 129.9, bpmSpread: 0.01, confidence: 0.8))), last)
        XCTAssertEqual(patternCandidates(quantize(makeSummary(bpm: 140, bpmSpread: 0.01, confidence: 0.54))), last)
        XCTAssertEqual(patternCandidates(quantize(makeSummary(bpm: 140, bpmSpread: 0.031, confidence: 0.8))), last)
        // Energy at ENERGY_HIGH_DB's edge picks between the two rows.
        XCTAssertEqual(
            patternCandidates(quantize(makeSummary(bpm: 140, bpmSpread: 0.01, confidence: 0.8, energy: ear(-46.5)))),
            [.landscape, .ring]
        )
        XCTAssertEqual(
            patternCandidates(quantize(makeSummary(bpm: 140, bpmSpread: 0.01, confidence: 0.8, energy: ear(-45.5)))),
            [.landscape]
        )
    }

    /// The row stands above the balance rows: a fast, steady song that is
    /// bass-led or bright used to get `ripple` / `bars-bold` or `stipple` /
    /// `ring`; now it gets the `landscape` row. At a mid tempo nothing
    /// changed.
    func testFastSteadyComesBeforeTheBalanceRows() {
        let bassLed = makeSummary(
            bpm: 140, bpmSpread: 0.01, confidence: 0.8, low: ear(-49), mid: ear(-55), high: ear(-66)
        )
        XCTAssertEqual(quantize(bassLed).balance, .low)
        XCTAssertEqual(patternCandidates(quantize(bassLed)), [.landscape, .ring])
        let brightFast = makeSummary(
            bpm: 140, bpmSpread: 0.01, confidence: 0.8, low: ear(-57), mid: ear(-55), high: ear(-59)
        )
        XCTAssertEqual(quantize(brightFast).balance, .high)
        XCTAssertEqual(patternCandidates(quantize(brightFast)), [.landscape, .ring])
        XCTAssertEqual(patternCandidates(quantize(lowSteady)), [.ripple, .barsBold])
        var brightMid = brightFast
        brightMid.bpm = 110
        XCTAssertEqual(patternCandidates(quantize(brightMid)), [.stipple, .ring])
        // Fast but not steady, the balance rows still decide.
        var bassFair = bassLed
        bassFair.confidence = 0.45
        bassFair.bpmSpread = 0.05
        XCTAssertEqual(patternCandidates(quantize(bassFair)), [.ring, .ripple, .wave, .barsBold])
        var brightFair = brightFast
        brightFair.confidence = 0.45
        brightFair.bpmSpread = 0.05
        XCTAssertEqual(patternCandidates(quantize(brightFair)), [.stipple, .ring])
    }

    /// Before: a third of the songs in the last row (the largest) got the
    /// stand-in `bars`. Now the seed picks among four, none of them `bars`.
    func testTheLastRowNeverGivesBars() {
        let seeds = (0..<40).map { "架空の人/歌\($0)" }
        let picks = seeds.map { choosePattern(summary: plain, seed: $0) }
        XCTAssertFalse(picks.contains(.bars))
        XCTAssertTrue(Set(picks).isSubset(of: [.ring, .ripple, .wave, .barsBold]))
        for (seed, pick) in zip(seeds, picks) {
            XCTAssertEqual(pick, PatternTable.fallbackCandidates[Int(fnv1a(seed) % 4)])
        }
    }

    /// The rain and lantern rows (BRIEF23) are as they were.
    func testTheBiasFixLeavesTheSlowQuietRowsAlone() {
        let warm = makeSummary(
            bpm: 80, bpmSpread: 0.05, confidence: 0.45, energy: ear(-62),
            low: ear(-49), mid: ear(-55), high: ear(-66)
        )
        XCTAssertEqual(patternCandidates(quantize(warm)), [.tatewaku, .wave, .lantern])
        XCTAssertEqual(patternCandidates(quantize(slowQuiet)), [.tatewaku, .wave, .rain])
    }

    func testFallbackPatternIsTheSeedsPickFromTheLastRow() {
        for seed in ["架空の人/架空の歌", "架空の組/夜の別歌", "a/b", "x/y", ""] {
            let key = fallbackPattern(seed: seed)
            XCTAssertEqual(key, PatternTable.fallbackCandidates[Int(fnv1a(seed) % 4)])
            XCTAssertEqual(fallbackPattern(seed: seed), key)
            XCTAssertNotEqual(key, .bars)
        }
        let picks = Set((0..<40).map { fallbackPattern(seed: "架空の人/歌\($0)") })
        XCTAssertGreaterThan(picks.count, 1)
        XCTAssertTrue(picks.isSubset(of: Set(PatternTable.fallbackCandidates)))
    }

    func testSlowQuietSteadyGetsTatewakuRow() {
        var steadySlow = slowQuiet
        steadySlow.bpmSpread = 0.01
        steadySlow.confidence = 0.8
        // BRIEF23 (Expo's rules 5): the row shares its pick with `rain`.
        XCTAssertEqual(patternCandidates(quantize(steadySlow)), [.tatewaku, .wave, .rain])
        XCTAssertEqual(patternCandidates(quantize(slowQuiet)), [.tatewaku, .wave, .rain])
    }

    /// BRIEF23 (Expo's rules 6): "a slow, quiet and bass-led song with a
    /// fair beat shares the quiet row with lantern".
    func testSlowQuietBassLedFairGetsTheLanternRow() {
        let warm = makeSummary(
            bpm: 80, bpmSpread: 0.05, confidence: 0.45, energy: ear(-62),
            low: ear(-49), mid: ear(-55), high: ear(-66)
        )
        XCTAssertEqual(patternCandidates(quantize(warm)), [.tatewaku, .wave, .lantern])
        // A steady beat sends the bass-led song to the ripple row first, a
        // loose one to the loose row; neither reaches `lantern`.
        var steady = warm
        steady.confidence = 0.8
        steady.bpmSpread = 0.01
        XCTAssertEqual(patternCandidates(quantize(steady)), [.ripple, .barsBold])
        var looseWarm = warm
        looseWarm.confidence = 0.2
        XCTAssertEqual(patternCandidates(quantize(looseWarm)), [.wave, .tatewaku])
        // Louder or faster, the same song leaves the quiet rows altogether.
        var louder = warm
        louder.energy = ear(-52)
        XCTAssertFalse(patternCandidates(quantize(louder)).contains(.lantern))
        var faster = warm
        faster.bpm = 110
        XCTAssertFalse(patternCandidates(quantize(faster)).contains(.lantern))
    }

    func testRainAndLanternAreTheSeedsThirdPickOfTheirRowsOnly() {
        let warm = makeSummary(
            bpm: 80, bpmSpread: 0.05, confidence: 0.45, energy: ear(-62),
            low: ear(-49), mid: ear(-55), high: ear(-66)
        )
        let seeds = (0..<24).map { "架空の人/架空の歌\($0)" }
        XCTAssertTrue(Set(seeds.map { choosePattern(summary: warm, seed: $0) }).isSubset(of: [.tatewaku, .wave, .lantern]))
        XCTAssertTrue(Set(seeds.map { choosePattern(summary: slowQuiet, seed: $0) }).isSubset(of: [.tatewaku, .wave, .rain]))
        for seed in seeds {
            let third = fnv1a(seed) % 3 == 2
            XCTAssertEqual(choosePattern(summary: warm, seed: seed) == .lantern, third)
            XCTAssertEqual(choosePattern(summary: slowQuiet, seed: seed) == .rain, third)
        }
        // Each stands in one row and no other.
        XCTAssertEqual(PatternTable.rows.filter { $0.candidates.contains(.rain) }.count, 1)
        XCTAssertEqual(PatternTable.rows.filter { $0.candidates.contains(.lantern) }.count, 1)
    }

    func testCurtainIsInNoRowRingAndTatewakuInTwoEach() {
        func rowsWith(_ key: String) -> Int {
            PatternTable.rows.filter { row in row.candidates.contains { $0.rawValue == key } }.count
        }
        XCTAssertEqual(rowsWith("curtain"), 0)
        // Three since BRIEF23 split the slow, quiet row in two.
        XCTAssertEqual(rowsWith("tatewaku"), 3)
        // Three since BRIEF25: the fast, steady row, the bright row, the last.
        XCTAssertEqual(rowsWith("ring"), 3)
        XCTAssertEqual(rowsWith("bars"), 0)
    }

    // MARK: choosePattern

    func testChoosePatternDeterministic() {
        for s in [fastLoudSteady, lowSteady, bright, loose, plain] {
            let first = choosePattern(summary: s, seed: "架空の人/架空の歌")
            for _ in 0..<5 {
                XCTAssertEqual(choosePattern(summary: s, seed: "架空の人/架空の歌"), first)
            }
        }
    }

    func testSeedPicksAmongCandidates() {
        let candidates = patternCandidates(quantize(plain))
        for seed in ["架空の人/架空の歌", "架空の組/夜の別歌", "a/b", "x/y"] {
            XCTAssertEqual(
                choosePattern(summary: plain, seed: seed),
                candidates[Int(fnv1a(seed) % UInt32(candidates.count))]
            )
        }
        let picks = Set((0..<40).map { choosePattern(summary: plain, seed: "架空の人/歌\($0)") })
        XCTAssertGreaterThan(picks.count, 1)
    }

    func testSingleCandidateRowIgnoresSeed() {
        for seed in ["a/b", "c/d", "架空の人/架空の歌"] {
            XCTAssertEqual(choosePattern(summary: fastLoudSteady, seed: seed), .landscape)
        }
    }

    func testSameClassesSamePattern() {
        var near = bright
        near.high = ear(-59.5)
        near.mid = ear(-55.5)
        near.energy = ear(-51)
        XCTAssertEqual(choosePattern(summary: near, seed: "a/b"), choosePattern(summary: bright, seed: "a/b"))
    }

    // MARK: the observer

    private func makeSample(
        _ timestampMs: Double,
        bpm: Double? = 140,
        confidence: Double = 0.8,
        energy: Double? = nil,
        low: Double? = nil,
        mid: Double? = nil,
        high: Double? = nil,
        silence: Bool = false
    ) -> PatternSample {
        PatternSample(
            timestampMs: timestampMs,
            bpm: bpm,
            confidence: confidence,
            energy: energy ?? ear(-42),
            low: low ?? ear(-48),
            mid: mid ?? ear(-48),
            high: high ?? ear(-60),
            silence: silence
        )
    }

    /// Feeds `count` frames FRAME_MS apart from `from`; returns the last verdict.
    private func feed(
        _ observer: PatternObserver, from: Double, count: Int,
        make: (Double) -> PatternSample
    ) -> PatternVerdict {
        var verdict = observer.push(make(from))
        for i in 1..<count {
            verdict = observer.push(make(from + Double(i) * frameMs))
        }
        return verdict
    }

    private func frames(_ ms: Double) -> Int { Int((ms / frameMs).rounded()) }

    func testObserverDecidesAfterAudibleWindowAndKeepsVerdict() {
        let observer = PatternObserver(seed: "架空の人/架空の歌")
        XCTAssertEqual(
            feed(observer, from: 0, count: frames(PatternRules.observeAudibleMs - 200)) { t in makeSample(t) },
            .observing
        )
        let verdict = feed(observer, from: PatternRules.observeAudibleMs - 200, count: frames(400)) { t in
            makeSample(t)
        }
        XCTAssertEqual(verdict, .chosen(.landscape))
        // Later frames of another character do not change it.
        XCTAssertEqual(
            feed(observer, from: PatternRules.observeAudibleMs + 400, count: frames(9000)) { t in
                makeSample(t, bpm: 80, confidence: 0.1, energy: 0.01)
            },
            verdict
        )
    }

    func testObserverSilentFramesDoNotCount() {
        let observer = PatternObserver(seed: "a/b")
        // 5 s of silence (with values that would read as another class), then sound.
        XCTAssertEqual(
            feed(observer, from: 0, count: frames(5000)) { t in
                makeSample(t, bpm: 80, energy: 0.01, silence: true)
            },
            .observing
        )
        XCTAssertEqual(
            feed(observer, from: 5000, count: frames(PatternRules.observeAudibleMs - 100)) { t in makeSample(t) },
            .observing
        )
        XCTAssertEqual(
            feed(observer, from: 5000 + PatternRules.observeAudibleMs - 100, count: frames(200)) { t in
                makeSample(t)
            },
            .chosen(.landscape)
        )
    }

    func testObserverGivesUpAfterLimit() {
        let observer = PatternObserver(seed: "a/b")
        // Sound one frame in three: about a third of the time is heard.
        var verdict = observer.push(makeSample(0))
        for i in 1...frames(PatternRules.observeLimitMs) + 5 {
            verdict = observer.push(makeSample(Double(i) * frameMs, silence: i % 3 != 0))
        }
        // Rewritten for BRIEF25 (Expo c6539cd): the verdict carries the
        // seed's pick from the last row instead of leaving the song on `bars`.
        XCTAssertEqual(verdict, .gaveUp(fallbackPattern(seed: "a/b")))
        XCTAssertNotEqual(verdict, .gaveUp(.bars))
        // It stays, whatever is heard after.
        XCTAssertEqual(
            feed(observer, from: PatternRules.observeLimitMs + 1000, count: frames(9000)) { t in makeSample(t) },
            verdict
        )
        // The same seed gives up to the same key; the key is the seed's alone.
        let again = PatternObserver(seed: "a/b")
        var second = again.push(makeSample(0, bpm: 80, confidence: 0.1))
        for i in 1...frames(PatternRules.observeLimitMs) + 5 {
            second = again.push(makeSample(Double(i) * frameMs, bpm: 80, confidence: 0.1, silence: i % 3 != 0))
        }
        XCTAssertEqual(second, verdict)
    }

    func testObserverInASilentRoomGivesUpToTheFallback() {
        let observer = PatternObserver(seed: "架空の人/架空の歌")
        var verdict = observer.push(makeSample(0, silence: true))
        for i in 1..<frames(PatternRules.observeLimitMs) {
            verdict = observer.push(makeSample(Double(i) * frameMs, silence: true))
            XCTAssertEqual(verdict, .observing)
        }
        verdict = observer.push(makeSample(PatternRules.observeLimitMs, silence: true))
        XCTAssertEqual(verdict, .gaveUp(fallbackPattern(seed: "架空の人/架空の歌")))
    }

    func testObserverHitchCountsAtMostFrameMax() {
        let observer = PatternObserver(seed: "a/b")
        observer.push(makeSample(0))
        // One frame 9 s later: without the cap this alone would fill the window.
        XCTAssertEqual(observer.push(makeSample(9000)), .observing)
    }

    func testObserverSameStreamSamePattern() {
        func run() -> PatternVerdict {
            let observer = PatternObserver(seed: "架空の組/夜の別歌")
            var verdict = observer.push(makeSample(0, bpm: 110, confidence: 0.4, low: 0.15, high: 0.45))
            for i in 1..<frames(PatternRules.observeAudibleMs) + 10 {
                verdict = observer.push(makeSample(
                    Double(i) * frameMs,
                    bpm: 110 + Double(i % 3),
                    confidence: 0.4,
                    energy: 0.05 + Double(i % 7) / 100,
                    low: 0.15,
                    high: 0.45
                ))
            }
            return verdict
        }
        let first = run()
        if case .chosen = first {
            // expected
        } else {
            XCTFail("expected a chosen verdict, got \(first)")
        }
        XCTAssertEqual(run(), first)
    }
}
