import Foundation
import XCTest
@testable import MusicageCore

// Port of the Expo tests src/typesetting/__tests__/motionParts.test.ts (all
// of it: the build 15c tracking entrances, kakejiku, the proof-delete and
// condense exits, the furin hold) and the cases of
// src/typesetting/__tests__/motion.test.ts that MotionTests.swift does not
// already carry (the breathe hold with its letter-spacing breath, the
// silent-room cases beyond pulse, scatter / trace / gather, shake, drift,
// beat derivation, anticipation, the scatter grid, the character wave, the
// derived exits and the recognition drop).
//
// `base` there is entrance cut, hold still, glyphCount 5, feel 1,
// confidence 1 and seed 1 (MotionInput's default seed is 0, so `at` sets 1).
// TS `identity` / SETTLED_TRANSFORM is GlyphTransform.identity; a TS
// transform without `scaleX` is a Swift one with scaleX 1. jest's
// toBeCloseTo(v, p) is ported as accuracy 0.5·10^-p.
// Unverified: this VM has no Swift toolchain; these run first on Codemagic.

final class MotionPartsTests: XCTestCase {
    private typealias Configure = (inout MotionInput) -> Void

    private func at(_ configure: Configure) -> GlyphTransform {
        var input = MotionInput(seed: 1)
        configure(&input)
        return Motion.glyphTransform(input)
    }

    /// withPhase(phase, timeMs) in the TS test: phase on a 1000 ms grid.
    private func withPhase(_ phase: Double, timeMs: Double = 10_000) -> Configure {
        { input in
            input.timeMs = timeMs
            input.periodMs = 1000
            input.nextBeatAtMs = timeMs + (1 - phase) * 1000
        }
    }

    /// withOnset(timeMs) in the TS test: a fresh onset exactly at `timeMs`.
    private func withOnset(_ timeMs: Double = 10_000) -> Configure {
        { input in
            input.timeMs = timeMs
            input.lastOnsetAtMs = timeMs
        }
    }

    private func signum(_ v: Double) -> Int { v > 0 ? 1 : (v < 0 ? -1 : 0) }

    // MARK: - motionParts.test.ts: track-in

    private func trackIn(_ elapsedMs: Double, _ configure: Configure = { _ in }) -> GlyphTransform {
        at {
            $0.entrance = .trackIn
            $0.elapsedMs = elapsedMs
            $0.trackX = 0
            $0.trackY = 40
            configure(&$0)
        }
    }

    func testTrackInClosesFromItsOpenLetterSpacingToHomeIn600msWhileItInksIn() {
        XCTAssertEqual(Motion.entranceDurationMsBase(.trackIn), 600)
        XCTAssertEqual(trackIn(0), GlyphTransform(dy: 40, opacity: 0))
        let mid = trackIn(300)
        XCTAssertEqual(mid.dy, 40 * 0.125, accuracy: 5e-11)
        XCTAssertEqual(mid.opacity, 0.875, accuracy: 5e-11)
        XCTAssertEqual(trackIn(600), .identity)
        XCTAssertEqual(trackIn(5000), .identity)
        // Decelerating, never past home.
        var previous: Double = 40
        for ms in stride(from: 50.0, through: 600.0, by: 50.0) {
            let dy = trackIn(ms).dy
            XCTAssertLessThan(dy, previous)
            XCTAssertGreaterThanOrEqual(dy, 0)
            previous = dy
        }
    }

    func testTrackInEveryGlyphMovesAtOnceThereIsNoStagger() {
        XCTAssertEqual(Motion.entranceDurationMs(.trackIn, glyphCount: 14), 600)
        XCTAssertEqual(Motion.entranceDurationMs(.trackIn, glyphCount: 14, periodMs: 500), 600)
        let opacities = [0, 5, 13].map { i in trackIn(200) { $0.glyphIndex = i; $0.glyphCount = 14 }.opacity }
        XCTAssertEqual(Set(opacities).count, 1)
        // The share of the way home is the same for every glyph, whatever its own distance.
        XCTAssertEqual(trackIn(200) { $0.trackY = -80 }.dy / -80, trackIn(200).dy / 40, accuracy: 5e-11)
    }

    func testTrackInTheGlyphNeverChangesSizeAndNothingInTheRoomMovesIt() {
        for ms in stride(from: 0.0, through: 700.0, by: 50.0) {
            XCTAssertEqual(trackIn(ms).scale, 1)
            XCTAssertEqual(trackIn(ms).rotateDeg, 0)
            let loud = trackIn(ms) {
                $0.low = 1
                $0.lastOnsetAtMs = 5
                $0.timeMs = 10
                $0.periodMs = 500
                $0.nextBeatAtMs = 300
            }
            XCTAssertEqual(loud, trackIn(ms))
        }
    }

    func testTrackInAHorizontalLineClosesAlongX() {
        let t = at { $0.entrance = .trackIn; $0.elapsedMs = 0; $0.trackX = -30; $0.trackY = 0 }
        XCTAssertEqual(t, GlyphTransform(dx: -30, opacity: 0))
    }

    func testTrackInWithoutThePartGeometryItIsAPlainInkIn() {
        let t = at { $0.entrance = .trackIn; $0.elapsedMs = 300 }
        XCTAssertEqual(t.dx, 0)
        XCTAssertEqual(t.dy, 0)
        XCTAssertEqual(t.scale, 1)
        XCTAssertEqual(t.rotateDeg, 0)
        XCTAssertEqual(t.scaleX, 1)
        XCTAssertEqual(t.opacity, 0.875, accuracy: 5e-11)
    }

    // MARK: track-out

    private func trackOut(_ elapsedMs: Double) -> GlyphTransform {
        at { $0.entrance = .trackOut; $0.elapsedMs = elapsedMs; $0.trackX = 6; $0.trackY = 0 }
    }

    func testTrackOutOpensFromItsClosedLetterSpacingToHomeIn500ms() {
        XCTAssertEqual(Motion.entranceDurationMsBase(.trackOut), 500)
        XCTAssertEqual(Motion.entranceDurationMs(.trackOut, glyphCount: 14), 500)
        XCTAssertEqual(trackOut(0), GlyphTransform(dx: 6, opacity: 0))
        XCTAssertEqual(trackOut(250).dx, 6 * 0.125, accuracy: 5e-11)
        XCTAssertEqual(trackOut(500), .identity)
    }

    func testTrackOutTheClosedUpLineInksInQuicklyAndTheGlyphsNeverChangeSize() {
        XCTAssertEqual(trackOut(100).opacity, 0.5, accuracy: 5e-11)
        XCTAssertEqual(trackOut(200).opacity, 1)
        for ms in stride(from: 0.0, through: 500.0, by: 50.0) { XCTAssertEqual(trackOut(ms).scale, 1) }
    }

    // MARK: the hold starts once a tracking entrance is done

    func testBreatheDoesNotMoveTheGlyphDuringTrackIn() {
        let during = at {
            $0.entrance = .trackIn; $0.hold = .breathe; $0.elapsedMs = 300; $0.timeMs = 1000; $0.emY = 40; $0.trackY = 40
        }
        XCTAssertEqual(during.scale, 1)
        XCTAssertEqual(during.dy, 5, accuracy: 5e-11)
        let after = at {
            $0.entrance = .trackIn; $0.hold = .breathe; $0.elapsedMs = 600; $0.timeMs = 1000; $0.emY = 40; $0.trackY = 40
        }
        XCTAssertEqual(after.scale, 1.015, accuracy: 5e-11)
        XCTAssertEqual(after.dy, 1.6, accuracy: 5e-11)
    }

    // MARK: kakejiku

    func testKakejikuTheGlyphsNeitherMoveNorFade() {
        let times: [Double] = [-200, 0, 1, 400, 800, 5000]
        for elapsedMs in times {
            for glyphIndex in [0, 2, 4] {
                let t = at { $0.entrance = .kakejiku; $0.elapsedMs = elapsedMs; $0.glyphIndex = glyphIndex; $0.anticipationMs = 200 }
                XCTAssertEqual(t, .identity)
            }
        }
    }

    func testKakejikuTheRodRollsFor800msOrTwoBeatsWhenThatIsShorter() {
        XCTAssertEqual(Motion.entranceDurationMsBase(.kakejiku), 800)
        XCTAssertEqual(Motion.entranceDurationMs(.kakejiku, glyphCount: 5), 800)
        XCTAssertEqual(Motion.entranceDurationMs(.kakejiku, glyphCount: 5, periodMs: 0), 800)
        XCTAssertEqual(Motion.entranceDurationMs(.kakejiku, glyphCount: 5, periodMs: 500), 800)
        XCTAssertEqual(Motion.entranceDurationMs(.kakejiku, glyphCount: 5, periodMs: 400), 800)
        XCTAssertEqual(Motion.entranceDurationMs(.kakejiku, glyphCount: 5, periodMs: 350), 700)
        XCTAssertEqual(Motion.entranceDurationMs(.kakejiku, glyphCount: 5, periodMs: 333), 666)
    }

    func testKakejikuTheLengthNeverDependsOnHowLongTheLineIs() {
        XCTAssertEqual(Motion.entranceDurationMs(.kakejiku, glyphCount: 1), Motion.entranceDurationMs(.kakejiku, glyphCount: 40))
        XCTAssertEqual(
            Motion.entranceDurationMs(.kakejiku, glyphCount: 1, periodMs: 300),
            Motion.entranceDurationMs(.kakejiku, glyphCount: 40, periodMs: 300)
        )
    }

    func testKakejikuTheHoldWaitsForTheRod() {
        XCTAssertFalse(Motion.entranceDone(.kakejiku, glyphCount: 5, elapsedMs: 799))
        let early = at { $0.entrance = .kakejiku; $0.hold = .pulse; $0.elapsedMs = 799; $0.timeMs = 10_000; $0.lastOnsetAtMs = 10_000 }
        XCTAssertEqual(early.scale, 1)
        let done = at { $0.entrance = .kakejiku; $0.hold = .pulse; $0.elapsedMs = 800; $0.timeMs = 10_000; $0.lastOnsetAtMs = 10_000 }
        XCTAssertEqual(done.scale, 1.06, accuracy: 5e-11)
    }

    // MARK: the exits of the new entrances

    func testALineThatEnteredByABuild15cEntranceFadesUnlessItsDirectionNamesAnExit() {
        XCTAssertEqual(Motion.exitForEntrance(.kakejiku), .fade)
        XCTAssertEqual(Motion.exitForEntrance(.trackIn), .fade)
        XCTAssertEqual(Motion.exitForEntrance(.trackOut), .fade)
        XCTAssertEqual(Motion.exitDurationMs(.kakejiku, glyphCount: 5, periodMs: 0), 300)
        let t = at { $0.entrance = .trackIn; $0.exiting = true; $0.elapsedMs = 150; $0.trackY = 40 }
        XCTAssertEqual(t, GlyphTransform(opacity: 0.5))
    }

    func testAutoIsTheDefaultTheExitDerivedFromTheEntrance() {
        let entrances: [Entrance] = [.drop, .scatter, .trace, .fade, .cut]
        for entrance in entrances {
            XCTAssertEqual(
                Motion.exitDurationMs(entrance, glyphCount: 7, periodMs: 400, exit: .auto),
                Motion.exitDurationMs(entrance, glyphCount: 7, periodMs: 400)
            )
            XCTAssertEqual(
                at { $0.entrance = entrance; $0.exiting = true; $0.elapsedMs = 100; $0.exit = .auto; $0.glyphIndex = 2 },
                at { $0.entrance = entrance; $0.exiting = true; $0.elapsedMs = 100; $0.glyphIndex = 2 }
            )
        }
    }

    // MARK: proof-delete

    private func proof(_ elapsedMs: Double, _ configure: Configure = { _ in }) -> GlyphTransform {
        at {
            $0.entrance = .fade
            $0.exiting = true
            $0.exit = .proofDelete
            $0.elapsedMs = elapsedMs
            configure(&$0)
        }
    }

    func testProofDeleteRuns480msWithoutAGridAndWithinOneBeatWithOne() {
        XCTAssertEqual(Motion.partExitMs, 480)
        XCTAssertEqual(Motion.exitDurationMs(.fade, glyphCount: 5, periodMs: 0, exit: .proofDelete), 480)
        XCTAssertEqual(Motion.exitDurationMs(.fade, glyphCount: 5, periodMs: 1000, exit: .proofDelete), 480)
        XCTAssertEqual(Motion.exitDurationMs(.fade, glyphCount: 5, periodMs: 400, exit: .proofDelete), 400)
        XCTAssertEqual(Motion.exitDurationMs(.cut, glyphCount: 5, periodMs: 0, exit: .proofDelete), 480)
        XCTAssertEqual(Motion.exitDurationMs(.trace, glyphCount: 60, periodMs: 0, exit: .proofDelete), 480)
    }

    func testProofDeleteTheGlyphsStayWhereTheyAreAndFadeFromTheHeadOfTheLine() {
        for ms in stride(from: 0.0, through: 480.0, by: 40.0) {
            for glyphIndex in [0, 2, 4] {
                let t = proof(ms) { $0.glyphIndex = glyphIndex }
                XCTAssertEqual(t.dx, 0)
                XCTAssertEqual(t.dy, 0)
                XCTAssertEqual(t.scale, 1)
                XCTAssertEqual(t.rotateDeg, 0)
            }
        }
        XCTAssertEqual(proof(0).opacity, 1)
        XCTAssertEqual(proof(120) { $0.glyphIndex = 0 }.opacity, 0.5, accuracy: 5e-11)
        XCTAssertEqual(proof(120) { $0.glyphIndex = 2 }.opacity, 1)
        XCTAssertEqual(proof(200) { $0.glyphIndex = 2 }.opacity, 0.5, accuracy: 5e-11)
        let at150 = [0, 1, 2, 3, 4].map { i in proof(150) { $0.glyphIndex = i }.opacity }
        for i in 1..<at150.count { XCTAssertGreaterThanOrEqual(at150[i], at150[i - 1]) }
    }

    func testProofDeleteEveryGlyphIsGoneAtTheEndOfTheExit() {
        let periods: [Double] = [0, 400, 300]
        for glyphCount in [1, 5, 30] {
            for periodMs in periods {
                let duration = Motion.exitDurationMs(.fade, glyphCount: glyphCount, periodMs: periodMs, exit: .proofDelete)
                for glyphIndex in 0..<glyphCount {
                    let t = proof(duration) {
                        $0.glyphIndex = glyphIndex
                        $0.glyphCount = glyphCount
                        $0.periodMs = periodMs
                    }
                    XCTAssertEqual(t.opacity, 0)
                }
            }
        }
    }

    func testProofDeleteALongLineIsStruckAFewGlyphsAtATime() {
        func op(_ glyphIndex: Int) -> Double {
            proof(100) { $0.glyphIndex = glyphIndex; $0.glyphCount = 30 }.opacity
        }
        XCTAssertEqual(op(0), op(3), accuracy: 5e-13)
        XCTAssertGreaterThan(op(4), op(3))
    }

    func testProofDeleteHoldsStillUntilItsClockStartsAndIsGoneUnderReducedMotion() {
        XCTAssertEqual(proof(-50), .identity)
        XCTAssertEqual(proof(100) { $0.reducedMotion = true }.opacity, 0)
    }

    // MARK: condense

    private func condense(_ elapsedMs: Double, _ configure: Configure = { _ in }) -> GlyphTransform {
        at {
            $0.entrance = .fade
            $0.exiting = true
            $0.exit = .condense
            $0.elapsedMs = elapsedMs
            $0.centerDx = 40
            configure(&$0)
        }
    }

    func testCondenseRuns480msWithoutAGridAndWithinOneBeatWithOne() {
        XCTAssertEqual(Motion.exitDurationMs(.rise, glyphCount: 5, periodMs: 0, exit: .condense), 480)
        XCTAssertEqual(Motion.exitDurationMs(.rise, glyphCount: 5, periodMs: 400, exit: .condense), 400)
        XCTAssertEqual(Motion.exitDurationMs(.cut, glyphCount: 5, periodMs: 0, exit: .condense), 480)
    }

    func testCondenseTheGlyphIsSqueezedAcrossTowardTheBlockCentreLineThinningOut() {
        XCTAssertEqual(condense(0), GlyphTransform(scaleX: 1))
        // Half way through the fold (the first 60% of the exit).
        let mid = condense(144)
        XCTAssertEqual(mid.scaleX, 0.75, accuracy: 5e-11)
        XCTAssertEqual(mid.dx, 10, accuracy: 5e-11)
        XCTAssertEqual(mid.opacity, 0.5, accuracy: 5e-11)
        let folded = condense(288)
        XCTAssertEqual(folded.scaleX, 0)
        XCTAssertEqual(folded.dx, 40, accuracy: 5e-11)
        XCTAssertEqual(folded.opacity, 0)
        XCTAssertEqual(condense(480).opacity, 0)
    }

    func testCondenseAPointOfTheGlyphEndsOnTheCentreLine() {
        // The glyph's origin is 40px left of the centre line; take a point 12px into the glyph.
        let times: [Double] = [0, 60, 144, 220, 288]
        for ms in times {
            let t = condense(ms)
            let k = t.scaleX
            let pointFromCentre = -40 + t.dx + 12 * k
            // Every point keeps its side and closes on the line by the same factor.
            XCTAssertEqual(pointFromCentre, (-40 + 12) * k, accuracy: 5e-9)
        }
    }

    func testCondenseOnlyAcrossNoVerticalMoveNoTurnNoChangeOfTheUniformScale() {
        for ms in stride(from: 0.0, through: 480.0, by: 48.0) {
            let t = condense(ms) { $0.glyphIndex = 3 }
            XCTAssertEqual(t.dy, 0)
            XCTAssertEqual(t.scale, 1)
            XCTAssertEqual(t.rotateDeg, 0)
        }
    }

    func testCondenseAGlyphLeftOfTheLineMovesRightOneRightOfItMovesLeft() {
        XCTAssertGreaterThan(condense(144) { $0.centerDx = 40 }.dx, 0)
        XCTAssertLessThan(condense(144) { $0.centerDx = -40 }.dx, 0)
        XCTAssertEqual(condense(144) { $0.centerDx = 0 }.dx, 0)
    }

    func testNoOtherExitSqueezes() {
        // TS: scaleX is undefined; Swift's non-optional scaleX stays at 1.
        XCTAssertEqual(at { $0.entrance = .fade; $0.exiting = true; $0.elapsedMs = 100 }.scaleX, 1)
        XCTAssertEqual(at { $0.entrance = .fade; $0.exiting = true; $0.exit = .proofDelete; $0.elapsedMs = 100 }.scaleX, 1)
        XCTAssertEqual(at { $0.entrance = .fade; $0.elapsedMs = 100 }.scaleX, 1)
    }

    // MARK: hold furin (design spec §9.2 item 4)

    func testFurinTheGlyphsRestAtIdentityOnceTheEntranceIsOver() {
        let times: [Double] = [300, 1000, 2500, 60_000]
        for timeMs in times {
            for glyphIndex in [0, 2, 4] {
                let t = at {
                    $0.entrance = .fade
                    $0.hold = .furin
                    $0.elapsedMs = timeMs
                    $0.timeMs = timeMs
                    $0.glyphIndex = glyphIndex
                    $0.lastOnsetAtMs = timeMs - 10
                    $0.nextBeatAtMs = timeMs + 490
                    $0.periodMs = 500
                    $0.low = 1
                    $0.bar = 3
                }
                XCTAssertEqual(t, .identity)
            }
        }
    }

    func testFurinSilenceAndALowConfidenceChangeNothing() {
        XCTAssertEqual(at { $0.entrance = .cut; $0.hold = .furin; $0.elapsedMs = 5000; $0.timeMs = 5000; $0.silent = true }, .identity)
        XCTAssertEqual(at { $0.entrance = .cut; $0.hold = .furin; $0.elapsedMs = 5000; $0.timeMs = 5000; $0.confidence = 0.1 }, .identity)
    }

    func testFurinTheEntrancePlaysAsUsualAndAFurinLineLeavesByItsEntrancesExit() {
        XCTAssertEqual(at { $0.entrance = .fade; $0.hold = .furin; $0.elapsedMs = 150 }.opacity, 0.5, accuracy: 5e-11)
        XCTAssertEqual(
            at { $0.entrance = .fade; $0.hold = .furin; $0.exiting = true; $0.elapsedMs = 150 }.opacity, 0.5, accuracy: 5e-11
        )
    }

    // MARK: - motion.test.ts: entrances not in MotionTests.swift

    func testScatterStaggersGlyphsBy40ms() {
        func sc(_ glyphIndex: Int, _ elapsedMs: Double) -> GlyphTransform {
            at { $0.entrance = .scatter; $0.glyphIndex = glyphIndex; $0.elapsedMs = elapsedMs }
        }
        XCTAssertEqual(sc(3, 100).opacity, 0)
        XCTAssertEqual(sc(3, 120).opacity, 0)
        XCTAssertGreaterThan(sc(3, 400).opacity, 0.5)
        let start = sc(2, 80)
        XCTAssertLessThanOrEqual(abs(start.dx), 30)
        XCTAssertLessThanOrEqual(abs(start.dy), 30)
        XCTAssertLessThanOrEqual(abs(start.rotateDeg), 12)
        XCTAssertGreaterThan(abs(start.dx) + abs(start.dy), 0)
        XCTAssertEqual(sc(3, 120 + 600), .identity)
    }

    func testTraceRevealsGlyphsInOrder60msEach() {
        func op(_ i: Int, _ ms: Double) -> Double {
            at { $0.entrance = .trace; $0.glyphIndex = i; $0.elapsedMs = ms }.opacity
        }
        XCTAssertEqual(op(0, 0), 0)
        XCTAssertEqual(op(2, 119), 0)
        XCTAssertEqual(op(2, 120), 0)
        XCTAssertEqual(op(2, 180), 0.5, accuracy: 5e-6)
        XCTAssertEqual(op(2, 240), 1)
        XCTAssertEqual(op(0, 60), 0.5, accuracy: 5e-6)
    }

    func testSettledTransformIsWhereEveryStillGlyphRestsOnceEntranceDoneAndUnderReducedMotion() {
        // SETTLED_TRANSFORM in the TS is GlyphTransform.identity here.
        let periods: [Double] = [0, 500, 1300]
        let anticipations: [Double] = [0, 200]
        for entrance in Entrance.allCases {
            for periodMs in periods {
                for anticipationMs in anticipations {
                    for glyphCount in [1, 5, 14] {
                        let doneAt = Motion.entranceDurationMs(entrance, glyphCount: glyphCount, periodMs: periodMs)
                        for glyphIndex in 0..<glyphCount {
                            for elapsedMs in [doneAt, doneAt + 1, doneAt + 60_000] {
                                XCTAssertTrue(
                                    Motion.entranceDone(entrance, glyphCount: glyphCount, elapsedMs: elapsedMs, periodMs: periodMs)
                                )
                                let t = at {
                                    $0.entrance = entrance
                                    $0.periodMs = periodMs
                                    $0.anticipationMs = anticipationMs
                                    $0.glyphCount = glyphCount
                                    $0.glyphIndex = glyphIndex
                                    $0.elapsedMs = elapsedMs
                                    $0.low = 1
                                    $0.lastOnsetAtMs = 5
                                    $0.timeMs = 10
                                }
                                XCTAssertEqual(t, .identity, "\(entrance) period \(periodMs) anticipation \(anticipationMs) count \(glyphCount) index \(glyphIndex) at \(elapsedMs)")
                            }
                            let reduced = at {
                                $0.entrance = entrance
                                $0.periodMs = periodMs
                                $0.anticipationMs = anticipationMs
                                $0.glyphCount = glyphCount
                                $0.glyphIndex = glyphIndex
                                $0.elapsedMs = 0
                                $0.reducedMotion = true
                            }
                            XCTAssertEqual(reduced, .identity)
                        }
                    }
                }
            }
        }
    }

    func testFadeIsOpacityOnly() {
        XCTAssertEqual(at { $0.entrance = .fade; $0.elapsedMs = 150 }, GlyphTransform(opacity: 0.5))
        XCTAssertEqual(at { $0.entrance = .fade; $0.elapsedMs = 300 }, .identity)
    }

    func testGatherBringsEveryGlyphAtOnceFrom90pxAwayStraightInEachFromItsOwnDirection() {
        func g(_ glyphIndex: Int, _ elapsedMs: Double) -> GlyphTransform {
            at { $0.entrance = .gather; $0.glyphIndex = glyphIndex; $0.glyphCount = 6; $0.elapsedMs = elapsedMs; $0.seed = 3 }
        }
        let starts = [0, 1, 2, 3, 4, 5].map { g($0, 0) }
        for t in starts {
            XCTAssertEqual(hypot(t.dx, t.dy), 90, accuracy: 5e-7)
            XCTAssertEqual(t.rotateDeg, 0)
            XCTAssertEqual(t.opacity, 0)
        }
        XCTAssertGreaterThan(Set(starts.map { (atan2($0.dy, $0.dx) * 100).rounded() }).count, 3)
        // All glyphs move together: the same distance left at the same time.
        let mid = [0, 1, 2, 3, 4, 5].map { i in hypot(g(i, 200).dx, g(i, 200).dy) }
        for d in mid { XCTAssertEqual(d, mid[0], accuracy: 5e-7) }
        XCTAssertLessThan(mid[0], 90)
        XCTAssertEqual(g(4, Motion.entranceDurationMsBase(.gather)), .identity)
    }

    func testExitsPrintErasesFromTheTailGatherDispersesSlideSlidesOffToTheRight() {
        XCTAssertEqual(Motion.exitForEntrance(.print), .trace)
        XCTAssertEqual(Motion.exitForEntrance(.gather), .scatter)
        XCTAssertEqual(Motion.exitForEntrance(.slide), .slide)
        let mid = at { $0.entrance = .slide; $0.exiting = true; $0.elapsedMs = 160; $0.periodMs = 1000 }
        XCTAssertGreaterThan(mid.dx, 0)
        XCTAssertEqual(mid.dy, 0)
        XCTAssertEqual(mid.opacity, 0.5, accuracy: 5e-6)
        XCTAssertEqual(at { $0.entrance = .slide; $0.exiting = true; $0.elapsedMs = 320; $0.periodMs = 1000 }.opacity, 0)
    }

    func testExitUsesTheDurationCapturedAtTheHandover() {
        let leaving = at {
            $0.entrance = .drop
            $0.exiting = true
            $0.leavingMs = 320
            $0.periodMs = 200
            $0.elapsedMs = 160
        }
        XCTAssertEqual(leaving.opacity, 0.5)
        XCTAssertEqual(leaving.dy, 15)
    }

    func testNoneOfPrintGatherSlideEverLightsTheLineBeyondFullInk() {
        let entrances: [Entrance] = [.print, .gather, .slide]
        for entrance in entrances {
            for ms in stride(from: -100.0, through: 1500.0, by: 25.0) {
                for glyphIndex in [0, 3, 7] {
                    let t = at { $0.entrance = entrance; $0.glyphIndex = glyphIndex; $0.glyphCount = 8; $0.elapsedMs = ms }
                    XCTAssertGreaterThanOrEqual(t.opacity, 0)
                    XCTAssertLessThanOrEqual(t.opacity, 1)
                }
            }
        }
    }

    func testReducedMotionReturnsIdentityRegardlessOfElapsed() {
        let entrances: [Entrance] = [.drop, .rise, .scatter, .trace, .fade, .print, .gather, .slide]
        for entrance in entrances {
            let onset = withOnset()
            XCTAssertEqual(
                at { $0.entrance = entrance; $0.elapsedMs = 0; $0.reducedMotion = true; $0.hold = .pulse; onset(&$0) },
                .identity
            )
            XCTAssertEqual(at { $0.entrance = entrance; $0.elapsedMs = 77; $0.reducedMotion = true }, .identity)
        }
    }

    // MARK: continuous beat derivation

    func testDerivePulseIs1AtTheOnsetAnd1OverEAfter120ms() {
        XCTAssertEqual(Motion.derivePulse(timeMs: 10_000, lastOnsetAtMs: 10_000), 1)
        XCTAssertEqual(Motion.derivePulse(timeMs: 10_120, lastOnsetAtMs: 10_000), exp(-1), accuracy: 5e-11)
        XCTAssertEqual(Motion.derivePulse(timeMs: 10_240, lastOnsetAtMs: 10_000), exp(-2), accuracy: 5e-11)
    }

    func testDerivePulseIs0BeforeTheOnsetAndWhenThereHasBeenNone() {
        XCTAssertEqual(Motion.derivePulse(timeMs: 9_999, lastOnsetAtMs: 10_000), 0)
        XCTAssertEqual(Motion.derivePulse(timeMs: 10_000, lastOnsetAtMs: 0), 0)
    }

    func testDerivePhaseReadsThePositionInsideTheBeatFromTheNextBeatTime() {
        XCTAssertEqual(Motion.derivePhase(timeMs: 10_000, nextBeatAtMs: 10_500, periodMs: 1000), 0.5, accuracy: 5e-11)
        XCTAssertEqual(Motion.derivePhase(timeMs: 10_000, nextBeatAtMs: 10_250, periodMs: 1000), 0.75, accuracy: 5e-11)
        XCTAssertEqual(Motion.derivePhase(timeMs: 10_000, nextBeatAtMs: 10_000, periodMs: 1000), 0)
        // A stale prediction one period behind still lands on the same phase.
        XCTAssertEqual(Motion.derivePhase(timeMs: 10_000, nextBeatAtMs: 9_500, periodMs: 1000), 0.5, accuracy: 5e-11)
    }

    func testDerivePhaseIs0WithoutABeatGrid() {
        XCTAssertEqual(Motion.derivePhase(timeMs: 10_000, nextBeatAtMs: 0, periodMs: 1000), 0)
        XCTAssertEqual(Motion.derivePhase(timeMs: 10_000, nextBeatAtMs: 10_500, periodMs: 0), 0)
    }

    // MARK: a silent room (the cases beyond pulse)

    func testSilentBreatheAndShakeRestTooDriftIsNotBeatDrivenAndKeepsGoing() {
        let phase = withPhase(0.25)
        XCTAssertEqual(at { $0.hold = .breathe; phase(&$0); $0.silent = true }, .identity)
        let onset = withOnset()
        XCTAssertEqual(at { $0.hold = .shake; onset(&$0); $0.periodMs = 500; $0.silent = true }, .identity)
        let drift = at { $0.hold = .drift; $0.elapsedMs = 900; $0.silent = true }
        XCTAssertTrue(drift.dx != 0 || drift.dy != 0)
    }

    func testSilentFalseIsTheOldBehaviour() {
        let phase = withPhase(0.925)
        XCTAssertEqual(at { $0.hold = .pulse; phase(&$0); $0.silent = false }.scale, 0.98, accuracy: 5e-11)
    }

    func testSilentTheEntranceAndTheExitAreNotAffected() {
        XCTAssertEqual(at { $0.entrance = .rise; $0.elapsedMs = 0; $0.silent = true }.dy, 24)
        XCTAssertEqual(
            at { $0.entrance = .rise; $0.exiting = true; $0.elapsedMs = 160; $0.silent = true }.opacity, 0.5, accuracy: 5e-11
        )
    }

    // MARK: shake

    func testHoldShakeMovesAtMost1_5pxStepsWithTheBeatPhaseAndOnlyWhileThePulseIsHot() {
        // Pulse long decayed: no shake even on a grid.
        let half = withPhase(0.5)
        XCTAssertEqual(at { $0.hold = .shake; $0.timeMs = 10_000; $0.lastOnsetAtMs = 9_000; half(&$0) }, .identity)
        var moved = false
        let onset = withOnset()
        for step in 0..<16 {
            let phase = withPhase(Double(step) / 16)
            let t = at { $0.hold = .shake; onset(&$0); phase(&$0); $0.glyphIndex = 2 }
            XCTAssertLessThanOrEqual(abs(t.dx), 1.5)
            XCTAssertLessThanOrEqual(abs(t.dy), 1.5)
            if t.dx != 0 || t.dy != 0 { moved = true }
        }
        XCTAssertTrue(moved)
        let quarter = withPhase(0.25)
        let a = at { $0.hold = .shake; onset(&$0); quarter(&$0); $0.glyphIndex = 0 }
        let b = at { $0.hold = .shake; onset(&$0); quarter(&$0); $0.glyphIndex = 1 }
        XCTAssertFalse(a.dx == b.dx && a.dy == b.dy)
    }

    // MARK: hold breathe (design spec §9.2 item 3, build 15c)

    private func breathe(_ bar: Int, _ phase: Double, _ configure: Configure = { _ in }) -> GlyphTransform {
        let grid = withPhase(phase)
        return at {
            $0.hold = .breathe
            $0.bar = bar
            grid(&$0)
            configure(&$0)
        }
    }

    private func breatheScale(_ bar: Int, _ phase: Double, _ configure: Configure = { _ in }) -> Double {
        breathe(bar, phase, configure).scale
    }

    func testBreatheTheScaleRidesTheContinuousPhaseOverATwoBarCycleWithin1_5Percent() {
        XCTAssertEqual(breatheScale(0, 0), 1, accuracy: 5e-11)
        XCTAssertEqual(breatheScale(0, 0.5), 1.015, accuracy: 5e-11)
        XCTAssertEqual(breatheScale(1, 0), 1, accuracy: 5e-11)
        XCTAssertEqual(breatheScale(1, 0.5), 0.985, accuracy: 5e-11)
        XCTAssertEqual(breatheScale(2, 0.5), breatheScale(0, 0.5), accuracy: 5e-11)
        XCTAssertEqual(breatheScale(3, 0.5), breatheScale(1, 0.5), accuracy: 5e-11)
        for bar in 0..<2 {
            for phase in stride(from: 0.0, to: 1.0, by: 0.05) {
                XCTAssertLessThanOrEqual(abs(breatheScale(bar, phase) - 1), 0.015 + 1e-12)
            }
        }
        // A per-glyph phase offset shifts the cycle.
        XCTAssertEqual(breatheScale(0, 0) { $0.phaseOffset = 0.25 }, 1.015, accuracy: 5e-11)
        XCTAssertEqual(breatheScale(0, 0.5) { $0.phaseOffset = 0.25 }, 1, accuracy: 5e-11)
    }

    func testBreatheTheAmplitudeNeverListensToTheRoom() {
        XCTAssertEqual(breatheScale(0, 0.5) { $0.low = 1 }, breatheScale(0, 0.5) { $0.low = 0 }, accuracy: 5e-13)
        XCTAssertEqual(
            breathe(0, 0.5) { $0.low = 1; $0.emY = 40 }.dy,
            breathe(0, 0.5) { $0.low = 0; $0.emY = 40 }.dy,
            accuracy: 5e-13
        )
    }

    func testBreatheTheLetterSpacingBreathesInTheSamePhaseWithin4PercentOfTheAdvance() {
        // A glyph 2 em below its column's centre per 1em of spacing (em = 20px).
        let part: Configure = { $0.emX = 0; $0.emY = 40 }
        XCTAssertEqual(breathe(0, 0, part).dy, 0, accuracy: 5e-11)
        XCTAssertEqual(breathe(0, 0.5, part).dy, 40 * 0.04, accuracy: 5e-11)
        XCTAssertEqual(breathe(1, 0.5, part).dy, -40 * 0.04, accuracy: 5e-11)
        XCTAssertEqual(breathe(0, 0.5, part).dx, 0)
        // Open when the scale is large, closed when it is small: one breath.
        XCTAssertEqual(signum(breathe(0, 0.25, part).dy), signum(breatheScale(0, 0.25) - 1))
        XCTAssertEqual(signum(breathe(1, 0.25, part).dy), signum(breatheScale(1, 0.25) - 1))
        // The glyph above the centre moves the other way; a horizontal line breathes along x.
        XCTAssertEqual(breathe(0, 0.5) { $0.emX = 0; $0.emY = -40 }.dy, -40 * 0.04, accuracy: 5e-11)
        let across = breathe(0, 0.5) { $0.emX = 30; $0.emY = 0 }
        XCTAssertEqual(across.dx, 1.2, accuracy: 5e-11)
        XCTAssertEqual(across.dy, 0)
        for phase in stride(from: 0.0, to: 1.0, by: 0.05) {
            XCTAssertLessThanOrEqual(abs(breathe(0, phase, part).dy), 40 * 0.04 + 1e-12)
        }
        // Without the part geometry the glyph only breathes in scale.
        XCTAssertEqual(breathe(0, 0.5).dx, 0)
        XCTAssertEqual(breathe(0, 0.5).dy, 0)
    }

    func testBreatheOffTheGridOrOnAGridTheEngineDoesNotTrustTheBreathIsAFixed4s() {
        func freeBreath(_ timeMs: Double, _ configure: Configure = { _ in }) -> GlyphTransform {
            at {
                $0.hold = .breathe
                $0.timeMs = timeMs
                $0.elapsedMs = timeMs
                $0.emY = 40
                configure(&$0)
            }
        }
        XCTAssertEqual(freeBreath(0).scale, 1, accuracy: 5e-11)
        XCTAssertEqual(freeBreath(1000).scale, 1.015, accuracy: 5e-11)
        XCTAssertEqual(freeBreath(3000).scale, 0.985, accuracy: 5e-11)
        XCTAssertEqual(freeBreath(5000).scale, freeBreath(1000).scale, accuracy: 5e-11)
        XCTAssertEqual(freeBreath(1000).dy, 1.6, accuracy: 5e-11)
        // Low confidence: the same wall-clock breath, at full depth, whatever the grid says.
        let guessed = freeBreath(1000) {
            $0.periodMs = 500
            $0.nextBeatAtMs = 1100
            $0.bar = 1
            $0.confidence = 0.4
        }
        XCTAssertEqual(guessed.scale, 1.015, accuracy: 5e-11)
        XCTAssertEqual(guessed.dy, 1.6, accuracy: 5e-11)
    }

    func testBreatheItRestsInASilentRoom() {
        let t = at { $0.hold = .breathe; $0.timeMs = 1000; $0.elapsedMs = 1000; $0.emY = 40; $0.silent = true }
        XCTAssertEqual(t, .identity)
    }

    // MARK: drift and low confidence

    func testHoldDriftAmplitudeIs2pxPlus4pxTimesLow() {
        func maxAt(_ low: Double) -> Double {
            var maximum: Double = 0
            var moved = false
            for ms in stride(from: 0.0, to: 20_000.0, by: 250.0) {
                let t = at { $0.hold = .drift; $0.elapsedMs = ms; $0.glyphIndex = 2; $0.low = low }
                maximum = max(maximum, abs(t.dx), abs(t.dy))
                if t.dx != 0 { moved = true }
            }
            XCTAssertTrue(moved)
            return maximum
        }
        XCTAssertLessThanOrEqual(maxAt(0), 2)
        XCTAssertGreaterThan(maxAt(0), 1.9)
        XCTAssertLessThanOrEqual(maxAt(1), 6)
        XCTAssertGreaterThan(maxAt(1), 5)
    }

    func testLowConfidenceDampsBeatDerivedMotionToAQuarter() {
        let onset = withOnset()
        XCTAssertEqual(at { $0.hold = .pulse; onset(&$0); $0.confidence = 0.4 }.scale, 1.015, accuracy: 5e-11)
        XCTAssertEqual(at { $0.hold = .pulse; onset(&$0); $0.confidence = 0.5 }.scale, 1.06, accuracy: 5e-11)
        // The anticipation pull-back is beat-derived too.
        let late = withPhase(0.925)
        XCTAssertEqual(at { $0.hold = .pulse; late(&$0); $0.confidence = 0.4 }.scale, 0.995, accuracy: 5e-11)
        // (breathe is not damped: on a guess it leaves the grid for a fixed 4 s breath, see its own tests.)
        for step in 0..<16 {
            let phase = withPhase(Double(step) / 16)
            let full = at { $0.hold = .shake; onset(&$0); phase(&$0) }
            let low = at { $0.hold = .shake; onset(&$0); phase(&$0); $0.confidence = 0.1 }
            XCTAssertEqual(low.dx, full.dx * 0.25, accuracy: 5e-11)
            XCTAssertEqual(low.dy, full.dy * 0.25, accuracy: 5e-11)
        }
    }

    func testEntranceDoneIsTrueAfterDurationPlusStaggerForScatterAndTrace() {
        XCTAssertTrue(Motion.entranceDone(.cut, glyphCount: 5, elapsedMs: 0))
        XCTAssertFalse(Motion.entranceDone(.drop, glyphCount: 5, elapsedMs: 419))
        XCTAssertTrue(Motion.entranceDone(.drop, glyphCount: 5, elapsedMs: 420))
        XCTAssertTrue(Motion.entranceDone(.fade, glyphCount: 5, elapsedMs: 300))
        XCTAssertFalse(Motion.entranceDone(.scatter, glyphCount: 5, elapsedMs: 600 + 160 - 1))
        XCTAssertTrue(Motion.entranceDone(.scatter, glyphCount: 5, elapsedMs: 600 + 160))
        XCTAssertFalse(Motion.entranceDone(.trace, glyphCount: 5, elapsedMs: 500 + 240 - 1))
        XCTAssertTrue(Motion.entranceDone(.trace, glyphCount: 5, elapsedMs: 500 + 240))
    }

    // MARK: anticipation (entrance anchored to a beat head)

    private func anchoredDrop(_ elapsedMs: Double, anticipationMs: Double = 200) -> GlyphTransform {
        at { $0.entrance = .drop; $0.elapsedMs = elapsedMs; $0.anticipationMs = anticipationMs }
    }

    func testAnticipationBeforeTheLandingTheGlyphIsOnItsWayInAndCrouchesBelowScale1() {
        let mid = anchoredDrop(-100)
        XCTAssertLessThan(mid.scale, 1)
        XCTAssertEqual(mid.scale, 0.92, accuracy: 5e-6)
        XCTAssertGreaterThan(mid.opacity, 0)
        XCTAssertLessThan(mid.opacity, 1)
        XCTAssertLessThan(mid.dy, 0)
        XCTAssertGreaterThan(mid.dy, -40)
    }

    func testAnticipationAtTheLandingTheGlyphIsHome() {
        let landed = anchoredDrop(0)
        XCTAssertLessThan(abs(landed.dy), 0.01)
        XCTAssertEqual(landed.opacity, 1, accuracy: 5e-6)
        XCTAssertEqual(landed.scale, 1)
    }

    func testAnticipationAtTheStartOfTheWindowTheGlyphIsStillInvisible() {
        XCTAssertEqual(anchoredDrop(-200).opacity, 0)
        XCTAssertEqual(anchoredDrop(-200).dy, -40)
    }

    func testAnticipationRiseLandsTheSameWayFromBelow() {
        let landed = at { $0.entrance = .rise; $0.elapsedMs = 0; $0.anticipationMs = 250 }
        XCTAssertLessThan(abs(landed.dy), 0.01)
        XCTAssertEqual(landed.opacity, 1, accuracy: 5e-6)
        let mid = at { $0.entrance = .rise; $0.elapsedMs = -125; $0.anticipationMs = 250 }
        XCTAssertGreaterThan(mid.dy, 0)
        XCTAssertLessThan(mid.dy, 24)
        XCTAssertLessThan(mid.scale, 1)
    }

    func testAnticipationAfterTheLandingTheSpringSettlesToIdentity() {
        XCTAssertEqual(anchoredDrop(420), .identity)
        XCTAssertEqual(at { $0.entrance = .rise; $0.elapsedMs = 420; $0.anticipationMs = 250 }, .identity)
    }

    func testWithoutAnticipationANegativeElapsedIsTheOldBehaviour() {
        let t = anchoredDrop(-100, anticipationMs: 0)
        XCTAssertEqual(t.opacity, 0)
        XCTAssertEqual(t.dy, -40)
        XCTAssertEqual(t.scale, 1)
    }

    // MARK: scatter stagger on the beat grid

    private func scatterAt(_ glyphIndex: Int, _ elapsedMs: Double, glyphCount: Int = 4, periodMs: Double = 1000) -> GlyphTransform {
        at {
            $0.entrance = .scatter
            $0.glyphIndex = glyphIndex
            $0.glyphCount = glyphCount
            $0.elapsedMs = elapsedMs
            $0.periodMs = periodMs
        }
    }

    func testScatterGlyphsAppearOnSixteenthNoteDelaysSpreadOverOneBeat() {
        // 4 glyphs on a 1000ms grid: delays 0 / 250 / 500 / 750.
        XCTAssertEqual(scatterAt(1, 249).opacity, 0)
        XCTAssertEqual(scatterAt(1, 250).opacity, 0)
        XCTAssertGreaterThan(scatterAt(1, 300).opacity, 0)
        XCTAssertEqual(scatterAt(3, 749).opacity, 0)
        XCTAssertGreaterThan(scatterAt(3, 800).opacity, 0)
        XCTAssertGreaterThan(scatterAt(0, 1).opacity, 0)
    }

    func testScatterMoreThan8GlyphsSpreadOverTwoBeats() {
        // 10 glyphs: glyph 5 sits at (5/10)*2 beats = 1000ms.
        XCTAssertEqual(scatterAt(5, 999, glyphCount: 10).opacity, 0)
        XCTAssertGreaterThan(scatterAt(5, 1050, glyphCount: 10).opacity, 0)
    }

    func testScatterEntranceDoneAccountsForTheBeatGridStagger() {
        XCTAssertFalse(Motion.entranceDone(.scatter, glyphCount: 4, elapsedMs: 600 + 750 - 1, periodMs: 1000))
        XCTAssertTrue(Motion.entranceDone(.scatter, glyphCount: 4, elapsedMs: 600 + 750, periodMs: 1000))
    }

    func testScatterWithoutAGridTheFixed40msStaggerRemains() {
        XCTAssertEqual(at { $0.entrance = .scatter; $0.glyphIndex = 3; $0.elapsedMs = 119; $0.periodMs = 0 }.opacity, 0)
        XCTAssertGreaterThan(at { $0.entrance = .scatter; $0.glyphIndex = 3; $0.elapsedMs = 400; $0.periodMs = 0 }.opacity, 0.5)
    }

    // MARK: the character wave on hold pulse

    func testThePulseReachesLaterGlyphsLaterTravellingOverOneBeat() {
        func wave(_ glyphIndex: Int, _ timeMs: Double) -> Double {
            at {
                $0.hold = .pulse
                $0.glyphIndex = glyphIndex
                $0.glyphCount = 4
                $0.timeMs = timeMs
                $0.lastOnsetAtMs = 10_000
                $0.periodMs = 1000
            }.scale
        }
        // At the onset only the first glyph has the pulse.
        XCTAssertEqual(wave(0, 10_000), 1.06, accuracy: 5e-11)
        XCTAssertEqual(wave(1, 10_000), 1)
        XCTAssertEqual(wave(2, 10_000), 1)
        XCTAssertEqual(wave(3, 10_000), 1)
        // 300ms later the wave is on the second glyph, past the first.
        XCTAssertGreaterThan(wave(1, 10_300), wave(0, 10_300))
        XCTAssertGreaterThan(wave(0, 10_300), wave(2, 10_300))
        XCTAssertEqual(wave(2, 10_300), 1)
    }

    func testWithoutAGridThereIsNoWave() {
        let onset = withOnset()
        func plain(_ glyphIndex: Int) -> Double {
            at { $0.hold = .pulse; $0.glyphIndex = glyphIndex; $0.glyphCount = 4; onset(&$0); $0.periodMs = 0 }.scale
        }
        XCTAssertEqual(plain(0), plain(3), accuracy: 5e-11)
    }

    // MARK: exits (derived from the entrance)

    func testExitKindIsDerivedDeterministicallyFromTheEntrance() {
        XCTAssertEqual(Motion.exitForEntrance(.drop), .fall)
        XCTAssertEqual(Motion.exitForEntrance(.rise), .rise)
        XCTAssertEqual(Motion.exitForEntrance(.scatter), .scatter)
        XCTAssertEqual(Motion.exitForEntrance(.trace), .trace)
        XCTAssertEqual(Motion.exitForEntrance(.fade), .fade)
        XCTAssertEqual(Motion.exitForEntrance(.cut), .cut)
    }

    func testARiseLineLeavesUpward() {
        let mid = at { $0.entrance = .rise; $0.exiting = true; $0.elapsedMs = 160; $0.periodMs = 1000 }
        XCTAssertLessThan(mid.dy, 0)
        XCTAssertEqual(mid.opacity, 0.5, accuracy: 5e-6)
    }

    func testAScatterLineScattersOutward() {
        let mid = at { $0.entrance = .scatter; $0.exiting = true; $0.elapsedMs = 210; $0.glyphIndex = 2; $0.periodMs = 1000 }
        XCTAssertGreaterThan(abs(mid.dx) + abs(mid.dy), 0)
        XCTAssertEqual(mid.opacity, 0.5, accuracy: 5e-6)
        XCTAssertEqual(at { $0.entrance = .scatter; $0.exiting = true; $0.elapsedMs = 420; $0.periodMs = 1000 }.opacity, 0)
    }

    func testATraceLineDisappearsFromTheTailFirst() {
        let ops = [0, 1, 2, 3, 4].map { i in
            at { $0.entrance = .trace; $0.exiting = true; $0.elapsedMs = 100; $0.glyphIndex = i; $0.glyphCount = 5 }.opacity
        }
        XCTAssertLessThan(ops[4], 1)
        XCTAssertEqual(ops[0], 1)
        for i in 1..<ops.count { XCTAssertLessThanOrEqual(ops[i], ops[i - 1]) }
        let total = Motion.exitDurationMs(.trace, glyphCount: 5, periodMs: 0)
        XCTAssertEqual(
            at { $0.entrance = .trace; $0.exiting = true; $0.elapsedMs = total; $0.glyphIndex = 0; $0.glyphCount = 5 }.opacity, 0
        )
    }

    func testAFadeLineJustFades() {
        let mid = at { $0.entrance = .fade; $0.exiting = true; $0.elapsedMs = 150; $0.periodMs = 1000 }
        XCTAssertEqual(mid, GlyphTransform(opacity: 0.5))
        XCTAssertEqual(at { $0.entrance = .fade; $0.exiting = true; $0.elapsedMs = 300; $0.periodMs = 1000 }.opacity, 0)
    }

    func testEveryExitConvergesWithinOneBeatWhenAGridExists() {
        let entrances: [Entrance] = [.drop, .rise, .scatter, .trace, .fade, .print, .gather, .slide]
        for entrance in entrances {
            XCTAssertLessThanOrEqual(Motion.exitDurationMs(entrance, glyphCount: 12, periodMs: 400), 400)
            XCTAssertGreaterThan(Motion.exitDurationMs(entrance, glyphCount: 12, periodMs: 400), 0)
        }
    }

    func testAnExitIgnoresTheEntranceAndHoldEntirely() {
        let onset = withOnset(150)
        let t = at {
            $0.entrance = .fade
            $0.hold = .pulse
            $0.exiting = true
            $0.elapsedMs = 150
            $0.periodMs = 1000
            onset(&$0)
        }
        XCTAssertEqual(t.scale, 1)
        XCTAssertEqual(t.opacity, 0.5, accuracy: 5e-6)
    }

    func testReducedMotionMakesAnExitingGlyphInvisibleAtOnce() {
        XCTAssertEqual(at { $0.entrance = .drop; $0.exiting = true; $0.elapsedMs = 0; $0.reducedMotion = true }.opacity, 0)
    }

    // MARK: the recognition drop

    func testDropHeadMsIsTheFirstBeatHeadAtOrAfterTheFireTime() {
        XCTAssertEqual(Motion.dropHeadMs(fireAtMs: 10_000, nextBeatAtMs: 10_300, periodMs: 500, confidence: 0.9), 10_300)
        XCTAssertEqual(Motion.dropHeadMs(fireAtMs: 10_000, nextBeatAtMs: 10_000, periodMs: 500, confidence: 0.9), 10_000)
        // A stale prediction is carried forward by whole periods.
        XCTAssertEqual(Motion.dropHeadMs(fireAtMs: 10_000, nextBeatAtMs: 9_400, periodMs: 500, confidence: 0.9), 10_400)
    }

    func testWithoutAGridOrWithLowConfidenceTheDropIsImmediate() {
        XCTAssertEqual(Motion.dropHeadMs(fireAtMs: 10_000, nextBeatAtMs: 0, periodMs: 0, confidence: 1), 10_000)
        XCTAssertEqual(Motion.dropHeadMs(fireAtMs: 10_000, nextBeatAtMs: 10_300, periodMs: 500, confidence: 0.3), 10_000)
    }

    func testTheWaitForTheHeadIsCappedSoTheWholeDropStaysInsideTwoSeconds() {
        XCTAssertLessThanOrEqual(Motion.dropMaxWaitMs, 1000)
        XCTAssertEqual(
            Motion.dropHeadMs(fireAtMs: 10_000, nextBeatAtMs: 10_000 + Motion.dropMaxWaitMs, periodMs: 1500, confidence: 0.9),
            10_000 + Motion.dropMaxWaitMs
        )
        XCTAssertEqual(
            Motion.dropHeadMs(fireAtMs: 10_000, nextBeatAtMs: 10_000 + Motion.dropMaxWaitMs + 1, periodMs: 1500, confidence: 0.9),
            10_000
        )
    }

    func testTheIdleExitHoldsStillUntilTheBeatHeadThenScatters() {
        // The exit clock is anchored at the head: before it (negative elapsed)
        // the glyphs are exactly where they were, fully opaque.
        XCTAssertEqual(at { $0.entrance = .scatter; $0.exiting = true; $0.elapsedMs = -200; $0.periodMs = 500 }, .identity)
        XCTAssertEqual(
            at { $0.entrance = .scatter; $0.exiting = true; $0.elapsedMs = -1; $0.periodMs = 500; $0.glyphIndex = 3 }, .identity
        )
        let mid = at { $0.entrance = .scatter; $0.exiting = true; $0.elapsedMs = 210; $0.periodMs = 500; $0.glyphIndex = 2 }
        XCTAssertEqual(mid.opacity, 0.5, accuracy: 5e-6)
        XCTAssertGreaterThan(abs(mid.dx) + abs(mid.dy), 0)
        XCTAssertEqual(at { $0.entrance = .scatter; $0.exiting = true; $0.elapsedMs = 420; $0.periodMs = 500 }.opacity, 0)
    }
}
