import Foundation
import XCTest
@testable import MusicageCore

// Ports of src/audio/earLevel.ts's contract and the Expo tests
// src/visualizer/__tests__/patterns.test.ts and discipline.test.ts.
// Unverified: this VM has no Swift toolchain; these run first on Codemagic.

final class EarLevelTests: XCTestCase {
    func testFloorAndCeiling() {
        XCTAssertEqual(EarLevelConstants.floorDb, -72)
        XCTAssertEqual(EarLevelConstants.ceilingDb, -12)
        XCTAssertEqual(earLevelDb(0), -.infinity)
        XCTAssertEqual(earLevelDb(-0.2), -.infinity)
        XCTAssertEqual(earLevelDb(Double.nan), -.infinity)
        XCTAssertEqual(earLevelDb(.infinity), .infinity)
        XCTAssertEqual(earLevelDb(1), -12, accuracy: 1e-9)
        XCTAssertEqual(earLevelDb(0.5), -57, accuracy: 1e-9)
    }

    func testFromDb() {
        XCTAssertEqual(earLevelFromDb(-72), 0)
        XCTAssertEqual(earLevelFromDb(-90), 0)
        XCTAssertEqual(earLevelFromDb(.nan), 0)
        XCTAssertEqual(earLevelFromDb(-12), 1)
        XCTAssertEqual(earLevelFromDb(0), 1)
        XCTAssertEqual(earLevelFromDb(-42), sqrt(0.5), accuracy: 1e-12)
        // Round trip inside the range.
        for db in [-70.0, -52.0, -30.0, -13.0] {
            XCTAssertEqual(earLevelDb(earLevelFromDb(db)), db, accuracy: 1e-9)
        }
    }
}

final class PatternsTests: XCTestCase {
    private let allDrawable: (VisualizerKey) -> Bool = { _ in true }

    func testEightKeysBarsFirstFootAndBack() {
        // Rewritten for build 15b step 2 (Expo 35e31dd): `tatewaku` stands
        // where `curtain` stood.
        XCTAssertEqual(
            VisualizerKey.allCases.map(\.rawValue),
            ["bars", "bars-bold", "wave", "ripple", "rain", "lantern", "stipple", "tatewaku", "ring", "landscape"]
        )
        XCTAssertEqual(VisualizerPatterns.defaultPattern, .bars)
        XCTAssertEqual(VisualizerKey.allCases.filter { $0.place == .foot }, [.bars, .barsBold, .wave])
        XCTAssertEqual(VisualizerKey.tatewaku.place, .back)
        // BRIEF23: `rain` and `lantern` after `ripple`, as in VISUALIZER_KEYS.
        XCTAssertEqual(VisualizerKey.rain.place, .back)
        XCTAssertEqual(VisualizerKey.lantern.place, .back)
    }

    func testIsVisualizerKey() {
        for key in VisualizerKey.allCases {
            XCTAssertTrue(VisualizerKey.isVisualizerKey(key.rawValue))
        }
        for value in ["", "mandala", "BARS"] {
            XCTAssertFalse(VisualizerKey.isVisualizerKey(value))
        }
        XCTAssertFalse(VisualizerKey.isVisualizerKey(nil))
        // `curtain` was shelved (build 15b step 2): no key any more, so a
        // stored one is dropped.
        XCTAssertFalse(VisualizerKey.isVisualizerKey("curtain"))
    }

    func testClockAlwaysBars() {
        let songs: [VisualizerKey?] = [nil] + VisualizerKey.allCases.map { $0 as VisualizerKey? }
        for song in songs {
            XCTAssertEqual(stagePatternKey(stage: .clock, songPattern: song), .bars)
        }
    }

    func testNameplateAndSyncedUseSongPattern() {
        for stage in [VisualizerStage.nameplate, .synced, .interlude] {
            XCTAssertEqual(stagePatternKey(stage: stage, songPattern: nil), .bars)
            for key in VisualizerKey.allCases {
                XCTAssertEqual(stagePatternKey(stage: stage, songPattern: key), key)
            }
        }
    }

    func testSheetAlwaysBarsBoldFoot() {
        let songs: [VisualizerKey?] = [nil] + VisualizerKey.allCases.map { $0 as VisualizerKey? }
        for song in songs {
            XCTAssertEqual(stagePatternKey(stage: .sheet, songPattern: song), .barsBold)
            XCTAssertEqual(planStageVisualizer(stage: .sheet, songPattern: song, drawable: allDrawable).place, .foot)
        }
    }

    func testSyncedBackPatternDimmedAndClearingLine() {
        for key in VisualizerKey.allCases {
            let plan = planStageVisualizer(stage: .synced, songPattern: key, drawable: allDrawable)
            if key.place == .back {
                XCTAssertEqual(plan.key, key)
                XCTAssertEqual(plan.place, .back)
                XCTAssertEqual(plan.opacityScale, 0.6)
                XCTAssertTrue(plan.clearsLine)
            } else {
                XCTAssertEqual(plan.key, key)
                XCTAssertEqual(plan.place, .foot)
                XCTAssertEqual(plan.opacityScale, 1)
                XCTAssertFalse(plan.clearsLine)
            }
        }
    }

    func testElsewhereOwnOpacity() {
        for stage in [VisualizerStage.clock, .nameplate, .sheet] {
            for key in VisualizerKey.allCases {
                let plan = planStageVisualizer(stage: stage, songPattern: key, drawable: allDrawable)
                XCTAssertEqual(plan.opacityScale, 1)
                XCTAssertFalse(plan.clearsLine)
            }
        }
    }

    func testUndrawablePatternFallsBackToBarsKeepingRequest() {
        let onlyBars: (VisualizerKey) -> Bool = { $0 == .bars }
        let plan = planStageVisualizer(stage: .nameplate, songPattern: .landscape, drawable: onlyBars)
        XCTAssertEqual(plan.requested, .landscape)
        XCTAssertEqual(plan.key, .bars)
        XCTAssertEqual(plan.place, .foot)
        XCTAssertEqual(plan.opacityScale, 1)
        XCTAssertFalse(plan.clearsLine)
        for stage in VisualizerStage.allCases {
            for key in VisualizerKey.allCases {
                XCTAssertEqual(planStageVisualizer(stage: stage, songPattern: key, drawable: onlyBars).key, .bars)
            }
        }
    }

    // MARK: the registry (15a: bars, bars-bold; 15b: wave, ripple, landscape, then ring, tatewaku)

    func testEveryPatternHasARenderer() {
        // Rewritten for BRIEF25 (Expo c6539cd): `stipple` is drawn too, so
        // no key falls back any more.
        for key in VisualizerKey.allCases {
            XCTAssertTrue(PatternRegistry.isDrawable(key))
            XCTAssertEqual(PatternRegistry.rendererKey(key), key)
        }
        XCTAssertEqual(Set(PatternRegistry.renderers.keys), Set(VisualizerKey.allCases))
        XCTAssertEqual(PatternRegistry.renderers[.stipple]?.budget, stippleBudget())
        XCTAssertEqual(PatternRegistry.renderers[.stipple]?.plateBudget, stippleBudget(.plate))
    }

    func testWithTheRealRegistryWhatEachStageDrawsToday() {
        let drawn: (VisualizerStage, VisualizerKey?) -> VisualizerKey = { stage, song in
            planStageVisualizer(stage: stage, songPattern: song, drawable: PatternRegistry.isDrawable).key
        }
        XCTAssertEqual(drawn(.clock, .barsBold), .bars)
        XCTAssertEqual(drawn(.clock, .landscape), .bars)
        XCTAssertEqual(drawn(.nameplate, .barsBold), .barsBold)
        XCTAssertEqual(drawn(.nameplate, .ripple), .ripple)
        XCTAssertEqual(drawn(.nameplate, .tatewaku), .tatewaku)
        XCTAssertEqual(drawn(.nameplate, .ring), .ring)
        XCTAssertEqual(drawn(.sheet, .ripple), .barsBold)
        XCTAssertEqual(drawn(.sheet, .ring), .barsBold)
        XCTAssertEqual(drawn(.synced, .landscape), .landscape)
        XCTAssertEqual(drawn(.synced, .wave), .wave)
        XCTAssertEqual(drawn(.synced, .ring), .ring)
        XCTAssertEqual(drawn(.synced, .tatewaku), .tatewaku)
        // BRIEF25: `stipple` draws as itself on the synced stage, between
        // its lines and on the nameplate (it was `bars` / `bars-bold`).
        XCTAssertEqual(drawn(.synced, .stipple), .stipple)
        XCTAssertEqual(drawn(.interlude, .stipple), .stipple)
        XCTAssertEqual(drawn(.nameplate, .stipple), .stipple)
        XCTAssertEqual(drawn(.sheet, .stipple), .barsBold)
        XCTAssertEqual(drawn(.clock, .stipple), .bars)
        XCTAssertEqual(drawn(.synced, nil), .bars)
        XCTAssertEqual(drawn(.interlude, .ripple), .ripple)
        XCTAssertEqual(drawn(.interlude, .tatewaku), .tatewaku)
        // BRIEF23: both draw as themselves wherever the song's pattern shows.
        for key in [VisualizerKey.rain, .lantern] {
            XCTAssertEqual(drawn(.nameplate, key), key)
            XCTAssertEqual(drawn(.synced, key), key)
            XCTAssertEqual(drawn(.interlude, key), key)
            XCTAssertEqual(drawn(.sheet, key), .barsBold)
            XCTAssertEqual(drawn(.clock, key), .bars)
            XCTAssertFalse(interludeShowsClock(songPattern: key, drawable: PatternRegistry.isDrawable))
        }
    }

    // MARK: the nameplate's stronger stage (design spec §9.6, Expo b537212)

    private func only(_ keys: [VisualizerKey]) -> (VisualizerKey) -> Bool {
        { keys.contains($0) }
    }

    func testTheNameplateDrawsAtThePlatePresenceEveryOtherStageAtStandard() {
        let songs: [VisualizerKey?] = [nil] + VisualizerKey.allCases.map { $0 as VisualizerKey? }
        for stage in VisualizerStage.allCases {
            for song in songs {
                let expected: VisualizerPresence = stage == .nameplate ? .plate : .standard
                XCTAssertEqual(planStageVisualizer(stage: stage, songPattern: song, drawable: allDrawable).presence, expected)
                XCTAssertEqual(planStageVisualizer(stage: stage, songPattern: song, drawable: PatternRegistry.isDrawable).presence, expected)
            }
        }
    }

    func testTheStandInLeftIsStippleToBarsBold() {
        XCTAssertEqual(VisualizerPatterns.nameplateStandIn, [.stipple: .barsBold])
        for (key, standIn) in VisualizerPatterns.nameplateStandIn {
            XCTAssertNotEqual(standIn, key)
            XCTAssertNotEqual(standIn, VisualizerPatterns.defaultPattern)
            // A stand-in is not itself stood in for (no chains).
            XCTAssertNil(VisualizerPatterns.nameplateStandIn[standIn])
        }
    }

    // From here the registries are ones without `stipple` (BRIEF25: the
    // real one draws it; the stand-in is a provision, as in Expo).
    func testOnTheNameplateAPatternWithoutARendererIsDrawnAsItsStandIn() {
        let today = only([.bars, .barsBold, .wave, .ripple, .tatewaku, .ring, .landscape])
        let plan = planStageVisualizer(stage: .nameplate, songPattern: .stipple, drawable: today)
        XCTAssertEqual(plan.requested, .stipple)
        XCTAssertEqual(plan.key, .barsBold)
        XCTAssertEqual(plan.place, .foot)
        // Not dimmed, nothing cut away, like any pattern there.
        XCTAssertEqual(plan.opacityScale, 1)
        XCTAssertFalse(plan.clearsLine)
    }

    func testAPatternWithItsOwnRendererIsDrawnAsItself() {
        for key in VisualizerKey.allCases {
            XCTAssertEqual(planStageVisualizer(stage: .nameplate, songPattern: key, drawable: allDrawable).key, key)
        }
        XCTAssertEqual(planStageVisualizer(stage: .nameplate, songPattern: .stipple, drawable: only([.bars, .barsBold, .stipple])).key, .stipple)
        // `ring` and `tatewaku` have no stand-in any more.
        XCTAssertEqual(planStageVisualizer(stage: .nameplate, songPattern: .ring, drawable: only([.bars, .ripple])).key, .bars)
        XCTAssertEqual(planStageVisualizer(stage: .nameplate, songPattern: .tatewaku, drawable: only([.bars, .wave])).key, .bars)
    }

    func testAStandInWithoutARendererEitherFallsBackToBars() {
        XCTAssertEqual(planStageVisualizer(stage: .nameplate, songPattern: .stipple, drawable: only([.bars])).key, .bars)
        XCTAssertEqual(planStageVisualizer(stage: .nameplate, songPattern: .stipple, drawable: only([.bars, .ripple])).key, .bars)
    }

    func testTheOtherStagesKeepThePlainFallback() {
        let today = only([.bars, .barsBold, .wave, .ripple, .tatewaku, .ring, .landscape])
        for stage in [VisualizerStage.synced, .interlude] {
            XCTAssertEqual(planStageVisualizer(stage: stage, songPattern: .stipple, drawable: today).key, .bars)
        }
        XCTAssertTrue(interludeShowsClock(songPattern: .stipple, drawable: today))
    }

    // Rewritten for BRIEF25: ten of ten, each as itself (`stipple` was
    // `bars-bold` there).
    func testWithTodaysRegistryEveryPatternShowsOnTheNameplateAsItself() {
        let drawn = VisualizerKey.allCases.map {
            planStageVisualizer(stage: .nameplate, songPattern: $0, drawable: PatternRegistry.isDrawable).key
        }
        XCTAssertEqual(drawn, VisualizerKey.allCases)
        XCTAssertEqual(drawn.filter { $0 == .bars }.count, 1)
    }

    // MARK: the synced song between its lines (§9.4 decision 5, Expo da8a87c)

    func testBetweenLinesTheSongsPatternStays() {
        XCTAssertEqual(stagePatternKey(stage: .interlude, songPattern: nil), .bars)
        for key in VisualizerKey.allCases {
            XCTAssertEqual(stagePatternKey(stage: .interlude, songPattern: key), key)
        }
    }

    func testBetweenLinesABackPatternKeepsTheSyncedDimmingAndCutOut() {
        for key in VisualizerKey.allCases {
            let plan = planStageVisualizer(stage: .interlude, songPattern: key, drawable: allDrawable)
            XCTAssertEqual(plan.key, key)
            if key.place == .back {
                XCTAssertEqual(plan.place, .back)
                XCTAssertEqual(plan.opacityScale, 0.6)
                XCTAssertTrue(plan.clearsLine)
            } else {
                XCTAssertEqual(plan.place, .foot)
                XCTAssertEqual(plan.opacityScale, 1)
                XCTAssertFalse(plan.clearsLine)
            }
        }
    }

    func testTheClockFillsTheEmptyPrintAreaUnderAFootPatternOnly() {
        XCTAssertTrue(interludeShowsClock(songPattern: nil, drawable: allDrawable))
        XCTAssertTrue(interludeShowsClock(songPattern: .bars, drawable: allDrawable))
        XCTAssertTrue(interludeShowsClock(songPattern: .barsBold, drawable: allDrawable))
        XCTAssertTrue(interludeShowsClock(songPattern: .wave, drawable: allDrawable))
        for key in [VisualizerKey.ripple, .rain, .lantern, .stipple, .tatewaku, .ring, .landscape] {
            XCTAssertFalse(interludeShowsClock(songPattern: key, drawable: allDrawable))
        }
        // A back pattern not drawn yet is drawn as `bars`, a foot pattern:
        // the clock shows.
        XCTAssertTrue(interludeShowsClock(songPattern: .stipple, drawable: { $0 == .bars }))
        XCTAssertFalse(interludeShowsClock(songPattern: .ring, drawable: PatternRegistry.isDrawable))
        XCTAssertFalse(interludeShowsClock(songPattern: .tatewaku, drawable: PatternRegistry.isDrawable))
        // BRIEF25: drawn as itself, `stipple` keeps the print area too.
        XCTAssertFalse(interludeShowsClock(songPattern: .stipple, drawable: PatternRegistry.isDrawable))
    }

    func testLineClearance() {
        XCTAssertEqual(
            lineClearance(VizBox(x: 100, y: 200, width: 50, height: 80)),
            VizBox(x: 84, y: 184, width: 82, height: 112)
        )
        let c = lineClearance(VizBox(x: 100, y: 200, width: 50, height: 80))
        XCTAssertFalse(clearOfLine(c, x: 120, y: 240))
        XCTAssertFalse(clearOfLine(c, x: 90, y: 190)) // within the 16 px margin
        XCTAssertTrue(clearOfLine(c, x: 83, y: 240))
        XCTAssertTrue(clearOfLine(c, x: 120, y: 297))
        XCTAssertTrue(clearOfLine(nil, x: 120, y: 240))
    }

    func testCrossfadeIn() {
        XCTAssertEqual(VisualizerPatterns.crossfadeMs, 1200)
        XCTAssertEqual(crossfadeIn(0), 0)
        XCTAssertEqual(crossfadeIn(-50), 0)
        XCTAssertEqual(crossfadeIn(600), 0.5, accuracy: 1e-9)
        XCTAssertEqual(crossfadeIn(1200), 1)
        XCTAssertEqual(crossfadeIn(5000), 1)
        XCTAssertEqual(crossfadeIn(.nan), 0)
    }
}

final class DisciplineTests: XCTestCase {
    private func at(_ db: Double) -> Double { vizReading(band: earLevelFromDb(db)) }

    func testGainMapping() {
        XCTAssertEqual(VizDiscipline.gain, 1.15)
        XCTAssertEqual(VizDiscipline.floorDb, -68)
        XCTAssertEqual(VizDiscipline.spanDb, 30)
        XCTAssertEqual(vizGainScale(VizDiscipline.gain), 1)
        XCTAssertEqual(at(-68), 0, accuracy: 1e-9)
        XCTAssertEqual(at(-53), 0.5, accuracy: 1e-9)
        XCTAssertEqual(at(-38), 1, accuracy: 1e-9)
        XCTAssertEqual(at(-50) - at(-60), 10.0 / 30.0, accuracy: 1e-9)
    }

    func testSilenceStaysAtBase() {
        XCTAssertEqual(vizReading(band: BeatConstants.silenceRms), 0)
        XCTAssertEqual(at(-70), 0)
        XCTAssertLessThan(earLevelDb(BeatConstants.silenceRms), VizDiscipline.floorDb)
    }

    func testOrdinaryMusicMovesThroughTravel() {
        XCTAssertGreaterThan(at(-62), 0.1)
        XCTAssertLessThan(at(-62), 0.3)
        XCTAssertGreaterThan(at(-50), 0.5)
        XCTAssertLessThan(at(-50), 0.7)
        XCTAssertLessThan(at(-42), 1)
        XCTAssertEqual(at(-46) - at(-54), 8.0 / 30.0, accuracy: 1e-9)
    }

    func testSlopeAgainstOldMeter() {
        let old = earLevelFromDb(-49.5) - earLevelFromDb(-50.5)
        let now = at(-49.5) - at(-50.5)
        XCTAssertGreaterThan(now / old, 2.2)
        XCTAssertLessThan(now / old, 2.7)
    }

    func testAnotherGainScalesSlope() {
        XCTAssertEqual(vizReading(band: earLevelFromDb(-53), gain: VizDiscipline.gain / 2), 0.25, accuracy: 1e-9)
        XCTAssertEqual(vizReading(band: earLevelFromDb(-53), gain: VizDiscipline.gain * 2), 1)
    }

    func testBrokenReadingsAndGains() {
        XCTAssertEqual(vizReading(band: 0.9), 1)
        XCTAssertEqual(vizReading(band: 7), 1)
        XCTAssertEqual(vizReading(band: 0), 0)
        XCTAssertEqual(vizReading(band: -0.2), 0)
        XCTAssertEqual(vizReading(band: .nan), 0)
        XCTAssertEqual(vizReading(band: .infinity), 1)
        XCTAssertEqual(vizReading(band: -.infinity), 0)
        XCTAssertEqual(vizReading(band: 0.2, gain: .nan), 0)
        XCTAssertEqual(vizReading(band: 0.2, gain: 0), 0)
        XCTAssertEqual(vizReading(band: 0.2, gain: -1), 0)
    }

    func testCaps() {
        XCTAssertEqual(VizDiscipline.footOpacityMax, 0.7)
        XCTAssertEqual(VizDiscipline.backOpacityMax, 0.45)
        XCTAssertEqual(VizDiscipline.steadyLightMax255, 3)
        XCTAssertEqual(VizDiscipline.flashLightMax255, 2)
        XCTAssertEqual(VizDiscipline.flashAreaMaxFraction, 0.1)
    }

    func testMeterBudgetsWithinCapsOnBothScreens() {
        for (width, height) in [(375.0, 667.0), (390.0, 844.0)] {
            for variant in MeterVariant.allCases {
                let light = lightBudgetOf(meterBudget(variant), screenWidth: width, screenHeight: height)
                XCTAssertLessThanOrEqual(light.steady255, VizDiscipline.steadyLightMax255)
                XCTAssertLessThanOrEqual(light.flash255, VizDiscipline.flashLightMax255)
                XCTAssertLessThanOrEqual(light.flashFraction, VizDiscipline.flashAreaMaxFraction)
                XCTAssertTrue(light.ok)
            }
        }
    }

    func testBarsNeverFlashesBoldFlashesASliver() {
        let bars = meterBudget(.bars)
        XCTAssertEqual(bars.flashArea, 0)
        XCTAssertEqual(bars.flashInk, 0)
        let bold = meterBudget(.barsBold)
        XCTAssertGreaterThan(bold.flashArea, 0)
        XCTAssertLessThan(bold.flashArea / (375 * 667), 0.001)
    }

    func testBudgetCatchesALitScreen() {
        let screen = 390.0 * 844.0
        XCTAssertFalse(lightBudgetOf(
            VisualizerBudget(steadyInk: 0, flashArea: screen, flashInk: screen * 0.1),
            screenWidth: 390, screenHeight: 844
        ).ok)
        XCTAssertFalse(lightBudgetOf(
            VisualizerBudget(steadyInk: screen * 0.05, flashArea: 0, flashInk: 0),
            screenWidth: 390, screenHeight: 844
        ).ok)
        // A flash over 10% of the screen fails even when it is faint.
        XCTAssertFalse(lightBudgetOf(
            VisualizerBudget(steadyInk: 0, flashArea: screen * 0.11, flashInk: 1),
            screenWidth: 390, screenHeight: 844
        ).ok)
    }

    func testBarsBudgetIsTheOldMeters() {
        XCTAssertEqual(
            meterBudget(.bars).steadyInk,
            Double(MeterConstants.ruleCount) * 2 * 36 * 0.7,
            accuracy: 1e-6
        )
    }
}
