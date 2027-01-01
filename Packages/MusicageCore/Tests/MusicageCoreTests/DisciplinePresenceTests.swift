import Foundation
import XCTest
@testable import MusicageCore

// The cases of the Expo test src/visualizer/__tests__/discipline.test.ts
// (build 15b) that DisciplineTests (VisualizerTests.swift) does not carry
// yet: the 15a mapping's saturation, the band meter's target at VIZ_GAIN,
// and the caps checked over every registered renderer (PatternRegistry).
// Unverified: this VM has no Swift toolchain; these run first on Codemagic.

final class DisciplinePresenceTests: XCTestCase {
    /// The smallest and a common current iPhone screen, in points.
    private let screens: [(width: Double, height: Double)] = [(375, 667), (390, 844)]

    func testThe15aMappingWasAlreadyFullNineDbOverSilence() {
        // From 'ordinary music moves through the travel instead of pinning the top'.
        XCTAssertGreaterThan(earLevelFromDb(-62.8) * (1.15 / 0.45), 0.999)
    }

    func testTheBandMeterHeadsForTheSameReadingAtVizGainByDefault() {
        for band in [0, 0.2, 0.4, 0.55, 0.7, 0.9] {
            XCTAssertEqual(meterTarget(band: band, silence: 0), vizReading(band: band, gain: VizDiscipline.gain), accuracy: 1e-9)
        }
        // Silence still wins over any gain.
        XCTAssertEqual(meterTarget(band: 0.6, silence: 1), 0)
    }

    func testEveryRegisteredPatternKeepsWithinTheCapsOnBothScreens() {
        let entries = PatternRegistry.renderers
        // Build 15b step 2: seven of the eight are drawn, so seven are checked.
        XCTAssertGreaterThanOrEqual(entries.count, 7)
        for screen in screens {
            for (key, renderer) in entries {
                let light = lightBudgetOf(renderer.budget, screenWidth: screen.width, screenHeight: screen.height)
                let at = "\(key.rawValue) on \(screen.width)×\(screen.height)"
                XCTAssertLessThanOrEqual(light.steady255, VizDiscipline.steadyLightMax255, at)
                XCTAssertLessThanOrEqual(light.flash255, VizDiscipline.flashLightMax255, at)
                XCTAssertLessThanOrEqual(light.flashFraction, VizDiscipline.flashAreaMaxFraction, at)
                XCTAssertTrue(light.ok, at)
            }
        }
    }

    // BRIEF23: `rain`'s falling dots are a beat flash too (Expo: "only
    // `bars-bold`, `rain`, `ripple` and `stipple` have a separate beat
    // flash"); the lantern has none.
    // BRIEF25: `stipple` is registered and its swell's light is a flash.
    func testOnlyBarsBoldRainRippleAndStippleFlash() {
        let flashing = PatternRegistry.renderers
            .filter { $0.value.budget.flashArea > 0 || $0.value.budget.flashInk > 0 }
            .map { $0.key.rawValue }
            .sorted()
        XCTAssertEqual(flashing, ["bars-bold", "rain", "ripple", "stipple"])
        XCTAssertEqual(PatternRegistry.renderers.count, VisualizerKey.allCases.count)
        for (key, renderer) in PatternRegistry.renderers {
            // The nameplate lights the same elements only (§9.6).
            XCTAssertEqual(renderer.plateBudget.flashArea > 0, renderer.budget.flashArea > 0, key.rawValue)
        }
    }
}
