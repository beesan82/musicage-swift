import Foundation
import XCTest
@testable import MusicageCore

// Port of the Expo test src/visualizer/patterns/__tests__/wave.test.ts
// (build 15b): `wave` 波形の線 (design spec §9.1, foot pattern).
// Unverified: this VM has no Swift toolchain; these run first on Codemagic.

private let waveRow = VizRow(x: 24, width: 342, baseline: 700)
private let waveLoud = earLevelFromDb(-38)

private func waveInput(_ band: Double, silence: Double = 0) -> WaveInput {
    WaveInput(low: band, mid: band, high: band, silence: silence, gain: VizDiscipline.gain)
}

private struct WaveRunState {
    var level: Double
    var presence: Double
    var head: Double
    var history: [Double]
    var settled: Bool
}

/// Runs frames of `dtMs` and returns the state and the history, as the
/// renderer would.
private func waveRun(
    _ frames: Int,
    _ dtMs: Double,
    _ feed: (Int) -> WaveInput,
    start: WaveRunState = WaveRunState(level: 0, presence: 0, head: 0, history: waveEmptyHistory(), settled: false)
) -> WaveRunState {
    var s = start
    s.settled = false
    for i in 0..<frames {
        let f = waveFrame(
            level: s.level, presence: s.presence, head: s.head, flat: waveFlat(s.history), input: feed(i), dtMs: dtMs
        )
        s.level = f.level
        s.presence = f.presence
        s.head = f.head
        if f.clear {
            s.history = waveEmptyHistory()
        } else {
            for _ in 0..<f.pushes { s.history = wavePush(s.history, level: f.level) }
        }
        s.settled = f.settled
    }
    return s
}

final class WaveTests: XCTestCase {
    func testAboutThreeSecondsOfHistoryAcrossTheRow() {
        let ms = Double(WaveConstants.samples) * WaveConstants.stepMs
        XCTAssertGreaterThanOrEqual(ms, 2800)
        XCTAssertLessThanOrEqual(ms, 3300)
        XCTAssertEqual(waveEmptyHistory().count, WaveConstants.samples + 1)
    }

    func testTheLineAndTwoFainterLowerAfterLinesWithinTheFootCap() {
        let lines = WaveConstants.lines
        XCTAssertEqual(lines.count, 3)
        for line in lines { XCTAssertLessThanOrEqual(line.opacity, VizDiscipline.footOpacityMax) }
        XCTAssertLessThan(lines[1].opacity, lines[0].opacity)
        XCTAssertLessThan(lines[2].opacity, lines[1].opacity)
        XCTAssertGreaterThan(lines[1].lag, 0)
        XCTAssertGreaterThan(lines[2].lag, lines[1].lag)
    }

    func testLouderBandsLiftTheLevelSilenceAndBrokenReadingsGiveNothing() {
        let g = VizDiscipline.gain
        let q = earLevelFromDb(-60)
        let soft = waveLevelTarget(low: q, mid: q, high: q, silence: 0, gain: g)
        let loud = waveLevelTarget(low: waveLoud, mid: waveLoud, high: waveLoud, silence: 0, gain: g)
        XCTAssertGreaterThan(loud, soft)
        XCTAssertLessThanOrEqual(loud, 1)
        XCTAssertEqual(waveLevelTarget(low: waveLoud, mid: waveLoud, high: waveLoud, silence: 1, gain: g), 0)
        XCTAssertLessThanOrEqual(waveLevelTarget(low: .nan, mid: -1, high: .infinity, silence: 0, gain: g), 1)
        // Low-leaning: the low band alone lifts it more than the high band alone.
        XCTAssertGreaterThan(
            waveLevelTarget(low: waveLoud, mid: 0, high: 0, silence: 0, gain: g),
            waveLevelTarget(low: 0, mid: 0, high: waveLoud, silence: 0, gain: g)
        )
    }

    func testNewestSampleJoinsAtTheRightAndMovesAtMostAThirdOfTheTravel() {
        var h = waveEmptyHistory()
        h = wavePush(h, level: 1)
        XCTAssertEqual(h[h.count - 1], WaveConstants.slopeMax, accuracy: 1e-9)
        XCTAssertEqual(h.count, WaveConstants.samples + 1)
        // Full, nothing, full … every sample: the steps never exceed the cap.
        for i in 0..<200 { h = wavePush(h, level: i % 2 == 0 ? 1 : 0) }
        for i in 1..<h.count {
            XCTAssertLessThanOrEqual(abs(h[i] - h[i - 1]) * WaveConstants.span, 12 + 1e-9)
        }
        for v in wavePush(h, level: .nan) { XCTAssertGreaterThanOrEqual(v, 0) }
    }

    func testRightIsNowOneStepPerPushAndTheSlideIsContinuous() {
        var h = waveEmptyHistory()
        h = wavePush(h, level: 1)
        let before = wavePoints(h, row: waveRow, lag: 0, scale: 1)
        let after = wavePoints(wavePush(h, level: 0.3), row: waveRow, lag: 0, scale: 1)
        let step = waveStepPx(waveRow.width)
        // The raised sample was the last point; after a push it is the one before.
        XCTAssertEqual(after[after.count - 2].y, before[before.count - 1].y, accuracy: 1e-9)
        XCTAssertEqual(after[after.count - 2].x, before[before.count - 1].x - step, accuracy: 1e-9)
        // Sliding the head to 1 moves every point a step left: where the next push puts it.
        XCTAssertEqual(waveSlideX(head: 1, width: waveRow.width), -step, accuracy: 1e-9)
        XCTAssertEqual(waveSlideX(head: 0, width: waveRow.width), 0)
        XCTAssertEqual(waveSlideX(head: 0, width: waveRow.width).sign, .plus)
    }

    func testEveryPointStaysInTheBandAtAnyHistory() {
        var h = waveEmptyHistory()
        for _ in 0..<80 { h = wavePush(h, level: 1) }
        for line in WaveConstants.lines {
            for p in wavePoints(h, row: waveRow, lag: line.lag, scale: line.scale) {
                XCTAssertLessThanOrEqual(p.y, waveBaseY(waveRow.baseline))
                XCTAssertGreaterThanOrEqual(p.y, waveRow.baseline - MeterConstants.maxHeight)
            }
        }
    }

    func testAnAfterLineIsLowerAndLaterThanTheLine() {
        var h = waveEmptyHistory()
        for _ in 0..<10 { h = wavePush(h, level: 1) }
        let main = wavePoints(h, row: waveRow, lag: 0, scale: 1)
        let after = wavePoints(h, row: waveRow, lag: 2, scale: WaveConstants.lines[1].scale)
        let topMain = main.map(\.y).min()!
        let topAfter = after.map(\.y).min()!
        XCTAssertGreaterThan(topAfter, topMain)
        // Later: where the line first rises, the after-line is still on its base.
        let base = waveBaseY(waveRow.baseline)
        guard let firstRise = main.firstIndex(where: { $0.y < base }) else {
            return XCTFail("the line never rose")
        }
        XCTAssertEqual(after[firstRise].y, base)
    }

    func testWithSoundItPushesEvery48msAndComesUpToFullPresence() {
        let r = waveRun(60, 16) { _ in waveInput(waveLoud) }
        XCTAssertGreaterThan(r.presence, 0.99)
        XCTAssertGreaterThan(r.level, 0.5)
        XCTAssertTrue(r.history.contains { $0 > 0 })
        // 60 frames × 16 ms = 960 ms = 20 pushes: the 20 newest samples are up.
        let up = r.history.filter { $0 > 0 }.count
        XCTAssertGreaterThanOrEqual(up, 19)
        XCTAssertLessThanOrEqual(up, 21)
    }

    func testALateFrameCountsAs50msAndNoTimeChangesNothing() {
        let late = waveFrame(level: 0.4, presence: 1, head: 0.5, flat: true, input: waveInput(waveLoud), dtMs: 5000)
        let capped = waveFrame(level: 0.4, presence: 1, head: 0.5, flat: true, input: waveInput(waveLoud), dtMs: 50)
        XCTAssertEqual(late, capped)
        XCTAssertEqual(late.pushes, 1)
        for dt in [0, -16, Double.nan] {
            let f = waveFrame(level: 0.4, presence: 1, head: 0.5, flat: true, input: waveInput(waveLoud), dtMs: dt)
            XCTAssertEqual(f.head, 0.5)
            XCTAssertEqual(f.pushes, 0)
            XCTAssertEqual(f.presence, 1)
        }
    }

    func testInSilenceTheLineLaysDownIsClearedOnceThenNothingMoves() {
        let playing = waveRun(120, 16) { _ in waveInput(waveLoud) }
        let quiet = waveRun(120, 16, { _ in waveInput(waveLoud, silence: 1) }, start: playing)
        XCTAssertEqual(quiet.presence, 0)
        XCTAssertEqual(quiet.level, 0)
        XCTAssertTrue(waveFlat(quiet.history))
        XCTAssertTrue(quiet.settled)
        let again = waveFrame(
            level: quiet.level, presence: quiet.presence, head: quiet.head, flat: true,
            input: waveInput(waveLoud, silence: 1), dtMs: 16
        )
        XCTAssertEqual(again.level, 0)
        XCTAssertEqual(again.presence, 0)
        XCTAssertEqual(again.head, quiet.head)
        XCTAssertEqual(again.pushes, 0)
        XCTAssertFalse(again.clear)
        XCTAssertTrue(again.settled)
    }

    func testWorstCaseKeepsWithinTheCapsOnEveryScreenAndNoFlash() {
        let budget = waveBudget()
        XCTAssertEqual(budget.flashArea, 0)
        XCTAssertEqual(budget.flashInk, 0)
        for (w, h) in [(375.0, 667.0), (390.0, 844.0), (430.0, 932.0)] {
            XCTAssertTrue(lightBudgetOf(budget, screenWidth: w, screenHeight: h).ok, "\(w)×\(h)")
        }
        // The budget is not below what a full, jagged line actually inks.
        var hist = waveEmptyHistory()
        for i in 0..<200 { hist = wavePush(hist, level: i % 2 == 0 ? 1 : 0) }
        var inked = 0.0
        for line in WaveConstants.lines {
            let pts = wavePoints(hist, row: VizRow(x: 0, width: 430, baseline: 700), lag: line.lag, scale: line.scale)
            for i in 1..<pts.count {
                inked += hypot(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y) * line.width * line.opacity
            }
        }
        // The drawn polyline has one step more than the row (one off each edge, clipped): compare per step.
        let samples = Double(WaveConstants.samples)
        XCTAssertGreaterThanOrEqual(budget.steadyInk * (samples / (samples - 1)), inked)
    }
}
