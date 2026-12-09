import Foundation
import XCTest
@testable import MusicageCore

// BRIEF15's development tools (StageDiagnostics.swift): the pattern
// override must leave the automatic plan untouched when it is off, and go
// through the stage's own fallbacks and dimming when it is on; the overlay
// prints levels with their dBFS. Swift-only (no Expo counterpart).
// Unverified: this VM has no Swift toolchain; these run first on Codemagic.

final class StageDiagnosticsTests: XCTestCase {
    private let allDrawable: (VisualizerKey) -> Bool = { _ in true }

    func testNoOverrideIsTheAutomaticPlan() {
        let drawables: [(VisualizerKey) -> Bool] = [allDrawable, PatternRegistry.isDrawable, { $0 == .bars }]
        let songs: [VisualizerKey?] = [nil] + VisualizerKey.allCases.map { $0 as VisualizerKey? }
        for drawable in drawables {
            for stage in VisualizerStage.allCases {
                for song in songs {
                    XCTAssertEqual(
                        planStageVisualizer(stage: stage, songPattern: song, drawable: drawable, override: nil),
                        planStageVisualizer(stage: stage, songPattern: song, drawable: drawable)
                    )
                }
            }
        }
    }

    func testOverrideIsAskedForOnEveryStage() {
        for stage in VisualizerStage.allCases {
            for key in VisualizerKey.allCases {
                let plan = planStageVisualizer(stage: stage, songPattern: .bars, drawable: allDrawable, override: key)
                XCTAssertEqual(plan.requested, key)
                XCTAssertEqual(plan.key, key)
                XCTAssertEqual(plan.place, key.place)
                XCTAssertEqual(plan.presence, stage == .nameplate ? .plate : .standard)
            }
        }
    }

    func testOverriddenBackPatternBehindTheSyncedLineIsDimmedAndCutOut() {
        for stage in [VisualizerStage.synced, .interlude] {
            let plan = planStageVisualizer(stage: stage, songPattern: nil, drawable: allDrawable, override: .ring)
            XCTAssertEqual(plan.opacityScale, VisualizerPatterns.syncedBackOpacityScale)
            XCTAssertTrue(plan.clearsLine)
        }
        let clock = planStageVisualizer(stage: .clock, songPattern: nil, drawable: allDrawable, override: .ring)
        XCTAssertEqual(clock.opacityScale, 1)
        XCTAssertFalse(clock.clearsLine)
    }

    func testOverrideWithoutRendererFallsBackLikeTheSong() {
        // stipple has no renderer: bars on the synced stage, its stand-in on
        // the nameplate, as for a song whose pattern is stipple.
        let synced = planStageVisualizer(stage: .synced, songPattern: nil, drawable: PatternRegistry.isDrawable, override: .stipple)
        XCTAssertEqual(synced.requested, .stipple)
        XCTAssertEqual(synced.key, .bars)
        let plate = planStageVisualizer(stage: .nameplate, songPattern: nil, drawable: PatternRegistry.isDrawable, override: .stipple)
        XCTAssertEqual(plate.key, .barsBold)
    }

    func testDiagnosticLevelPrintsDbfs() {
        XCTAssertEqual(diagnosticLevel(0), "0.00(-inf)")
        XCTAssertEqual(diagnosticLevel(1), "1.00(-12.0)")
        // 0.5 on the ear's square-root scale is -72 + 60 * 0.25 = -57 dBFS.
        XCTAssertEqual(diagnosticLevel(0.5), "0.50(-57.0)")
        XCTAssertEqual(diagnosticLevel(.nan), "0.00(-inf)")
    }

    func testLinesShowReduceMotionAndTheDrawnPattern() {
        let readout = StageDiagnosticReadout(
            rms: 0.6, low: 0.5, mid: 0.5, high: 0.3, energy: 0.6, surge: 0, confidence: 0.4,
            bpm: nil, silence: false, pulse: 0, frameAgeMs: 42, stage: "synced",
            requested: .stipple, drawn: .bars, source: .chosen, overridden: false, reduceMotion: true
        )
        let lines = stageDiagnosticLines(readout)
        XCTAssertTrue(lines.contains { $0.contains("stipple→bars") })
        XCTAssertTrue(lines.contains { $0.contains("ON") })
        XCTAssertTrue(lines.contains { $0.contains("42ms") })
    }
}
