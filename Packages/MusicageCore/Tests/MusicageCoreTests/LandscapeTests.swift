import Foundation
import XCTest
@testable import MusicageCore

// Port of the Expo test src/visualizer/patterns/__tests__/landscape.test.ts
// (build 15b: the skeleton da8a87c, the ridges and rocks 35e31dd / 2b9a2cb,
// the nameplate's look b537212). Jest's toBeCloseTo(x, n) is |a − b| <
// 10^−n / 2; here accuracy: 0.5 × 10^−n.
// Unverified: this VM has no Swift toolchain; these run first on Codemagic.

private let lsLoud = earLevelFromDb(-38)
private let lsAreas = [
    VizArea(left: 24, right: 351, top: 75, bottom: 510),
    VizArea(left: 24, right: 366, top: 75, bottom: 605),
    VizArea(left: 24, right: 406, top: 80, bottom: 690),
]
private let lsArea = lsAreas[1]
private let lsTravels: [Double] = [0, 0.37, 1.9, 12.3, 57.04]
private let lsScreens: [(Double, Double)] = [(375, 667), (390, 844), (430, 932)]

private struct LsRun {
    var state: LandscapeState
    var settled: Bool
}

/// Runs `ms` of frames of `dtMs`, with onsets at the given times. (run.)
private func lsRun(
    _ ms: Double,
    energy: Double = 0,
    silence: Double = 0,
    onsets: [Double] = [],
    low: Double? = nil,
    dtMs: Double = 16,
    from: LandscapeState = LandscapeState(),
    t0: Double = 0
) -> LsRun {
    var s = from
    var onset = s.onsetSeenAtMs
    var settled = false
    var t = t0 + dtMs
    while t <= t0 + ms {
        for o in onsets where o <= t && o > onset { onset = o }
        let f = landscapeFrame(
            s,
            LandscapeInput(energy: energy, low: low ?? lsLoud, onsetAtMs: onset, silence: silence, gain: VizDiscipline.gain),
            dtMs: dtMs
        )
        settled = f.settled
        s = f.state
        t += dtMs
    }
    return LsRun(state: s, settled: settled)
}

private func lsInput(energy: Double = 0, low: Double, onsetAtMs: Double = 0, silence: Double = 0) -> LandscapeInput {
    LandscapeInput(energy: energy, low: low, onsetAtMs: onsetAtMs, silence: silence, gain: VizDiscipline.gain)
}

private func lsWidth(_ area: VizArea) -> Double { area.right - area.left }
private func lsHeight(_ area: VizArea) -> Double { area.bottom - area.top }

private func lsSign(_ v: Double) -> Double { v > 0 ? 1 : v < 0 ? -1 : 0 }

/// The length of an open line through the points.
private func lsPolyline(_ points: [VizPoint]) -> Double {
    var sum = 0.0
    var i = 1
    while i < points.count {
        sum += hypot(points[i].x - points[i - 1].x, points[i].y - points[i - 1].y)
        i += 1
    }
    return sum
}

/// The length of `lines` points taken in pairs.
private func lsPairs(_ points: [VizPoint]) -> Double {
    var sum = 0.0
    var i = 0
    while i + 1 < points.count {
        sum += hypot(points[i + 1].x - points[i].x, points[i + 1].y - points[i].y)
        i += 2
    }
    return sum
}

/// Everything drawn at `travel`, as ink (length × width × opacity).
private func lsInk(_ travel: Double, _ area: VizArea, _ presence: VisualizerPresence) -> Double {
    let look = landscapeLook(presence)
    var sum = lsWidth(area) * look.stroke * look.horizonOpacity
    sum += lsPairs(landscapeRays(area)) * look.stroke * look.rayOpacity
    for n in 0..<LandscapeConstants.contours {
        let c = landscapeContour(
            depth: landscapeContourDepth(travel: travel, n: n), area: area, stroke: look.stroke,
            opacityMin: look.contourOpacityMin, opacityMax: look.contourOpacityMax
        )
        sum += c.width * look.stroke * c.opacity
    }
    for layer in 0..<LandscapeConstants.ridgeLayers {
        sum += lsPairs(landscapeRidgePoints(layer: layer, travel: travel, area: area)) * look.stroke * look.ridgeOpacities[layer]
    }
    for slot in 0..<LandscapeConstants.rockSlots {
        sum += lsPolyline(landscapeRockPoints(slot: slot, travel: travel, area: area))
            * look.stroke
            * landscapeRockOpacity(
                slot: slot, travel: travel, area: area,
                opacityMin: look.contourOpacityMin, opacityMax: look.contourOpacityMax
            )
    }
    return sum
}

final class LandscapeTests: XCTestCase {
    // MARK: the skeleton (design spec §9.1, §9.5 step 4: speed only)

    func testWithSoundEvenAtNoEnergyAContourReachesTheFootIn3sAtMost() {
        XCTAssertEqual(landscapeBaseSpeed(0), 1.0 / 3.0, accuracy: 5e-10)
        let r = lsRun(1000, energy: 0, dtMs: 20).state
        XCTAssertGreaterThanOrEqual(r.speed, LandscapeConstants.speedMin)
        XCTAssertGreaterThanOrEqual(r.travel, 1.0 / 3.0 - 1e-9)
    }

    func testAtFullEnergyOnePassTakesAbout07s() {
        let r = lsRun(3000, energy: lsLoud).state
        XCTAssertGreaterThan(1 / r.speed, 0.6)
        XCTAssertLessThan(1 / r.speed, 0.8)
        XCTAssertLessThanOrEqual(r.speed, LandscapeConstants.speedMax)
    }

    func testItStartsAtItsBaseNotFromAStandstill() {
        let first = landscapeFrame(LandscapeState(), lsInput(energy: lsLoud, low: 0), dtMs: 16)
        XCTAssertEqual(first.state.speed, LandscapeConstants.speedMax, accuracy: 5e-10)
        XCTAssertTrue(first.state.started)
    }

    func testTheSpeedFollowsTheEnergyInAbout300ms() {
        let slow = lsRun(3000, energy: 0).state
        let after300 = lsRun(300, energy: lsLoud, from: slow).state
        let share = (after300.speed - slow.speed) / (LandscapeConstants.speedMax - slow.speed)
        XCTAssertGreaterThan(share, 0.55)
        XCTAssertLessThan(share, 0.72)
    }

    func testAKickPushesTheLandByAbout60PercentGoneWithin400ms() {
        let cruising = lsRun(3000, energy: 0, t0: 0).state
        func step(_ from: LandscapeState, _ onsetAtMs: Double) -> LandscapeState {
            landscapeFrame(from, lsInput(energy: 0, low: lsLoud, onsetAtMs: onsetAtMs), dtMs: 16).state
        }
        let plain = step(cruising, 0)
        let kicked = step(cruising, 3010)
        XCTAssertEqual(kicked.boost, LandscapeConstants.kickBoost)
        let ratio = (kicked.travel - cruising.travel) / (plain.travel - cruising.travel)
        XCTAssertGreaterThan(ratio, 1.5)
        XCTAssertLessThan(ratio, 1.7)
        // 400 ms later the push is under 10 %.
        let later = lsRun(400, energy: 0, from: kicked, t0: 3016).state
        let a = landscapeFrame(later, lsInput(energy: 0, low: lsLoud, onsetAtMs: 3010), dtMs: 16).state
        var unpushed = later
        unpushed.boost = 0
        let b = landscapeFrame(unpushed, lsInput(energy: 0, low: lsLoud, onsetAtMs: 3010), dtMs: 16).state
        XCTAssertLessThan((a.travel - later.travel) / (b.travel - later.travel), 1.1)
    }

    func testASoftLowBandOrSilenceBringsNoPush() {
        let cruising = lsRun(1000, energy: 0).state
        let soft = landscapeFrame(cruising, lsInput(energy: 0, low: earLevelFromDb(-66), onsetAtMs: 1010), dtMs: 16)
        XCTAssertLessThan(soft.state.boost, LandscapeConstants.kickBoost)
        let silent = landscapeFrame(cruising, lsInput(energy: 0, low: lsLoud, onsetAtMs: 1010, silence: 1), dtMs: 16)
        XCTAssertEqual(silent.state.boost, 0)
    }

    func testInSilenceItSlowsToAStopWithin15sAndTheLandStays() {
        let running = lsRun(2000, energy: lsLoud).state
        let stopped = lsRun(1500, energy: lsLoud, silence: 1, from: running).state
        XCTAssertEqual(stopped.speed, 0)
        XCTAssertGreaterThan(stopped.travel, running.travel)
        let still = landscapeFrame(stopped, lsInput(energy: lsLoud, low: lsLoud, onsetAtMs: 0, silence: 1), dtMs: 16)
        XCTAssertEqual(still.state.travel, stopped.travel)
        XCTAssertTrue(still.settled)
        // The land is not gone: its contours are still where they stopped.
        let c = landscapeContour(depth: landscapeContourDepth(travel: stopped.travel, n: 3), area: lsArea)
        XCTAssertGreaterThan(c.width, 0)
    }

    func testWhenSoundComesBackItMovesAtOnceAtNoLessThanTheSlowest() {
        let stopped = lsRun(3000, silence: 1, from: lsRun(1000, energy: lsLoud).state).state
        XCTAssertEqual(stopped.speed, 0)
        let back = landscapeFrame(stopped, lsInput(energy: 0, low: 0), dtMs: 16).state
        XCTAssertGreaterThanOrEqual(back.speed, LandscapeConstants.speedMin)
        XCTAssertGreaterThan(back.travel, stopped.travel)
    }

    func testALateFrameCountsAs50msNoTimeChangesNothingBrokenStateStartsClean() {
        let s = lsRun(1000, energy: lsLoud).state
        let input = lsInput(energy: lsLoud, low: 0)
        XCTAssertEqual(
            landscapeFrame(s, input, dtMs: 5000).state.travel,
            landscapeFrame(s, input, dtMs: 50).state.travel,
            accuracy: 5e-13
        )
        XCTAssertEqual(landscapeFrame(s, input, dtMs: 0).state.travel, s.travel)
        XCTAssertEqual(landscapeFrame(s, input, dtMs: .nan).state.travel, s.travel)
        var brokenState = s
        brokenState.travel = .nan
        brokenState.speed = .infinity
        brokenState.boost = .nan
        let broken = landscapeFrame(brokenState, input, dtMs: 16).state
        XCTAssertTrue(broken.travel.isFinite)
        XCTAssertLessThanOrEqual(broken.speed, LandscapeConstants.speedMax)
    }

    func testTheContoursOpenOutDarkenTowardTheFootAndMoveWithTravel() {
        let yH = landscapeHorizonY(lsArea)
        XCTAssertEqual(yH, lsArea.bottom - (lsArea.bottom - lsArea.top) / 3, accuracy: 5e-10)
        let depths: [Double] = [0, 0.2, 0.4, 0.6, 0.8, 0.99]
        let ys = depths.map { landscapeContour(depth: $0, area: lsArea).y }
        let gaps = (1..<ys.count).map { ys[$0] - ys[$0 - 1] }
        for i in 1..<gaps.count { XCTAssertGreaterThan(gaps[i], gaps[i - 1]) }
        XCTAssertLessThan(landscapeContour(depth: 0, area: lsArea).opacity, landscapeContour(depth: 0.9, area: lsArea).opacity)
        XCTAssertLessThanOrEqual(landscapeContour(depth: 0.999, area: lsArea).opacity, VizDiscipline.backOpacityMax)
        // Every contour moves when the land does.
        for n in 0..<LandscapeConstants.contours {
            XCTAssertNotEqual(
                landscapeContour(depth: landscapeContourDepth(travel: 0.31, n: n), area: lsArea).y,
                landscapeContour(depth: landscapeContourDepth(travel: 0.3, n: n), area: lsArea).y
            )
        }
        // Deterministic: the same travel, the same land.
        XCTAssertEqual(landscapeContourDepth(travel: 12.345, n: 2), landscapeContourDepth(travel: 12.345, n: 2))
    }

    func testEverythingStaysInThePrintAreaOnEveryScreen() {
        for area in lsAreas {
            var t = 0.0
            while t < 2 {
                for n in 0..<LandscapeConstants.contours {
                    let c = landscapeContour(depth: landscapeContourDepth(travel: t, n: n), area: area)
                    XCTAssertGreaterThanOrEqual(c.x, area.left - 1e-9)
                    XCTAssertLessThanOrEqual(c.x + c.width, area.right + 1e-9)
                    XCTAssertGreaterThanOrEqual(c.y, landscapeHorizonY(area) - 1e-9)
                    XCTAssertLessThanOrEqual(c.y + 1, area.bottom + 1e-9)
                }
                t += 0.013
            }
            for p in landscapeRays(area) {
                XCTAssertGreaterThanOrEqual(p.x, area.left - 1e-9)
                XCTAssertLessThanOrEqual(p.x, area.right + 1e-9)
                XCTAssertLessThanOrEqual(p.y, area.bottom + 1e-9)
                XCTAssertGreaterThanOrEqual(p.y, landscapeHorizonY(area) - 1e-9)
            }
        }
    }

    func testTheRidgesDriftAllToTheLeftFar1Mid25Near6() {
        let w = 342.0
        let far = landscapeRidgeOffset(travel: 2, layer: 0, areaWidth: w)
        let mid = landscapeRidgeOffset(travel: 2, layer: 1, areaWidth: w)
        let near = landscapeRidgeOffset(travel: 2, layer: 2, areaWidth: w)
        XCTAssertLessThan(far, 0)
        XCTAssertEqual(mid / far, LandscapeConstants.ridgeRatios[1] / LandscapeConstants.ridgeRatios[0], accuracy: 5e-10)
        XCTAssertEqual(near / far, 6, accuracy: 5e-10)
        XCTAssertEqual(abs(landscapeRidgeOffset(travel: 0, layer: 2, areaWidth: w)), 0)
    }

    func testItsWorstCaseKeepsWithinTheCapsAndNeverFlashes() {
        let budget = landscapeBudget()
        XCTAssertEqual(budget.flashArea, 0)
        for (w, h) in lsScreens {
            XCTAssertTrue(lightBudgetOf(budget, screenWidth: w, screenHeight: h).ok, "\(w)×\(h)")
        }
    }

    // MARK: the ridges (build 15b step 2)

    func testThreeRidgeLayersFarMountainsNearHillsTheFarOnesFainter() {
        XCTAssertEqual(LandscapeConstants.ridgeLayers, 3)
        XCTAssertGreaterThan(LandscapeConstants.ridgeHeights[0], LandscapeConstants.ridgeHeights[1])
        XCTAssertGreaterThan(LandscapeConstants.ridgeHeights[1], LandscapeConstants.ridgeHeights[2])
        XCTAssertEqual(LandscapeConstants.ridgeOpacities, [0.15, 0.3, VizDiscipline.backOpacityMax])
        let plate = landscapeLook(.plate).ridgeOpacities
        for (layer, o) in plate.enumerated() {
            XCTAssertGreaterThan(o, LandscapeConstants.ridgeOpacities[layer])
            XCTAssertLessThanOrEqual(o, VizDiscipline.plateBackOpacityMax)
        }
        XCTAssertEqual(landscapeLook().ridgeOpacities, LandscapeConstants.ridgeOpacities)
    }

    func testTheRidgeProfileStaysBetweenFloorAndFullHeightContinuousDeterministic() {
        for layer in 0..<LandscapeConstants.ridgeLayers {
            var at = -6.0
            while at < 40 {
                let v = landscapeRidgeProfile(layer: layer, at: at)
                XCTAssertGreaterThanOrEqual(v, LandscapeConstants.ridgeFloor)
                XCTAssertLessThanOrEqual(v, 1)
                at += 0.173
            }
            // At a cell's edge it is that edge's own value, from both sides.
            let edge = LandscapeConstants.ridgeFloor
                + (1 - LandscapeConstants.ridgeFloor) * landscapeHash(3, Double(layer * 7 + 3))
            XCTAssertEqual(landscapeRidgeProfile(layer: layer, at: 3), edge, accuracy: 5e-13)
            XCTAssertEqual(landscapeRidgeProfile(layer: layer, at: 3 - 1e-7), edge, accuracy: 5e-6)
            XCTAssertEqual(landscapeRidgeProfile(layer: layer, at: 3 + 1e-7), edge, accuracy: 5e-6)
            XCTAssertEqual(landscapeRidgeProfile(layer: layer, at: 4.321), landscapeRidgeProfile(layer: layer, at: 4.321))
        }
        XCTAssertEqual(landscapeRidgeProfile(layer: 0, at: .nan), landscapeRidgeProfile(layer: 0, at: 0))
        let hashKeys: [(Double, Double)] = [(0, 0), (17, 3), (-4, 10), (9000, 41)]
        for (a, b) in hashKeys {
            let h = landscapeHash(a, b)
            XCTAssertGreaterThanOrEqual(h, 0)
            XCTAssertLessThan(h, 1)
        }
    }

    func testEveryRidgeStandsOverTheHorizonNoHigherThanItsLayerOnEveryScreen() {
        for area in lsAreas {
            let yH = landscapeHorizonY(area)
            for travel in lsTravels {
                for layer in 0..<LandscapeConstants.ridgeLayers {
                    let most = LandscapeConstants.ridgeHeights[layer] * lsHeight(area)
                    for s in 0...LandscapeConstants.ridgeSamples {
                        let x = area.left + (lsWidth(area) * Double(s)) / Double(LandscapeConstants.ridgeSamples)
                        let rise = yH - landscapeRidgeY(layer: layer, x: x, travel: travel, area: area)
                        XCTAssertGreaterThanOrEqual(rise, LandscapeConstants.ridgeFloor * most - 1e-9)
                        XCTAssertLessThanOrEqual(rise, most + 1e-9)
                    }
                    for p in landscapeRidgePoints(layer: layer, travel: travel, area: area) {
                        XCTAssertGreaterThanOrEqual(p.x, area.left - 1e-9)
                        XCTAssertLessThanOrEqual(p.x, area.right + 1e-9)
                        XCTAssertLessThan(p.y, yH)
                        XCTAssertGreaterThanOrEqual(p.y, area.top)
                    }
                }
            }
        }
    }

    func testTheRidgesAreCarriedWithTheLandNearOneFastest() {
        let travel = 3.7
        for layer in 0..<LandscapeConstants.ridgeLayers {
            let offset = landscapeRidgeOffset(travel: travel, layer: layer, areaWidth: lsWidth(lsArea))
            XCTAssertLessThan(offset, 0)
            for x in [lsArea.left + 40, lsArea.left + 171, lsArea.right - 20] {
                // What stood at x before the land ran stands `offset` to the left of it now.
                XCTAssertEqual(
                    landscapeRidgeY(layer: layer, x: x + offset, travel: travel, area: lsArea),
                    landscapeRidgeY(layer: layer, x: x, travel: 0, area: lsArea),
                    accuracy: 5e-7
                )
            }
        }
        XCTAssertEqual(
            landscapeRidgeOffset(travel: travel, layer: 2, areaWidth: 342) / landscapeRidgeOffset(travel: travel, layer: 0, areaWidth: 342),
            6, accuracy: 5e-10
        )
        XCTAssertEqual(
            landscapeRidgeOffset(travel: travel, layer: 1, areaWidth: 342) / landscapeRidgeOffset(travel: travel, layer: 0, areaWidth: 342),
            2.5, accuracy: 5e-10
        )
        XCTAssertEqual(LandscapeConstants.ridgeWavelengths.count, LandscapeConstants.ridgeLayers)
    }

    func testNoRidgeStandsStillWhileTheLandRuns() {
        for layer in 0..<LandscapeConstants.ridgeLayers {
            var moved = 0
            for s in 0...LandscapeConstants.ridgeSamples {
                let x = lsArea.left + (lsWidth(lsArea) * Double(s)) / Double(LandscapeConstants.ridgeSamples)
                if landscapeRidgeY(layer: layer, x: x, travel: 0.31, area: lsArea)
                    != landscapeRidgeY(layer: layer, x: x, travel: 0.3, area: lsArea) { moved += 1 }
            }
            XCTAssertGreaterThan(Double(moved), Double(LandscapeConstants.ridgeSamples) / 2)
        }
        XCTAssertNotEqual(
            landscapeRidgePoints(layer: 2, travel: 0.31, area: lsArea),
            landscapeRidgePoints(layer: 2, travel: 0.3, area: lsArea)
        )
        // The same travel, the same ridges (a stopped land is a still picture).
        for layer in 0..<LandscapeConstants.ridgeLayers {
            XCTAssertEqual(
                landscapeRidgePoints(layer: layer, travel: 12.345, area: lsArea),
                landscapeRidgePoints(layer: layer, travel: 12.345, area: lsArea)
            )
        }
    }

    func testTheNearRidgeIsWholeAFartherOneOnlyWhereItStandsOverEveryNearerRidge() {
        var shown = [0, 0, 0]
        for travel in lsTravels + [2.2, 5.5, 8.1, 20.6, 33.3] {
            let near = landscapeRidgePoints(layer: 2, travel: travel, area: lsArea)
            XCTAssertEqual(near.count, LandscapeConstants.ridgeSamples * 2)
            XCTAssertEqual(near.first?.x, lsArea.left)
            XCTAssertEqual(near.last?.x ?? .nan, lsArea.right, accuracy: 5e-10)
            for layer in 0..<(LandscapeConstants.ridgeLayers - 1) {
                var seen: [Bool] = []
                for s in 0...LandscapeConstants.ridgeSamples {
                    let x = lsArea.left + (lsWidth(lsArea) * Double(s)) / Double(LandscapeConstants.ridgeSamples)
                    let y = landscapeRidgeY(layer: layer, x: x, travel: travel, area: lsArea)
                    var over = true
                    for nearer in (layer + 1)..<LandscapeConstants.ridgeLayers
                    where !(y < landscapeRidgeY(layer: nearer, x: x, travel: travel, area: lsArea)) {
                        over = false
                    }
                    seen.append(over)
                }
                var segments = 0
                for s in 1...LandscapeConstants.ridgeSamples where seen[s] && seen[s - 1] { segments += 1 }
                let points = landscapeRidgePoints(layer: layer, travel: travel, area: lsArea)
                XCTAssertEqual(points.count, segments * 2)
                for p in points {
                    for nearer in (layer + 1)..<LandscapeConstants.ridgeLayers {
                        XCTAssertLessThan(p.y, landscapeRidgeY(layer: nearer, x: p.x, travel: travel, area: lsArea))
                    }
                }
                shown[layer] += segments
            }
            shown[2] += LandscapeConstants.ridgeSamples
        }
        // Over a stretch of land every layer shows somewhere (none is always behind the others).
        for count in shown { XCTAssertGreaterThan(count, 0) }
    }

    // MARK: the rocks (build 15b step 2)

    /// The travel at which slot 0's rock of pass `pass` is at `depth`.
    private func at(_ pass: Int, _ depth: Double) -> Double { Double(pass) + depth }

    func testARockRidesTheGroundSlotsAThirdOfAPassApart() {
        for travel in [0.2, 3.71, 40.05] {
            let rock = landscapeRock(slot: 0, travel: travel, area: lsArea)
            XCTAssertEqual(rock.depth, landscapeContourDepth(travel: travel, n: 0))
            XCTAssertEqual(rock.y, landscapeContour(depth: rock.depth, area: lsArea).y, accuracy: 5e-7)
            let next = landscapeRock(slot: 1, travel: travel, area: lsArea)
            let apart = ((next.depth - rock.depth).truncatingRemainder(dividingBy: 1) + 1).truncatingRemainder(dividingBy: 1)
            XCTAssertEqual(apart, 1.0 / Double(LandscapeConstants.rockSlots), accuracy: 5e-10)
        }
    }

    func testARockIsBornSmallNearTheMiddleAndGrowsOutToOneSide() {
        let cx = (lsArea.left + lsArea.right) / 2
        let yH = landscapeHorizonY(lsArea)
        for pass in 0..<40 {
            let born = landscapeRock(slot: 0, travel: at(pass, 0.001), area: lsArea)
            XCTAssertLessThanOrEqual(abs(born.x - cx), 0.09 * lsWidth(lsArea))
            XCTAssertLessThan(born.size, LandscapeConstants.rockSizeMin + 0.1)
            XCTAssertEqual(born.y, yH, accuracy: 0.5)
            var previous = born
            for tenth in 1...9 {
                let rock = landscapeRock(slot: 0, travel: at(pass, Double(tenth) / 10), area: lsArea)
                XCTAssertGreaterThan(abs(rock.x - cx), abs(previous.x - cx))
                XCTAssertGreaterThan(rock.size, previous.size)
                XCTAssertGreaterThan(rock.y, previous.y)
                // The same rock all the way: the same side, the same outline.
                XCTAssertEqual(lsSign(rock.x - cx), lsSign(born.x - cx))
                XCTAssertEqual(rock.shape, born.shape)
                XCTAssertLessThanOrEqual(rock.size, LandscapeConstants.rockSizeMax)
                previous = rock
            }
        }
    }

    func testEveryRockHasLeftBySideBeforeTheFootOnEveryScreen() {
        for area in lsAreas {
            for pass in 0..<60 {
                for slot in 0..<LandscapeConstants.rockSlots {
                    // Slot `slot` at depth 0.995 of its pass.
                    let travel = Double(pass) + 0.995 - Double(slot) / Double(LandscapeConstants.rockSlots)
                    let rock = landscapeRock(slot: slot, travel: travel, area: area)
                    XCTAssertEqual(rock.depth, 0.995, accuracy: 5e-7)
                    XCTAssertFalse(rock.shown)
                    XCTAssertEqual(landscapeRockPoints(slot: slot, travel: travel, area: area), [])
                    XCTAssertEqual(landscapeRockOpacity(slot: slot, travel: travel, area: area), 0)
                }
            }
        }
    }

    func testAboutTwoPassesInThreeBearARockOnEitherSideInEachOutline() {
        var bearing = 0
        var sides = Set<Double>()
        var shapes = Set<Int>()
        let cx = (lsArea.left + lsArea.right) / 2
        let passes = 300
        for pass in 0..<passes {
            // Early in its pass a rock is well inside the area, so it is shown if the pass bears one.
            let rock = landscapeRock(slot: 0, travel: at(pass, 0.3), area: lsArea)
            if !rock.shown { continue }
            bearing += 1
            sides.insert(lsSign(rock.x - cx))
            shapes.insert(rock.shape)
            XCTAssertEqual(landscapeRock(slot: 0, travel: at(pass, 0.3), area: lsArea), rock)
        }
        let share = Double(bearing) / Double(passes)
        XCTAssertGreaterThan(share, LandscapeConstants.rockShare - 0.15)
        XCTAssertLessThan(share, LandscapeConstants.rockShare + 0.15)
        XCTAssertEqual(sides, [-1, 1])
        XCTAssertEqual(shapes, Set(0..<LandscapeConstants.rockShapes.count))
    }

    func testTheRockOutlineIsAnOpenAngularLineOnTheGroundAsWideAsTheRock() {
        var drawn = 0
        var pass = 0
        while pass < 60 && drawn < 12 {
            defer { pass += 1 }
            let travel = at(pass, 0.5)
            let rock = landscapeRock(slot: 0, travel: travel, area: lsArea)
            let points = landscapeRockPoints(slot: 0, travel: travel, area: lsArea)
            if !rock.shown {
                XCTAssertEqual(points, [])
                continue
            }
            drawn += 1
            XCTAssertEqual(points.count, LandscapeConstants.rockShapes[rock.shape].count / 2)
            guard let first = points.first, let last = points.last else { continue }
            // Both ends on the ground, the top at the rock's height, the width its size.
            XCTAssertEqual(first.y, rock.y, accuracy: 5e-10)
            XCTAssertEqual(last.y, rock.y, accuracy: 5e-10)
            let xs = points.map(\.x)
            let ys = points.map(\.y)
            XCTAssertEqual(xs.max()! - xs.min()!, rock.size, accuracy: 5e-10)
            XCTAssertEqual(rock.y - ys.min()!, rock.size * LandscapeConstants.rockAspect, accuracy: 5e-10)
            XCTAssertLessThanOrEqual(ys.max()!, lsArea.bottom)
            // Open: it does not come back to where it began.
            XCTAssertNotEqual(last.x, first.x)
        }
        XCTAssertGreaterThan(drawn, 0)
        for shape in LandscapeConstants.rockShapes {
            XCTAssertEqual(shape.count % 2, 0)
            XCTAssertEqual(shape[0], -0.5)
            XCTAssertEqual(shape[1], 0)
            XCTAssertEqual(shape[shape.count - 2], 0.5)
            XCTAssertEqual(shape[shape.count - 1], 0)
            let tops = shape.enumerated().filter { $0.offset % 2 == 1 }.map(\.element)
            XCTAssertEqual(tops.max() ?? .nan, 1)
        }
    }

    func testARockIsAsDarkAsTheGroundAtItsDepth() {
        let look = landscapeLook(.plate)
        var seen = 0
        for pass in 0..<80 {
            let far = landscapeRockOpacity(slot: 0, travel: at(pass, 0.1), area: lsArea)
            let near = landscapeRockOpacity(slot: 0, travel: at(pass, 0.6), area: lsArea)
            if far == 0 || near == 0 { continue }
            seen += 1
            XCTAssertEqual(far, landscapeContour(depth: 0.1, area: lsArea).opacity, accuracy: 5e-7)
            XCTAssertGreaterThan(near, far)
            XCTAssertLessThanOrEqual(near, VizDiscipline.backOpacityMax)
            let plate = landscapeRockOpacity(
                slot: 0, travel: at(pass, 0.6), area: lsArea,
                opacityMin: look.contourOpacityMin, opacityMax: look.contourOpacityMax
            )
            XCTAssertGreaterThan(plate, near)
            XCTAssertLessThanOrEqual(plate, VizDiscipline.plateBackOpacityMax)
        }
        XCTAssertGreaterThan(seen, 0)
    }

    func testTheRocksComeWithTheLandAndAStoppedLandKeepsThem() {
        // Within a pass the slot holds the same rock; a pass of travel later it is as deep again, with the next one.
        XCTAssertEqual(landscapeRock(slot: 0, travel: 7.1, area: lsArea).shape, landscapeRock(slot: 0, travel: 7.9, area: lsArea).shape)
        XCTAssertEqual(landscapeRock(slot: 0, travel: 7.5, area: lsArea).depth, 0.5, accuracy: 5e-10)
        XCTAssertEqual(landscapeRock(slot: 0, travel: 8.5, area: lsArea).depth, 0.5, accuracy: 5e-10)
        for slot in 0..<LandscapeConstants.rockSlots {
            XCTAssertEqual(
                landscapeRockPoints(slot: slot, travel: 4.44, area: lsArea),
                landscapeRockPoints(slot: slot, travel: 4.44, area: lsArea)
            )
            // Broken travel is the land at its start, not a crash.
            XCTAssertEqual(landscapeRock(slot: slot, travel: .nan, area: lsArea), landscapeRock(slot: slot, travel: 0, area: lsArea))
        }
    }

    // MARK: its light (build 15b step 2)

    func testTheBudgetIsNoLessThanWhatIsDrawnWhereverTheLandHasRun() {
        for presence in [VisualizerPresence.standard, .plate] {
            for area in lsAreas {
                let budget = landscapeBudget(lsWidth(area), lsHeight(area), presence).steadyInk
                var travel = 0.0
                while travel < 30 {
                    XCTAssertLessThanOrEqual(lsInk(travel, area, presence), budget)
                    travel += 0.0431
                }
            }
        }
    }

    func testWithRidgesAndRocksItKeepsWithinTheCapsAtBothPresencesAndNeverFlashes() {
        for presence in [VisualizerPresence.standard, .plate] {
            let budget = landscapeBudget(430, 932, presence)
            XCTAssertEqual(budget.flashArea, 0)
            XCTAssertEqual(budget.flashInk, 0)
            for (w, h) in lsScreens {
                XCTAssertTrue(
                    lightBudgetOf(budget, screenWidth: w, screenHeight: h, presence: presence).ok,
                    "\(presence) \(w)×\(h)"
                )
            }
        }
        // The nameplate's land is the stronger one.
        XCTAssertGreaterThan(landscapeBudget(430, 932, .plate).steadyInk, landscapeBudget().steadyInk * 1.5)
    }
}
