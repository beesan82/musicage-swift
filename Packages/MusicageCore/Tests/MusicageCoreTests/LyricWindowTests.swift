import Foundation
import XCTest
@testable import MusicageCore

// The watch's current/next line window, on invented text only.
final class LyricWindowTests: XCTestCase {
    private let lines = [
        LyricLine(startMs: 1_000, text: "いちぎょうめ"),
        LyricLine(startMs: 5_000, text: "にぎょうめ"),
        LyricLine(startMs: 9_000, text: ""),
        LyricLine(startMs: 13_000, text: "さんぎょうめ"),
    ]

    func testBeforeTheFirstLineShowsItAsNext() {
        let window = lyricWindow(lines: lines, positionMs: 500)
        XCTAssertNil(window.current)
        XCTAssertEqual(window.next, "いちぎょうめ")
    }

    func testMidSongCurrentAndNext() {
        let window = lyricWindow(lines: lines, positionMs: 6_000)
        XCTAssertEqual(window.current, "にぎょうめ")
        XCTAssertEqual(window.next, "さんぎょうめ")
    }

    func testEmptyBreakLineKeepsTheLastSungLine() {
        // Inside the empty-text break the face keeps the previous line,
        // and the next sung line is already announced.
        let window = lyricWindow(lines: lines, positionMs: 10_000)
        XCTAssertEqual(window.current, "にぎょうめ")
        XCTAssertEqual(window.next, "さんぎょうめ")
    }

    func testAfterTheLastLineNextIsNil() {
        let window = lyricWindow(lines: lines, positionMs: 60_000)
        XCTAssertEqual(window.current, "さんぎょうめ")
        XCTAssertNil(window.next)
    }

    func testNoLinesIsAnEmptyWindow() {
        let window = lyricWindow(lines: [], positionMs: 1_000)
        XCTAssertEqual(window, .empty)
    }

    func testPlainWindowTakesTheFirstTwoNonEmptyLines() {
        let window = plainLyricWindow(text: "\n  いちぎょうめ \n\nにぎょうめ\nさんぎょうめ\n")
        XCTAssertEqual(window.current, "いちぎょうめ")
        XCTAssertEqual(window.next, "にぎょうめ")
    }

    func testPlainWindowWithOneLineAndWithNoText() {
        XCTAssertEqual(plainLyricWindow(text: "ひとつだけ").next, nil)
        XCTAssertEqual(plainLyricWindow(text: "  \n\n"), .empty)
    }
}
