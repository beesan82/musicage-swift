import Foundation
import XCTest
@testable import MusicageCore

// BRIEF25: the `stipple` back pattern (src/visualizer/patterns/stipple.ts and
// StipplePattern.tsx in the Expo repo, c6539cd). The values are worked by
// hand from the Expo constants. Synthetic feature values only: no audio, no
// song. Unverified: this VM has no Swift toolchain; these run first on
// Codemagic.
final class StippleTests: XCTestCase {
    private let frameMs: Double = 1000.0 / 60.0
    private let area = VizArea(left: 24, right: 366, top: 75, bottom: 605)
    private let eps = 1e-9

    private var geometry: VizGeometry {
        VizGeometry(
            row: VizRow(x: 24, width: 342, baseline: 605), area: area, focus: UvPoint(x: 0.5, y: 0.4),
            viewportWidth: 390, viewportHeight: 844
        )
    }

    private var noArea: VizGeometry {
        VizGeometry(
            row: VizRow(x: 24, width: 342, baseline: 605), area: nil, focus: UvPoint(x: 0.5, y: 0.4),
            viewportWidth: 390, viewportHeight: 844
        )
    }

    /// A loud room with a fresh onset on a 120 BPM beat.
    private func loud(onsetAtMs: Double = 9000) -> VizFrameInput {
        VizFrameInput(
            low: 1, mid: 1, high: 1, energy: 0.5, onsetAtMs: onsetAtMs,
            confidence: 0.9, silence: 0, pulse: 1, periodMs: 500
        )
    }

    /// A room with sound but flat bands (the followers stay at 0), so a
    /// frame test sees the swell alone.
    private func beat(
        onsetAtMs: Double = 0, confidence: Double = 0.9, periodMs: Double = 500, silence: Double = 0
    ) -> StippleInput {
        StippleInput(onsetAtMs: onsetAtMs, confidence: confidence, periodMs: periodMs, silence: silence)
    }

    private func dots(_ mark: VizMark?) -> (points: [VizPoint], r: Double)? {
        guard let mark, case let .dots(points, r) = mark.shape else { return nil }
        return (points, r)
    }

    // MARK: stipple.ts

    func testConstantsAreExpos() {
        XCTAssertEqual(StippleConstants.cols, 12)
        XCTAssertEqual(StippleConstants.rows, 24)
        XCTAssertEqual(StippleConstants.rMin, 1)
        XCTAssertEqual(StippleConstants.rMax, 2.5)
        XCTAssertEqual(StippleConstants.opacity, 0.4)
        XCTAssertEqual(StippleConstants.tauMs, 120)
        XCTAssertEqual(StippleConstants.waveGain, 0.5)
        XCTAssertEqual(StippleConstants.waveWidth, 0.12)
        XCTAssertEqual(StippleConstants.wavePeriodShare, 0.8)
        XCTAssertEqual(StippleConstants.waveMs, 400)
        XCTAssertEqual(StippleConstants.waveMinMs, 200)
        XCTAssertEqual(StippleConstants.waveMaxMs, 600)
        XCTAssertEqual(StippleConstants.beatConfidence, 0.5)
        XCTAssertEqual(StippleConstants.plateRMin, 1.25)
        XCTAssertEqual(StippleConstants.plateRMax, 3)
        XCTAssertEqual(StippleConstants.plateOpacity, 0.5)
        XCTAssertEqual(StippleConstants.reachMax, 1.35)
    }

    func testTheLookIsDarkerAndLargerOnTheNameplateAndUnderTheBackCaps() {
        XCTAssertEqual(stippleLook(), StippleLook(rMin: 1, rMax: 2.5, opacity: 0.4))
        XCTAssertEqual(stippleLook(.standard), stippleLook())
        XCTAssertEqual(stippleLook(.plate), StippleLook(rMin: 1.25, rMax: 3, opacity: 0.5))
        XCTAssertLessThanOrEqual(stippleLook().opacity, VizDiscipline.backOpacityMax)
        XCTAssertLessThanOrEqual(stippleLook(.plate).opacity, VizDiscipline.plateBackOpacityMax)
    }

    func testTheFootRowReadsTheLowBandTheTopRowTheHigh() {
        XCTAssertEqual(stippleRowAt(0), 0)
        XCTAssertEqual(stippleRowAt(23), 1)
        XCTAssertEqual(stippleBandAt(0, low: 0.2, mid: 0.5, high: 0.9), 0.2, accuracy: 1e-12)
        XCTAssertEqual(stippleBandAt(23, low: 0.2, mid: 0.5, high: 0.9), 0.9, accuracy: 1e-12)
        // Row 11 is just under the middle (11/23), row 12 just over (12/23).
        XCTAssertEqual(
            stippleBandAt(11, low: 0.2, mid: 0.5, high: 0.9),
            0.2 + 0.3 * ((11.0 / 23.0) / 0.5), accuracy: 1e-12
        )
        XCTAssertEqual(
            stippleBandAt(12, low: 0.2, mid: 0.5, high: 0.9),
            0.5 + 0.4 * ((12.0 / 23.0 - 0.5) / 0.5), accuracy: 1e-12
        )
        // Upward only: with the bands in order, no row reads under the one below.
        for row in 1..<StippleConstants.rows {
            XCTAssertGreaterThan(
                stippleBandAt(row, low: 0.2, mid: 0.5, high: 0.9),
                stippleBandAt(row - 1, low: 0.2, mid: 0.5, high: 0.9)
            )
        }
        // Broken readings never pass 0..1.
        XCTAssertEqual(stippleBandAt(0, low: .nan, mid: 0.5, high: 0.9), 0)
        XCTAssertEqual(stippleBandAt(0, low: 7, mid: 0.5, high: 0.9), 1)
        XCTAssertEqual(stippleBandAt(23, low: 0.2, mid: 0.5, high: -3), 0)
    }

    func testTheCrestComesInUnderTheFootAndGoesOutOverTheTop() {
        XCTAssertEqual(stippleCrest(0), -0.12, accuracy: 1e-12)
        XCTAssertEqual(stippleCrest(0.5), 0.5, accuracy: 1e-12)
        XCTAssertEqual(stippleCrest(1), 1.12, accuracy: 1e-12)
        XCTAssertEqual(stippleCrest(-1), stippleCrest(0))
        XCTAssertEqual(stippleCrest(2), stippleCrest(1))
        XCTAssertEqual(stippleCrest(.nan), stippleCrest(1))
    }

    func testTheSwellIsATentAboutTheCrestOneAtATime() {
        // At the start the crest is a tent's half-width under the foot row:
        // nothing is swollen yet.
        for row in 0..<StippleConstants.rows {
            XCTAssertEqual(stippleSwellAt(row, progress: 0), 0)
        }
        // The crest on the foot row, then on the top row.
        let atFoot = 0.12 / 1.24
        XCTAssertEqual(stippleSwellAt(0, progress: atFoot), 1, accuracy: eps)
        XCTAssertEqual(stippleSwellAt(23, progress: atFoot), 0)
        let atTop = 1.12 / 1.24
        XCTAssertEqual(stippleSwellAt(23, progress: atTop), 1, accuracy: eps)
        XCTAssertEqual(stippleSwellAt(0, progress: atTop), 0)
        // Halfway the crest is at 0.5: row 11 (11/23) is 1/46 under it.
        XCTAssertEqual(stippleSwellAt(11, progress: 0.5), 1 - (0.5 - 11.0 / 23.0) / 0.12, accuracy: eps)
        // Over, or broken: no swell anywhere.
        for row in 0..<StippleConstants.rows {
            XCTAssertEqual(stippleSwellAt(row, progress: 1), 0)
            XCTAssertEqual(stippleSwellAt(row, progress: 1.5), 0)
            XCTAssertEqual(stippleSwellAt(row, progress: -0.1), 0)
            XCTAssertEqual(stippleSwellAt(row, progress: .nan), 0)
        }
        // Never more rows at once than the budget counts, and through the
        // middle of the run always some.
        XCTAssertEqual(stippleSwellRowsMax(), 7)
        for step in 0...100 {
            let progress = Double(step) / 100
            let touched = (0..<StippleConstants.rows).filter { stippleSwellAt($0, progress: progress) > 0 }.count
            XCTAssertLessThanOrEqual(touched, stippleSwellRowsMax())
            if step >= 10 && step <= 90 { XCTAssertGreaterThan(touched, 0) }
            for row in 0..<StippleConstants.rows {
                let s = stippleSwellAt(row, progress: progress)
                XCTAssertGreaterThanOrEqual(s, 0)
                XCTAssertLessThanOrEqual(s, 1)
            }
        }
    }

    func testARadiusStaysBetweenTheSmallestAndTheLargest() {
        XCTAssertEqual(stippleRadius(band: 0, swell: 0, strength: 0, rMin: 1, rMax: 2.5), 1)
        XCTAssertEqual(stippleRadius(band: 1, swell: 0, strength: 0, rMin: 1, rMax: 2.5), 2.5)
        XCTAssertEqual(stippleRadius(band: 0.5, swell: 0, strength: 0, rMin: 1, rMax: 2.5), 1.75, accuracy: 1e-12)
        // A whole swell adds STIPPLE_WAVE_GAIN to the reading: 0.2 + 0.5.
        XCTAssertEqual(stippleRadius(band: 0.2, swell: 1, strength: 1, rMin: 1, rMax: 2.5), 2.05, accuracy: 1e-12)
        // A swell without strength adds nothing.
        XCTAssertEqual(stippleRadius(band: 0.2, swell: 1, strength: 0, rMin: 1, rMax: 2.5), 1.3, accuracy: 1e-12)
        // Never past the largest, however loud and however strong.
        XCTAssertEqual(stippleRadius(band: 0.5, swell: 1, strength: 1, rMin: 1, rMax: 2.5), 2.5)
        XCTAssertEqual(stippleRadius(band: 0.9, swell: 1, strength: 1.35, rMin: 1, rMax: 2.5), 2.5)
        XCTAssertEqual(stippleRadius(band: 5, swell: 9, strength: 99, rMin: 1, rMax: 2.5), 2.5)
        // The strength is bounded by REACH_MAX: 0.5 × 1.35 = 0.675.
        XCTAssertEqual(stippleRadius(band: 0, swell: 1, strength: 99, rMin: 1, rMax: 2.5), 2.0125, accuracy: 1e-12)
        // Broken values answer nothing.
        XCTAssertEqual(stippleRadius(band: 0.3, swell: 1, strength: .nan, rMin: 1, rMax: 2.5), 1.45, accuracy: 1e-12)
        XCTAssertEqual(stippleRadius(band: 0.3, swell: 1, strength: -2, rMin: 1, rMax: 2.5), 1.45, accuracy: 1e-12)
        XCTAssertEqual(stippleRadius(band: .nan, swell: .nan, strength: 1, rMin: 1, rMax: 2.5), 1)
        XCTAssertEqual(stippleRadius(band: 1, swell: 0, strength: 0, rMin: .nan, rMax: 2.5), 2.5)
        XCTAssertEqual(stippleRadius(band: 1, swell: 1, strength: 1, rMin: 2, rMax: 1), 2)
    }

    func testTheSwellRunsTheGridInFourFifthsOfABeatWithinItsLimits() {
        XCTAssertEqual(stippleWaveMs(periodMs: 500), 400, accuracy: eps)
        XCTAssertEqual(stippleWaveMs(periodMs: 600), 480, accuracy: eps)
        XCTAssertEqual(stippleWaveMs(periodMs: 250), 200, accuracy: eps)
        XCTAssertEqual(stippleWaveMs(periodMs: 200), 200)
        XCTAssertEqual(stippleWaveMs(periodMs: 750), 600, accuracy: eps)
        XCTAssertEqual(stippleWaveMs(periodMs: 1000), 600)
        // Without a period: STIPPLE_WAVE_MS.
        XCTAssertEqual(stippleWaveMs(periodMs: 0), 400)
        XCTAssertEqual(stippleWaveMs(periodMs: -3), 400)
        XCTAssertEqual(stippleWaveMs(periodMs: .nan), 400)
        XCTAssertEqual(stippleWaveMs(periodMs: .infinity), 400)
    }

    // MARK: stippleFrame

    func testAFreshGridRestsWithNoSwellUnderWay() {
        XCTAssertEqual(
            StippleState(),
            StippleState(low: 0, mid: 0, high: 0, progress: 1, waveMs: 400, strength: 0, flash: 0, onsetSeenAtMs: 0)
        )
        // A room with sound but no beat: nothing moves.
        let f = stippleFrame(StippleState(), beat(), dtMs: 16)
        XCTAssertEqual(f.state, StippleState())
        XCTAssertTrue(f.settled)
    }

    func testABeatStartsOneSwellFromTheFootWithItsLight() {
        let f = stippleFrame(StippleState(), beat(onsetAtMs: 1000), dtMs: 16)
        XCTAssertEqual(f.state.progress, 0)
        XCTAssertEqual(f.state.waveMs, 400, accuracy: eps)
        XCTAssertEqual(f.state.strength, 1)
        XCTAssertEqual(f.state.flash, 1)
        XCTAssertEqual(f.state.onsetSeenAtMs, 1000)
        XCTAssertFalse(f.settled)
        // The same onset again is not a new beat: the swell runs on (16 ms of
        // 400), its light decaying with the beat flash's 120 ms.
        let g = stippleFrame(f.state, beat(onsetAtMs: 1000), dtMs: 16)
        XCTAssertEqual(g.state.progress, 16.0 / 400.0, accuracy: 1e-12)
        XCTAssertEqual(g.state.strength, 1)
        XCTAssertEqual(g.state.flash, exp(-16.0 / 120.0), accuracy: 1e-12)
        XCTAssertEqual(g.state.onsetSeenAtMs, 1000)
        XCTAssertFalse(g.settled)
        // An older onset is no beat either.
        let h = stippleFrame(g.state, beat(onsetAtMs: 400), dtMs: 16)
        XCTAssertEqual(h.state.progress, 32.0 / 400.0, accuracy: 1e-12)
        XCTAssertEqual(h.state.onsetSeenAtMs, 1000)
    }

    func testAGuessedBeatBarelySwellsAndABeatOfNoConfidenceStartsNone() {
        let guessed = stippleFrame(StippleState(), beat(onsetAtMs: 1000, confidence: 0.25), dtMs: 16)
        XCTAssertEqual(guessed.state.progress, 0)
        XCTAssertEqual(guessed.state.strength, 0.5, accuracy: 1e-12)
        XCTAssertEqual(guessed.state.flash, 0.5, accuracy: 1e-12)
        // At STIPPLE_BEAT_CONFIDENCE and over, the swell is whole.
        XCTAssertEqual(stippleFrame(StippleState(), beat(onsetAtMs: 1000, confidence: 0.5), dtMs: 16).state.strength, 1)
        XCTAssertEqual(stippleFrame(StippleState(), beat(onsetAtMs: 1000, confidence: 4), dtMs: 16).state.strength, 1)
        for confidence in [0, -1, Double.nan] {
            let none = stippleFrame(StippleState(), beat(onsetAtMs: 1000, confidence: confidence), dtMs: 16)
            XCTAssertEqual(none.state.progress, 1)
            XCTAssertEqual(none.state.strength, 0)
            XCTAssertEqual(none.state.flash, 0)
            // The onset is still marked seen, and nothing drawn moved.
            XCTAssertEqual(none.state.onsetSeenAtMs, 1000)
            XCTAssertTrue(none.settled)
        }
    }

    func testInSilenceNoSwellStartsAndOneUnderWayRunsOut() {
        let quiet = stippleFrame(StippleState(), beat(onsetAtMs: 1000, silence: 1), dtMs: 16)
        XCTAssertEqual(quiet.state.progress, 1)
        XCTAssertEqual(quiet.state.strength, 0)
        XCTAssertEqual(quiet.state.flash, 0)
        XCTAssertEqual(quiet.state.onsetSeenAtMs, 1000)

        var state = stippleFrame(StippleState(), beat(onsetAtMs: 1000), dtMs: 16).state
        var last = state.progress
        // 400 ms at 16 ms a frame is 25 frames; 30 to be clear of rounding.
        for _ in 0..<30 {
            let f = stippleFrame(state, beat(onsetAtMs: 1000, silence: 1), dtMs: 16)
            XCTAssertGreaterThanOrEqual(f.state.progress, last)
            last = f.state.progress
            state = f.state
        }
        XCTAssertEqual(state.progress, 1)
        XCTAssertEqual(state.strength, 0)
        XCTAssertEqual(state.flash, 0)
        // Then the grid is at rest: a frame changes nothing.
        let rest = stippleFrame(state, beat(onsetAtMs: 1000, silence: 1), dtMs: 16)
        XCTAssertTrue(rest.settled)
        XCTAssertEqual(rest.state, state)
    }

    func testTheNextBeatStartsTheSwellAgainFromTheFootAtItsOwnSpeed() {
        var state = stippleFrame(StippleState(), beat(onsetAtMs: 1000), dtMs: 16).state
        for _ in 0..<5 {
            // A slower beat's period meanwhile does not change the swell
            // under way: its speed was fixed when it started.
            state = stippleFrame(state, beat(onsetAtMs: 1000, periodMs: 1000), dtMs: 16).state
        }
        XCTAssertEqual(state.progress, 5 * 16.0 / 400.0, accuracy: 1e-12)
        XCTAssertEqual(state.waveMs, 400, accuracy: eps)
        let next = stippleFrame(state, beat(onsetAtMs: 1250, confidence: 0.3, periodMs: 250), dtMs: 16)
        XCTAssertEqual(next.state.progress, 0)
        XCTAssertEqual(next.state.waveMs, 200, accuracy: eps)
        XCTAssertEqual(next.state.strength, 0.6, accuracy: 1e-12)
        XCTAssertEqual(next.state.flash, 0.6, accuracy: 1e-12)
        XCTAssertEqual(next.state.onsetSeenAtMs, 1250)
    }

    func testALateFrameNeverJumpsAndAFrameWithoutTimeMovesNothing() {
        let started = stippleFrame(StippleState(), beat(onsetAtMs: 1000), dtMs: 16).state
        // 5 s late counts as VIZ_MAX_DT_MS (50 ms of 400).
        let late = stippleFrame(started, beat(onsetAtMs: 1000), dtMs: 5000)
        XCTAssertEqual(late.state.progress, 50.0 / 400.0, accuracy: 1e-12)
        XCTAssertEqual(late.state.flash, exp(-50.0 / 120.0), accuracy: 1e-12)
        for dt in [0, -16, Double.nan] {
            let still = stippleFrame(started, beat(onsetAtMs: 1000), dtMs: dt)
            XCTAssertEqual(still.state, started)
            XCTAssertTrue(still.settled)
        }
    }

    func testTheRowsFollowTheirBandsAndFallInSilence() {
        let sound = StippleInput(low: 1, mid: 1, high: 1)
        let first = stippleFrame(StippleState(), sound, dtMs: 16)
        // A band at full reading, one frame of the 120 ms follower.
        XCTAssertEqual(first.state.low, 1 - exp(-16.0 / 120.0), accuracy: 1e-12)
        XCTAssertEqual(first.state.mid, first.state.low)
        XCTAssertEqual(first.state.high, first.state.low)
        XCTAssertFalse(first.settled)
        var state = first.state
        for _ in 0..<200 { state = stippleFrame(state, sound, dtMs: 16).state }
        XCTAssertEqual(state.low, 1)
        XCTAssertEqual(state.high, 1)
        XCTAssertTrue(stippleFrame(state, sound, dtMs: 16).settled)
        let silent = StippleInput(low: 1, mid: 1, high: 1, silence: 1)
        for _ in 0..<200 { state = stippleFrame(state, silent, dtMs: 16).state }
        XCTAssertEqual(state.low, 0)
        XCTAssertEqual(state.mid, 0)
        XCTAssertEqual(state.high, 0)
        XCTAssertTrue(stippleFrame(state, silent, dtMs: 16).settled)
    }

    func testABrokenStateComesBackToRest() {
        let broken = StippleState(
            low: .nan, mid: -4, high: .infinity, progress: .nan, waveMs: -1,
            strength: .infinity, flash: .nan, onsetSeenAtMs: 0
        )
        let f = stippleFrame(broken, beat(silence: 1), dtMs: 16)
        XCTAssertEqual(f.state.low, 0)
        XCTAssertEqual(f.state.mid, 0)
        XCTAssertEqual(f.state.progress, 1)
        XCTAssertEqual(f.state.waveMs, 400)
        XCTAssertEqual(f.state.strength, 0)
        XCTAssertEqual(f.state.flash, 0)
        XCTAssertGreaterThanOrEqual(f.state.high, 0)
        XCTAssertLessThanOrEqual(f.state.high, 1)
        XCTAssertFalse(f.settled)
    }

    func testTheSameFramesGiveTheSameGrid() {
        func run() -> (PatternRunner, [VizDrawing]) {
            var runner = PatternRunner(songSeed: 7)
            var drawings: [VizDrawing] = []
            for i in 0..<90 {
                // A beat every 30 frames, the bands rising and falling.
                let level = 0.4 + 0.3 * sin(Double(i) / 9)
                let input = VizFrameInput(
                    low: level, mid: 0.5, high: 1 - level, energy: 0.5,
                    onsetAtMs: 1000 + Double(i / 30) * 500, confidence: 0.7,
                    silence: 0, pulse: 0, periodMs: 500
                )
                runner.step([.stipple], input: input, geometry: geometry, dtMs: frameMs, reducedMotion: false)
                drawings.append(runner.drawing(.stipple, geometry: geometry, presence: .standard, reducedMotion: false))
            }
            return (runner, drawings)
        }
        let first = run()
        let second = run()
        XCTAssertEqual(first.0, second.0)
        XCTAssertEqual(first.1, second.1)
        // Something did move on the way.
        XCTAssertNotEqual(first.1.first, first.1.last)
    }

    // MARK: the dots' places

    func testEveryRowHasTwelveDotsInsetByTheLargestRadius() {
        let foot = stippleRowPoints(0, area: area, inset: 2.5)
        XCTAssertEqual(foot.count, 12)
        // The area is 342 × 530; inset by 2.5 the grid spans 337 × 525.
        XCTAssertEqual(foot[0].x, 26.5, accuracy: eps)
        XCTAssertEqual(foot[1].x, 26.5 + 337.0 / 11.0, accuracy: eps)
        XCTAssertEqual(foot[11].x, 363.5, accuracy: eps)
        for p in foot { XCTAssertEqual(p.y, 602.5, accuracy: eps) }
        let top = stippleRowPoints(23, area: area, inset: 2.5)
        for p in top { XCTAssertEqual(p.y, 77.5, accuracy: eps) }
        XCTAssertEqual(top.map(\.x), foot.map(\.x))
        // Row 1 stands 525 / 23 above the foot.
        XCTAssertEqual(stippleRowPoints(1, area: area, inset: 2.5)[0].y, 602.5 - 525.0 / 23.0, accuracy: eps)
        // No dot at its largest ever leaves the area, at either presence.
        for presence in VisualizerPresence.allCases {
            let rMax = stippleLook(presence).rMax
            for row in 0..<StippleConstants.rows {
                for p in stippleRowPoints(row, area: area, inset: rMax) {
                    XCTAssertGreaterThanOrEqual(p.x - rMax, area.left - eps)
                    XCTAssertLessThanOrEqual(p.x + rMax, area.right + eps)
                    XCTAssertGreaterThanOrEqual(p.y - rMax, area.top - eps)
                    XCTAssertLessThanOrEqual(p.y + rMax, area.bottom + eps)
                }
            }
        }
        // The same area gives the same places.
        XCTAssertEqual(stippleRowPoints(7, area: area, inset: 2.5), stippleRowPoints(7, area: area, inset: 2.5))
    }

    func testAnAreaTooSmallForTheInsetHasNoDotsAndABrokenInsetIsNone() {
        XCTAssertEqual(stippleRowPoints(0, area: VizArea(left: 0, right: 4, top: 0, bottom: 100), inset: 2.5), [])
        XCTAssertEqual(stippleRowPoints(0, area: VizArea(left: 0, right: 100, top: 0, bottom: 4), inset: 2.5), [])
        let plain = stippleRowPoints(0, area: area, inset: .nan)
        XCTAssertEqual(plain.count, 12)
        XCTAssertEqual(plain[0].x, 24, accuracy: eps)
        XCTAssertEqual(plain[11].x, 366, accuracy: eps)
        XCTAssertEqual(plain[0].y, 605, accuracy: eps)
    }

    // MARK: the light caps

    func testTheBudgetIsEveryDotAtItsLargestAndTheSwellsRowsLit() {
        // 288 dots × π·2.5² × 0.4 = 720π; 7 rows × 12 × π·2.5² = 525π.
        let standard = stippleBudget()
        XCTAssertEqual(standard.steadyInk, 720 * Double.pi, accuracy: 1e-6)
        XCTAssertEqual(standard.flashArea, 525 * Double.pi, accuracy: 1e-6)
        XCTAssertEqual(standard.flashInk, 210 * Double.pi, accuracy: 1e-6)
        // 288 × π·3² × 0.5 = 1296π; 84 × π·3² = 756π.
        let plate = stippleBudget(.plate)
        XCTAssertEqual(plate.steadyInk, 1296 * Double.pi, accuracy: 1e-6)
        XCTAssertEqual(plate.flashArea, 756 * Double.pi, accuracy: 1e-6)
        XCTAssertEqual(plate.flashInk, 378 * Double.pi, accuracy: 1e-6)
    }

    func testBothLooksKeepWithinTheCapsOnTheSmallestScreen() {
        // 375 × 667 = 250 125 px²: 255 × 720π / 250125 ≈ 2.31 of 3.
        let light = lightBudgetOf(stippleBudget(), screenWidth: 375, screenHeight: 667)
        XCTAssertEqual(light.steady255, 2.306, accuracy: 0.005)
        XCTAssertEqual(light.flash255, 0.673, accuracy: 0.005)
        XCTAssertEqual(light.flashFraction, 0.00659, accuracy: 0.0001)
        XCTAssertTrue(light.ok)
        // 255 × 1296π / 250125 ≈ 4.15 of the nameplate's 6.
        let plate = lightBudgetOf(stippleBudget(.plate), screenWidth: 375, screenHeight: 667, presence: .plate)
        XCTAssertEqual(plate.steady255, 4.151, accuracy: 0.005)
        XCTAssertEqual(plate.flash255, 1.211, accuracy: 0.005)
        XCTAssertEqual(plate.flashFraction, 0.00950, accuracy: 0.0001)
        XCTAssertTrue(plate.ok)
        // At the back patterns' cap of 0.45 it would stand too near the 3.
        XCTAssertGreaterThan(light.steady255 * VizDiscipline.backOpacityMax / StippleConstants.opacity, 2.5)
        for presence in VisualizerPresence.allCases {
            XCTAssertTrue(lightBudgetOf(
                stippleBudget(presence), screenWidth: 390, screenHeight: 844, presence: presence
            ).ok)
        }
    }

    // MARK: StipplePattern.tsx on PatternRunner

    func testASilentGridIsTwentyFourRowsOfTheSmallestDotsAndTheirUnlitTwins() {
        for presence in VisualizerPresence.allCases {
            let look = stippleLook(presence)
            let d = PatternRunner().drawing(.stipple, geometry: geometry, presence: presence, reducedMotion: false)
            XCTAssertNil(d.clip)
            XCTAssertEqual(d.marks.count, 48)
            for row in 0..<StippleConstants.rows {
                XCTAssertEqual(d.marks[row * 2].id, "stipple-row-\(row)")
                XCTAssertEqual(d.marks[row * 2 + 1].id, "stipple-flash-\(row)")
                let ink = d.marks[row * 2]
                let twin = d.marks[row * 2 + 1]
                guard let shape = dots(ink) else { return XCTFail("a row is dots") }
                XCTAssertEqual(shape.points, stippleRowPoints(row, area: area, inset: look.rMax))
                XCTAssertEqual(shape.r, look.rMin)
                XCTAssertEqual(ink.opacity, look.opacity)
                XCTAssertEqual(ink.color, .ink)
                // The twin lies on its row, in the accent, not lit.
                XCTAssertEqual(twin.shape, ink.shape)
                XCTAssertEqual(twin.color, .accent)
                XCTAssertEqual(twin.opacity, 0)
            }
        }
    }

    func testNothingIsDrawnWithoutAPrintArea() {
        var runner = PatternRunner()
        runner.step([.stipple], input: loud(), geometry: noArea, dtMs: frameMs, reducedMotion: false)
        for reducedMotion in [false, true] {
            XCTAssertEqual(
                runner.drawing(.stipple, geometry: noArea, presence: .standard, reducedMotion: reducedMotion),
                VizDrawing()
            )
        }
    }

    func testABeatsSwellLightsTheRowsItPassesAndNoDotGrowsPastTheLargest() {
        var runner = PatternRunner()
        // The beat's frame starts the swell under the foot; the next frame
        // brings it onto the foot rows.
        runner.step([.stipple], input: loud(), geometry: geometry, dtMs: frameMs, reducedMotion: false)
        XCTAssertEqual(runner.stipple.progress, 0)
        XCTAssertEqual(runner.stipple.strength, 1)
        XCTAssertEqual(runner.stipple.flash, 1)
        XCTAssertEqual(runner.stipple.waveMs, 400, accuracy: eps)
        runner.step([.stipple], input: loud(), geometry: geometry, dtMs: frameMs, reducedMotion: false)
        let s = runner.stipple
        XCTAssertEqual(s.progress, frameMs / 400, accuracy: 1e-12)
        for presence in VisualizerPresence.allCases {
            let look = stippleLook(presence)
            let d = runner.drawing(.stipple, geometry: geometry, presence: presence, reducedMotion: false)
            XCTAssertEqual(d.marks.count, 48)
            var lit = 0
            for row in 0..<StippleConstants.rows {
                guard let ink = d.mark("stipple-row-\(row)"), let twin = d.mark("stipple-flash-\(row)"),
                      let shape = dots(ink)
                else { return XCTFail("a row and its twin") }
                let expected = stippleRadius(
                    band: stippleBandAt(row, low: s.low, mid: s.mid, high: s.high),
                    swell: stippleSwellAt(row, progress: s.progress), strength: s.strength,
                    rMin: look.rMin, rMax: look.rMax
                )
                XCTAssertEqual(shape.r, expected, accuracy: 1e-12)
                XCTAssertGreaterThanOrEqual(shape.r, look.rMin)
                XCTAssertLessThanOrEqual(shape.r, look.rMax)
                // The ink keeps the look's opacity; only the twin's moves.
                XCTAssertEqual(ink.opacity, look.opacity)
                XCTAssertEqual(twin.shape, ink.shape)
                XCTAssertEqual(
                    twin.opacity, look.opacity * stippleLit(row, progress: s.progress, flash: s.flash),
                    accuracy: 1e-12
                )
                XCTAssertLessThanOrEqual(twin.opacity, look.opacity)
                if twin.opacity > 0 { lit += 1 }
            }
            // The foot rows are lit, the top is not yet.
            XCTAssertGreaterThan(lit, 0)
            XCTAssertLessThanOrEqual(lit, stippleSwellRowsMax())
            XCTAssertGreaterThan(d.mark("stipple-flash-0")?.opacity ?? 0, 0)
            XCTAssertEqual(d.mark("stipple-flash-23")?.opacity, 0)
            // The swollen foot row is larger than the row its swell has not reached.
            XCTAssertGreaterThan(dots(d.mark("stipple-row-0"))?.r ?? 0, dots(d.mark("stipple-row-23"))?.r ?? 0)
        }
    }

    func testTheLightIsTheFlashTimesTheSwellsShareAndNeverOverOne() {
        let atFoot = 0.12 / 1.24
        XCTAssertEqual(stippleLit(0, progress: atFoot, flash: 0.5), 0.5, accuracy: eps)
        XCTAssertEqual(stippleLit(0, progress: atFoot, flash: 3), 1, accuracy: eps)
        XCTAssertEqual(stippleLit(23, progress: atFoot, flash: 1), 0)
        XCTAssertEqual(stippleLit(0, progress: atFoot, flash: 0), 0)
        XCTAssertEqual(stippleLit(0, progress: atFoot, flash: .nan), 0)
        XCTAssertEqual(stippleLit(0, progress: 1, flash: 1), 0)
    }

    func testALoudRoomWithoutABeatFillsTheDotsAndLightsNothing() {
        var runner = PatternRunner()
        let steady = VizFrameInput(low: 1, mid: 1, high: 1, energy: 0.5, silence: 0)
        for _ in 0..<120 {
            runner.step([.stipple], input: steady, geometry: geometry, dtMs: frameMs, reducedMotion: false)
        }
        XCTAssertEqual(runner.stipple.low, 1)
        XCTAssertEqual(runner.stipple.progress, 1)
        let d = runner.drawing(.stipple, geometry: geometry, presence: .standard, reducedMotion: false)
        for row in 0..<StippleConstants.rows {
            XCTAssertEqual(dots(d.mark("stipple-row-\(row)"))?.r, StippleConstants.rMax)
            XCTAssertEqual(d.mark("stipple-flash-\(row)")?.opacity, 0)
        }
        // Once there, a frame writes nothing.
        let settled = runner
        runner.step([.stipple], input: steady, geometry: geometry, dtMs: frameMs, reducedMotion: false)
        XCTAssertEqual(runner, settled)
    }

    func testUnderReducedMotionTheGridIsTheStillPrintOfTheSmallestDots() {
        // Music first, a swell under way …
        var runner = PatternRunner()
        for _ in 0..<6 {
            runner.step([.stipple], input: loud(), geometry: geometry, dtMs: frameMs, reducedMotion: false)
        }
        XCTAssertGreaterThan(runner.stipple.low, 0)
        XCTAssertLessThan(runner.stipple.progress, 1)
        let before = runner.stipple
        // … then the setting comes on: no frame runs, the state rests.
        runner.step([.stipple], input: loud(onsetAtMs: 9500), geometry: geometry, dtMs: frameMs, reducedMotion: true)
        XCTAssertEqual(runner.stipple, StippleState(waveMs: before.waveMs, onsetSeenAtMs: before.onsetSeenAtMs))
        for presence in VisualizerPresence.allCases {
            let look = stippleLook(presence)
            let d = runner.drawing(.stipple, geometry: geometry, presence: presence, reducedMotion: true)
            XCTAssertEqual(d.marks.map(\.id), (0..<StippleConstants.rows).map { "stipple-row-\($0)" })
            for (row, mark) in d.marks.enumerated() {
                guard let shape = dots(mark) else { return XCTFail("a row is dots") }
                XCTAssertEqual(shape.r, look.rMin)
                XCTAssertEqual(shape.points, stippleRowPoints(row, area: area, inset: look.rMax))
                XCTAssertEqual(mark.opacity, look.opacity)
                XCTAssertEqual(mark.color, .ink)
            }
            // The still print is the same whatever was played before.
            XCTAssertEqual(d, PatternRunner().drawing(.stipple, geometry: geometry, presence: presence, reducedMotion: true))
        }
        // Back off, the grid starts from its smallest dots, not mid-swell.
        let after = runner.drawing(.stipple, geometry: geometry, presence: .standard, reducedMotion: false)
        XCTAssertEqual(after, PatternRunner().drawing(.stipple, geometry: geometry, presence: .standard, reducedMotion: false))
    }

    func testDuringACrossfadeTheGridRunsOnceAndLeavesTheOtherPatternsAlone() {
        var once = PatternRunner()
        once.step([.stipple], input: loud(), geometry: geometry, dtMs: frameMs, reducedMotion: false)
        var doubled = PatternRunner()
        doubled.step([.stipple, .stipple], input: loud(), geometry: geometry, dtMs: frameMs, reducedMotion: false)
        XCTAssertEqual(doubled, once)
        XCTAssertEqual(once.ring, PatternRunner().ring)
        XCTAssertEqual(once.meter, PatternRunner().meter)
        // Another pattern's frame leaves the grid alone.
        var other = PatternRunner()
        other.step([.ring, .bars], input: loud(), geometry: geometry, dtMs: frameMs, reducedMotion: false)
        XCTAssertEqual(other.stipple, StippleState())
    }

    func testBehindTheSyncedLineTheGridIsDimmedAndCutOutByTheStageNotByItself() {
        for stage in [VisualizerStage.synced, .interlude] {
            let plan = planStageVisualizer(stage: stage, songPattern: .stipple, drawable: PatternRegistry.isDrawable)
            XCTAssertEqual(plan.key, .stipple)
            XCTAssertEqual(plan.place, .back)
            XCTAssertEqual(plan.opacityScale, VisualizerPatterns.syncedBackOpacityScale)
            XCTAssertTrue(plan.clearsLine)
        }
        let plate = planStageVisualizer(stage: .nameplate, songPattern: .stipple, drawable: PatternRegistry.isDrawable)
        XCTAssertEqual(plate.key, .stipple)
        XCTAssertEqual(plate.presence, .plate)
        XCTAssertEqual(plate.opacityScale, 1)
        // The marks keep the pattern's own opacity: the whole grid is drawn
        // and the stage's cut-out erases it around the line.
        let d = PatternRunner().drawing(.stipple, geometry: geometry, presence: .standard, reducedMotion: false)
        XCTAssertEqual(d.mark("stipple-row-0")?.opacity, StippleConstants.opacity)
        XCTAssertEqual(dots(d.mark("stipple-row-12"))?.points.count, StippleConstants.cols)
    }
}
