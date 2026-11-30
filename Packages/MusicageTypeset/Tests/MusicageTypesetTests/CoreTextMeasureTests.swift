import CoreText
import XCTest
import MusicageCore
@testable import MusicageTypeset

// Sanity checks on a system face (the bundled fonts live in the app target).
// They pin the conventions, not any font's numbers: Skia-signed ascent, one
// entry per Unicode scalar, advance rather than ink width.
final class CoreTextMeasureTests: XCTestCase {
    /// Helvetica, not the UI font: SF switches optical sizes (Text / Display)
    /// with the point size, which would break the linear-scaling check.
    private func systemFont(size: Double) -> CTFont {
        CTFontCreateWithName("Helvetica" as CFString, CGFloat(size), nil)
    }

    func testAscentIsNegativeDescentPositive() {
        let r = CoreTextMeasure.measure("A", font: systemFont(size: 40))
        XCTAssertLessThan(r.metrics.ascent, 0)
        XCTAssertGreaterThan(r.metrics.descent, 0)
        XCTAssertGreaterThan(r.metrics.advance, 0)
        XCTAssertTrue(r.mapped)
    }

    func testAdvanceScalesWithSize() {
        let small = CoreTextMeasure.measure("M", font: systemFont(size: 20)).metrics.advance
        let large = CoreTextMeasure.measure("M", font: systemFont(size: 40)).metrics.advance
        XCTAssertEqual(large, small * 2, accuracy: 0.01)
    }

    func testSpaceHasAdvanceButNoInk() {
        // A space has no outline at all, yet moves the pen: the advance is not the ink box.
        let font = systemFont(size: 40)
        let r = CoreTextMeasure.measure(" ", font: font)
        XCTAssertGreaterThan(r.metrics.advance, 0)
        let path = GlyphOutline.path(for: r.glyph, font: font)
        XCTAssertTrue(path == nil || path!.boundingBoxOfPath.isEmpty)
    }

    func testOneEntryPerScalar() throws {
        let font = systemFont(size: 30)
        var m = CoreTextMeasure(descriptor: CTFontCopyFontDescriptor(font))
        let line = m.measureLine("ab\u{1F600}e\u{301}", size: 30)
        XCTAssertEqual(line.expected.advances.count, 5)
    }
}
