import Foundation
import XCTest
@testable import MusicageCore

// Port of the Expo test src/visualizer/patterns/__tests__/tatewaku.test.ts
// (build 15b step 2, in `curtain`'s place). The build 15d-3 case (a surge's
// reach, the kime swell) is not ported: Tatewaku.swift has no reach or kime
// input. Unverified: this VM has no Swift toolchain; these run first on
// Codemagic.
//
// Jest's toBeCloseTo(v, n) passes when |diff| < 10^-n / 2; the accuracies
// below are those bounds.

private let tatewakuLoud = earLevelFromDb(-38)
private let tatewakuAreas: [VizArea] = [
    VizArea(left: 24, right: 351, top: 75, bottom: 510),
    VizArea(left: 24, right: 366, top: 75, bottom: 605),
    VizArea(left: 24, right: 406, top: 80, bottom: 690),
]
private let tatewakuArea = tatewakuAreas[1]
private let tatewakuPitch = (tatewakuArea.right - tatewakuArea.left) / Double(TatewakuConstants.lines)
private let tatewakuStart = TatewakuState(sway: 0, swell: 0, speed: 0, phase: 0, onsetSeenAtMs: 0)

private struct TatewakuRun {
    var state: TatewakuState
    var settled: Bool
    /// The whole distance the waves rose, in waves.
    var risen: Double
}

/// Runs `ms` of frames of `dtMs` with one input.
private func tatewakuRun(
    _ ms: Double, _ input: TatewakuInput, from: TatewakuState = tatewakuStart, dtMs: Double = 16
) -> TatewakuRun {
    var s = from
    var settled = false
    var risen = 0.0
    var t = dtMs
    while t <= ms {
        let f = tatewakuFrame(s, input, dtMs: dtMs)
        risen += (f.state.speed * dtMs) / 1000
        settled = f.settled
        s = f.state
        t += dtMs
    }
    return TatewakuRun(state: s, settled: settled, risen: risen)
}

private func tatewakuLength(_ points: [VizPoint]) -> Double {
    var sum = 0.0
    var i = 1
    while i < points.count {
        sum += hypot(points[i].x - points[i - 1].x, points[i].y - points[i - 1].y)
        i += 1
    }
    return sum
}

final class TatewakuTests: XCTestCase {
    func testSixLinesEachInItsColumnTopToFoot() {
        XCTAssertEqual(TatewakuConstants.lines, 6)
        let area = tatewakuArea
        for line in 0..<TatewakuConstants.lines {
            let points = tatewakuLinePoints(line: line, sway: 0.5, swell: 0, phase: 0.2, area: area)
            XCTAssertEqual(points.count, TatewakuConstants.segments + 1)
            XCTAssertEqual(points[0].y, area.top)
            XCTAssertEqual(points[points.count - 1].y, area.bottom, accuracy: 5e-10)
            let middle = area.left + tatewakuPitch * (Double(line) + 0.5)
            for p in points {
                XCTAssertLessThanOrEqual(abs(p.x - middle), TatewakuConstants.ampMax * tatewakuPitch + 1e-9)
            }
            // Top to foot, evenly.
            for i in 1..<points.count {
                XCTAssertEqual(
                    points[i].y - points[i - 1].y,
                    (area.bottom - area.top) / Double(TatewakuConstants.segments),
                    accuracy: 5e-10
                )
            }
        }
    }

    func testNeighbouringLinesMirrorEachOther() {
        let area = tatewakuArea
        let pitch = tatewakuPitch
        let a = tatewakuLinePoints(line: 2, sway: 1, swell: 0, phase: 0.1, area: area)
        let b = tatewakuLinePoints(line: 3, sway: 1, swell: 0, phase: 0.1, area: area)
        let gaps = zip(a, b).map { $1.x - $0.x }
        for i in 0..<a.count {
            // Mirrored about the edge between the two columns.
            XCTAssertEqual(a[i].x - (area.left + pitch * 2.5), area.left + pitch * 3.5 - b[i].x, accuracy: 5e-10)
            // They never meet: the gap stays over 0.48 of a column.
            XCTAssertGreaterThanOrEqual(gaps[i], pitch * (1 - 2 * TatewakuConstants.ampMax) - 1e-9)
        }
        // The gap both widens past a column and narrows under one down the area.
        XCTAssertGreaterThan(gaps.max() ?? 0, pitch * 1.3)
        XCTAssertLessThan(gaps.min() ?? .infinity, pitch * 0.7)
        // Lines two apart are the same curve, one column pair over.
        let c = tatewakuLinePoints(line: 4, sway: 1, swell: 0, phase: 0.1, area: area)
        for i in 0..<c.count {
            XCTAssertEqual(c[i].x - a[i].x, pitch * 2, accuracy: 5e-10)
        }
    }

    func testSwingNarrowAtRestWiderWithSwayMoreOnABeatCapped() {
        let pitch = tatewakuPitch
        XCTAssertEqual(tatewakuAmplitude(sway: 0, swell: 0, pitch: pitch), TatewakuConstants.ampRest * pitch, accuracy: 5e-10)
        XCTAssertEqual(
            tatewakuAmplitude(sway: 1, swell: 0, pitch: pitch),
            (TatewakuConstants.ampMax - TatewakuConstants.ampBeat) * pitch,
            accuracy: 5e-10
        )
        XCTAssertEqual(tatewakuAmplitude(sway: 1, swell: 1, pitch: pitch), TatewakuConstants.ampMax * pitch, accuracy: 5e-10)
        XCTAssertGreaterThan(
            tatewakuAmplitude(sway: 0.5, swell: 0, pitch: pitch), tatewakuAmplitude(sway: 0, swell: 0, pitch: pitch)
        )
        XCTAssertEqual(
            tatewakuAmplitude(sway: 0.5, swell: 1, pitch: pitch) - tatewakuAmplitude(sway: 0.5, swell: 0, pitch: pitch),
            TatewakuConstants.ampBeat * pitch,
            accuracy: 5e-10
        )
        let sways: [Double] = [.nan, .infinity, -.infinity, 7, -3]
        let swells: [Double] = [.nan, .infinity, -2, 9]
        for sway in sways {
            for swell in swells {
                let amplitude = tatewakuAmplitude(sway: sway, swell: swell, pitch: pitch)
                XCTAssertGreaterThanOrEqual(amplitude, TatewakuConstants.ampRest * pitch - 1e-9)
                XCTAssertLessThanOrEqual(amplitude, TatewakuConstants.ampMax * pitch + 1e-9)
            }
        }
        XCTAssertEqual(tatewakuAmplitude(sway: 1, swell: 1, pitch: .nan), 0)
        XCTAssertEqual(tatewakuAmplitude(sway: 1, swell: 1, pitch: -4), 0)
    }

    func testGrowingPhaseCarriesWavesUpwardWholeWaveRepeats() {
        let base = tatewakuArea
        let wave = TatewakuConstants.wavelength * tatewakuPitch
        // The line's x at a height, straight from the same sine the points are made from.
        func at(_ phase: Double, _ y: Double) -> Double {
            let area = VizArea(
                left: base.left, right: base.right, top: base.top,
                bottom: base.top + y * Double(TatewakuConstants.segments)
            )
            return tatewakuLinePoints(line: 0, sway: 1, swell: 0, phase: phase, area: area)[1].x
        }
        // What is at height y at phase 0 is a tenth of a wave higher at phase 0.1.
        XCTAssertEqual(at(0.1, 100 - wave / 10), at(0, 100), accuracy: 5e-7)
        let a = tatewakuLinePoints(line: 1, sway: 0.7, swell: 0.2, phase: 0.25, area: base)
        let b = tatewakuLinePoints(line: 1, sway: 0.7, swell: 0.2, phase: 1.25, area: base)
        for i in 0..<a.count {
            XCTAssertEqual(b[i].x, a[i].x, accuracy: 5e-7)
        }
        // A broken phase is the pattern at phase 0.
        XCTAssertEqual(
            tatewakuLinePoints(line: 1, sway: 0.7, swell: 0.2, phase: .nan, area: base),
            tatewakuLinePoints(line: 1, sway: 0.7, swell: 0.2, phase: 0, area: base)
        )
    }

    func testSwayFollowsEnergySlowlyWiderForLouderSong() {
        let gain = VizDiscipline.gain
        XCTAssertEqual(tatewakuSwayTarget(energy: 0, silence: 0, gain: gain), TatewakuConstants.swayMin, accuracy: 5e-10)
        XCTAssertEqual(tatewakuSwayTarget(energy: tatewakuLoud, silence: 0, gain: gain), 1, accuracy: 5e-7)
        XCTAssertEqual(tatewakuSwayTarget(energy: tatewakuLoud, silence: 1, gain: gain), 0)
        let after500 = tatewakuRun(496, TatewakuInput(energy: tatewakuLoud))
        XCTAssertGreaterThan(after500.state.sway, 0.55)
        XCTAssertLessThan(after500.state.sway, 0.7)
        let quiet = tatewakuRun(4000, TatewakuInput(energy: 0))
        let loud = tatewakuRun(4000, TatewakuInput(energy: tatewakuLoud))
        XCTAssertEqual(quiet.state.sway, TatewakuConstants.swayMin, accuracy: 5e-4)
        XCTAssertGreaterThan(loud.state.sway, 0.99)
    }

    func testSteamRisesFasterWithEnergy() {
        XCTAssertEqual(tatewakuRise(0), TatewakuConstants.riseMin, accuracy: 5e-13)
        XCTAssertEqual(tatewakuRise(1), TatewakuConstants.riseMax, accuracy: 5e-13)
        XCTAssertEqual(tatewakuRise(.nan), TatewakuConstants.riseMin, accuracy: 5e-13)
        XCTAssertEqual(tatewakuRise(9), TatewakuConstants.riseMax, accuracy: 5e-13)
        let quiet = tatewakuRun(6000, TatewakuInput(energy: 0))
        let loud = tatewakuRun(6000, TatewakuInput(energy: tatewakuLoud))
        XCTAssertEqual(quiet.state.speed, TatewakuConstants.riseMin, accuracy: 5e-4)
        XCTAssertEqual(loud.state.speed, TatewakuConstants.riseMax, accuracy: 5e-4)
        XCTAssertLessThanOrEqual(loud.state.speed, TatewakuConstants.riseMax)
        // Once it runs, a second carries the waves on by the speed.
        let second = tatewakuRun(1000, TatewakuInput(energy: tatewakuLoud), from: loud.state, dtMs: 20)
        XCTAssertEqual(second.risen, TatewakuConstants.riseMax, accuracy: 5e-3)
        // The phase stays within one wave.
        XCTAssertGreaterThanOrEqual(second.state.phase, 0)
        XCTAssertLessThan(second.state.phase, 1)
    }

    func testBeatSwellsByConfidenceGoneIn250msNoneInSilence() {
        let beat = tatewakuFrame(tatewakuStart, TatewakuInput(onsetAtMs: 1000), dtMs: 16).state
        XCTAssertEqual(beat.swell, 1)
        XCTAssertEqual(beat.onsetSeenAtMs, 1000)
        XCTAssertLessThan(tatewakuRun(256, TatewakuInput(onsetAtMs: 1000), from: beat).state.swell, 0.13)
        XCTAssertEqual(tatewakuRun(2000, TatewakuInput(onsetAtMs: 1000), from: beat).state.swell, 0)
        XCTAssertEqual(
            tatewakuFrame(tatewakuStart, TatewakuInput(onsetAtMs: 1000, confidence: 0.25), dtMs: 16).state.swell,
            0.5, accuracy: 5e-10
        )
        XCTAssertEqual(tatewakuFrame(tatewakuStart, TatewakuInput(onsetAtMs: 1000, confidence: 0), dtMs: 16).state.swell, 0)
        let silent = tatewakuFrame(tatewakuStart, TatewakuInput(onsetAtMs: 1000, silence: 1), dtMs: 16).state
        XCTAssertEqual(silent.swell, 0)
        XCTAssertEqual(silent.onsetSeenAtMs, 1000)
    }

    func testSilenceStopsRisingAndSettlesToNarrowPatternWhereItWas() {
        let running = tatewakuRun(4000, TatewakuInput(energy: tatewakuLoud))
        let stopped = tatewakuRun(1500, TatewakuInput(energy: tatewakuLoud, silence: 1), from: running.state)
        XCTAssertEqual(stopped.state.speed, 0)
        XCTAssertGreaterThan(stopped.risen, 0)
        let rest = tatewakuRun(4000, TatewakuInput(energy: tatewakuLoud, silence: 1), from: stopped.state)
        XCTAssertEqual(rest.state.sway, 0)
        XCTAssertEqual(rest.state.swell, 0)
        XCTAssertEqual(rest.state.phase, stopped.state.phase)
        XCTAssertTrue(rest.settled)
        // The pattern is still there: the rest swing, not straight rules.
        let xs = tatewakuLinePoints(
            line: 0, sway: rest.state.sway, swell: rest.state.swell, phase: rest.state.phase, area: tatewakuArea
        ).map { $0.x }
        XCTAssertGreaterThan((xs.max() ?? 0) - (xs.min() ?? 0), TatewakuConstants.ampRest * tatewakuPitch)
        // And when the sound comes back it rises again.
        let back = tatewakuRun(500, TatewakuInput(energy: 0), from: rest.state)
        XCTAssertGreaterThan(back.state.speed, 0)
        XCTAssertFalse(back.settled)
    }

    func testLateFrameNoTimeAndBrokenValues() {
        let s = tatewakuRun(2000, TatewakuInput(energy: tatewakuLoud)).state
        let late = tatewakuFrame(s, TatewakuInput(energy: tatewakuLoud), dtMs: 5000).state
        let capped = tatewakuFrame(s, TatewakuInput(energy: tatewakuLoud), dtMs: 50).state
        XCTAssertEqual(late.phase, capped.phase, accuracy: 5e-13)
        XCTAssertEqual(late.sway, capped.sway, accuracy: 5e-13)
        let dts: [Double] = [0, -5, .nan]
        for dt in dts {
            let f = tatewakuFrame(s, TatewakuInput(energy: tatewakuLoud), dtMs: dt).state
            XCTAssertEqual(f.phase, s.phase)
            XCTAssertEqual(f.sway, s.sway)
            XCTAssertEqual(f.speed, s.speed)
        }
        let broken = tatewakuFrame(
            TatewakuState(sway: .nan, swell: .infinity, speed: .nan, phase: .nan, onsetSeenAtMs: 0),
            TatewakuInput(energy: .nan, onsetAtMs: .nan, confidence: .nan),
            dtMs: 16
        ).state
        for v in [broken.sway, broken.swell, broken.phase] {
            XCTAssertGreaterThanOrEqual(v, 0)
            XCTAssertLessThanOrEqual(v, 1)
        }
        XCTAssertGreaterThanOrEqual(broken.speed, 0)
        XCTAssertLessThanOrEqual(broken.speed, TatewakuConstants.riseMax)
        var fast = s
        fast.speed = .infinity
        XCTAssertLessThanOrEqual(
            tatewakuFrame(fast, TatewakuInput(energy: tatewakuLoud), dtMs: 16).state.speed, TatewakuConstants.riseMax
        )
    }

    func testEveryPointStaysInPrintArea() {
        let values: [Double] = [0, 0.5, 1, .nan, .infinity, -2, 9]
        let phases: [Double] = [0, 0.13, 0.5, 0.87, .nan, 12.4]
        for area in tatewakuAreas {
            var outside = 0
            for sway in values {
                for swell in values {
                    for phase in phases {
                        for line in 0..<TatewakuConstants.lines {
                            for p in tatewakuLinePoints(line: line, sway: sway, swell: swell, phase: phase, area: area)
                            where !(p.x >= area.left - 1e-9 && p.x <= area.right + 1e-9
                                && p.y >= area.top - 1e-9 && p.y <= area.bottom + 1e-9) {
                                outside += 1
                            }
                        }
                    }
                }
            }
            XCTAssertEqual(outside, 0, "points outside \(area)")
        }
    }

    func testLookFullBackOpacityAndPlate() {
        XCTAssertEqual(tatewakuLook(), LineLook(stroke: TatewakuConstants.stroke, opacity: TatewakuConstants.opacity))
        XCTAssertEqual(TatewakuConstants.opacity, VizDiscipline.backOpacityMax)
        XCTAssertEqual(tatewakuLook(.standard), tatewakuLook())
        let plate = tatewakuLook(.plate)
        XCTAssertEqual(plate.stroke, 2)
        XCTAssertLessThanOrEqual(plate.opacity, VizDiscipline.plateBackOpacityMax)
        // The curtain's 32 full-height rules at the same opacity would be far over the steady cap.
        let curtain = 32 * 932 * 1 * VizDiscipline.backOpacityMax
        XCTAssertGreaterThan(
            lightBudgetOf(
                VisualizerBudget(steadyInk: curtain, flashArea: 0, flashInk: 0), screenWidth: 375, screenHeight: 667
            ).steady255,
            4 * VizDiscipline.steadyLightMax255
        )
    }

    func testBudgetCoversWidestPatternAtAnyPhaseKeepsCapsNeverFlashes() {
        for presence in [VisualizerPresence.standard, .plate] {
            let look = tatewakuLook(presence)
            for area in tatewakuAreas {
                let budget = tatewakuBudget(area.right - area.left, area.bottom - area.top, presence)
                var phase = 0.0
                while phase < 1 {
                    var drawn = 0.0
                    for line in 0..<TatewakuConstants.lines {
                        drawn += tatewakuLength(tatewakuLinePoints(line: line, sway: 1, swell: 1, phase: phase, area: area))
                    }
                    XCTAssertGreaterThanOrEqual(budget.steadyInk, drawn * look.stroke * look.opacity)
                    phase += 0.05
                }
                XCTAssertEqual(budget.flashArea, 0)
                XCTAssertEqual(budget.flashInk, 0)
            }
            let worst = tatewakuBudget(430, 932, presence)
            let screens: [(Double, Double)] = [(375, 667), (390, 844), (430, 932)]
            for (w, h) in screens {
                XCTAssertTrue(lightBudgetOf(worst, screenWidth: w, screenHeight: h, presence: presence).ok, "\(presence) \(w)x\(h)")
            }
        }
    }
}
