import Foundation
import XCTest
@testable import MusicageCore

final class LanternTests: XCTestCase {
    func testSongSeedAndLightMatchExpo() {
        let seed = lanternSeed(artist: "fixture-artist", title: "fixture-title")
        XCTAssertEqual(seed, 3_686_990_340)
        let light = lanternLight(seed: seed, timeMs: 2_000, envelope: 0.5)
        XCTAssertEqual(light, 0.5537604129424144, accuracy: 1e-12)
        XCTAssertEqual(lanternLight(seed: seed, timeMs: 2_000, envelope: 0.5), light)
        XCTAssertNotEqual(lanternLight(seed: seed, timeMs: 3_000, envelope: 0.5), light)
        XCTAssertNotEqual(lanternLight(seed: seed &+ 1, timeMs: 2_000, envelope: 0.5), light)
        XCTAssertEqual(lanternLight(seed: .max, timeMs: 2_000, envelope: 0.5), 0.5397834638030268, accuracy: 1e-12)
    }

    func testLouderEnvelopeBrightensAndWidensTheBoundedHalo() {
        for timeMs in stride(from: 0.0, through: 15_000, by: 100) {
            let quiet = lanternLight(seed: 17, timeMs: timeMs, envelope: 0.1)
            let loud = lanternLight(seed: 17, timeMs: timeMs, envelope: 1)
            XCTAssertGreaterThan(quiet, LanternConstants.restLight)
            XCTAssertGreaterThan(loud, quiet)
            XCTAssertLessThanOrEqual(loud, 1)
            for presence in VisualizerPresence.allCases {
                let soft = lanternLook(light: quiet, presence: presence)
                let strong = lanternLook(light: loud, presence: presence)
                let maxRadius = presence == .plate ? 65.0 : 60.0
                let maxOpacity = presence == .plate ? 0.52 : 0.4
                XCTAssertGreaterThan(strong.radius, soft.radius)
                XCTAssertGreaterThan(strong.opacity, soft.opacity)
                XCTAssertLessThanOrEqual(strong.radius, maxRadius)
                XCTAssertLessThanOrEqual(strong.opacity, maxOpacity)
            }
        }
    }

    func testEnvelopeFollowsLouderInputAndBeatThroughAn850msLag() {
        let quiet = lanternEnvelope(0, energy: 0.4, silence: 0, dtMs: 16)
        let loud = lanternEnvelope(0, energy: 0.6, silence: 0, dtMs: 16)
        let beat = lanternEnvelope(0, energy: 0.6, pulse: 1, confidence: 1, silence: 0, dtMs: 16)
        XCTAssertGreaterThan(quiet, 0)
        XCTAssertGreaterThan(loud, quiet)
        XCTAssertGreaterThan(beat, loud)
        XCTAssertLessThan(beat, 0.05)

        var envelope = 0.0
        for _ in 0..<17 {
            let next = lanternEnvelope(envelope, energy: 1, silence: 0, dtMs: 50)
            XCTAssertGreaterThan(next, envelope)
            envelope = next
        }
        XCTAssertEqual(envelope, 1 - exp(-1.0), accuracy: 1e-12)
        XCTAssertEqual(
            lanternEnvelope(0, energy: 1, silence: 0, dtMs: 1_000),
            lanternEnvelope(0, energy: 1, silence: 0, dtMs: 50)
        )
    }

    func testSilenceSettlesToTheSameWeakLightForEverySeed() {
        var envelope = 1.0
        for _ in 0..<200 {
            let next = lanternEnvelope(envelope, energy: 1, pulse: 1, confidence: 1, silence: 1, dtMs: 50)
            XCTAssertLessThanOrEqual(next, envelope)
            envelope = next
        }
        XCTAssertEqual(envelope, 0)
        XCTAssertEqual(lanternLight(seed: 17, timeMs: 0, envelope: envelope), 0.26)
        XCTAssertEqual(lanternLight(seed: 18, timeMs: 13_000, envelope: envelope), 0.26)
    }

    // MARK: BRIEF23 — the phone's back pattern (lantern.ts, LanternPattern.tsx)

    private let area = VizArea(left: 24, right: 366, top: 75, bottom: 605)
    private let frameMs: Double = 1000.0 / 60.0

    private var geometry: VizGeometry {
        VizGeometry(
            row: VizRow(x: 24, width: 342, baseline: 605), area: area, focus: UvPoint(x: 0.5, y: 0.4),
            viewportWidth: 390, viewportHeight: 844
        )
    }

    private func loud() -> VizFrameInput {
        VizFrameInput(low: 1, mid: 1, high: 1, energy: 0.5, onsetAtMs: 9000, confidence: 0.9, silence: 0, pulse: 1)
    }

    private func glow(_ drawing: VizDrawing) -> (cx: Double, cy: Double, r: Double, stops: [LanternStop])? {
        guard drawing.marks.count == 1, let mark = drawing.mark("lantern"),
              case let .glow(cx, cy, r, stops) = mark.shape else { return nil }
        return (cx, cy, r, stops)
    }

    func testTheProfileAndTheRangesAreExpos() {
        XCTAssertEqual(LanternConstants.stops, [
            LanternStop(position: 0, red: 255, green: 224, blue: 166, alpha: 1),
            LanternStop(position: 0.12, red: 255, green: 181, blue: 81, alpha: 0.42),
            LanternStop(position: 0.4, red: 241, green: 130, blue: 40, alpha: 0.1),
            LanternStop(position: 1, red: 218, green: 93, blue: 25, alpha: 0),
        ])
        XCTAssertEqual(LanternConstants.centreX, 0.5)
        XCTAssertEqual(LanternConstants.centreY, 0.61)
        XCTAssertEqual(lanternRange(), LanternRange(minRadius: 34, maxRadius: 60, maxOpacity: 0.4))
        XCTAssertEqual(lanternRange(.plate), LanternRange(minRadius: 38, maxRadius: 65, maxOpacity: 0.52))
        // The look the Watch has drawn since BRIEF21 is the same range.
        for presence in VisualizerPresence.allCases {
            let range = lanternRange(presence)
            XCTAssertEqual(lanternLook(light: 0, presence: presence), LanternLook(radius: range.minRadius, opacity: 0))
            XCTAssertEqual(
                lanternLook(light: 1, presence: presence),
                LanternLook(radius: range.maxRadius, opacity: range.maxOpacity)
            )
        }
    }

    func testTheBudgetWeighsEachAnnulusByItsInnerAlphaAndNeverFlashes() {
        // 0.12² · 1 + (0.4² − 0.12²) · 0.42 + (1 − 0.4²) · 0.1 = 0.159552
        XCTAssertEqual(lanternWeightedArea(radius: 60), Double.pi * 3600 * 0.159552, accuracy: 1e-6)
        XCTAssertEqual(lanternWeightedArea(radius: 0), 0)
        let standard = lanternBudget()
        XCTAssertEqual(standard.steadyInk, Double.pi * 3600 * 0.159552 * 0.4, accuracy: 1e-6)
        XCTAssertEqual(standard.flashArea, 0)
        XCTAssertEqual(standard.flashInk, 0)
        let plate = lanternBudget(.plate)
        XCTAssertEqual(plate.steadyInk, Double.pi * 4225 * 0.159552 * 0.52, accuracy: 1e-6)
        XCTAssertEqual(plate.flashInk, 0)
        XCTAssertEqual(PatternRegistry.renderers[.lantern], PatternRenderer(budget: standard, plateBudget: plate))
        for (width, height) in [(375.0, 667.0), (390.0, 844.0), (430.0, 932.0)] {
            XCTAssertTrue(lightBudgetOf(standard, screenWidth: width, screenHeight: height).ok)
            XCTAssertTrue(lightBudgetOf(plate, screenWidth: width, screenHeight: height, presence: .plate).ok)
        }
    }

    func testInAQuietRoomAndUnderReducedMotionTheWeakSteadyLight() {
        for presence in VisualizerPresence.allCases {
            let range = lanternRange(presence)
            let rest = LanternLook(
                radius: range.minRadius + (range.maxRadius - range.minRadius) * 0.26, opacity: range.maxOpacity * 0.26
            )
            var runner = PatternRunner(songSeed: 17)
            // A silent room: the envelope stays at 0 and the breath's clock does not move.
            for _ in 0..<30 {
                runner.step([.lantern], input: VizFrameInput(), geometry: geometry, dtMs: frameMs, reducedMotion: false)
            }
            XCTAssertEqual(runner.lantern, LanternState())
            let quiet = runner.drawing(.lantern, geometry: geometry, presence: presence, reducedMotion: false)
            XCTAssertEqual(quiet.clip, VizBox(x: 24, y: 75, width: 342, height: 530))
            XCTAssertEqual(glow(quiet)?.cx ?? .nan, 24 + 0.5 * 342, accuracy: 1e-9)
            XCTAssertEqual(glow(quiet)?.cy ?? .nan, 75 + 0.61 * 530, accuracy: 1e-9)
            XCTAssertEqual(glow(quiet)?.r ?? .nan, rest.radius, accuracy: 1e-9)
            XCTAssertEqual(glow(quiet)?.stops, LanternConstants.stops)
            XCTAssertEqual(quiet.mark("lantern")?.opacity ?? .nan, rest.opacity, accuracy: 1e-9)

            // Reduced motion: no frame runs, and a lit lantern is drawn at rest too.
            var lit = PatternRunner(songSeed: 17)
            for _ in 0..<60 {
                lit.step([.lantern], input: loud(), geometry: geometry, dtMs: frameMs, reducedMotion: false)
            }
            let before = lit.lantern
            lit.step([.lantern], input: loud(), geometry: geometry, dtMs: frameMs, reducedMotion: true)
            XCTAssertEqual(lit.lantern, before)
            let still = lit.drawing(.lantern, geometry: geometry, presence: presence, reducedMotion: true)
            XCTAssertEqual(glow(still)?.r ?? .nan, rest.radius, accuracy: 1e-9)
            XCTAssertEqual(still.mark("lantern")?.opacity ?? .nan, rest.opacity, accuracy: 1e-9)
        }
    }

    func testSoundBrightensAndWidensItThroughTheSlowFollowerWithinTheCaps() {
        var runner = PatternRunner(songSeed: 17)
        var lastEnvelope = 0.0
        for frame in 1...120 {
            runner.step([.lantern], input: loud(), geometry: geometry, dtMs: frameMs, reducedMotion: false)
            XCTAssertGreaterThan(runner.lantern.envelope, lastEnvelope)
            lastEnvelope = runner.lantern.envelope
            XCTAssertEqual(runner.lantern.clock, Double(frame) * frameMs, accuracy: 1e-6)
            for presence in VisualizerPresence.allCases {
                let range = lanternRange(presence)
                let d = runner.drawing(.lantern, geometry: geometry, presence: presence, reducedMotion: false)
                let light = lanternLight(seed: 17, timeMs: runner.lantern.clock, envelope: runner.lantern.envelope)
                XCTAssertEqual(glow(d)?.r ?? .nan, lanternLook(light: light, presence: presence).radius, accuracy: 1e-9)
                XCTAssertEqual(
                    d.mark("lantern")?.opacity ?? .nan, lanternLook(light: light, presence: presence).opacity,
                    accuracy: 1e-9
                )
                XCTAssertGreaterThan(glow(d)?.r ?? 0, range.minRadius)
                XCTAssertLessThanOrEqual(glow(d)?.r ?? .infinity, range.maxRadius)
                XCTAssertLessThanOrEqual(d.mark("lantern")?.opacity ?? .infinity, range.maxOpacity)
            }
        }
        // One frame is the same step the pure follower takes (the beat term included).
        var one = PatternRunner(songSeed: 17)
        one.step([.lantern], input: loud(), geometry: geometry, dtMs: frameMs, reducedMotion: false)
        XCTAssertEqual(
            one.lantern.envelope,
            lanternEnvelope(0, energy: 0.5, pulse: 1, confidence: 0.9, silence: 0, dtMs: frameMs)
        )
        // A hitch counts for 50 ms at most; a broken frame time for nothing.
        var hitch = PatternRunner(songSeed: 17)
        hitch.step([.lantern], input: loud(), geometry: geometry, dtMs: 4000, reducedMotion: false)
        XCTAssertEqual(hitch.lantern.clock, 50)
        hitch.step([.lantern], input: loud(), geometry: geometry, dtMs: .nan, reducedMotion: false)
        XCTAssertEqual(hitch.lantern.clock, 50)
    }

    func testTheSongsSeedPhasesTheBreathAndSilenceLetsItSettle() {
        var a = PatternRunner(songSeed: lanternSeed(artist: "架空の演者", title: "架空の題"))
        var b = PatternRunner(songSeed: lanternSeed(artist: "架空の演者", title: "架空の題"))
        var other = PatternRunner(songSeed: lanternSeed(artist: "架空の演者", title: "べつの題"))
        let stage = geometry
        for _ in 0..<90 {
            a.step([.lantern], input: loud(), geometry: stage, dtMs: frameMs, reducedMotion: false)
            b.step([.lantern], input: loud(), geometry: stage, dtMs: frameMs, reducedMotion: false)
            other.step([.lantern], input: loud(), geometry: stage, dtMs: frameMs, reducedMotion: false)
        }
        func draw(_ runner: PatternRunner) -> VizDrawing {
            runner.drawing(.lantern, geometry: stage, presence: .standard, reducedMotion: false)
        }
        XCTAssertEqual(draw(a), draw(b))
        XCTAssertEqual(a.lantern, other.lantern)
        XCTAssertNotEqual(draw(a), draw(other))

        // Silence: the envelope falls to 0, the clock stops there, the light is at rest.
        for _ in 0..<400 {
            a.step([.lantern], input: VizFrameInput(), geometry: geometry, dtMs: 50, reducedMotion: false)
        }
        XCTAssertEqual(a.lantern.envelope, 0)
        let stopped = a.lantern.clock
        a.step([.lantern], input: VizFrameInput(), geometry: geometry, dtMs: 50, reducedMotion: false)
        XCTAssertEqual(a.lantern.clock, stopped)
        XCTAssertEqual(glow(draw(a))?.r ?? .nan, 34 + 26 * 0.26, accuracy: 1e-9)
        // Only the lantern ran; and without a print area nothing runs.
        XCTAssertEqual(a.ripple, RippleState())
        XCTAssertEqual(a.rain, RainState())
        var bare = PatternRunner(songSeed: 17)
        var g = geometry
        g.area = nil
        bare.step([.lantern], input: loud(), geometry: g, dtMs: frameMs, reducedMotion: false)
        XCTAssertEqual(bare.lantern, LanternState())
    }
}
