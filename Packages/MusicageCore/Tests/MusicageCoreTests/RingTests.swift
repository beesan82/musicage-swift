import Foundation
import XCTest
@testable import MusicageCore

// Port of the Expo test src/visualizer/patterns/__tests__/ring.test.ts
// (build 15b step 2). The build 15d-3 cases (a surge's reach, the kime
// breath) are not ported: Ring.swift has no reach or kime input.
// Unverified: this VM has no Swift toolchain; these run first on Codemagic.
//
// Jest's toBeCloseTo(v, n) passes when |diff| < 10^-n / 2; the accuracies
// below are those bounds.

private let ringLoud = earLevelFromDb(-38)
private let ringAreas: [VizArea] = [
    VizArea(left: 24, right: 351, top: 75, bottom: 510),
    VizArea(left: 24, right: 366, top: 75, bottom: 605),
    VizArea(left: 24, right: 406, top: 80, bottom: 690),
]
private let ringArea = ringAreas[1]
private let ringCX = (ringArea.left + ringArea.right) / 2
private let ringCY = (ringArea.top + ringArea.bottom) / 2
private let ringStart = RingState(low: 0, mid: 0, high: 0, breath: 0, onsetSeenAtMs: 0)

private struct RingRun {
    var state: RingState
    var settled: Bool
}

/// Runs `ms` of frames of `dtMs` with one input.
private func ringRun(_ ms: Double, _ input: RingInput, from: RingState = ringStart, dtMs: Double = 16) -> RingRun {
    var s = from
    var settled = false
    var t = dtMs
    while t <= ms {
        let f = ringFrame(s, input, dtMs: dtMs)
        settled = f.settled
        s = f.state
        t += dtMs
    }
    return RingRun(state: s, settled: settled)
}

private struct RingRule {
    var right: Double
    var left: Double
    var rightIn: VizPoint
    var leftIn: VizPoint
}

/// The rules of a point list: [inner, outer] for the right one and its
/// mirror, per rule of a side.
private func ringRules(_ points: [VizPoint]) -> [RingRule] {
    var out: [RingRule] = []
    var i = 0
    while i + 3 < points.count {
        let ri = points[i], ro = points[i + 1], li = points[i + 2], lo = points[i + 3]
        out.append(RingRule(
            right: hypot(ro.x - ri.x, ro.y - ri.y),
            left: hypot(lo.x - li.x, lo.y - li.y),
            rightIn: ri,
            leftIn: li
        ))
        i += 4
    }
    return out
}

final class RingTests: XCTestCase {
    func testSixtyFourRulesOnACircleMirrored() {
        XCTAssertEqual(RingConstants.rules, 64)
        let points = ringPoints(low: 0.7, mid: 0.4, high: 0.2, breath: 0, area: ringArea)
        XCTAssertEqual(points.count, RingConstants.rules * 2)
        let size = ringSize(ringArea)
        XCTAssertEqual(size, ringArea.right - ringArea.left)
        var i = 0
        while i + 3 < points.count {
            let ri = points[i], ro = points[i + 1], li = points[i + 2], lo = points[i + 3]
            // Mirrored about the vertical through the centre.
            XCTAssertEqual(li.x, 2 * ringCX - ri.x, accuracy: 5e-10)
            XCTAssertEqual(lo.x, 2 * ringCX - ro.x, accuracy: 5e-10)
            XCTAssertEqual(li.y, ri.y)
            XCTAssertEqual(lo.y, ro.y)
            // The inner end is on the circle, the rule points outward, and no rule lies on the axis.
            XCTAssertEqual(hypot(ri.x - ringCX, ri.y - ringCY), RingConstants.radius * size, accuracy: 5e-7)
            XCTAssertGreaterThan(hypot(ro.x - ringCX, ro.y - ringCY), hypot(ri.x - ringCX, ri.y - ringCY))
            XCTAssertGreaterThan(ri.x, ringCX)
            i += 4
        }
    }

    func testFootIsLowTopIsHighSidesAreMid() {
        let half = Double(RingConstants.rules / 2)
        XCTAssertEqual(ringBandAt(0, low: 0.9, mid: 0.5, high: 0.1), 0.9, accuracy: 5e-10)
        XCTAssertEqual(ringBandAt(half - 1, low: 0.9, mid: 0.5, high: 0.1), 0.1, accuracy: 5e-10)
        XCTAssertEqual(ringBandAt((half - 1) / 2, low: 0.9, mid: 0.5, high: 0.1), 0.5, accuracy: 5e-10)
        // Only the low band sounds: the rules at the foot are long, those at the top stay at the base.
        let low = ringRules(ringPoints(low: 1, mid: 0, high: 0, breath: 0, area: ringArea))
        XCTAssertGreaterThan(low[0].rightIn.y, ringCY)
        XCTAssertLessThan(low[low.count - 1].rightIn.y, ringCY)
        XCTAssertGreaterThan(low[0].right, 20)
        XCTAssertEqual(low[low.count - 1].right, RingConstants.base, accuracy: 5e-7)
        // Only the high band: the other way round.
        let high = ringRules(ringPoints(low: 0, mid: 0, high: 1, breath: 0, area: ringArea))
        XCTAssertEqual(high[0].right, RingConstants.base, accuracy: 5e-7)
        XCTAssertGreaterThan(high[high.count - 1].right, 20)
        for r in low + high {
            XCTAssertEqual(r.left, r.right, accuracy: 5e-10)
        }
    }

    func testRuleLengthFollowsBandFromBaseToReachClamped() {
        let size = 342.0
        XCTAssertEqual(ringRuleLength(band: 0, shape: 1, size: size), RingConstants.base)
        XCTAssertEqual(ringRuleLength(band: 1, shape: 1, size: size), RingConstants.reach * size, accuracy: 5e-10)
        XCTAssertEqual(
            ringRuleLength(band: 0.5, shape: 1, size: size),
            RingConstants.base + (RingConstants.reach * size - RingConstants.base) / 2,
            accuracy: 5e-10
        )
        XCTAssertLessThan(ringRuleLength(band: 1, shape: 0.8, size: size), ringRuleLength(band: 1, shape: 1, size: size))
        let brokens: [Double] = [.nan, .infinity, -.infinity, 7, -3]
        for broken in brokens {
            for length in [
                ringRuleLength(band: broken, shape: 1, size: size),
                ringRuleLength(band: 1, shape: broken, size: size),
                ringRuleLength(band: broken, shape: broken, size: size),
            ] {
                XCTAssertGreaterThanOrEqual(length, RingConstants.base)
                XCTAssertLessThanOrEqual(length, RingConstants.reach * size + 1e-9)
            }
        }
        // An area too small for a reach keeps the base.
        XCTAssertEqual(ringRuleLength(band: 1, shape: 1, size: 10), RingConstants.base)
    }

    /// The 15b part of the Expo case; its REACH_MAX lines (15d-3) are not
    /// ported, so here the breath is clamped to 0..1.
    func testRadiusBreathesByTwoPercentOnABeat() {
        let size = 342.0
        XCTAssertEqual(RingConstants.breath, 0.02)
        XCTAssertEqual(ringRadius(size: size, breath: 0), RingConstants.radius * size, accuracy: 5e-10)
        XCTAssertEqual(ringRadius(size: size, breath: 1), RingConstants.radius * size * 1.02, accuracy: 5e-10)
        let breaths: [Double] = [-1, 0, 0.3, 1, 5, .nan, .infinity]
        for breath in breaths {
            let ratio = ringRadius(size: size, breath: breath) / (RingConstants.radius * size)
            XCTAssertGreaterThanOrEqual(ratio, 1)
            XCTAssertLessThanOrEqual(ratio, 1 + RingConstants.breath + 1e-12)
        }
    }

    func testFollowersHeadForBandsInAbout120msAndLieDownInSilence() {
        let up = ringRun(120, RingInput(low: ringLoud, mid: ringLoud, high: ringLoud))
        // Seven 16 ms frames = 112 ms of a 120 ms follower.
        XCTAssertGreaterThan(up.state.low, 0.55)
        XCTAssertLessThan(up.state.low, 0.68)
        XCTAssertEqual(up.state.mid, up.state.low)
        let full = ringRun(2000, RingInput(low: ringLoud, mid: 0, high: 0))
        XCTAssertEqual(full.state.low, 1, accuracy: 5e-7)
        XCTAssertEqual(full.state.mid, 0)
        let down = ringRun(2000, RingInput(low: ringLoud, silence: 1), from: full.state)
        XCTAssertEqual(down.state.low, 0)
        XCTAssertTrue(down.settled)
    }

    func testBeatSetsBreathByConfidenceGoneIn250msNoneInSilence() {
        let beat = ringFrame(ringStart, RingInput(onsetAtMs: 1000, confidence: 0.9), dtMs: 16).state
        XCTAssertEqual(beat.breath, 1)
        XCTAssertEqual(beat.onsetSeenAtMs, 1000)
        // The same onset again is no new beat.
        let after = ringFrame(beat, RingInput(onsetAtMs: 1000), dtMs: 16).state
        XCTAssertLessThan(after.breath, 1)
        let later = ringRun(256, RingInput(onsetAtMs: 1000), from: beat)
        XCTAssertLessThan(later.state.breath, 0.13)
        XCTAssertEqual(ringRun(2000, RingInput(onsetAtMs: 1000), from: beat).state.breath, 0)
        // A guessed beat barely breathes; none at no confidence.
        XCTAssertEqual(ringFrame(ringStart, RingInput(onsetAtMs: 1000, confidence: 0.25), dtMs: 16).state.breath, 0.5, accuracy: 5e-10)
        XCTAssertEqual(ringFrame(ringStart, RingInput(onsetAtMs: 1000, confidence: 0), dtMs: 16).state.breath, 0)
        // Silence: the onset is seen, nothing breathes.
        let silent = ringFrame(ringStart, RingInput(onsetAtMs: 1000, silence: 1), dtMs: 16).state
        XCTAssertEqual(silent.breath, 0)
        XCTAssertEqual(silent.onsetSeenAtMs, 1000)
    }

    func testStillRoomSettles() {
        XCTAssertTrue(ringFrame(ringStart, RingInput(silence: 1), dtMs: 16).settled)
        XCTAssertFalse(ringFrame(ringStart, RingInput(low: ringLoud), dtMs: 16).settled)
        // A steady tone settles too, once the followers are on it.
        XCTAssertTrue(ringRun(3000, RingInput(low: ringLoud, mid: ringLoud, high: ringLoud)).settled)
    }

    func testLateFrameNoTimeAndBrokenValues() {
        let s = ringRun(200, RingInput(low: ringLoud)).state
        XCTAssertEqual(
            ringFrame(s, RingInput(low: ringLoud), dtMs: 5000).state.low,
            ringFrame(s, RingInput(low: ringLoud), dtMs: 50).state.low,
            accuracy: 5e-13
        )
        let dts: [Double] = [0, -5, .nan]
        for dt in dts {
            let f = ringFrame(s, RingInput(low: ringLoud), dtMs: dt).state
            XCTAssertEqual(f.low, s.low)
            XCTAssertEqual(f.breath, s.breath)
        }
        let broken = ringFrame(
            RingState(low: .nan, mid: .infinity, high: -.infinity, breath: .nan, onsetSeenAtMs: 0),
            RingInput(low: .nan, mid: .infinity, high: -3, onsetAtMs: .nan, confidence: .nan),
            dtMs: 16
        ).state
        for v in [broken.low, broken.mid, broken.high, broken.breath] {
            XCTAssertGreaterThanOrEqual(v, 0)
            XCTAssertLessThanOrEqual(v, 1)
        }
        XCTAssertEqual(broken.onsetSeenAtMs, 0)
    }

    func testEveryPointStaysInPrintArea() {
        let values: [Double] = [0, 0.5, 1, .nan, .infinity, -2, 9]
        for area in ringAreas {
            var outside = 0
            for low in values {
                for high in values {
                    let points = ringPoints(low: low, mid: 1, high: high, breath: 1, area: area)
                    XCTAssertEqual(points.count, RingConstants.rules * 2)
                    for p in points
                    where !(p.x >= area.left - 1e-9 && p.x <= area.right + 1e-9
                        && p.y >= area.top - 1e-9 && p.y <= area.bottom + 1e-9) {
                        outside += 1
                    }
                }
            }
            XCTAssertEqual(outside, 0, "points outside \(area)")
            // At full reach and a beat's full breath the ring is inside without the clamp: its outer end is
            // under half the side. (Expo checks this at a surge's REACH_MAX breath, which is 15d-3.)
            let size = ringSize(area)
            XCTAssertLessThan(ringRadius(size: size, breath: 1) + RingConstants.reach * size, size / 2)
        }
    }

    func testDeterministic() {
        XCTAssertEqual(
            ringPoints(low: 0.3, mid: 0.6, high: 0.2, breath: 0.4, area: ringArea),
            ringPoints(low: 0.3, mid: 0.6, high: 0.2, breath: 0.4, area: ringArea)
        )
    }

    func testLookStandardAndPlate() {
        XCTAssertEqual(ringLook(), LineLook(stroke: RingConstants.stroke, opacity: RingConstants.opacity))
        XCTAssertLessThanOrEqual(RingConstants.opacity, VizDiscipline.backOpacityMax)
        XCTAssertEqual(ringLook(.standard), ringLook())
        XCTAssertEqual(ringLook(.plate), LineLook(stroke: 2, opacity: VizDiscipline.plateBackOpacityMax))
    }

    func testBudgetCoversFullestRingKeepsCapsNeverFlashes() {
        for presence in [VisualizerPresence.standard, .plate] {
            let look = ringLook(presence)
            for area in ringAreas {
                let drawn = ringRules(ringPoints(low: 1, mid: 1, high: 1, breath: 1, area: area))
                    .reduce(0.0) { $0 + $1.right + $1.left }
                let budget = ringBudget(area.right - area.left, area.bottom - area.top, presence)
                XCTAssertGreaterThanOrEqual(budget.steadyInk, drawn * look.stroke * look.opacity)
                XCTAssertEqual(budget.flashArea, 0)
                XCTAssertEqual(budget.flashInk, 0)
            }
            let worst = ringBudget(430, 932, presence)
            let screens: [(Double, Double)] = [(375, 667), (390, 844), (430, 932)]
            for (w, h) in screens {
                XCTAssertTrue(lightBudgetOf(worst, screenWidth: w, screenHeight: h, presence: presence).ok, "\(presence) \(w)x\(h)")
            }
        }
    }
}
