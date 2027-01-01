import Foundation
import XCTest
@testable import MusicageCore

// The nameplate's stronger band meter (Expo b537212, design spec §9.6,
// 2026-12-05): the cases of src/visualizer/__tests__/platePresence.test.ts
// ("the nameplate's caps", "the band meter on the nameplate") and of
// src/typesetting/__tests__/bandMeter.test.ts ("on the nameplate's taller
// band the same drop stands further clear") not yet in BandMeterTests /
// NameplateTests / VisualizerTests, and the meter the nameplate stage draws
// through PatternRunner. Unverified: this VM has no Swift toolchain; these
// run first on Codemagic.

final class NameplateMeterTests: XCTestCase {
    private let frameMs: Double = 1000.0 / 60.0
    /// The smallest and a common current iPhone screen, in points.
    private let screens: [(width: Double, height: Double)] = [(375, 667), (390, 844)]

    private func steady(_ per255: Double, screen: Double) -> VisualizerBudget {
        VisualizerBudget(steadyInk: (screen * per255) / 255, flashArea: 0, flashInk: 0)
    }

    // MARK: - The nameplate's caps

    func testTheSpecsNumbersFoot085Back06Steady6AndTheStandardCapsUntouched() {
        XCTAssertEqual(VizDiscipline.plateFootOpacityMax, 0.85)
        XCTAssertEqual(VizDiscipline.plateBackOpacityMax, 0.6)
        XCTAssertEqual(VizDiscipline.plateSteadyLightMax255, 6)
        XCTAssertEqual(VizDiscipline.footOpacityMax, 0.7)
        XCTAssertEqual(VizDiscipline.backOpacityMax, 0.45)
        XCTAssertEqual(VizDiscipline.steadyLightMax255, 3)
        XCTAssertEqual(steadyLightMax(), 3)
        XCTAssertEqual(steadyLightMax(.standard), 3)
        XCTAssertEqual(steadyLightMax(.plate), 6)
    }

    func testStrongerThanTheStandardCapsAndStillNotASolidInk() {
        XCTAssertGreaterThan(VizDiscipline.plateFootOpacityMax, VizDiscipline.footOpacityMax)
        XCTAssertGreaterThan(VizDiscipline.plateBackOpacityMax, VizDiscipline.backOpacityMax)
        XCTAssertLessThan(VizDiscipline.plateFootOpacityMax, 1)
        // A back pattern passes behind the title: it keeps well under the title's ink.
        XCTAssertLessThanOrEqual(VizDiscipline.plateBackOpacityMax, 0.6)
    }

    func testLightBudgetOfJudgesTheSteadyLightByThePresenceTheFlashCapsAreTheSame() {
        let screen = 390.0 * 844.0
        XCTAssertFalse(lightBudgetOf(steady(5, screen: screen), screenWidth: 390, screenHeight: 844).ok)
        XCTAssertFalse(lightBudgetOf(steady(5, screen: screen), screenWidth: 390, screenHeight: 844, presence: .standard).ok)
        XCTAssertTrue(lightBudgetOf(steady(5, screen: screen), screenWidth: 390, screenHeight: 844, presence: .plate).ok)
        XCTAssertFalse(lightBudgetOf(steady(6.5, screen: screen), screenWidth: 390, screenHeight: 844, presence: .plate).ok)
        // A flash over the caps fails on the nameplate too.
        let flash = VisualizerBudget(steadyInk: 0, flashArea: screen * 0.01, flashInk: (screen * 2.5) / 255)
        XCTAssertFalse(lightBudgetOf(flash, screenWidth: 390, screenHeight: 844, presence: .plate).ok)
        XCTAssertFalse(lightBudgetOf(
            VisualizerBudget(steadyInk: 0, flashArea: screen * 0.11, flashInk: 1),
            screenWidth: 390, screenHeight: 844, presence: .plate
        ).ok)
    }

    func testEveryRegisteredPatternsNameplateLookKeepsWithinTheNameplatesCapsOnBothScreens() {
        XCTAssertGreaterThanOrEqual(PatternRegistry.renderers.count, 5)
        for screen in screens {
            for (key, renderer) in PatternRegistry.renderers {
                let light = lightBudgetOf(
                    renderer.plateBudget, screenWidth: screen.width, screenHeight: screen.height, presence: .plate
                )
                let at = "\(key.rawValue) on \(screen.width)x\(screen.height)"
                XCTAssertLessThanOrEqual(light.steady255, VizDiscipline.plateSteadyLightMax255, at)
                XCTAssertLessThanOrEqual(light.flash255, VizDiscipline.flashLightMax255, at)
                XCTAssertLessThanOrEqual(light.flashFraction, VizDiscipline.flashAreaMaxFraction, at)
                XCTAssertTrue(light.ok, at)
            }
        }
    }

    func testEveryRegisteredPatternIsReallyStrongerOnTheNameplate() {
        for (key, renderer) in PatternRegistry.renderers {
            XCTAssertGreaterThan(renderer.plateBudget.steadyInk, renderer.budget.steadyInk * 1.5, key.rawValue)
            // A pattern that does not flash on other stages does not start to on the nameplate.
            if renderer.budget.flashArea == 0 { XCTAssertEqual(renderer.plateBudget.flashArea, 0, key.rawValue) }
        }
    }

    func testTheRegistrysNameplateBudgetsAreThePatternsOwn() {
        let r = PatternRegistry.renderers
        XCTAssertEqual(r[.bars]?.plateBudget, meterBudget(.bars, .plate))
        XCTAssertEqual(r[.barsBold]?.plateBudget, meterBudget(.barsBold, .plate))
        XCTAssertEqual(r[.wave]?.plateBudget, waveBudget(430, .plate))
        XCTAssertEqual(r[.ripple]?.plateBudget, rippleBudget(.plate))
        XCTAssertEqual(r[.landscape]?.plateBudget, landscapeBudget(430, 932, .plate))
        XCTAssertEqual(r[.ring]?.plateBudget, ringBudget(430, 932, .plate))
        XCTAssertEqual(r[.tatewaku]?.plateBudget, tatewakuBudget(430, 932, .plate))
    }

    // MARK: - The band meter on the nameplate (`bars`, `bars-bold`)

    func testTheStandardLookIsTheRowAsItAlwaysWas() {
        for variant in MeterVariant.allCases {
            XCTAssertEqual(meterLook(variant), MeterLook(
                maxHeight: MeterConstants.maxHeight, ruleWidth: MeterConstants.ruleWidth,
                peakHeight: MeterConstants.peakHeight, opacity: MeterConstants.opacity
            ))
            XCTAssertEqual(meterLook(variant, .standard), meterLook(variant))
        }
        XCTAssertEqual(footBandHeight(), MeterConstants.maxHeight)
        XCTAssertEqual(footBandHeight(.standard), 36)
    }

    func testBarsOnTheNameplateDarkerThickerTaller() {
        XCTAssertEqual(meterLook(.bars, .plate), MeterLook(maxHeight: 56, ruleWidth: 4, peakHeight: 3, opacity: 0.85))
        XCTAssertEqual(MeterConstants.plateMaxHeight, 56)
        XCTAssertEqual(MeterConstants.plateRuleWidth, 4)
        XCTAssertEqual(MeterConstants.platePeakHeight, 3)
        XCTAssertEqual(footBandHeight(.plate), 56)
    }

    func testBarsBoldOnTheNameplateTheSameBandAndInkIts48RulesStill2pxATallerTick() {
        XCTAssertEqual(meterLook(.barsBold, .plate), MeterLook(maxHeight: 56, ruleWidth: 2, peakHeight: 3, opacity: 0.85))
        // 48 rules of 4 px would pass the nameplate's steady cap on the smallest screen.
        let wide = Double(MeterConstants.boldRuleCount) * MeterConstants.plateRuleWidth
            * MeterConstants.plateMaxHeight * VizDiscipline.plateFootOpacityMax
        XCTAssertGreaterThan((255 * wide) / (375 * 667), VizDiscipline.plateSteadyLightMax255)
    }

    func testTheTravelIs1Point6TimesTheStandardRows() {
        let standard = MeterConstants.maxHeight - MeterConstants.baseHeight
        let plate = MeterConstants.plateMaxHeight - MeterConstants.baseHeight
        XCTAssertEqual(standard, 33)
        XCTAssertEqual(plate, 53)
        XCTAssertGreaterThan(plate / standard, 1.5)
    }

    func testARuleInTheTallerBandTheSameBaseInSilenceTheBandsHeightAtFullReachClamped() {
        let h = MeterConstants.plateMaxHeight
        XCTAssertEqual(meterRuleHeight(value: 0, shape: 1, maxHeight: h), MeterConstants.baseHeight)
        XCTAssertEqual(meterRuleHeight(value: 1, shape: 1, maxHeight: h), h)
        XCTAssertEqual(meterRuleHeight(value: 0.5, shape: 1, maxHeight: h), MeterConstants.baseHeight + 53.0 / 2, accuracy: 1e-9)
        for broken in [Double.nan, Double.infinity, -Double.infinity, 7, -3] as [Double] {
            let v = meterRuleHeight(value: broken, shape: 1, maxHeight: h)
            XCTAssertGreaterThanOrEqual(v, MeterConstants.baseHeight)
            XCTAssertLessThanOrEqual(v, h)
        }
        // Without a height it is the standard row's, as before.
        XCTAssertEqual(meterRuleHeight(value: 1, shape: 1), MeterConstants.maxHeight)
    }

    func testTheWiderRulesStillSpanTheRowEdgeToEdgeNonePastItsRightEdge() {
        let x = 24.0
        let width = 342.0
        let count = MeterConstants.ruleCount
        let w = MeterConstants.plateRuleWidth
        XCTAssertEqual(meterRuleX(index: 0, count: count, x: x, width: width, ruleWidth: w), x)
        XCTAssertEqual(meterRuleX(index: count - 1, count: count, x: x, width: width, ruleWidth: w) + w, x + width, accuracy: 1e-9)
        // The gap between two 4 px rules stays wider than a rule: a row of rules, not a block.
        let pitch = meterRuleX(index: 1, count: count, x: x, width: width, ruleWidth: w) - x
        XCTAssertGreaterThan(pitch - w, w)
        // Without a width it is the standard rule's, as before.
        XCTAssertEqual(
            meterRuleX(index: count - 1, count: count, x: x, width: width),
            x + width - MeterConstants.ruleWidth, accuracy: 1e-9
        )
    }

    func testAPeakTickInTheTallerBandSitsJustOverItsReachAndNeverAboveTheBand() {
        let baseline = 600.0
        let top: (Double) -> Double = {
            meterPeakTop(peak: $0, baseline: baseline, maxHeight: MeterConstants.plateMaxHeight, peakHeight: MeterConstants.platePeakHeight)
        }
        XCTAssertEqual(top(0), baseline - MeterConstants.baseHeight - MeterConstants.peakGap - MeterConstants.platePeakHeight)
        XCTAssertEqual(
            top(0.5),
            baseline - (MeterConstants.baseHeight + 53.0 / 2) - MeterConstants.peakGap - MeterConstants.platePeakHeight,
            accuracy: 1e-9
        )
        XCTAssertEqual(top(1), baseline - MeterConstants.plateMaxHeight)
        for broken in [Double.nan, .infinity, 9] {
            XCTAssertGreaterThanOrEqual(top(broken), baseline - MeterConstants.plateMaxHeight)
        }
    }

    func testTheMotionDisciplineHoldsInTheTallerBandUnder7pxAFrameAStrobeUnder4px() {
        let travel = MeterConstants.plateMaxHeight - MeterConstants.baseHeight
        // One 60 fps frame of a full-travel change.
        let step = travel * meterFollow(current: 0, target: 1, dtMs: frameMs)
        XCTAssertEqual(step, 53 * (1 - exp(-frameMs / MeterConstants.tauMs)), accuracy: 1e-9)
        XCTAssertLessThan(step, 7)
        // A strobing reading (full, nothing, full … each frame), once it has settled.
        var value = 0.0
        var seen: [Double] = []
        for i in 0..<600 {
            value = meterFollow(current: value, target: i % 2 == 0 ? 1 : 0, dtMs: frameMs)
            if i >= 500 { seen.append(value) }
        }
        let shimmer = ((seen.max() ?? 0) - (seen.min() ?? 0)) * travel
        XCTAssertLessThan(shimmer, 4)
    }

    func testTheBudgetsBarsNeverFlashesBarsBoldFlashesOnlyItsLowSideTicks() {
        let bars = meterBudget(.bars, .plate)
        XCTAssertEqual(bars.steadyInk, Double(MeterConstants.ruleCount) * 4 * 56 * 0.85, accuracy: 1e-9)
        XCTAssertEqual(bars.flashArea, 0)
        XCTAssertEqual(bars.flashInk, 0)
        let bold = meterBudget(.barsBold, .plate)
        XCTAssertGreaterThan(bold.flashArea, 0)
        XCTAssertLessThan(bold.flashArea / (375 * 667), 0.001)
        // The standard budgets are what they were.
        XCTAssertEqual(meterBudget(.bars).steadyInk, Double(MeterConstants.ruleCount) * 2 * 36 * 0.7, accuracy: 1e-6)
        XCTAssertEqual(meterBudget(.bars, .standard), meterBudget(.bars))
    }

    // bandMeter.test.ts, "told from `bars`, in numbers".
    func testOnTheNameplatesTallerBandTheSameDropStandsFurtherClear() {
        // A band falling by 9 dB (0.3 of the 30 dB travel).
        let plate = meterPeakClearance(
            from: 0.6, to: 0.3, holdMs: MeterConstants.peakHoldMs,
            travelPx: MeterConstants.plateMaxHeight - MeterConstants.baseHeight
        )
        XCTAssertGreaterThan(plate.maxGapPx, 14)
        XCTAssertGreaterThan(plate.visibleMs, meterPeakClearance(from: 0.6, to: 0.3).visibleMs)
    }

    // MARK: - What the nameplate stage draws (StageVisualizer on `nameplate`)

    func testTheNameplatesMeterIsDrawnAtThePlateLookInTheTallerRoom() throws {
        // Before the song's pattern is chosen, the nameplate draws `bars`,
        // at the `plate` presence, on the nameplate's meter row.
        let plan = planStageVisualizer(stage: .nameplate, songPattern: nil, drawable: PatternRegistry.isDrawable)
        XCTAssertEqual(plan.key, .bars)
        XCTAssertEqual(plan.presence, .plate)
        let meter = MeterRow(x: 24, width: 342, baseline: 605, maxHeight: MeterConstants.plateMaxHeight)
        let geometry = VizGeometry(
            row: VizRow(x: meter.x, width: meter.width, baseline: meter.baseline),
            area: VizArea(left: 24, right: 366, top: 75, bottom: 605),
            focus: UvPoint(x: 0.5, y: 0.4), viewportWidth: 390, viewportHeight: 844
        )
        var runner = PatternRunner()
        let loud = VizFrameInput(low: 1, mid: 1, high: 1, energy: 0.5, silence: 0)
        for _ in 0..<120 {
            runner.step([plan.key], input: loud, geometry: geometry, dtMs: frameMs, reducedMotion: false)
        }
        let drawing = runner.drawing(plan.key, geometry: geometry, presence: plan.presence, reducedMotion: false)
        XCTAssertEqual(drawing.marks.count, MeterConstants.ruleCount)
        var tallest = 0.0
        for mark in drawing.marks {
            guard case let .rect(box) = mark.shape else { return XCTFail("a rule is a rect") }
            XCTAssertEqual(mark.opacity, VizDiscipline.plateFootOpacityMax)
            XCTAssertEqual(box.width, MeterConstants.plateRuleWidth)
            XCTAssertLessThanOrEqual(box.height, meter.maxHeight + 1e-9)
            XCTAssertEqual(box.y + box.height, meter.baseline, accuracy: 1e-9)
            tallest = max(tallest, box.height)
        }
        // Loud, the rules reach past the standard row's 36 px.
        XCTAssertGreaterThan(tallest, MeterConstants.maxHeight)

        // A `stipple` song stands in as `bars-bold` there, at the same look,
        // on a registry without `stipple` (rewritten for BRIEF25: the real
        // one draws it now).
        let standIn = planStageVisualizer(
            stage: .nameplate, songPattern: .stipple,
            drawable: { $0 != .stipple && PatternRegistry.isDrawable($0) }
        )
        XCTAssertEqual(standIn.key, .barsBold)
        let bold = runner.drawing(standIn.key, geometry: geometry, presence: standIn.presence, reducedMotion: false)
        let peak = try XCTUnwrap(bold.mark("peak-0"))
        guard case let .rect(tick) = peak.shape else { return XCTFail("a tick is a rect") }
        XCTAssertEqual(tick.height, MeterConstants.platePeakHeight)
        XCTAssertEqual(peak.opacity, VizDiscipline.plateFootOpacityMax)
    }
}
