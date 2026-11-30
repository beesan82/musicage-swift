import XCTest
@testable import MusicageCore

final class AdvanceGoldenTests: XCTestCase {
    func testDecodesPendingCase() throws {
        let json = """
        {
          "schemaVersion": 1,
          "source": { "kind": "pending", "expoCommit": null, "measuredAt": null, "measuredOn": null, "note": null },
          "cases": [
            { "id": "x", "fontKey": "mincho", "weight": "regular", "fontFile": "ShipporiMincho-Regular.ttf",
              "sizePx": 40, "text": "（あ）", "expected": null }
          ]
        }
        """
        let file = try AdvanceGolden.decode(Data(json.utf8))
        XCTAssertEqual(file.cases.count, 1)
        XCTAssertNil(file.cases[0].expected)
        XCTAssertEqual(file.source.kind, "pending")
    }

    func testRoundTrip() throws {
        let file = AdvanceGoldenFile(
            schemaVersion: 1,
            source: .init(kind: "coretext", expoCommit: nil, measuredAt: "2026-12-01T00:00:00Z", measuredOn: "test", note: nil),
            cases: [.init(id: "a", fontKey: "gothic", weight: "bold", fontFile: "ZenKakuGothicNew-Bold.ttf", sizePx: 20, text: "AB",
                          expected: .init(advances: [12, 13], ascent: -17, descent: 3))]
        )
        XCTAssertEqual(try AdvanceGolden.decode(AdvanceGolden.encode(file)), file)
    }

    func testCompare() {
        let measured = AdvanceGoldenFile.Expected(advances: [10, 20.5], ascent: -30, descent: 8)
        let expected = AdvanceGoldenFile.Expected(advances: [10, 20], ascent: -29, descent: 8)
        let c = AdvanceGolden.compare(caseId: "c", measured: measured, expected: expected)
        XCTAssertNil(c.problem)
        XCTAssertEqual(c.advanceDiffs, [0, 0.5])
        XCTAssertEqual(c.maxAbsAdvanceDiff, 0.5)
        XCTAssertEqual(c.ascentDiff, -1)
        XCTAssertNotNil(AdvanceGolden.compare(caseId: "c", measured: measured, expected: nil).problem)
        XCTAssertNotNil(AdvanceGolden.compare(caseId: "c", measured: measured,
                                              expected: .init(advances: [1], ascent: 0, descent: 0)).problem)
    }
}
