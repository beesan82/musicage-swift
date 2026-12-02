import CoreGraphics
import CoreText
import XCTest
@testable import MusicageTypeset

// Real-font glyph-outline checks for the standby screen's drawing pipeline:
// font file -> FontFile.descriptor -> CoreTextMeasure glyph id ->
// GlyphOutline.path (CTFontCreatePathForGlyph). The standby screen draws the
// clock's time line in Zen Old Mincho and the seconds / date line in Zen Kaku
// Gothic New, so those two bundled faces are pinned here against the actual
// TTF files in the repository's Fonts/ directory.
//
// The Fonts/ directory is located from #filePath at test time (see
// fontsDirectory()). On Codemagic, `swift test` runs inside the repository
// checkout, so Fonts/ is expected to be found there; if it is not (e.g. the
// package was copied out of the repo on its own), the tests skip with the
// reason instead of failing on a missing fixture.
final class GlyphOutlineTests: XCTestCase {
    private let oldMinchoName = "ZenOldMincho-Regular.ttf"
    private let kakuGothicName = "ZenKakuGothicNew-Regular.ttf"

    // MARK: - Locating the bundled fonts

    /// Repository root / Fonts, derived from this file's location:
    ///   <repo>/Packages/MusicageTypeset/Tests/MusicageTypesetTests/GlyphOutlineTests.swift
    /// Deleting the file name and then the four directories above it
    /// (MusicageTypesetTests, Tests, MusicageTypeset, Packages) lands on the
    /// repository root.
    private func fontsDirectory() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // MusicageTypesetTests/
            .deletingLastPathComponent() // Tests/
            .deletingLastPathComponent() // MusicageTypeset/
            .deletingLastPathComponent() // Packages/
            .deletingLastPathComponent() // repository root
            .appendingPathComponent("Fonts", isDirectory: true)
    }

    private func fontFileURL(_ name: String) throws -> URL {
        let url = fontsDirectory().appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw XCTSkip("Bundled font not found at \(url.path); GlyphOutlineTests expects to run inside the repository checkout (Fonts/ at the repo root).")
        }
        return url
    }

    private func descriptor(forFontNamed name: String) throws -> CTFontDescriptor {
        let url = try fontFileURL(name)
        return try XCTUnwrap(
            FontFile.descriptor(at: url),
            "FontFile.descriptor(at:) returned nil for the real font file \(name)"
        )
    }

    // MARK: - Glyph assertions

    private func scalar(_ text: String) -> Unicode.Scalar {
        text.unicodeScalars.first!
    }

    /// Measures one character in one bundled face and asserts the whole
    /// pipeline produced real ink: mapped, a non-.notdef glyph, and a path
    /// whose bounding box is a plausible size for the requested pixel size.
    private func assertGlyphHasOutline(
        fontName: String,
        character: String,
        sizePx: Double,
        checkHeightRange: Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let descriptor = try descriptor(forFontNamed: fontName)
        var measure = CoreTextMeasure(descriptor: descriptor)
        let result = measure.measure(scalar(character), size: sizePx)
        XCTAssertTrue(result.mapped, "\(fontName): '\(character)' was not mapped", file: file, line: line)
        XCTAssertNotEqual(result.glyph, 0, "\(fontName): '\(character)' resolved to glyph 0 (.notdef)", file: file, line: line)

        let font = measure.font(size: sizePx)
        let path = try XCTUnwrap(
            GlyphOutline.path(for: result.glyph, font: font),
            "\(fontName): GlyphOutline.path returned nil for '\(character)'",
            file: file, line: line
        )
        let box = path.boundingBoxOfPath
        XCTAssertFalse(box.isEmpty, "\(fontName): path for '\(character)' at \(sizePx)px has an empty bounding box", file: file, line: line)
        XCTAssertFalse(box.isNull, "\(fontName): path for '\(character)' at \(sizePx)px has a null bounding box", file: file, line: line)
        XCTAssertGreaterThan(box.width, 0, "\(fontName): path for '\(character)' at \(sizePx)px has zero width", file: file, line: line)
        XCTAssertGreaterThan(box.height, 0, "\(fontName): path for '\(character)' at \(sizePx)px has zero height", file: file, line: line)
        if checkHeightRange {
            // At 100px the ink of a digit / colon / kanji / fullwidth paren is
            // expected to be a substantial fraction of the em (digits sit on
            // the baseline at roughly cap height, kanji fill most of the em)
            // but never wildly larger than the em itself.
            XCTAssertGreaterThanOrEqual(box.height, 20, "\(fontName): path for '\(character)' at 100px is suspiciously short (\(box.height))", file: file, line: line)
            XCTAssertLessThanOrEqual(box.height, 130, "\(fontName): path for '\(character)' at 100px is taller than the em allows (\(box.height))", file: file, line: line)
        }
    }

    private func assertGlyphsHaveOutlines(
        fontName: String,
        characters: [String],
        sizePx: Double,
        checkHeightRange: Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        for character in characters {
            try assertGlyphHasOutline(
                fontName: fontName,
                character: character,
                sizePx: sizePx,
                checkHeightRange: checkHeightRange,
                file: file, line: line
            )
        }
    }

    // MARK: - Font files load

    func testZenOldMinchoDescriptorLoadsFromRealFile() throws {
        _ = try descriptor(forFontNamed: oldMinchoName)
    }

    func testZenKakuGothicNewDescriptorLoadsFromRealFile() throws {
        _ = try descriptor(forFontNamed: kakuGothicName)
    }

    // MARK: - Clock characters (time line, seconds)

    func testZenOldMinchoDigitsAndColonHaveOutlinesAt100() throws {
        try assertGlyphsHaveOutlines(
            fontName: oldMinchoName,
            characters: ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", ":"],
            sizePx: 100,
            checkHeightRange: true
        )
    }

    func testZenKakuGothicNewDigitsAndColonHaveOutlinesAt100() throws {
        try assertGlyphsHaveOutlines(
            fontName: kakuGothicName,
            characters: ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", ":"],
            sizePx: 100,
            checkHeightRange: true
        )
    }

    // MARK: - Date line characters

    func testZenKakuGothicNewDateCharactersHaveOutlinesAt100() throws {
        // 月 / 日 are the date suffixes, （ ） wrap the weekday, and 水 stands
        // in for the weekday kanji (水曜日).
        try assertGlyphsHaveOutlines(
            fontName: kakuGothicName,
            characters: ["月", "日", "（", "）", "水"],
            sizePx: 100,
            checkHeightRange: true
        )
    }

    func testOutlinesAreNotEmptyAtDateLineSize26() throws {
        // 26px is roughly the date line's real on-screen size; the pipeline
        // must still produce ink there, not only at the large clock size.
        let digitsAndColon = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", ":"]
        try assertGlyphsHaveOutlines(
            fontName: oldMinchoName,
            characters: digitsAndColon,
            sizePx: 26,
            checkHeightRange: false
        )
        try assertGlyphsHaveOutlines(
            fontName: kakuGothicName,
            characters: digitsAndColon + ["月", "日", "（", "）", "水"],
            sizePx: 26,
            checkHeightRange: false
        )
    }

    // MARK: - Orientation after the y-flip

    /// GlyphOutline flips the Core Text path into the canvas convention
    /// (y down, origin on the baseline). A digit's ink sits on the baseline
    /// and rises to cap height, so after the flip its box must extend above
    /// the baseline (minY < 0) and barely below it: any part below y = 0 is
    /// descender space only, well under 35% of the pixel size.
    func testFlippedDigitEightExtendsAboveBaselineOnly() throws {
        for fontName in [oldMinchoName, kakuGothicName] {
            let sizePx: Double = 100
            let descriptor = try descriptor(forFontNamed: fontName)
            var measure = CoreTextMeasure(descriptor: descriptor)
            let result = measure.measure(scalar("8"), size: sizePx)
            XCTAssertTrue(result.mapped, "\(fontName): '8' was not mapped")
            XCTAssertNotEqual(result.glyph, 0, "\(fontName): '8' resolved to glyph 0 (.notdef)")

            let font = measure.font(size: sizePx)
            let path = try XCTUnwrap(
                GlyphOutline.path(for: result.glyph, font: font),
                "\(fontName): GlyphOutline.path returned nil for '8'"
            )
            let box = path.boundingBoxOfPath
            XCTAssertFalse(box.isEmpty, "\(fontName): path for '8' has an empty bounding box")
            XCTAssertLessThan(box.minY, 0, "\(fontName): flipped '8' should extend above the baseline, got minY \(box.minY)")
            XCTAssertLessThan(box.maxY, sizePx * 0.35, "\(fontName): flipped '8' should stay within descender depth below the baseline, got maxY \(box.maxY)")
        }
    }
}
