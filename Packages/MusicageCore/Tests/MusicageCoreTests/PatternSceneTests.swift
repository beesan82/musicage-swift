import Foundation
import XCTest
@testable import MusicageCore

// Port of src/visualizer/patterns/__tests__/PatternRenderers.test.tsx (Expo
// repo, build 15b and the nameplate's look from b537212) onto the frame half
// of the renderers, PatternRunner (PatternScene.swift): what each pattern
// draws (the marks' ids mirror the Expo testIDs without the stage's
// `viz-<prefix>-` prefix), their counts, strokes and opacities, the still
// pictures under reduced motion, nothing drawn without a print area, and the
// per-song running state (patternState.ts, BandMeter.tsx's followers) that
// the renderers' frame callbacks write. Unverified: this VM has no Swift
// toolchain; these run first on Codemagic.

final class PatternSceneTests: XCTestCase {
    private let frameMs: Double = 1000.0 / 60.0
    private let printArea = VizArea(left: 24, right: 366, top: 75, bottom: 605)
    private let row = VizRow(x: 24, width: 342, baseline: 605)
    private let viewportWidth: Double = 390
    private let viewportHeight: Double = 844
    private let eps = 1e-9

    /// The stage as the Expo test mounts it: the lamp at (0.5, 0.4).
    private func geometry(withArea: Bool = true) -> VizGeometry {
        VizGeometry(
            row: row, area: withArea ? printArea : nil, focus: UvPoint(x: 0.5, y: 0.4),
            viewportWidth: viewportWidth, viewportHeight: viewportHeight
        )
    }

    /// A loud room with a fresh onset and a full beat pulse.
    private func loud(onsetAtMs: Double = 9000) -> VizFrameInput {
        VizFrameInput(
            low: 1, mid: 1, high: 1, energy: 0.5, onsetAtMs: onsetAtMs,
            confidence: 0.9, silence: 0, pulse: 1
        )
    }

    /// What `key` draws, as a renderer mounted on `runner`'s state would.
    /// Under reduced motion the renderer's effect first puts the state at its
    /// still picture (one reduced-motion step).
    private func draw(
        _ key: VisualizerKey,
        runner: PatternRunner = PatternRunner(),
        presence: VisualizerPresence = .standard,
        reducedMotion: Bool = false,
        withArea: Bool = true
    ) -> VizDrawing {
        var r = runner
        let g = geometry(withArea: withArea)
        if reducedMotion {
            r.step([key], input: VizFrameInput(), geometry: g, dtMs: frameMs, reducedMotion: true)
        }
        return r.drawing(key, geometry: g, presence: presence, reducedMotion: reducedMotion)
    }

    /// The marks whose id is `prefix` followed by a number only.
    private func numbered(_ drawing: VizDrawing, _ prefix: String) -> [VizMark] {
        drawing.marks.filter { $0.id.hasPrefix(prefix) && Int($0.id.dropFirst(prefix.count)) != nil }
    }

    private func points(_ mark: VizMark) -> [VizPoint] {
        switch mark.shape {
        case .polyline(let p), .segments(let p): return p
        case .dots(let p, _): return p
        case .circle, .rect, .disc, .glow: return []
        }
    }

    private func isPolyline(_ mark: VizMark) -> Bool {
        if case .polyline = mark.shape { return true }
        return false
    }

    private func isSegments(_ mark: VizMark) -> Bool {
        if case .segments = mark.shape { return true }
        return false
    }

    private func circle(_ mark: VizMark?) -> (cx: Double, cy: Double, r: Double)? {
        guard let mark, case let .circle(cx, cy, r) = mark.shape else { return nil }
        return (cx, cy, r)
    }

    private func box(_ mark: VizMark?) -> VizBox? {
        guard let mark, case let .rect(b) = mark.shape else { return nil }
        return b
    }

    private func assertInArea(_ pts: [VizPoint], file: StaticString = #filePath, line: UInt = #line) {
        for p in pts {
            XCTAssertGreaterThanOrEqual(p.x, printArea.left - eps, file: file, line: line)
            XCTAssertLessThanOrEqual(p.x, printArea.right + eps, file: file, line: line)
            XCTAssertGreaterThanOrEqual(p.y, printArea.top - eps, file: file, line: line)
            XCTAssertLessThanOrEqual(p.y, printArea.bottom + eps, file: file, line: line)
        }
    }

    /// Its elements never match the foot rules' ids (`<n>` alone).
    private func assertNoFootRuleIds(_ drawing: VizDrawing, file: StaticString = #filePath, line: UInt = #line) {
        for mark in drawing.marks {
            XCTAssertNil(Int(mark.id), mark.id, file: file, line: line)
        }
    }

    // MARK: - The 15b renderers

    func testWaveTheLineAndTwoAfterLinesInTheBandClippedToItUnderTheFootCap() {
        let d = draw(.wave)
        XCTAssertEqual(d.clip, VizBox(x: row.x, y: row.baseline - MeterConstants.maxHeight, width: row.width, height: MeterConstants.maxHeight))
        XCTAssertEqual(d.marks.count, 3)
        // The after-lines first, the line itself on top.
        XCTAssertEqual(d.marks.map(\.id), ["wave-after-4", "wave-after-2", "wave-line"])
        for mark in d.marks {
            XCTAssertLessThanOrEqual(mark.opacity, VizDiscipline.footOpacityMax)
            XCTAssertEqual(points(mark).count, WaveConstants.samples + 1)
            XCTAssertTrue(isPolyline(mark))
            XCTAssertTrue(mark.round)
        }
        assertNoFootRuleIds(d)
    }

    func testWaveUnderReducedMotionTheBaseLineAlone() {
        var runner = PatternRunner()
        for _ in 0..<30 {
            runner.step([.wave], input: loud(), geometry: geometry(), dtMs: frameMs, reducedMotion: false)
        }
        let d = draw(.wave, runner: runner, reducedMotion: true)
        XCTAssertEqual(d.marks.map(\.id), ["wave-line"])
        // The still base line: every point on the line's base.
        for p in points(d.marks[0]) { XCTAssertEqual(p.y, waveBaseY(row.baseline), accuracy: eps) }
    }

    func testRippleFourRingsAndTheFlashTwinNothingVisibleBeforeAKick() {
        let d = draw(.ripple)
        let rings = numbered(d, "ripple-")
        XCTAssertEqual(rings.count, RippleConstants.maxRings)
        for ring in rings {
            XCTAssertEqual(ring.opacity, 0)
            XCTAssertNotNil(circle(ring))
            XCTAssertEqual(ring.color, .ink)
        }
        let flash = d.mark("ripple-flash")
        XCTAssertEqual(flash?.opacity, 0)
        XCTAssertEqual(flash?.color, .accent)
        XCTAssertNil(d.clip)
    }

    func testRippleUnderReducedMotionTwoStillRingsAtTheLampFaint() {
        let d = draw(.ripple, reducedMotion: true)
        let still = d.marks.filter { $0.id.hasPrefix("ripple-still-") }
        XCTAssertEqual(still.count, 2)
        for (i, ring) in still.enumerated() {
            let c = circle(ring)
            XCTAssertEqual(c?.r, RippleConstants.stillRadii[i])
            XCTAssertEqual(ring.opacity, RippleConstants.stillOpacity)
            XCTAssertEqual(c?.cx ?? .nan, 0.5 * viewportWidth, accuracy: eps)
            XCTAssertEqual(c?.cy ?? .nan, 0.4 * viewportHeight, accuracy: eps)
        }
        XCTAssertEqual(numbered(d, "ripple-").count, 0)
        XCTAssertNil(d.mark("ripple-flash"))
    }

    func testLandscapeTheHorizonTheRaysAndTheContoursInThePrintAreaUnderTheBackCap() {
        let d = draw(.landscape)
        XCTAssertNotNil(box(d.mark("landscape-horizon")))
        let rays = d.mark("landscape-rays")
        XCTAssertNotNil(rays)
        if let rays { XCTAssertTrue(isSegments(rays)) }
        let contours = numbered(d, "landscape-contour-")
        XCTAssertEqual(contours.count, LandscapeConstants.contours)
        for c in contours {
            XCTAssertLessThanOrEqual(c.opacity, VizDiscipline.backOpacityMax)
            guard let b = box(c) else { return XCTFail("a contour is a rule") }
            XCTAssertGreaterThanOrEqual(b.x, printArea.left - eps)
            XCTAssertLessThanOrEqual(b.x + b.width, printArea.right + eps)
            XCTAssertLessThanOrEqual(b.y + b.height, printArea.bottom + eps)
        }
    }

    func testABackPatternWithoutAPrintAreaDrawsNothing() {
        for key in [VisualizerKey.landscape, .ring, .tatewaku, .rain, .lantern] {
            XCTAssertEqual(draw(key, withArea: false), VizDrawing(), key.rawValue)
            XCTAssertEqual(draw(key, presence: .plate, withArea: false), VizDrawing(), key.rawValue)
            XCTAssertEqual(draw(key, reducedMotion: true, withArea: false), VizDrawing(), key.rawValue)
        }
    }

    func testLandscapeThreeRidgesFarToNearAndTheRocksSlotsTheWholeLandClippedToThePrintArea() {
        let d = draw(.landscape)
        XCTAssertEqual(d.clip, VizBox(
            x: printArea.left, y: printArea.top,
            width: printArea.right - printArea.left, height: printArea.bottom - printArea.top
        ))
        // The far ridge first, the near one over it; then the ground.
        let order = d.marks.map(\.id)
        XCTAssertEqual(Array(order.prefix(5)), [
            "landscape-ridge-0", "landscape-ridge-1", "landscape-ridge-2", "landscape-horizon", "landscape-rays",
        ])
        XCTAssertEqual(order.count, LandscapeConstants.ridgeLayers + 2 + LandscapeConstants.contours + LandscapeConstants.rockSlots)
        let ridges = numbered(d, "landscape-ridge-")
        XCTAssertEqual(ridges.count, LandscapeConstants.ridgeLayers)
        for (layer, ridge) in ridges.enumerated() {
            XCTAssertTrue(isSegments(ridge))
            XCTAssertEqual(ridge.strokeWidth, 1)
            XCTAssertEqual(ridge.opacity, LandscapeConstants.ridgeOpacities[layer])
            XCTAssertLessThanOrEqual(ridge.opacity, VizDiscipline.backOpacityMax)
            let pts = points(ridge)
            XCTAssertEqual(pts.count % 2, 0)
            assertInArea(pts)
        }
        // The near ridge is whole.
        XCTAssertEqual(ridges.last.map { points($0).count }, LandscapeConstants.ridgeSamples * 2)
        let rocks = numbered(d, "landscape-rock-")
        XCTAssertEqual(rocks.count, LandscapeConstants.rockSlots)
        for rock in rocks {
            XCTAssertTrue(isPolyline(rock))
            XCTAssertLessThanOrEqual(rock.opacity, VizDiscipline.backOpacityMax)
            // A slot without a rock draws nothing; one with a rock, its open outline.
            if points(rock).isEmpty {
                XCTAssertEqual(rock.opacity, 0)
            } else {
                XCTAssertGreaterThan(rock.opacity, 0)
            }
        }
    }

    func testRingOneLineSetOf64RulesAboutTheMiddleOfThePrintAreaAtItsPrintedBaseInASilentRoom() {
        let d = draw(.ring)
        XCTAssertEqual(d.marks.count, 1)
        guard let rules = d.mark("ring-rules") else { return XCTFail("no ring-rules") }
        XCTAssertTrue(isSegments(rules))
        XCTAssertEqual(rules.strokeWidth, RingConstants.stroke)
        XCTAssertEqual(rules.opacity, VizDiscipline.backOpacityMax)
        let pts = points(rules)
        XCTAssertEqual(pts.count, RingConstants.rules * 2)
        assertInArea(pts)
        var i = 0
        while i + 1 < pts.count {
            XCTAssertEqual(hypot(pts[i + 1].x - pts[i].x, pts[i + 1].y - pts[i].y), RingConstants.base, accuracy: 1e-6)
            i += 2
        }
        assertNoFootRuleIds(d)
    }

    func testRingUnderReducedMotionIsTheSameStillDial() {
        // Even after loud frames, the still picture is the dial at its base.
        var runner = PatternRunner()
        for _ in 0..<20 {
            runner.step([.ring], input: loud(), geometry: geometry(), dtMs: frameMs, reducedMotion: false)
        }
        guard let rules = draw(.ring, runner: runner, reducedMotion: true).mark("ring-rules") else {
            return XCTFail("no ring-rules")
        }
        let pts = points(rules)
        XCTAssertEqual(pts.count, RingConstants.rules * 2)
        var i = 0
        while i + 1 < pts.count {
            XCTAssertEqual(hypot(pts[i + 1].x - pts[i].x, pts[i + 1].y - pts[i].y), RingConstants.base, accuracy: 1e-6)
            i += 2
        }
    }

    func testTatewakuSixWavingLinesDownThePrintAreaAtTheBackCapTheNarrowPrintedPatternInASilentRoom() {
        let d = draw(.tatewaku)
        let lines = numbered(d, "tatewaku-line-")
        XCTAssertEqual(lines.count, TatewakuConstants.lines)
        XCTAssertEqual(d.marks.count, TatewakuConstants.lines)
        let pitch = (printArea.right - printArea.left) / Double(TatewakuConstants.lines)
        for (i, line) in lines.enumerated() {
            XCTAssertTrue(isPolyline(line))
            // Butt ends: round ones would bead the translucent line.
            XCTAssertFalse(line.round)
            XCTAssertEqual(line.strokeWidth, 1)
            XCTAssertEqual(line.opacity, VizDiscipline.backOpacityMax)
            let pts = points(line)
            XCTAssertEqual(pts.count, TatewakuConstants.segments + 1)
            assertInArea(pts)
            XCTAssertEqual(pts.first?.y, printArea.top)
            XCTAssertEqual(pts.last?.y ?? .nan, printArea.bottom, accuracy: eps)
            // At rest: within the rest swing of its column's middle, and not a straight rule.
            let middle = printArea.left + pitch * (Double(i) + 0.5)
            let off = pts.map { abs($0.x - middle) }.max() ?? 0
            XCTAssertLessThanOrEqual(off, TatewakuConstants.ampRest * pitch + eps)
            XCTAssertGreaterThan(off, 0.5 * TatewakuConstants.ampRest * pitch)
        }
        assertNoFootRuleIds(d)
    }

    func testTatewakuUnderReducedMotionIsTheSameStillPattern() {
        var runner = PatternRunner()
        for _ in 0..<20 {
            runner.step([.tatewaku], input: loud(), geometry: geometry(), dtMs: frameMs, reducedMotion: false)
        }
        let lines = numbered(draw(.tatewaku, runner: runner, reducedMotion: true), "tatewaku-line-")
        XCTAssertEqual(lines.count, TatewakuConstants.lines)
        let pitch = (printArea.right - printArea.left) / Double(TatewakuConstants.lines)
        for (i, line) in lines.enumerated() {
            let pts = points(line)
            XCTAssertEqual(pts.count, TatewakuConstants.segments + 1)
            // The narrow printed pattern: the sway and the swell are gone.
            let middle = printArea.left + pitch * (Double(i) + 0.5)
            let off = pts.map { abs($0.x - middle) }.max() ?? 0
            XCTAssertLessThanOrEqual(off, TatewakuConstants.ampRest * pitch + eps)
        }
    }

    // MARK: - On the nameplate (`plate`, design spec §9.6)

    func testPlateWaveClippedToTheTallerBandTheLinesThickerAndDarkerUnderThePlateFootCap() {
        let d = draw(.wave, presence: .plate)
        XCTAssertEqual(d.clip, VizBox(
            x: row.x, y: row.baseline - MeterConstants.plateMaxHeight,
            width: row.width, height: MeterConstants.plateMaxHeight
        ))
        let line = d.mark("wave-line")
        XCTAssertEqual(line?.strokeWidth, 3)
        XCTAssertEqual(line?.opacity, VizDiscipline.plateFootOpacityMax)
        XCTAssertEqual(d.marks.count, 3)
        for mark in d.marks {
            XCTAssertLessThanOrEqual(mark.opacity, VizDiscipline.plateFootOpacityMax)
            XCTAssertGreaterThanOrEqual(mark.strokeWidth, 2)
            XCTAssertEqual(points(mark).count, WaveConstants.samples + 1)
        }
    }

    func testPlateRippleTheRingsAndTheFlashTwinAre2pxStillNothingVisibleBeforeAKick() {
        let d = draw(.ripple, presence: .plate)
        let rings = numbered(d, "ripple-")
        XCTAssertEqual(rings.count, RippleConstants.maxRings)
        for ring in rings {
            XCTAssertEqual(ring.strokeWidth, 2)
            XCTAssertEqual(ring.opacity, 0)
        }
        XCTAssertEqual(d.mark("ripple-flash")?.strokeWidth, 2)
        XCTAssertEqual(d.mark("ripple-flash")?.opacity, 0)
    }

    func testPlateRippleUnderReducedMotionTheTwoStillRingsThickerAndDarkerUnderThePlateBackCap() {
        let still = draw(.ripple, presence: .plate, reducedMotion: true).marks.filter { $0.id.hasPrefix("ripple-still-") }
        XCTAssertEqual(still.count, 2)
        for (i, ring) in still.enumerated() {
            XCTAssertEqual(circle(ring)?.r, RippleConstants.stillRadii[i])
            XCTAssertEqual(ring.strokeWidth, 2)
            XCTAssertEqual(ring.opacity, 0.3)
            XCTAssertGreaterThan(ring.opacity, RippleConstants.stillOpacity)
            XCTAssertLessThanOrEqual(ring.opacity, VizDiscipline.plateBackOpacityMax)
        }
    }

    func testPlateLandscapeEveryLine2pxAndDarkerUnderThePlateBackCapStillInThePrintArea() {
        let d = draw(.landscape, presence: .plate)
        let horizon = d.mark("landscape-horizon")
        XCTAssertEqual(box(horizon)?.height, 2)
        XCTAssertEqual(horizon?.opacity, 0.25)
        XCTAssertGreaterThan(horizon?.opacity ?? 0, LandscapeConstants.horizonOpacity)
        let rays = d.mark("landscape-rays")
        XCTAssertEqual(rays?.strokeWidth, 2)
        XCTAssertLessThanOrEqual(rays?.opacity ?? 1, VizDiscipline.plateBackOpacityMax)
        let contours = numbered(d, "landscape-contour-")
        XCTAssertEqual(contours.count, LandscapeConstants.contours)
        for c in contours {
            guard let b = box(c) else { return XCTFail("a contour is a rule") }
            XCTAssertEqual(b.height, 2)
            XCTAssertLessThanOrEqual(c.opacity, VizDiscipline.plateBackOpacityMax)
            XCTAssertGreaterThanOrEqual(b.x, printArea.left - eps)
            XCTAssertLessThanOrEqual(b.x + b.width, printArea.right + eps)
            XCTAssertLessThanOrEqual(b.y + b.height, printArea.bottom + eps)
        }
        let ridges = numbered(d, "landscape-ridge-")
        XCTAssertEqual(ridges.count, LandscapeConstants.ridgeLayers)
        for (layer, ridge) in ridges.enumerated() {
            XCTAssertEqual(ridge.strokeWidth, 2)
            XCTAssertEqual(ridge.opacity, LandscapeConstants.plateRidgeOpacities[layer])
            XCTAssertLessThanOrEqual(ridge.opacity, VizDiscipline.plateBackOpacityMax)
        }
        for rock in numbered(d, "landscape-rock-") {
            XCTAssertEqual(rock.strokeWidth, 2)
            XCTAssertLessThanOrEqual(rock.opacity, VizDiscipline.plateBackOpacityMax)
        }
    }

    func testPlateRingTheRules2pxAtThePlateBackCapTheSameDial() {
        let rules = draw(.ring, presence: .plate).mark("ring-rules")
        XCTAssertEqual(rules?.strokeWidth, 2)
        XCTAssertEqual(rules?.opacity, VizDiscipline.plateBackOpacityMax)
        XCTAssertEqual(rules.map { points($0).count }, RingConstants.rules * 2)
        // The same dial: the points do not depend on the look.
        XCTAssertEqual(rules.map { points($0) }, draw(.ring).mark("ring-rules").map { points($0) })
    }

    func testPlateTatewakuTheLines2pxUnderThePlateBackCapTheSameSix() {
        let lines = numbered(draw(.tatewaku, presence: .plate), "tatewaku-line-")
        XCTAssertEqual(lines.count, TatewakuConstants.lines)
        for line in lines {
            XCTAssertEqual(line.strokeWidth, 2)
            XCTAssertLessThanOrEqual(line.opacity, VizDiscipline.plateBackOpacityMax)
            XCTAssertEqual(points(line).count, TatewakuConstants.segments + 1)
        }
    }

    func testOpacityScaleIsToldNeverAppliedAgainByTheDrawing() {
        // The synced stage's 0.6 is the caller's (the layer's opacity in the
        // app, the Group's in Expo): the marks keep the pattern's own.
        let plan = planStageVisualizer(stage: .synced, songPattern: .landscape, drawable: PatternRegistry.isDrawable)
        XCTAssertEqual(plan.opacityScale, VisualizerPatterns.syncedBackOpacityScale)
        let d = draw(.landscape, presence: plan.presence)
        XCTAssertEqual(d.mark("landscape-horizon")?.opacity, LandscapeConstants.horizonOpacity)
        XCTAssertEqual(d.mark("landscape-ridge-2")?.opacity, VizDiscipline.backOpacityMax)
    }

    // MARK: - The band meter (BandMeter.tsx)

    func testBarsTwentyFourRulesStandingAtTheirPrintedBaseInSilence() {
        for presence in VisualizerPresence.allCases {
            let look = meterLook(.bars, presence)
            let d = draw(.bars, presence: presence)
            XCTAssertNil(d.clip)
            XCTAssertEqual(d.marks.map(\.id), (0..<MeterConstants.ruleCount).map { "\($0)" })
            for (i, mark) in d.marks.enumerated() {
                XCTAssertEqual(mark.opacity, look.opacity)
                XCTAssertEqual(mark.color, .ink)
                guard let b = box(mark) else { return XCTFail("a rule is a rect") }
                XCTAssertEqual(b.width, look.ruleWidth)
                XCTAssertEqual(b.height, MeterConstants.baseHeight, accuracy: eps)
                XCTAssertEqual(b.y + b.height, row.baseline, accuracy: eps)
                XCTAssertEqual(b.x, meterRuleX(
                    index: i, count: MeterConstants.ruleCount, x: row.x, width: row.width, ruleWidth: look.ruleWidth
                ), accuracy: eps)
            }
        }
        XCTAssertEqual(meterLook(.bars, .plate).ruleWidth, 4)
        XCTAssertEqual(meterLook(.bars, .plate).opacity, 0.85)
    }

    func testBarsBoldFortyEightRulesAPeakCapOverEachAndTheKickTwinsOnTheLowSideOnly() {
        let lowSide = (0..<MeterConstants.boldRuleCount).filter { meterKickSide(index: $0, count: MeterConstants.boldRuleCount) }
        XCTAssertGreaterThan(lowSide.count, 0)
        XCTAssertLessThan(lowSide.count, MeterConstants.boldRuleCount / 2)
        for presence in VisualizerPresence.allCases {
            let look = meterLook(.barsBold, presence)
            let d = draw(.barsBold, presence: presence)
            XCTAssertEqual(numbered(d, "").count, MeterConstants.boldRuleCount)
            let peaks = numbered(d, "peak-")
            XCTAssertEqual(peaks.count, MeterConstants.boldRuleCount)
            let kicks = numbered(d, "kick-")
            XCTAssertEqual(kicks.map(\.id), lowSide.map { "kick-\($0)" })
            for (i, peak) in peaks.enumerated() {
                guard let b = box(peak) else { return XCTFail("a tick is a rect") }
                // A cap wider than its rule, just over the reach in silence.
                XCTAssertEqual(b.width, meterPeakWidth(look.ruleWidth))
                XCTAssertEqual(b.height, look.peakHeight)
                XCTAssertEqual(b.y, meterPeakTop(peak: 0, baseline: row.baseline, maxHeight: look.maxHeight, peakHeight: look.peakHeight), accuracy: eps)
                let ruleX = meterRuleX(index: i, count: MeterConstants.boldRuleCount, x: row.x, width: row.width, ruleWidth: look.ruleWidth)
                XCTAssertEqual(b.x, meterPeakX(ruleX: ruleX, x: row.x, width: row.width, ruleWidth: look.ruleWidth), accuracy: eps)
                XCTAssertEqual(peak.opacity, look.opacity)
                XCTAssertEqual(peak.color, .ink)
            }
            for kick in kicks {
                XCTAssertEqual(kick.color, .accent)
                // No kick yet: the twin is not lit.
                XCTAssertEqual(kick.opacity, 0)
                // The twin lies on its tick.
                XCTAssertEqual(kick.shape, d.mark("peak-\(kick.id.dropFirst("kick-".count))")?.shape)
            }
        }
        // On the nameplate: 2 px rules still, a 3 px tick, 0.85.
        XCTAssertEqual(meterLook(.barsBold, .plate), MeterLook(maxHeight: 56, ruleWidth: 2, peakHeight: 3, opacity: 0.85))
    }

    func testBarsBoldAKickLightsTheLowSideTicksInTheAccentByThePulseWeightedByTheLowReading() {
        var runner = PatternRunner()
        runner.step([.barsBold], input: loud(), geometry: geometry(), dtMs: frameMs, reducedMotion: false)
        let expected = meterKickFlash(pulse: 1, low: runner.meter.low, silence: 0)
        XCTAssertGreaterThan(expected, 0)
        XCTAssertEqual(runner.meter.flash, expected, accuracy: eps)
        let d = draw(.barsBold, runner: runner)
        for kick in numbered(d, "kick-") {
            XCTAssertEqual(kick.opacity, MeterConstants.opacity * expected, accuracy: eps)
        }
        // `bars` has no flash: its frame leaves it alone.
        var plain = PatternRunner()
        plain.step([.bars], input: loud(), geometry: geometry(), dtMs: frameMs, reducedMotion: false)
        XCTAssertEqual(plain.meter.flash, 0)
        XCTAssertEqual(plain.meter.peaks, [])
        XCTAssertEqual(numbered(draw(.bars, runner: plain), "kick-").count, 0)
        // Silence puts it out.
        runner.step([.barsBold], input: VizFrameInput(pulse: 1), geometry: geometry(), dtMs: frameMs, reducedMotion: false)
        XCTAssertEqual(runner.meter.flash, 0)
    }

    func testBarsBoldPeaksRiseWithTheirRulesAndASilentRowSettles() {
        var runner = PatternRunner()
        for _ in 0..<30 {
            runner.step([.barsBold], input: loud(), geometry: geometry(), dtMs: frameMs, reducedMotion: false)
        }
        let count = MeterConstants.boldRuleCount
        XCTAssertEqual(runner.meter.peaks.count, count * 2)
        // A rule pushing up takes its peak with it: the peak is the rule's reach.
        for i in 0..<count {
            let p = Double(i) / Double(count - 1)
            let reach = meterBandAt(p, low: runner.meter.low, mid: runner.meter.mid, high: runner.meter.high)
                * meterShape(index: i, count: count)
            XCTAssertEqual(runner.meter.peaks[i], reach, accuracy: 1e-9)
        }
        // Silence: the rules fall, the peaks hold, then fall onto them.
        for _ in 0..<240 {
            runner.step([.barsBold], input: VizFrameInput(), geometry: geometry(), dtMs: frameMs, reducedMotion: false)
        }
        XCTAssertLessThan(runner.meter.low, 1e-6)
        for i in 0..<count { XCTAssertLessThan(runner.meter.peaks[i], 1e-3) }

        // A row that has not moved (a silent room from the start): the
        // first frame writes the table, the next finds nothing to change and
        // settles, and from then on a frame writes nothing.
        var quiet = PatternRunner()
        quiet.step([.barsBold], input: VizFrameInput(), geometry: geometry(), dtMs: frameMs, reducedMotion: false)
        XCTAssertEqual(quiet.meter.peaks, [Double](repeating: 0, count: count * 2))
        XCTAssertFalse(quiet.meter.peaksSettled)
        quiet.step([.barsBold], input: VizFrameInput(), geometry: geometry(), dtMs: frameMs, reducedMotion: false)
        XCTAssertTrue(quiet.meter.peaksSettled)
        let settled = quiet
        quiet.step([.barsBold], input: VizFrameInput(), geometry: geometry(), dtMs: frameMs, reducedMotion: false)
        XCTAssertEqual(quiet, settled)
        // A frame without time never counts as settled.
        var still = PatternRunner()
        still.step([.barsBold], input: VizFrameInput(), geometry: geometry(), dtMs: 0, reducedMotion: false)
        still.step([.barsBold], input: VizFrameInput(), geometry: geometry(), dtMs: 0, reducedMotion: false)
        XCTAssertFalse(still.meter.peaksSettled)
    }

    // Rewritten for BRIEF25 (Expo c6539cd): `stipple` was the one key drawn
    // as `bars`; it has its own renderer now, so no key is (StippleTests has
    // what it draws).
    func testEveryPatternIsDrawnByItsOwnRenderer() {
        for key in VisualizerKey.allCases {
            XCTAssertEqual(PatternRegistry.rendererKey(key), key)
        }
        XCTAssertNotEqual(draw(.stipple), draw(.bars))
        XCTAssertNotEqual(draw(.stipple, presence: .plate), draw(.bars, presence: .plate))
        XCTAssertEqual(draw(.stipple).marks.first?.id, "stipple-row-0")
    }

    // MARK: - The running state for one song (patternState.ts)

    func testDuringACrossfadeEachPatternRunsOnceAndTheMetersFollowersOnceForBothRows() {
        let g = geometry()
        var once = PatternRunner()
        once.step([.ring], input: loud(), geometry: g, dtMs: frameMs, reducedMotion: false)
        var doubled = PatternRunner()
        doubled.step([.ring, .ring], input: loud(), geometry: g, dtMs: frameMs, reducedMotion: false)
        XCTAssertEqual(doubled, once)
        // Run twice, it would have moved further.
        var twice = once
        twice.step([.ring], input: loud(), geometry: g, dtMs: frameMs, reducedMotion: false)
        XCTAssertNotEqual(twice.ring, once.ring)

        var bold = PatternRunner()
        bold.step([.barsBold], input: loud(), geometry: g, dtMs: frameMs, reducedMotion: false)
        var both = PatternRunner()
        both.step([.bars, .barsBold], input: loud(), geometry: g, dtMs: frameMs, reducedMotion: false)
        XCTAssertEqual(both.meter, bold.meter)
        var leaving = PatternRunner()
        leaving.step([.landscape, .ripple], input: loud(), geometry: g, dtMs: frameMs, reducedMotion: false)
        XCTAssertNotEqual(leaving.landscape, PatternRunner().landscape)
        XCTAssertNotEqual(leaving.ripple, PatternRunner().ripple)
    }

    func testOnlyThePatternsOnShowRun() {
        var runner = PatternRunner()
        runner.step([.wave], input: loud(), geometry: geometry(), dtMs: frameMs, reducedMotion: false)
        let fresh = PatternRunner()
        XCTAssertNotEqual(runner.wave, fresh.wave)
        XCTAssertEqual(runner.meter, fresh.meter)
        XCTAssertEqual(runner.ripple, fresh.ripple)
        XCTAssertEqual(runner.ring, fresh.ring)
        XCTAssertEqual(runner.tatewaku, fresh.tatewaku)
        XCTAssertEqual(runner.landscape, fresh.landscape)
    }

    func testAPatternsStateOutlivesASwapAndIsTakenUpWhereItWasLeft() {
        // The clock of a quiet spell swaps the renderer to `bars`; the ring
        // and the land wait where they were.
        let g = geometry()
        var runner = PatternRunner()
        for _ in 0..<10 {
            runner.step([.ring, .landscape], input: loud(), geometry: g, dtMs: frameMs, reducedMotion: false)
        }
        let ring = runner.ring
        let land = runner.landscape
        for _ in 0..<60 {
            runner.step([.bars], input: loud(), geometry: g, dtMs: frameMs, reducedMotion: false)
        }
        XCTAssertEqual(runner.ring, ring)
        XCTAssertEqual(runner.landscape, land)
        XCTAssertGreaterThan(runner.landscape.travel, 0)
    }

    func testUnderReducedMotionNoFrameRunsAndEachPatternStandsAtItsStillPicture() {
        let g = geometry()
        let all: [VisualizerKey] = [.barsBold, .wave, .ripple, .ring, .tatewaku, .landscape]
        var runner = PatternRunner()
        for _ in 0..<10 {
            runner.step(all, input: loud(), geometry: g, dtMs: frameMs, reducedMotion: false)
        }
        let before = runner
        XCTAssertGreaterThan(before.landscape.travel, 0)
        XCTAssertGreaterThan(before.tatewaku.phase, 0)
        runner.step(all, input: loud(onsetAtMs: 20_000), geometry: g, dtMs: frameMs, reducedMotion: true)
        // The meter: the printed base scale, no peaks, no flash.
        XCTAssertEqual(runner.meter, MeterState())
        // The wave: from nothing.
        XCTAssertEqual(runner.wave, WaveState())
        // The ring: the still dial; the onset it saw stays (no frame ran).
        XCTAssertEqual(runner.ring, RingState(onsetSeenAtMs: before.ring.onsetSeenAtMs))
        // The tatewaku: the narrow printed pattern where it was.
        XCTAssertEqual(runner.tatewaku, TatewakuState(
            sway: 0, swell: 0, speed: 0, phase: before.tatewaku.phase, onsetSeenAtMs: before.tatewaku.onsetSeenAtMs
        ))
        // The land stops where it is.
        XCTAssertEqual(runner.landscape.speed, 0)
        XCTAssertEqual(runner.landscape.boost, 0)
        XCTAssertEqual(runner.landscape.travel, before.landscape.travel)
        XCTAssertEqual(runner.landscape.onsetSeenAtMs, before.landscape.onsetSeenAtMs)
        // The ripple's state is left alone (its still rings need none).
        XCTAssertEqual(runner.ripple, before.ripple)
    }

    func testRippleAKickBearsARingAtTheLampWithItsAccentTwinThatSpreadsAndFades() {
        let g = geometry()
        var runner = PatternRunner()
        runner.step([.ripple], input: loud(), geometry: g, dtMs: frameMs, reducedMotion: false)
        var d = draw(.ripple, runner: runner)
        let born = circle(d.mark("ripple-0"))
        XCTAssertEqual(born?.cx ?? .nan, 0.5 * viewportWidth, accuracy: eps)
        XCTAssertEqual(born?.cy ?? .nan, 0.4 * viewportHeight, accuracy: eps)
        XCTAssertEqual(born?.r ?? .nan, RippleConstants.r0, accuracy: eps)
        XCTAssertEqual(d.mark("ripple-0")?.opacity ?? .nan, RippleConstants.opacity, accuracy: eps)
        for slot in 1..<RippleConstants.maxRings { XCTAssertEqual(d.mark("ripple-\(slot)")?.opacity, 0) }
        let flash = d.mark("ripple-flash")
        XCTAssertEqual(flash?.color, .accent)
        XCTAssertEqual(flash?.opacity ?? .nan, RippleConstants.opacity, accuracy: eps)
        XCTAssertEqual(circle(flash)?.cx ?? .nan, 0.5 * viewportWidth, accuracy: eps)

        // The same onset again is no new kick: the ring spreads and fades.
        runner.step([.ripple], input: loud(), geometry: g, dtMs: frameMs, reducedMotion: false)
        d = draw(.ripple, runner: runner)
        XCTAssertGreaterThan(circle(d.mark("ripple-0"))?.r ?? 0, RippleConstants.r0)
        XCTAssertLessThan(d.mark("ripple-0")?.opacity ?? 1, RippleConstants.opacity)
        XCTAssertEqual(d.mark("ripple-1")?.opacity, 0)
        XCTAssertLessThan(d.mark("ripple-flash")?.opacity ?? 1, RippleConstants.opacity)

        // On the nameplate the same ring is born darker.
        var plate = PatternRunner()
        plate.step([.ripple], input: loud(), geometry: g, dtMs: frameMs, reducedMotion: false)
        XCTAssertEqual(draw(.ripple, runner: plate, presence: .plate).mark("ripple-0")?.opacity ?? .nan,
                       VizDiscipline.plateBackOpacityMax, accuracy: eps)
    }
}
