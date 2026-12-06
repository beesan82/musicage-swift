import Foundation
import XCTest
@testable import MusicageCore

// Port of the Expo test src/visualizer/patterns/__tests__/ripple.test.ts
// (build 15b): `ripple` 波紋 (design spec §9.1, back pattern).
// Unverified: this VM has no Swift toolchain; these run first on Codemagic.

private let rippleLoud = earLevelFromDb(-38)
private let rippleQuietBand = earLevelFromDb(-66)
private let rippleArea = VizArea(left: 24, right: 366, top: 75, bottom: 640)
private let rippleViewportWidth: Double = 390
private let rippleViewportHeight: Double = 844

private struct RippleDriven {
    var clock: Double
    var rings: [Double]
    var born: [Double]
}

/// A ripple driven frame by frame, the way RipplePattern does, with onsets
/// at the given times.
private func rippleDrive(
    _ onsets: [Double], _ untilMs: Double, low: Double? = nil, silence: Double? = nil, energy: Double? = nil
) -> RippleDriven {
    var clock = 0.0
    var rings = emptyRings()
    var seen = 0.0
    var lastKick = 0.0
    var onset = 0.0
    var born: [Double] = []
    var t = 16.0
    while t <= untilMs {
        for o in onsets where o <= t && o > onset { onset = o }
        let f = rippleFrame(
            clock: clock, rings: rings, onsetSeenAtMs: seen, lastKickAtMs: lastKick,
            onsetAtMs: onset, low: low ?? rippleLoud, silence: silence ?? 0, gain: VizDiscipline.gain, dtMs: 16
        )
        seen = f.onsetSeenAtMs
        lastKick = f.lastKickAtMs
        if !f.settled {
            clock = f.clock
            if f.kick {
                rings = rippleBirth(
                    rings, now: f.clock, cx: 195, cy: 400,
                    speed: rippleSpeed(energy: energy ?? rippleLoud, silence: silence ?? 0, gain: VizDiscipline.gain)
                )
                born.append(t)
            }
        }
        t += 16
    }
    return RippleDriven(clock: clock, rings: rings, born: born)
}

private func rippleAliveCount(_ rings: [Double], _ now: Double) -> Int {
    (0..<RippleConstants.maxRings).filter { rippleAlive(rings, slot: $0, now: now) }.count
}

final class RippleTests: XCTestCase {
    func testARingLives1600msAtMostFourNeverAboveTheBackCap() {
        XCTAssertEqual(RippleConstants.lifeMs, 1600)
        XCTAssertEqual(RippleConstants.maxRings, 4)
        XCTAssertLessThanOrEqual(RippleConstants.opacity, VizDiscipline.backOpacityMax)
        XCTAssertEqual(emptyRings().count, RippleConstants.maxRings * RippleConstants.fields)
    }

    func testARingSpreadsAndFadesLinearlyToNothing() {
        XCTAssertEqual(rippleRadius(ageMs: 0, speed: 100), RippleConstants.r0)
        XCTAssertEqual(rippleRadius(ageMs: 1000, speed: 100), RippleConstants.r0 + 100, accuracy: 1e-9)
        XCTAssertEqual(rippleOpacity(ageMs: 0), RippleConstants.opacity)
        XCTAssertEqual(rippleOpacity(ageMs: 800), RippleConstants.opacity / 2, accuracy: 1e-9)
        XCTAssertEqual(rippleOpacity(ageMs: RippleConstants.lifeMs), 0)
        XCTAssertEqual(rippleOpacity(ageMs: -5), 0)
        // It stops growing at the end of its life, and a broken speed is no speed.
        XCTAssertEqual(rippleRadius(ageMs: 99_999, speed: 100), rippleRadius(ageMs: RippleConstants.lifeMs, speed: 100))
        XCTAssertEqual(rippleRadius(ageMs: 500, speed: .nan), RippleConstants.r0)
        XCTAssertEqual(rippleRadius(ageMs: 500, speed: 9999), rippleRadius(ageMs: 500, speed: RippleConstants.speedMax))
    }

    func testHowFastItSpreadsFollowsTheEnergyWhenItIsBorn() {
        let g = VizDiscipline.gain
        XCTAssertEqual(rippleSpeed(energy: 0, silence: 0, gain: g), RippleConstants.speedMin)
        XCTAssertEqual(rippleSpeed(energy: rippleLoud, silence: 0, gain: g), RippleConstants.speedMax, accuracy: 1e-9)
        let mid = rippleSpeed(energy: earLevelFromDb(-53), silence: 0, gain: g)
        XCTAssertGreaterThan(mid, RippleConstants.speedMin)
        XCTAssertLessThan(mid, RippleConstants.speedMax)
    }

    func testAKickBearsOneRingAtTheGivenCentreWithItsSpeedFixed() {
        let rings = rippleBirth(emptyRings(), now: 100, cx: 195, cy: 400, speed: 90)
        XCTAssertEqual(Array(rings[0..<4]), [100, 195, 400, 90])
        XCTAssertEqual(rippleAliveCount(rings, 100), 1)
        XCTAssertEqual(rippleYoungest(rings, now: 100), 0)
    }

    func testAFifthRingTakesTheOldestRingsSlotFourStay() {
        var rings = emptyRings()
        for (i, t) in [0.0, 200, 400, 600].enumerated() {
            rings = rippleBirth(rings, now: t, cx: Double(i), cy: Double(i), speed: 100)
        }
        XCTAssertEqual(rippleAliveCount(rings, 700), 4)
        rings = rippleBirth(rings, now: 800, cx: 9, cy: 9, speed: 100)
        XCTAssertEqual(rippleAliveCount(rings, 800), 4)
        XCTAssertEqual(Array(rings[0..<4]), [800, 9, 9, 100])
        XCTAssertEqual(rippleYoungest(rings, now: 800), 0)
    }

    func testAnExpiredRingFreesItsSlot() {
        var rings = rippleBirth(emptyRings(), now: 0, cx: 1, cy: 1, speed: 100)
        XCTAssertTrue(rippleAnyAlive(rings, now: RippleConstants.lifeMs - 1))
        XCTAssertFalse(rippleAnyAlive(rings, now: RippleConstants.lifeMs))
        rings = rippleBirth(rings, now: 2000, cx: 2, cy: 2, speed: 100)
        XCTAssertEqual(Array(rings[0..<4]), [2000, 2, 2, 100])
    }

    func testDrivenByOnsetsOneRingPerKickNoneWithinRefractoryNoneForSoftLow() {
        let r = rippleDrive([200, 260, 700], 900)
        XCTAssertEqual(r.born.count, 2)
        if r.born.count == 2 {
            XCTAssertGreaterThanOrEqual(r.born[1] - r.born[0], VizFollow.kickRefractoryMs)
        }
        XCTAssertEqual(rippleDrive([200, 700], 900, low: rippleQuietBand).born.count, 0)
    }

    func testInSilenceNoRingIsBornTheAliveOnesRunOutThenNothingMoves() {
        XCTAssertEqual(rippleDrive([200, 700], 900, silence: 1).born.count, 0)
        let playing = rippleDrive([200], 400)
        XCTAssertEqual(rippleAliveCount(playing.rings, playing.clock), 1)
        // Silence from here on: the clock runs the ring out, then stops.
        var clock = playing.clock
        let rings = playing.rings
        var frames = 0
        while true {
            let f = rippleFrame(
                clock: clock, rings: rings, onsetSeenAtMs: 200, lastKickAtMs: 200,
                onsetAtMs: 200, low: rippleLoud, silence: 1, gain: VizDiscipline.gain, dtMs: 16
            )
            if f.settled { break }
            clock = f.clock
            frames += 1
            XCTAssertLessThan(frames, 200)
            if frames >= 200 { break }
        }
        XCTAssertEqual(rippleAliveCount(rings, clock), 0)
        let still = rippleFrame(
            clock: clock, rings: rings, onsetSeenAtMs: 200, lastKickAtMs: 200,
            onsetAtMs: 200, low: rippleLoud, silence: 1, gain: VizDiscipline.gain, dtMs: 16
        )
        XCTAssertEqual(still.clock, clock)
        XCTAssertFalse(still.kick)
        XCTAssertTrue(still.settled)
    }

    func testALateFrameNeverJumpsARingMoreThan50ms() {
        let rings = rippleBirth(emptyRings(), now: 0, cx: 0, cy: 0, speed: 100)
        let late = rippleFrame(
            clock: 0, rings: rings, onsetSeenAtMs: 0, lastKickAtMs: 0,
            onsetAtMs: 0, low: 0, silence: 0, gain: VizDiscipline.gain, dtMs: 5000
        )
        XCTAssertEqual(late.clock, 50)
    }

    func testTheFlashIsGoneWithinFlashMsAndSmall() {
        XCTAssertEqual(rippleFlashOpacity(ageMs: 0), RippleConstants.opacity)
        XCTAssertLessThan(rippleFlashOpacity(ageMs: 250), 0.13 * RippleConstants.opacity)
        XCTAssertEqual(rippleFlashOpacity(ageMs: RippleConstants.flashMs), 0)
        XCTAssertLessThan(rippleRadius(ageMs: RippleConstants.flashMs, speed: RippleConstants.speedMax), 60)
    }

    func testTheRingIsBornAtTheLampsCentreKeptInsideThePrintArea() {
        XCTAssertEqual(
            rippleCentre(
                focus: UvPoint(x: 0.5, y: 0.5), viewportWidth: rippleViewportWidth,
                viewportHeight: rippleViewportHeight, area: rippleArea
            ),
            VizPoint(x: 195, y: 422)
        )
        XCTAssertEqual(
            rippleCentre(
                focus: UvPoint(x: -1, y: 2), viewportWidth: rippleViewportWidth,
                viewportHeight: rippleViewportHeight, area: rippleArea
            ),
            VizPoint(x: rippleArea.left, y: rippleArea.bottom)
        )
        XCTAssertEqual(
            rippleCentre(
                focus: UvPoint(x: .nan, y: 0.5), viewportWidth: rippleViewportWidth,
                viewportHeight: rippleViewportHeight, area: nil
            ),
            VizPoint(x: 195, y: 422)
        )
    }

    func testWorstCaseKeepsWithinTheCapsFlashFarUnderTenPercent() {
        let budget = rippleBudget()
        for (w, h) in [(375.0, 667.0), (390.0, 844.0), (430.0, 932.0)] {
            let light = lightBudgetOf(budget, screenWidth: w, screenHeight: h)
            XCTAssertTrue(light.ok, "\(w)×\(h)")
            XCTAssertLessThan(light.flashFraction, 0.01)
        }
        // Not below what four rings at their brightest actually ink.
        var peak = 0.0
        var a = 0.0
        while a < RippleConstants.lifeMs {
            peak = max(peak, 2 * Double.pi * rippleRadius(ageMs: a, speed: RippleConstants.speedMax) * rippleOpacity(ageMs: a))
            a += 1
        }
        XCTAssertGreaterThanOrEqual(budget.steadyInk, peak * Double(RippleConstants.maxRings) * 0.999)
    }
}
