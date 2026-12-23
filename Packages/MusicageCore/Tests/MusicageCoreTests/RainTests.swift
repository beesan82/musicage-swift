import Foundation
import XCTest
@testable import MusicageCore

// BRIEF23: the `rain` back pattern (src/visualizer/patterns/rain.ts and
// RainPattern.tsx in the Expo repo). The values are worked from the Expo
// constants; the scatter's sites are checked by their properties here (the
// exact Expo sites can be printed with .work-notes/stages23/reference.cjs).
// Unverified: this VM has no Swift toolchain; these run first on Codemagic.
final class RainTests: XCTestCase {
    private let frameMs: Double = 1000.0 / 60.0
    private let area = VizArea(left: 24, right: 366, top: 75, bottom: 605)
    private let seed = lanternSeed(artist: "架空の演者", title: "架空の題")
    private let eps = 1e-9

    private var geometry: VizGeometry {
        VizGeometry(
            row: VizRow(x: 24, width: 342, baseline: 605), area: area, focus: UvPoint(x: 0.5, y: 0.4),
            viewportWidth: 390, viewportHeight: 844
        )
    }

    private func loud(onsetAtMs: Double = 9000) -> VizFrameInput {
        VizFrameInput(
            low: 1, mid: 1, high: 1, energy: 0.5, onsetAtMs: onsetAtMs,
            confidence: 0.9, silence: 0, pulse: 1
        )
    }

    private func disc(_ mark: VizMark?) -> (cx: Double, cy: Double, r: Double)? {
        guard let mark, case let .disc(cx, cy, r) = mark.shape else { return nil }
        return (cx, cy, r)
    }

    private func circle(_ mark: VizMark?) -> (cx: Double, cy: Double, r: Double)? {
        guard let mark, case let .circle(cx, cy, r) = mark.shape else { return nil }
        return (cx, cy, r)
    }

    // MARK: rain.ts

    func testConstantsAreExpos() {
        XCTAssertEqual(RainConstants.fallMs, 120)
        XCTAssertEqual(RainConstants.fallHeight, 18)
        XCTAssertEqual(RainConstants.dropRadius, 2)
        XCTAssertEqual(RainConstants.stillRadii, [18, 36])
    }

    func testEverySiteIsInsideThePrintAreaAndTheSongs() {
        for s in [UInt32(0), 17, seed, .max] {
            var seen = Set<UInt64>()
            for index in 0..<64 {
                let p = rainPoint(seed: s, index: index, area: area)
                XCTAssertGreaterThanOrEqual(p.x, area.left)
                XCTAssertLessThan(p.x, area.right)
                XCTAssertGreaterThanOrEqual(p.y, area.top)
                XCTAssertLessThan(p.y, area.bottom)
                XCTAssertEqual(rainPoint(seed: s, index: index, area: area), p)
                // The scatter is a bijection of the index: no two drops of a
                // song share an x.
                XCTAssertTrue(seen.insert(p.x.bitPattern).inserted, "seed \(s) index \(index)")
            }
        }
        XCTAssertNotEqual(rainPoint(seed: 17, index: 0, area: area), rainPoint(seed: 18, index: 0, area: area))
        // x and y come from two different draws.
        let unit = VizArea(left: 0, right: 1, top: 0, bottom: 1)
        let p = rainPoint(seed: 17, index: 3, area: unit)
        XCTAssertEqual(p.x, rainScatter(seed: 17, index: 6))
        XCTAssertEqual(p.y, rainScatter(seed: 17, index: 7))
        XCTAssertNotEqual(p.x, p.y)
        // The mixer's fixed point: (index + 1) = 0 with seed 0 stays 0.
        XCTAssertEqual(rainScatter(seed: 0, index: -1), 0)
    }

    func testTheSitesSpreadOverTheArea() {
        // 256 draws: each quarter of the unit square's width gets its share.
        var quarters = [0, 0, 0, 0]
        for index in 0..<256 {
            let v = rainScatter(seed: seed, index: index)
            XCTAssertGreaterThanOrEqual(v, 0)
            XCTAssertLessThan(v, 1)
            quarters[min(3, Int(v * 4))] += 1
        }
        for count in quarters {
            XCTAssertGreaterThan(count, 32)
            XCTAssertLessThan(count, 96)
        }
    }

    func testAKickBearsOneToThreeDropsByTheReading() {
        let expected: [(reading: Double, count: Int)] = [
            (0, 1), (0.2, 1), (0.33, 1), (0.34, 2), (0.5, 2), (0.66, 2), (0.67, 3), (1, 3), (5, 3), (.nan, 1), (-1, 1),
        ]
        for (reading, count) in expected {
            let birth = rainBirth(emptyRings(), now: 1000, seed: seed, index: 5, reading: reading, area: area)
            XCTAssertEqual(birth.nextIndex, 5 + count, "reading \(reading)")
            XCTAssertEqual(birth.rings.count, RippleConstants.maxRings * RippleConstants.fields)
            for slot in 0..<RippleConstants.maxRings {
                let at = slot * RippleConstants.fields
                if slot < count {
                    let site = rainPoint(seed: seed, index: 5 + slot, area: area)
                    XCTAssertEqual(birth.rings[at], 1000)
                    XCTAssertEqual(birth.rings[at + 1], site.x)
                    XCTAssertEqual(birth.rings[at + 2], site.y)
                    XCTAssertEqual(birth.rings[at + 3], RippleConstants.speedMin)
                } else {
                    XCTAssertEqual(birth.rings[at], -1)
                }
            }
        }
    }

    func testAFullTableGivesItsOldestSlotsToTheNewDrops() {
        var rings = emptyRings()
        for (slot, born) in [100.0, 400, 200, 300].enumerated() {
            rings[slot * RippleConstants.fields] = born
        }
        let birth = rainBirth(rings, now: 500, seed: seed, index: 0, reading: 0.5, area: area)
        // Two drops: the oldest (slot 0), then the next oldest (slot 2).
        XCTAssertEqual(birth.rings[0], 500)
        XCTAssertEqual(birth.rings[2 * RippleConstants.fields], 500)
        XCTAssertEqual(birth.rings[1 * RippleConstants.fields], 400)
        XCTAssertEqual(birth.rings[3 * RippleConstants.fields], 300)
    }

    func testADropFallsThenItsRingSpreadsAndFades() {
        let before = rainShape(age: -1)
        XCTAssertEqual(before, RainShape(lift: 0, drop: 0, radius: RippleConstants.r0, ring: 0))
        let born = rainShape(age: 0)
        XCTAssertEqual(born.lift, 18)
        XCTAssertEqual(born.drop, 1)
        XCTAssertEqual(born.ring, 0)
        XCTAssertEqual(born.radius, 6)
        let half = rainShape(age: 60)
        XCTAssertEqual(half.lift, 9, accuracy: eps)
        XCTAssertEqual(half.drop, exp(-0.5), accuracy: eps)
        XCTAssertEqual(half.ring, 0)
        let landing = rainShape(age: 120)
        XCTAssertEqual(landing.lift, 0)
        XCTAssertEqual(landing.drop, 0)
        XCTAssertEqual(landing.radius, 6, accuracy: eps)
        XCTAssertEqual(landing.ring, 1 - 120.0 / 1600, accuracy: eps)
        let spread = rainShape(age: 620)
        XCTAssertEqual(spread.radius, 36, accuracy: eps)
        XCTAssertEqual(spread.ring, 1 - 620.0 / 1600, accuracy: eps)
        let end = rainShape(age: 1600)
        XCTAssertEqual(end.radius, 94.8, accuracy: eps)
        XCTAssertEqual(end.ring, 0)
        XCTAssertEqual(rainShape(age: 5000).ring, 0)
        XCTAssertEqual(rainShape(age: .nan).drop, 0)
        XCTAssertEqual(rainShape(age: .nan).ring, 0)
        // Never the dot and the ring at once; the ring only fades.
        var last = 1.0
        for age in stride(from: 0.0, through: 1700, by: 10) {
            let s = rainShape(age: age)
            XCTAssertTrue(s.drop == 0 || s.ring == 0)
            XCTAssertLessThanOrEqual(s.drop, 1)
            if age >= 120 {
                XCTAssertLessThanOrEqual(s.ring, last)
                last = s.ring
            }
        }
    }

    func testTheLookSharesTheRipplesOpacityAmongTheSlots() {
        XCTAssertEqual(rainLook(), RainLook(stroke: 1, opacity: 0.45 / 4, dropRadius: 2))
        XCTAssertEqual(rainLook(.plate), RainLook(stroke: 2, opacity: 0.6 / 4, dropRadius: 2))
    }

    func testTheBudgetIsEverySlotAtItsWidestAndWithinTheCaps() {
        let standard = rainBudget()
        XCTAssertEqual(standard.steadyInk, 4 * 2 * Double.pi * 94.8 * 1 * 0.1125, accuracy: 1e-6)
        XCTAssertEqual(standard.flashArea, 16 * Double.pi, accuracy: 1e-9)
        XCTAssertEqual(standard.flashInk, 16 * Double.pi * 0.1125, accuracy: 1e-9)
        let plate = rainBudget(.plate)
        XCTAssertEqual(plate.steadyInk, 4 * 2 * Double.pi * 94.8 * 2 * 0.15, accuracy: 1e-6)
        XCTAssertEqual(plate.flashInk, 16 * Double.pi * 0.15, accuracy: 1e-9)
        XCTAssertEqual(PatternRegistry.renderers[.rain], PatternRenderer(budget: standard, plateBudget: plate))
        for (width, height) in [(375.0, 667.0), (390.0, 844.0), (430.0, 932.0)] {
            XCTAssertTrue(lightBudgetOf(standard, screenWidth: width, screenHeight: height).ok)
            XCTAssertTrue(lightBudgetOf(plate, screenWidth: width, screenHeight: height, presence: .plate).ok)
        }
    }

    // MARK: RainPattern.tsx (PatternRunner)

    private func draw(
        _ runner: PatternRunner, presence: VisualizerPresence = .standard, reducedMotion: Bool = false
    ) -> VizDrawing {
        runner.drawing(.rain, geometry: geometry, presence: presence, reducedMotion: reducedMotion)
    }

    func testBeforeAKickFourEmptySlotsClippedToThePrintArea() {
        let d = draw(PatternRunner(songSeed: seed))
        XCTAssertEqual(d.clip, VizBox(x: 24, y: 75, width: 342, height: 530))
        XCTAssertEqual(d.marks.count, 8)
        for slot in 0..<4 {
            XCTAssertEqual(d.mark("rain-drop-\(slot)")?.opacity, 0)
            XCTAssertEqual(d.mark("rain-drop-\(slot)")?.color, .accent)
            XCTAssertEqual(d.mark("rain-ring-\(slot)")?.opacity, 0)
            XCTAssertEqual(d.mark("rain-ring-\(slot)")?.color, .ink)
        }
    }

    func testAKickDropsOnTheSongsNextSitesThenTheRingsSpread() {
        var runner = PatternRunner(songSeed: seed)
        runner.step([.rain], input: loud(), geometry: geometry, dtMs: frameMs, reducedMotion: false)
        let count = runner.rain.nextIndex
        XCTAssertTrue((1...3).contains(count))
        XCTAssertEqual(
            count,
            1 + min(2, Int((3 * bandTarget(0.5, silence: 0, gain: VizDiscipline.gain)).rounded(.down)))
        )
        XCTAssertEqual(runner.rain.ripple.lastKickAtMs, 9000)
        XCTAssertEqual(runner.rain.ripple.onsetSeenAtMs, 9000)
        var d = draw(runner)
        for slot in 0..<4 {
            let drop = d.mark("rain-drop-\(slot)")
            let ring = d.mark("rain-ring-\(slot)")
            XCTAssertEqual(ring?.opacity, 0)
            if slot < count {
                // Just born: the dot at its full height above the site.
                let site = rainPoint(seed: seed, index: slot, area: area)
                XCTAssertEqual(drop?.opacity ?? .nan, 0.1125, accuracy: eps)
                XCTAssertEqual(disc(drop)?.cx ?? .nan, site.x, accuracy: eps)
                XCTAssertEqual(disc(drop)?.cy ?? .nan, site.y - 18, accuracy: eps)
                XCTAssertEqual(disc(drop)?.r, 2)
                XCTAssertEqual(circle(ring)?.cx ?? .nan, site.x, accuracy: eps)
                XCTAssertEqual(circle(ring)?.cy ?? .nan, site.y, accuracy: eps)
            } else {
                XCTAssertEqual(drop?.opacity, 0)
            }
        }

        // The same onset again is no new kick: the dots fall …
        for _ in 0..<3 {
            runner.step([.rain], input: loud(), geometry: geometry, dtMs: frameMs, reducedMotion: false)
        }
        XCTAssertEqual(runner.rain.nextIndex, count)
        XCTAssertEqual(runner.rain.ripple.clock, 50, accuracy: 1e-6)
        d = draw(runner)
        let site = rainPoint(seed: seed, index: 0, area: area)
        XCTAssertEqual(disc(d.mark("rain-drop-0"))?.cy ?? .nan, site.y - 18 * (1 - 50.0 / 120), accuracy: 1e-6)
        XCTAssertEqual(d.mark("rain-drop-0")?.opacity ?? .nan, 0.1125 * exp(-50.0 / 120), accuracy: 1e-6)
        XCTAssertEqual(d.mark("rain-ring-0")?.opacity, 0)

        // … and land: the dot is gone, the ring spreads from the site.
        for _ in 0..<9 {
            runner.step([.rain], input: loud(), geometry: geometry, dtMs: frameMs, reducedMotion: false)
        }
        XCTAssertEqual(runner.rain.ripple.clock, 200, accuracy: 1e-6)
        d = draw(runner)
        XCTAssertEqual(d.mark("rain-drop-0")?.opacity, 0)
        XCTAssertEqual(d.mark("rain-ring-0")?.opacity ?? .nan, 0.1125 * (1 - 200.0 / 1600), accuracy: 1e-6)
        XCTAssertEqual(d.mark("rain-ring-0")?.strokeWidth, 1)
        XCTAssertEqual(circle(d.mark("rain-ring-0"))?.r ?? .nan, 6 + 60 * 0.08, accuracy: 1e-6)
        // On the nameplate the same ring is thicker and darker.
        let plate = draw(runner, presence: .plate)
        XCTAssertEqual(plate.mark("rain-ring-0")?.strokeWidth, 2)
        XCTAssertEqual(plate.mark("rain-ring-0")?.opacity ?? .nan, 0.15 * (1 - 200.0 / 1600), accuracy: 1e-6)

        // The next kick goes on from the song's next site.
        runner.step([.rain], input: loud(onsetAtMs: 9400), geometry: geometry, dtMs: frameMs, reducedMotion: false)
        XCTAssertEqual(runner.rain.nextIndex, count * 2)
        XCTAssertEqual(runner.rain.ripple.lastKickAtMs, 9400)
        let rings = runner.rain.ripple.rings
        let next = rainPoint(seed: seed, index: count, area: area)
        XCTAssertTrue((0..<4).contains { rings[$0 * 4 + 1] == next.x && rings[$0 * 4 + 2] == next.y })
    }

    func testTheSameSongRainsOnTheSamePlacesAnotherSongElsewhere() {
        var a = PatternRunner(songSeed: seed)
        var b = PatternRunner(songSeed: seed)
        var other = PatternRunner(songSeed: seed &+ 1)
        for i in 0..<40 {
            let input = loud(onsetAtMs: 9000 + Double(i / 15) * 400)
            a.step([.rain], input: input, geometry: geometry, dtMs: frameMs, reducedMotion: false)
            b.step([.rain], input: input, geometry: geometry, dtMs: frameMs, reducedMotion: false)
            other.step([.rain], input: input, geometry: geometry, dtMs: frameMs, reducedMotion: false)
        }
        XCTAssertEqual(a, b)
        XCTAssertEqual(draw(a), draw(b))
        XCTAssertEqual(a.rain.nextIndex, other.rain.nextIndex)
        XCTAssertNotEqual(a.rain.ripple.rings, other.rain.ripple.rings)
    }

    func testASilentRoomBearsNothingAndTheLastRingsFadeOut() {
        var runner = PatternRunner(songSeed: seed)
        runner.step([.rain], input: VizFrameInput(onsetAtMs: 9000), geometry: geometry, dtMs: frameMs, reducedMotion: false)
        XCTAssertEqual(runner.rain.nextIndex, 0)
        XCTAssertEqual(runner.rain.ripple.rings, emptyRings())
        XCTAssertEqual(runner.rain.ripple.clock, 0)

        runner = PatternRunner(songSeed: seed)
        runner.step([.rain], input: loud(), geometry: geometry, dtMs: frameMs, reducedMotion: false)
        let born = runner.rain.nextIndex
        // Silence from here: 1600 ms later every ring is over and the clock stops.
        for _ in 0..<40 {
            runner.step([.rain], input: VizFrameInput(onsetAtMs: 9000), geometry: geometry, dtMs: 50, reducedMotion: false)
        }
        XCTAssertEqual(runner.rain.nextIndex, born)
        let clock = runner.rain.ripple.clock
        XCTAssertGreaterThanOrEqual(clock, 1600)
        for mark in draw(runner).marks { XCTAssertEqual(mark.opacity, 0, mark.id) }
        runner.step([.rain], input: VizFrameInput(onsetAtMs: 9000), geometry: geometry, dtMs: 50, reducedMotion: false)
        XCTAssertEqual(runner.rain.ripple.clock, clock)
    }

    func testUnderReducedMotionTwoStillRingsAtTheSongsFirstTwoSites() {
        for presence in VisualizerPresence.allCases {
            var runner = PatternRunner(songSeed: 17)
            runner.step([.rain], input: loud(), geometry: geometry, dtMs: frameMs, reducedMotion: true)
            // No frame ran.
            XCTAssertEqual(runner.rain, RainState())
            let d = draw(runner, presence: presence, reducedMotion: true)
            XCTAssertEqual(d.clip, VizBox(x: 24, y: 75, width: 342, height: 530))
            XCTAssertEqual(d.marks.map(\.id), ["rain-still-0", "rain-still-1"])
            let look = rainLook(presence)
            for (i, r) in [18.0, 36.0].enumerated() {
                let site = rainPoint(seed: 17, index: i, area: area)
                let mark = d.marks[i]
                XCTAssertEqual(circle(mark)?.cx, site.x)
                XCTAssertEqual(circle(mark)?.cy, site.y)
                XCTAssertEqual(circle(mark)?.r, r)
                XCTAssertEqual(mark.strokeWidth, look.stroke)
                XCTAssertEqual(mark.opacity, look.opacity)
                XCTAssertEqual(mark.color, .ink)
            }
        }
    }

    func testRainAndRippleKeepSeparateTables() {
        var runner = PatternRunner(songSeed: seed)
        runner.step([.rain], input: loud(), geometry: geometry, dtMs: frameMs, reducedMotion: false)
        XCTAssertEqual(runner.ripple, RippleState())
        XCTAssertNotEqual(runner.rain, RainState())
        var other = PatternRunner(songSeed: seed)
        other.step([.ripple], input: loud(), geometry: geometry, dtMs: frameMs, reducedMotion: false)
        XCTAssertEqual(other.rain, RainState())
        // Without a print area nothing runs and nothing is drawn.
        var bare = PatternRunner(songSeed: seed)
        var g = geometry
        g.area = nil
        bare.step([.rain], input: loud(), geometry: g, dtMs: frameMs, reducedMotion: false)
        XCTAssertEqual(bare.rain, RainState())
        XCTAssertEqual(bare.drawing(.rain, geometry: g, presence: .standard, reducedMotion: false), VizDrawing())
    }
}
