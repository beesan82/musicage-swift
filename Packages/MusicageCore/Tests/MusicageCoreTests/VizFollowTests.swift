import Foundation
import XCTest
@testable import MusicageCore

// Port of the Expo test src/visualizer/__tests__/follow.test.ts (build 15b):
// the shared steps of the 15b patterns (Follow.swift). Not the song follow
// (SongFollow.swift, SongFollowTests).
// Unverified: this VM has no Swift toolchain; these run first on Codemagic.

final class VizFollowTests: XCTestCase {
    func testClamp01() {
        XCTAssertEqual(vizClamp01(0.4), 0.4)
        XCTAssertEqual(vizClamp01(-2), 0)
        XCTAssertEqual(vizClamp01(3), 1)
        XCTAssertEqual(vizClamp01(.nan), 0)
        XCTAssertEqual(vizClamp01(-.infinity), 0)
        XCTAssertEqual(vizClamp01(.infinity), 1)
    }

    func testFrameDtCapsALateFrameAt50msABrokenOrNegativeOneIsNoTime() {
        XCTAssertEqual(VizFollow.maxDtMs, 50)
        XCTAssertEqual(frameDt(16), 16)
        XCTAssertEqual(frameDt(5000), 50)
        XCTAssertEqual(frameDt(0), 0)
        XCTAssertEqual(frameDt(-8), 0)
        XCTAssertEqual(frameDt(.nan), 0)
    }

    func testFollowIsTheBandMetersFollower() {
        let cases: [(Double, Double, Double)] = [(0, 1, 16), (0.7, 0.2, 33), (0.3, 0.9, 5000)]
        for (from, to, dt) in cases {
            XCTAssertEqual(
                follow(from, to, dtMs: dt, tauMs: MeterConstants.tauMs),
                meterFollow(current: from, target: to, dtMs: dt),
                accuracy: 1e-9
            )
        }
    }

    func testAFollowerLandsOnItsTargetAndALateFrameNeverJumps() {
        var v = 0.0
        for _ in 0..<200 { v = follow(v, 1, dtMs: 16, tauMs: 120) }
        XCTAssertEqual(v, 1)
        XCTAssertEqual(follow(0, 1, dtMs: 5000, tauMs: 120), follow(0, 1, dtMs: 50, tauMs: 120))
        XCTAssertEqual(follow(0.4, 1, dtMs: 0, tauMs: 120), 0.4)
    }

    func testFollowToKeepsItsRangeBrokenInputsStayInsideIt() {
        XCTAssertGreaterThanOrEqual(followTo(.nan, 2, dtMs: 16, tauMs: 300, lo: 0.5, hi: 1.5), 0.5)
        XCTAssertLessThanOrEqual(followTo(0.6, .infinity, dtMs: 50, tauMs: 300, lo: 0.5, hi: 1.5), 1.5)
        XCTAssertGreaterThanOrEqual(followTo(0.6, .nan, dtMs: 50, tauMs: 300, lo: 0.5, hi: 1.5), 0.5)
        XCTAssertEqual(followTo(0.8, 1, dtMs: 16, tauMs: 0, lo: 0, hi: 1), 0.8)
    }

    func testBandTargetNothingInSilenceTheVisualizerReadingOtherwise() {
        let band = earLevelFromDb(-50)
        XCTAssertEqual(bandTarget(band, silence: 1, gain: 1.15), 0)
        XCTAssertEqual(bandTarget(band, silence: 0, gain: 1.15), vizReading(band: band, gain: 1.15))
    }

    // MARK: kickAt

    func testKickANewOnsetWithSoundTheLowBandUpThePreviousKickFarEnoughBack() {
        XCTAssertTrue(kickAt(previousOnsetAtMs: 1000, onsetAtMs: 1500, lowReading: 0.5, silence: 0, lastKickAtMs: 1000))
        XCTAssertTrue(kickAt(previousOnsetAtMs: 0, onsetAtMs: 1500, lowReading: 0.5, silence: 0, lastKickAtMs: 0))
    }

    func testNoKickWithoutANewOnsetInSilenceUnderTheGateOrWithinTheRefractoryTime() {
        XCTAssertFalse(kickAt(previousOnsetAtMs: 1500, onsetAtMs: 1500, lowReading: 0.9, silence: 0, lastKickAtMs: 0))
        XCTAssertFalse(kickAt(previousOnsetAtMs: 1500, onsetAtMs: 1400, lowReading: 0.9, silence: 0, lastKickAtMs: 0))
        XCTAssertFalse(kickAt(previousOnsetAtMs: 0, onsetAtMs: 0, lowReading: 0.9, silence: 0, lastKickAtMs: 0))
        XCTAssertFalse(kickAt(previousOnsetAtMs: 1000, onsetAtMs: 1500, lowReading: 0.9, silence: 1, lastKickAtMs: 0))
        XCTAssertFalse(kickAt(
            previousOnsetAtMs: 1000, onsetAtMs: 1500, lowReading: VizFollow.kickLowMin - 0.01, silence: 0, lastKickAtMs: 0
        ))
        XCTAssertFalse(kickAt(previousOnsetAtMs: 1000, onsetAtMs: 1500, lowReading: .nan, silence: 0, lastKickAtMs: 0))
        XCTAssertFalse(kickAt(
            previousOnsetAtMs: 1400, onsetAtMs: 1500, lowReading: 0.9, silence: 0,
            lastKickAtMs: 1500 - VizFollow.kickRefractoryMs + 1
        ))
        XCTAssertTrue(kickAt(
            previousOnsetAtMs: 1400, onsetAtMs: 1500, lowReading: 0.9, silence: 0,
            lastKickAtMs: 1500 - VizFollow.kickRefractoryMs
        ))
    }

    func testHoweverFastTheOnsetsComeKicksAreAtLeast180msApart() {
        var seen = 0.0
        var last = 0.0
        var kicks: [Double] = []
        for t in stride(from: 20.0, through: 3000.0, by: 20.0) {
            if kickAt(previousOnsetAtMs: seen, onsetAtMs: t, lowReading: 1, silence: 0, lastKickAtMs: last) {
                kicks.append(t)
                last = t
            }
            seen = t
        }
        for i in 1..<kicks.count {
            XCTAssertGreaterThanOrEqual(kicks[i] - kicks[i - 1], VizFollow.kickRefractoryMs)
        }
    }

    func testFlashAtDecaysLikeTheBeatPulse() {
        XCTAssertEqual(flashAt(0), 1)
        XCTAssertLessThan(flashAt(250), 0.13)
        XCTAssertEqual(flashAt(-1), 0)
        XCTAssertEqual(flashAt(.nan), 0)
    }
}
