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
        // Rewritten for BRIEF25: the real registry draws stipple now, so the
        // fallback is checked on a registry without it — bars on the synced
        // stage, its stand-in on the nameplate, as for a song whose pattern
        // is stipple.
        let without: (VisualizerKey) -> Bool = { $0 != .stipple && PatternRegistry.isDrawable($0) }
        let synced = planStageVisualizer(stage: .synced, songPattern: nil, drawable: without, override: .stipple)
        XCTAssertEqual(synced.requested, .stipple)
        XCTAssertEqual(synced.key, .bars)
        let plate = planStageVisualizer(stage: .nameplate, songPattern: nil, drawable: without, override: .stipple)
        XCTAssertEqual(plate.key, .barsBold)
        // With the real registry the override is drawn as itself.
        for stage in VisualizerStage.allCases {
            let plan = planStageVisualizer(
                stage: stage, songPattern: nil, drawable: PatternRegistry.isDrawable, override: .stipple
            )
            XCTAssertEqual(plan.key, .stipple)
        }
    }

    func testGaveUpLabelSaysTheKeyIsNotRemembered() {
        XCTAssertEqual(PatternSourceState.gaveUp.label, "観測できず（最終行から・覚えない）")
    }

    /// BRIEF25: the settings sheet's reading of a song that could not be
    /// observed (patternReading.ts `fallback`) — the key, and that neither
    /// the song's character nor the book had a part in it.
    func testPatternReadingOfAFallbackKey() {
        let lines = patternReadingLines(PatternReading(
            key: .ripple, version: PatternRules.version, summary: nil, fallback: true
        ))
        XCTAssertEqual(lines, [
            "ripple · 規則 v\(PatternRules.version) · 観測できず",
            "20 秒で音が足りず、最終行の候補から選びました。このキーは覚えません",
        ])
        // Without the flag the reading is as before.
        XCTAssertFalse(PatternReading(key: .ring, version: PatternRules.version, summary: nil).fallback)
        XCTAssertEqual(
            patternReadingLines(PatternReading(key: .ring, version: PatternRules.version, summary: nil)).first,
            "ring · 規則 v\(PatternRules.version) · 記憶から"
        )
    }

    func testDiagnosticLevelPrintsDbfs() {
        XCTAssertEqual(diagnosticLevel(0), "0.00(-inf)")
        XCTAssertEqual(diagnosticLevel(1), "1.00(-12.0)")
        // 0.5 on the ear's square-root scale is -72 + 60 * 0.25 = -57 dBFS.
        XCTAssertEqual(diagnosticLevel(0.5), "0.50(-57.0)")
        XCTAssertEqual(diagnosticLevel(.nan), "0.00(-inf)")
    }

    func testLinesShowTheDrawnPatternAndFrameAge() {
        let readout = StageDiagnosticReadout(
            rms: 0.6, low: 0.5, mid: 0.5, high: 0.3, energy: 0.6, surge: 0, confidence: 0.4,
            bpm: nil, silence: false, pulse: 0, frameAgeMs: 42, stage: "synced",
            requested: .stipple, drawn: .bars, source: .chosen, overridden: false
        )
        let lines = stageDiagnosticLines(readout)
        XCTAssertTrue(lines.contains { $0.contains("stipple→bars") })
        XCTAssertFalse(lines.contains { $0.contains("視差効果を減らす") })
        XCTAssertTrue(lines.contains { $0.contains("42ms") })
    }
}
