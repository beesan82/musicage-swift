import Foundation
import XCTest
@testable import MusicageCore

// Port of the Expo test src/visualizer/__tests__/platePresence.test.ts
// (build 15b, Expo b537212): the nameplate's stronger look (design spec
// §9.6, 2026-12-05). Every drawn pattern has a `plate` look that is darker,
// thicker and (at the foot) taller than its standard one, and still inside
// the nameplate's own caps.
// Unverified: this VM has no Swift toolchain; these run first on Codemagic.

final class PlatePresenceTests: XCTestCase {
    /// The smallest and a common current iPhone screen, in points (as discipline.test).
    private let screens: [(width: Double, height: Double)] = [(375, 667), (390, 844)]
    private let frameMs: Double = 1000.0 / 60.0
    private let landArea = VizArea(left: 24, right: 366, top: 75, bottom: 605)

    // MARK: the nameplate's caps

    func testTheSpecsNumbersAndTheStandardCapsUntouched() {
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

    func testLightBudgetJudgesTheSteadyLightByThePresenceFlashCapsTheSame() {
        let screen = 390.0 * 844.0
        let steady: (Double) -> VisualizerBudget = { per255 in
            VisualizerBudget(steadyInk: (screen * per255) / 255, flashArea: 0, flashInk: 0)
        }
        XCTAssertFalse(lightBudgetOf(steady(5), screenWidth: 390, screenHeight: 844).ok)
        XCTAssertFalse(lightBudgetOf(steady(5), screenWidth: 390, screenHeight: 844, presence: .standard).ok)
        XCTAssertTrue(lightBudgetOf(steady(5), screenWidth: 390, screenHeight: 844, presence: .plate).ok)
        XCTAssertFalse(lightBudgetOf(steady(6.5), screenWidth: 390, screenHeight: 844, presence: .plate).ok)
        // A flash over the caps fails on the nameplate too.
        let flash = VisualizerBudget(steadyInk: 0, flashArea: screen * 0.01, flashInk: (screen * 2.5) / 255)
        XCTAssertFalse(lightBudgetOf(flash, screenWidth: 390, screenHeight: 844, presence: .plate).ok)
        XCTAssertFalse(lightBudgetOf(
            VisualizerBudget(steadyInk: 0, flashArea: screen * 0.11, flashInk: 1),
            screenWidth: 390, screenHeight: 844, presence: .plate
        ).ok)
    }

    func testEveryRegisteredPatternsNameplateLookKeepsWithinTheNameplatesCaps() {
        let entries = PatternRegistry.renderers
        XCTAssertGreaterThanOrEqual(entries.count, 5)
        for screen in screens {
            for (key, renderer) in entries {
                let light = lightBudgetOf(
                    renderer.plateBudget, screenWidth: screen.width, screenHeight: screen.height, presence: .plate
                )
                let at = "\(key.rawValue) on \(screen.width)×\(screen.height)"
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
            if renderer.budget.flashArea == 0 {
                XCTAssertEqual(renderer.plateBudget.flashArea, 0, key.rawValue)
            }
        }
    }

    func testTheRegistrysNameplateBudgetsAreThePatternsOwn() {
        XCTAssertEqual(PatternRegistry.renderers[.bars]?.plateBudget, meterBudget(.bars, .plate))
        XCTAssertEqual(PatternRegistry.renderers[.barsBold]?.plateBudget, meterBudget(.barsBold, .plate))
        // The Expo test passes `undefined` for the row width (its default, 430 in both).
        XCTAssertEqual(PatternRegistry.renderers[.wave]?.plateBudget, waveBudget(430, .plate))
        XCTAssertEqual(PatternRegistry.renderers[.ripple]?.plateBudget, rippleBudget(.plate))
        XCTAssertEqual(PatternRegistry.renderers[.landscape]?.plateBudget, landscapeBudget(430, 932, .plate))
    }

    // MARK: the band meter on the nameplate (`bars`, `bars-bold`)

    func testTheStandardMeterLookIsTheRowAsItAlwaysWas() {
        for variant in MeterVariant.allCases {
            XCTAssertEqual(meterLook(variant), MeterLook(
                maxHeight: MeterConstants.maxHeight,
                ruleWidth: MeterConstants.ruleWidth,
                peakHeight: MeterConstants.peakHeight,
                opacity: MeterConstants.opacity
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

    func testBarsBoldOnTheNameplateKeepsItsRulesAt2pxWithATallerTick() {
        XCTAssertEqual(meterLook(.barsBold, .plate), MeterLook(maxHeight: 56, ruleWidth: 2, peakHeight: 3, opacity: 0.85))
        // 48 rules of 4 px would pass the nameplate's steady cap on the smallest screen.
        let wide = Double(MeterConstants.boldRuleCount) * MeterConstants.plateRuleWidth
            * MeterConstants.plateMaxHeight * VizDiscipline.plateFootOpacityMax
        XCTAssertGreaterThan((255 * wide) / (375 * 667), VizDiscipline.plateSteadyLightMax255)
    }

    func testTheTravelIs1point6TimesTheStandardRows() {
        let standard = MeterConstants.maxHeight - MeterConstants.baseHeight
        let plate = MeterConstants.plateMaxHeight - MeterConstants.baseHeight
        XCTAssertEqual(standard, 33)
        XCTAssertEqual(plate, 53)
        XCTAssertGreaterThan(plate / standard, 1.5)
    }

    func testARuleInTheTallerBand() {
        let band = MeterConstants.plateMaxHeight
        XCTAssertEqual(meterRuleHeight(value: 0, shape: 1, maxHeight: band), MeterConstants.baseHeight)
        XCTAssertEqual(meterRuleHeight(value: 1, shape: 1, maxHeight: band), band)
        XCTAssertEqual(meterRuleHeight(value: 0.5, shape: 1, maxHeight: band), MeterConstants.baseHeight + 53.0 / 2, accuracy: 1e-9)
        for broken in [Double.nan, Double.infinity, -Double.infinity, 7, -3] as [Double] {
            let h = meterRuleHeight(value: broken, shape: 1, maxHeight: band)
            XCTAssertGreaterThanOrEqual(h, MeterConstants.baseHeight)
            XCTAssertLessThanOrEqual(h, band)
        }
        // Without a height it is the standard row's, as before.
        XCTAssertEqual(meterRuleHeight(value: 1, shape: 1), MeterConstants.maxHeight)
    }

    func testTheWiderRulesStillSpanTheRowEdgeToEdge() {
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
            x + width - MeterConstants.ruleWidth,
            accuracy: 1e-9
        )
    }

    func testAPeakTickInTheTallerBandSitsJustOverItsReachAndNeverAboveTheBand() {
        let baseline = 600.0
        let top: (Double) -> Double = { peak in
            meterPeakTop(
                peak: peak, baseline: baseline,
                maxHeight: MeterConstants.plateMaxHeight, peakHeight: MeterConstants.platePeakHeight
            )
        }
        XCTAssertEqual(
            top(0),
            baseline - MeterConstants.baseHeight - MeterConstants.peakGap - MeterConstants.platePeakHeight
        )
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

    func testTheMotionDisciplineHoldsInTheTallerBand() {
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
        let shimmer = (seen.max()! - seen.min()!) * travel
        XCTAssertLessThan(shimmer, 4)
    }

    func testTheMeterBudgetsOnTheNameplate() {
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

    // MARK: `wave` on the nameplate

    func testTheStandardWaveLookIsTheWaveAsItWas() {
        let look = waveLook()
        XCTAssertEqual(look.bandHeight, MeterConstants.maxHeight)
        XCTAssertEqual(look.span, WaveConstants.span)
        XCTAssertEqual(look.lines, WaveConstants.lines)
        XCTAssertEqual(waveLook(.standard), look)
    }

    func testTheNameplatesWaveLook() {
        let look = waveLook(.plate)
        XCTAssertEqual(look.bandHeight, MeterConstants.plateMaxHeight)
        XCTAssertEqual(look.span, 52)
        XCTAssertGreaterThan(look.span, WaveConstants.span)
        XCTAssertEqual(look.lines, WaveConstants.plateLines)
        XCTAssertEqual(look.lines.count, WaveConstants.lines.count)
        for (i, line) in look.lines.enumerated() {
            let standard = WaveConstants.lines[i]
            XCTAssertEqual(line.lag, standard.lag)
            XCTAssertEqual(line.scale, standard.scale)
            XCTAssertGreaterThan(line.width, standard.width)
            XCTAssertGreaterThan(line.opacity, standard.opacity)
            XCTAssertLessThanOrEqual(line.opacity, VizDiscipline.plateFootOpacityMax)
        }
        XCTAssertEqual(look.lines.first?.opacity, VizDiscipline.plateFootOpacityMax)
    }

    func testThePointsReachTheNameplatesTravelAndNeverLeaveItsBand() {
        let row = VizRow(x: 24, width: 342, baseline: 605)
        var history = waveEmptyHistory()
        for _ in 0..<(WaveConstants.samples + 1) { history = wavePush(history, level: 1) }
        let look = waveLook(.plate)
        let plate = wavePoints(history, row: row, lag: 0, scale: 1, span: look.span)
        let standard = wavePoints(history, row: row, lag: 0, scale: 1)
        XCTAssertEqual(plate.count, standard.count)
        guard let plateLast = plate.last, let standardLast = standard.last else { return XCTFail("no points") }
        XCTAssertGreaterThanOrEqual(plate.map(\.y).min()!, row.baseline - look.bandHeight)
        XCTAssertLessThanOrEqual(plate.map(\.y).max()!, row.baseline)
        // Full level: the line stands `span` over its base.
        XCTAssertEqual(plateLast.y, row.baseline - 3 - look.span, accuracy: 1e-9)
        XCTAssertEqual(standardLast.y, row.baseline - 3 - WaveConstants.span, accuracy: 1e-9)
        // The x positions do not depend on the look.
        XCTAssertEqual(plate.map(\.x), standard.map(\.x))
    }

    func testTheSlopeCapScalesWithTheTravel() {
        let history = wavePush(waveEmptyHistory(), level: 1)
        let points = wavePoints(history, row: VizRow(x: 0, width: 342, baseline: 100), lag: 0, scale: 1, span: waveLook(.plate).span)
        XCTAssertGreaterThanOrEqual(points.count, 2)
        guard points.count >= 2 else { return }
        let rise = abs(points[points.count - 1].y - points[points.count - 2].y)
        XCTAssertEqual(rise, WaveConstants.slopeMax * 52, accuracy: 1e-9)
    }

    // MARK: `ripple` on the nameplate

    func testTheStandardRippleLookIsTheRippleAsItWas() {
        let look = rippleLook()
        XCTAssertEqual(look.stroke, RippleConstants.stroke)
        XCTAssertEqual(look.opacity, RippleConstants.opacity)
        XCTAssertEqual(look.stillOpacity, RippleConstants.stillOpacity)
    }

    func testTheNameplatesRippleLook() {
        let look = rippleLook(.plate)
        XCTAssertEqual(look.stroke, 2)
        XCTAssertEqual(look.opacity, VizDiscipline.plateBackOpacityMax)
        XCTAssertEqual(look.stillOpacity, 0.3)
        XCTAssertGreaterThan(look.stroke, RippleConstants.stroke)
        XCTAssertGreaterThan(look.stillOpacity, RippleConstants.stillOpacity)
        XCTAssertLessThanOrEqual(look.stillOpacity, VizDiscipline.plateBackOpacityMax)
    }

    func testARingFadesFromTheLooksOpacityToNothingOverItsLife() {
        let max = rippleLook(.plate).opacity
        XCTAssertEqual(rippleOpacity(ageMs: 0, max: max), max)
        XCTAssertEqual(rippleOpacity(ageMs: RippleConstants.lifeMs / 2, max: max), max / 2, accuracy: 1e-9)
        XCTAssertEqual(rippleOpacity(ageMs: RippleConstants.lifeMs, max: max), 0)
        XCTAssertEqual(rippleOpacity(ageMs: -1, max: max), 0)
        XCTAssertEqual(rippleFlashOpacity(ageMs: 0, max: max), max)
        XCTAssertEqual(rippleFlashOpacity(ageMs: RippleConstants.flashMs, max: max), 0)
        for a in stride(from: 0.0, through: RippleConstants.lifeMs, by: 50.0) {
            XCTAssertLessThanOrEqual(rippleOpacity(ageMs: a, max: max), VizDiscipline.plateBackOpacityMax)
            XCTAssertLessThanOrEqual(rippleFlashOpacity(ageMs: a, max: max), VizDiscipline.plateBackOpacityMax)
        }
        // Without a maximum they are the standard ring's, as before.
        XCTAssertEqual(rippleOpacity(ageMs: 0), RippleConstants.opacity)
        XCTAssertEqual(rippleFlashOpacity(ageMs: 0), RippleConstants.opacity)
    }

    // MARK: `landscape` on the nameplate

    func testTheStandardLandscapeLookIsTheLandAsItWas() {
        let look = landscapeLook()
        XCTAssertEqual(look.stroke, LandscapeConstants.stroke)
        XCTAssertEqual(look.contourOpacityMax, LandscapeConstants.contourOpacityMax)
        XCTAssertEqual(landscapeLook(.standard), look)
    }

    func testTheNameplatesLandscapeLook() {
        let standard = landscapeLook()
        let plate = landscapeLook(.plate)
        XCTAssertEqual(plate.stroke, 2)
        XCTAssertEqual(plate.contourOpacityMax, VizDiscipline.plateBackOpacityMax)
        XCTAssertGreaterThan(plate.contourOpacityMin, standard.contourOpacityMin)
        XCTAssertGreaterThan(plate.rayOpacity, standard.rayOpacity)
        XCTAssertGreaterThan(plate.horizonOpacity, standard.horizonOpacity)
        for o in [plate.contourOpacityMin, plate.contourOpacityMax, plate.rayOpacity, plate.horizonOpacity] {
            XCTAssertLessThanOrEqual(o, VizDiscipline.plateBackOpacityMax)
        }
        // The far lines stay fainter than the near ones (depth).
        XCTAssertLessThan(plate.contourOpacityMin, plate.contourOpacityMax)
        XCTAssertLessThan(plate.rayOpacity, plate.contourOpacityMax)
    }

    func testANameplateContourLiesWhereTheStandardOneDoesDarkerAndInTheArea() {
        let look = landscapeLook(.plate)
        for depth in [0, 0.25, 0.5, 0.9, 1] {
            let standard = landscapeContour(depth: depth, area: landArea)
            let plate = landscapeContour(
                depth: depth, area: landArea, stroke: look.stroke,
                opacityMin: look.contourOpacityMin, opacityMax: look.contourOpacityMax
            )
            XCTAssertEqual(plate.x, standard.x)
            XCTAssertEqual(plate.width, standard.width)
            XCTAssertGreaterThan(plate.opacity, standard.opacity)
            XCTAssertLessThanOrEqual(plate.opacity, VizDiscipline.plateBackOpacityMax)
            XCTAssertLessThanOrEqual(plate.y + look.stroke, landArea.bottom + 1e-9)
        }
        XCTAssertEqual(
            landscapeContour(
                depth: 1, area: landArea, stroke: look.stroke,
                opacityMin: look.contourOpacityMin, opacityMax: look.contourOpacityMax
            ).opacity,
            VizDiscipline.plateBackOpacityMax,
            accuracy: 1e-9
        )
    }
}
