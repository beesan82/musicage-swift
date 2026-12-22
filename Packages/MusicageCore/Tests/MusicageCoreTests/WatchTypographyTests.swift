import XCTest
@testable import MusicageCore

final class WatchTypographyTests: XCTestCase {
    func testAllDirectorEntrancesMapToReadableWatchProfiles() {
        for style in Entrance.allCases {
            let profile = watchEntrance(style, displayMs: 1_000)
            XCTAssertEqual(profile.style, style)
            XCTAssertEqual(profile.durationMs == 0, style == .cut)
            XCTAssertLessThanOrEqual(profile.durationMs, 300)
            XCTAssertGreaterThanOrEqual(profile.initial.opacity * (1 - profile.groupContrast), 0.75)
            XCTAssertEqual(profile.progress(elapsedMs: profile.durationMs), 1)
        }
        for style in [Entrance.scatter, .trace, .print] {
            let profile = watchEntrance(style, displayMs: 1_000)
            XCTAssertGreaterThan(profile.groupContrast, 0)
            XCTAssertLessThanOrEqual(profile.groupContrast, 0.09)
        }
    }

    func testTimeBudgetUsesNinetyTwoPercentAndFallsBackToFadeOrCut() {
        XCTAssertEqual(watchEntrance(.drop, displayMs: 280).style, .fade)
        XCTAssertEqual(watchEntrance(.drop, displayMs: 283).style, .drop)
        XCTAssertEqual(watchEntrance(.drop, displayMs: 142).style, .fade)
        XCTAssertEqual(watchEntrance(.drop, displayMs: 141).style, .cut)
        XCTAssertEqual(watchEntrance(.fade, displayMs: 0).style, .cut)
    }

    func testWideLineUsesFadeOrCutAndMotionReservesExtraWidth() {
        XCTAssertEqual(watchEntrance(.slide, displayMs: 800, fitsWidth: false).style, .fade)
        XCTAssertEqual(watchEntrance(.slide, displayMs: 120, fitsWidth: false).style, .cut)
        XCTAssertEqual(watchEntrance(.cut, displayMs: 800, fitsWidth: false).style, .cut)
        let slide = watchEntrance(.slide, displayMs: 800)
        XCTAssertEqual(slide.requiredWidth(textWidth: 100), 110 / 0.92, accuracy: 0.001)
    }

    func testSongUsesDirectorChoicesAndIsDeterministic() {
        let texts = ["試片のギャ箱", "", "仮符号を送信", "試片のギャ箱"]
        let lines = texts.enumerated().map {
            LyricLine(startMs: Double($0.offset) * 1_000, text: $0.element)
        }
        for seed in ["watch-fixture-a", "watch-fixture-b"] {
            let result = watchLyricTypes(lines: lines, seed: seed)
            let direction = directSongByRules(lines: texts, seed: seed)
            XCTAssertEqual(result, watchLyricTypes(lines: lines, seed: seed))
            XCTAssertEqual(result.map { $0.entrance.style }, direction.lines.map(\.entrance))
            XCTAssertEqual(result.map(\.strong), [true, false, false, true])
            XCTAssertTrue(result[1].pointSizes.isEmpty)
        }
        XCTAssertEqual(sungLyricIndex(lines: lines, positionMs: 1_500), 0)
        XCTAssertEqual(sungLyricIndex(lines: lines, positionMs: 3_000), 3)
        XCTAssertNil(sungLyricIndex(lines: lines, positionMs: -1))
    }

    func testWatchMicrotypeUsesGraphemesAndWatchPointSizes() {
        let text = "試片のギャ👩‍🔧"
        let lines = [LyricLine(startMs: 0, text: text)]
        let result = watchLyricTypes(lines: lines, seed: "watch-microtype")[0]
        XCTAssertEqual(result.pointSizes.count, text.count)
        XCTAssertEqual(result.pointSizes[0], 17)
        XCTAssertEqual(result.pointSizes[2], 13)
        XCTAssertEqual(result.pointSizes[4], 14)
        XCTAssertEqual(result.pointSizes[5], 15)
    }
}
