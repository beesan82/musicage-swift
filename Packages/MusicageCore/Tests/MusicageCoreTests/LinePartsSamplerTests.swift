import XCTest
@testable import MusicageCore

// The development sampler (LinePartsSampler.swift): no Expo counterpart (Expo
// tries the parts through its fixture song); these pin what it promises.

final class LinePartsSamplerTests: XCTestCase {
    private func song(_ lines: [String]) -> SongDirection {
        directSongByRules(lines: lines, seed: "sampler")
    }

    func testEmptyLinesAreLeftAndSamplesCountNonEmptyLinesOnly() {
        let lines = ["一の行", "", "二の行", "三の行"]
        let rules = song(lines)
        let sampled = sampleLineParts(rules, lines: lines)
        XCTAssertEqual(sampled.lines[1], rules.lines[1])
        XCTAssertEqual(sampled.lines[0].entrance, .kakejiku)
        XCTAssertEqual(sampled.lines[2].hold, .breathe)
        XCTAssertEqual(sampled.lines[3].hold, .furin)
    }

    func testEveryPartComesUpWithinEightLines() {
        let lines = (1...8).map { "行\($0)の歌" }
        let sampled = sampleLineParts(song(lines), lines: lines).lines
        XCTAssertTrue(sampled.contains { $0.entrance == .kakejiku })
        XCTAssertTrue(sampled.contains { $0.hold == .breathe })
        XCTAssertTrue(sampled.contains { $0.hold == .furin })
        XCTAssertTrue(sampled.contains { $0.exit == .condense })
        XCTAssertTrue(sampled.contains { $0.entrance == .trackIn && $0.ornament == .colophon })
        XCTAssertTrue(sampled.contains { $0.ornament == .seigaiha && $0.camera == .beatBreath })
        XCTAssertTrue(sampled.contains { $0.exit == .proofDelete })
        XCTAssertTrue(sampled.contains { $0.entrance == .trackOut })
        // The ninth line starts over.
        let nine = (1...9).map { "行\($0)の歌" }
        XCTAssertEqual(sampleLineParts(song(nine), lines: nine).lines[8].entrance, .kakejiku)
    }

    func testTypeAndColourStayTheRules() {
        let lines = ["夜明けの鼓動", "走れ！", "夜明けの鼓動"]
        let rules = song(lines)
        let sampled = sampleLineParts(rules, lines: lines)
        for (a, b) in zip(rules.lines, sampled.lines) {
            XCTAssertEqual(a.font, b.font)
            XCTAssertEqual(a.weight, b.weight)
            XCTAssertEqual(a.size, b.size)
            XCTAssertEqual(a.orientation, b.orientation)
            XCTAssertEqual(a.emphasis, b.emphasis)
            XCTAssertEqual(a.accent, b.accent)
        }
        XCTAssertEqual(rules.palette, sampled.palette)
    }

    func testTrackingEntrancesOnlyOnShortLines() {
        let long = String(repeating: "長", count: LineParts.trackMaxGlyphs + 1)
        let base = LineDirection(
            font: .mincho, weight: .regular, size: .m, orientation: .horizontal,
            entrance: .fade, hold: .pulse, emphasis: [], accent: false, ornament: .none
        )
        let tooLong = long.unicodeScalars.count
        XCTAssertEqual(LinePartsSample.trackInColophon.apply(to: base, glyphCount: tooLong).entrance, .fade)
        XCTAssertEqual(LinePartsSample.trackOut.apply(to: base, glyphCount: tooLong).entrance, .fade)
        XCTAssertEqual(LinePartsSample.trackInColophon.apply(to: base, glyphCount: 5).entrance, .trackIn)
        XCTAssertEqual(LinePartsSample.trackOut.apply(to: base, glyphCount: 5).entrance, .trackOut)
    }
}
