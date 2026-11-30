import XCTest
@testable import MusicageCore

final class SpikeLayoutTests: XCTestCase {
    /// The jest stand-in font: every character is 1 em wide, ascent -0.88 em, descent 0.12 em.
    private let squareFont: GlyphMeasure = { _, size in
        GlyphMetrics(advance: size, ascent: -size * 0.88, descent: size * 0.12)
    }

    func testCountsCodePointsLikeJavaScriptSpread() {
        // e + combining acute is two code points in JS ([...s]) but one Character in Swift.
        XCTAssertEqual(SpikeLayout.scalars(of: "e\u{301}").count, 2)
        XCTAssertEqual(SpikeLayout.scalars(of: "かなカナ").count, 4)
    }

    func testRotationAndShiftSetsMatchLayoutTs() {
        for s in "Az09ー（）「」『』【】()[]<>〈〉…‐–—".unicodeScalars {
            XCTAssertTrue(VerticalRules.isRotated(s), "\(s) should rotate")
        }
        for s in "あ漢、。，．".unicodeScalars {
            XCTAssertFalse(VerticalRules.isRotated(s), "\(s) should stay upright")
        }
        for s in "、。，．".unicodeScalars {
            XCTAssertTrue(VerticalRules.isShifted(s))
        }
        XCTAssertFalse(VerticalRules.isShifted("あ"))
    }

    func testVerticalOriginUprightRotatedAndShifted() {
        let m = squareFont("あ", 40)
        let upright = VerticalRules.verticalOrigin("あ", metrics: m, sizePx: 40, centerX: 100, cellTop: 0)
        XCTAssertEqual(upright.x, 80, accuracy: 1e-9)
        XCTAssertEqual(upright.y, 35.2, accuracy: 1e-9)
        XCTAssertEqual(upright.rotateDeg, 0)

        let rotated = VerticalRules.verticalOrigin("A", metrics: m, sizePx: 40, centerX: 100, cellTop: 0)
        // centerX - (-ascent - descent) / 2 = 100 - (35.2 - 4.8) / 2
        XCTAssertEqual(rotated.x, 84.8, accuracy: 1e-9)
        XCTAssertEqual(rotated.y, 0, accuracy: 1e-9)
        XCTAssertEqual(rotated.rotateDeg, 90)

        let shifted = VerticalRules.verticalOrigin("。", metrics: m, sizePx: 40, centerX: 100, cellTop: 0)
        XCTAssertEqual(shifted.x, 100, accuracy: 1e-9)
        XCTAssertEqual(shifted.y, 15.2, accuracy: 1e-9)
        XCTAssertEqual(shifted.rotateDeg, 0)
    }

    func testHorizontalRowIsCentred() {
        let area = SpikeRect(x: 0, y: 0, width: 400, height: 200)
        let row = SpikeLayout.layoutLine("あいう", sizePx: 40, orientation: .horizontal, area: area, measure: squareFont)
        XCTAssertEqual(row.map(\.x), [140, 180, 220])
        // Box from ascent to descent straddles midY: baseline = 100 - (-35.2 + 4.8) / 2.
        XCTAssertEqual(row[0].y, 115.2, accuracy: 1e-9)
    }

    func testVerticalColumnIsCentred() {
        let area = SpikeRect(x: 0, y: 0, width: 400, height: 400)
        let column = SpikeLayout.layoutLine("あいう", sizePx: 40, orientation: .vertical, area: area, measure: squareFont)
        XCTAssertEqual(column.count, 3)
        // Column of 120 centred on 200: cells start at 140.
        XCTAssertEqual(column[0].y, 140 + 35.2, accuracy: 1e-9)
        XCTAssertEqual(column[2].y, 220 + 35.2, accuracy: 1e-9)
    }
}
