import Foundation
import XCTest
@testable import MusicageCore

// Port of the Expo test src/visualizer/__tests__/cutout.test.ts (build 15b
// da8a87c): the line's cut-out (design spec §9.4 decision 6), edge E3 with
// close-then-open M3, and the E2 + M1 fallback.
// Unverified: this VM has no Swift toolchain; these run first on Codemagic.

final class CutoutTests: XCTestCase {
    private let line = VizBox(x: 100, y: 200, width: 120, height: 60)

    private func hole(_ motion: CutoutMotion, _ startMs: Double, _ durationMs: Double, key: String = "line:0") -> CutoutHole {
        CutoutHole(key: key, bounds: line, motion: motion, startMs: startMs, durationMs: durationMs)
    }

    func testTheSoftEdgeWithCloseAndOpenIsTheDefault() {
        XCTAssertEqual(CutoutConstants.edge, .soft)
    }

    func testAnOpeningHoleGoesUpOverTheEntranceAClosingOneDownOverTheExitEased() {
        XCTAssertEqual(holeOpenness(.open, startMs: 1000, durationMs: 400, nowMs: 900), 0)
        XCTAssertEqual(holeOpenness(.open, startMs: 1000, durationMs: 400, nowMs: 1000), 0)
        XCTAssertEqual(holeOpenness(.open, startMs: 1000, durationMs: 400, nowMs: 1200), 0.5, accuracy: 1e-9)
        XCTAssertEqual(holeOpenness(.open, startMs: 1000, durationMs: 400, nowMs: 1400), 1)
        XCTAssertEqual(holeOpenness(.close, startMs: 1000, durationMs: 300, nowMs: 1000), 1)
        XCTAssertEqual(holeOpenness(.close, startMs: 1000, durationMs: 300, nowMs: 1300), 0)
        // Eased: slow at both ends.
        XCTAssertLessThan(holeOpenness(.open, startMs: 0, durationMs: 400, nowMs: 40), 0.1)
        // Monotonic.
        var last = -1.0
        for t in stride(from: 0.0, through: 400.0, by: 10.0) {
            let o = holeOpenness(.open, startMs: 0, durationMs: 400, nowMs: t)
            XCTAssertGreaterThanOrEqual(o, last)
            last = o
        }
    }

    func testAZeroLengthMotionIsAStepAndAClockPastEveryMotionStandsAtTheEnd() {
        XCTAssertEqual(holeOpenness(.open, startMs: 1000, durationMs: 0, nowMs: 999), 0)
        XCTAssertEqual(holeOpenness(.open, startMs: 1000, durationMs: 0, nowMs: 1000), 1)
        XCTAssertEqual(holeOpenness(.open, startMs: 1000, durationMs: 400, nowMs: .infinity), 1)
        XCTAssertEqual(holeOpenness(.close, startMs: 1000, durationMs: 400, nowMs: .infinity), 0)
        XCTAssertEqual(holeOpenness(.open, startMs: -.infinity, durationMs: 0, nowMs: 5), 1)
    }

    func testFullyOpenTheSoftHolesErasedCoreIsTheClearanceFeatheredBeyondIt() {
        let s = holeShape(line, openness: 1, edge: .soft)
        let c = lineClearance(line)
        let half = CutoutConstants.featherPx / 2
        XCTAssertEqual(s.x, c.x - half, accuracy: 1e-9)
        XCTAssertEqual(s.y, c.y - half, accuracy: 1e-9)
        XCTAssertEqual(s.width, c.width + CutoutConstants.featherPx, accuracy: 1e-9)
        XCTAssertEqual(s.height, c.height + CutoutConstants.featherPx, accuracy: 1e-9)
        // The blur (2σ each side of the edge) spans the feather: ≥ 98 % erased from the clearance in.
        XCTAssertEqual(2 * cutoutBlurSigma(), half, accuracy: 1e-9)
        XCTAssertEqual(VisualizerPatterns.lineClearancePx, 16)
    }

    func testTheHardHoleIsTheClearanceExactly() {
        let s = holeShape(line, openness: 1, edge: .hard)
        XCTAssertEqual(VizBox(x: s.x, y: s.y, width: s.width, height: s.height), lineClearance(line))
        XCTAssertEqual(hardClip(line).rect, lineClearance(line))
    }

    func testAHoleOpensAndClosesAboutItsOwnCentreNeverSliding() {
        let cx = line.x + line.width / 2
        let cy = line.y + line.height / 2
        for o in [0, 0.25, 0.5, 1] {
            let s = holeShape(line, openness: o, edge: .soft)
            XCTAssertEqual(s.x + s.width / 2, cx, accuracy: 1e-9)
            XCTAssertEqual(s.y + s.height / 2, cy, accuracy: 1e-9)
            XCTAssertLessThanOrEqual(s.r, min(s.width, s.height) / 2 + 1e-9)
        }
        let shut = holeShape(line, openness: 0, edge: .soft)
        XCTAssertEqual(shut.width, 0)
        XCTAssertEqual(shut.height, 0)
        XCTAssertEqual(holeShape(line, openness: .nan, edge: .soft).width, 0)
        XCTAssertEqual(holeShape(line, openness: 7, edge: .soft).width, holeShape(line, openness: 1, edge: .soft).width)
    }

    func testSoftKeepsBothHolesHardKeepsTheLineOnStagesOnlyOpenAtOnce() {
        let both = [hole(.close, 1000, 300, key: "line:0"), hole(.open, 1000, 600, key: "line:1")]
        XCTAssertEqual(holesFor(.soft, both).count, 2)
        let hard = holesFor(.hard, both)
        XCTAssertEqual(hard.count, 1)
        guard let first = hard.first else { return XCTFail("no hole left") }
        XCTAssertEqual(first.key, "line:1")
        XCTAssertEqual(holeOpenness(first.motion, startMs: first.startMs, durationMs: first.durationMs, nowMs: 1000), 1)
        XCTAssertEqual(holesFor(.hard, [hole(.close, 1000, 300)]).count, 0)
    }

    func testTheHolesStopFollowingTheClockOnceTheLastOneHasFinished() {
        XCTAssertEqual(holesSettleAtMs([]), -.infinity)
        XCTAssertEqual(holesSettleAtMs([hole(.close, 1000, 300), hole(.open, 1000, 600)]), 1600)
    }
}
