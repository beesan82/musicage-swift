import Foundation
import XCTest
@testable import MusicageCore

// Port of src/visualizer/__tests__/patternStore.test.ts (Expo repo). The
// TypeScript book loads asynchronously (`ready`); this port loads
// synchronously at creation, so the "chosen before the stored keys arrive"
// test is expressed as its meaning: a session choice overrides the stored
// key for the same song and never drops the other stored keys.
// Unverified: this VM has no Swift toolchain; these run first on Codemagic.

final class PatternStoreTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("musicage-pattern-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func parsed(_ text: String) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] ?? [:]
    }

    func testFileHoldsKeysAndVersionOnly() {
        let text = serializePatternEntries(["shazam-1": .ripple, "shazam-2": .barsBold])
        let object = parsed(text)
        XCTAssertEqual(object["version"] as? Int, PatternRules.version)
        XCTAssertEqual(
            object["patterns"] as? [String: String],
            ["shazam-1": "ripple", "shazam-2": "bars-bold"]
        )
        XCTAssertEqual(Set(object.keys), Set(["version", "patterns"]))
    }

    // Rewritten for build 15b step 2 (Expo 35e31dd): the table changed
    // (`tatewaku` in `curtain`'s place), so the version went 2 → 3.
    // BRIEF23: the slow, quiet row gained `rain` and `lantern`, so the
    // version went 3 → 4 (this port's own count; see PatternRules.version).
    // BRIEF25: the bias fix (Expo c6539cd) changed the `landscape` rows and
    // the last row, so the version went 4 → 5 and the literal versions in
    // this file's fixtures went with it.
    func testRulesVersionIs5() {
        XCTAssertEqual(PatternRules.version, 5)
        XCTAssertEqual(PatternStoreConstants.fileName, "musicage-patterns.json")
    }

    func testACurtainKeptFromTheOlderRulesIsDroppedOnReading() {
        XCTAssertEqual(parsePatternEntries("{\"version\":2,\"patterns\":{\"a\":\"curtain\",\"b\":\"wave\"}}"), [:])
        XCTAssertEqual(
            parsePatternEntries("{\"version\":5,\"patterns\":{\"a\":\"curtain\",\"b\":\"wave\",\"c\":\"tatewaku\"}}"),
            ["b": .wave, "c": .tatewaku]
        )
    }

    func testRainAndLanternAreKeptUnderTheirExpoKeys() {
        // The stored strings are Expo's VISUALIZER_KEYS `rain` / `lantern`.
        let text = serializePatternEntries(["shazam-1": .rain, "shazam-2": .lantern])
        XCTAssertEqual(parsed(text)["patterns"] as? [String: String], ["shazam-1": "rain", "shazam-2": "lantern"])
        XCTAssertEqual(parsePatternEntries(text), ["shazam-1": .rain, "shazam-2": .lantern])
        // A file kept under the rules before them reads as no patterns: its
        // songs are observed again and may now get either.
        XCTAssertEqual(parsePatternEntries("{\"version\":3,\"patterns\":{\"a\":\"wave\"}}"), [:])
        let store = MemoryPatternStore()
        let book = PatternBook(store: store)
        book.remember("shazam-3", .rain)
        XCTAssertEqual(PatternBook(store: store).recall("shazam-3"), .rain)
    }

    func testOtherVersionReadsAsNoPatterns() {
        XCTAssertEqual(parsePatternEntries("{\"patterns\":{\"a\":\"wave\"}}"), [:])
        XCTAssertEqual(parsePatternEntries("{\"version\":1,\"patterns\":{\"a\":\"wave\"}}"), [:])
        XCTAssertEqual(parsePatternEntries("{\"version\":\"2\",\"patterns\":{\"a\":\"wave\"}}"), [:])
        XCTAssertEqual(parsePatternEntries("{\"version\":2,\"patterns\":{\"a\":\"wave\"}}"), [:])
        XCTAssertEqual(parsePatternEntries("{\"version\":3,\"patterns\":{\"a\":\"wave\"}}"), [:])
        // A file kept under the rules before the bias fix (a `bars` among
        // its choices) reads as no patterns: its songs are observed again.
        XCTAssertEqual(parsePatternEntries("{\"version\":4,\"patterns\":{\"a\":\"wave\",\"b\":\"bars\"}}"), [:])
        XCTAssertEqual(parsePatternEntries("{\"version\":5,\"patterns\":{\"a\":\"wave\"}}"), ["a": .wave])
        // Explicit versions round-trip, and only under their own version.
        XCTAssertEqual(parsePatternEntries(serializePatternEntries(["a": .ring], version: 7), version: 7), ["a": .ring])
        XCTAssertEqual(parsePatternEntries(serializePatternEntries(["a": .ring], version: 7)), [:])
    }

    func testAfterRulesChangeSongIsObservedAgain() throws {
        // The device's file as build 15a (version 1) left it.
        let store = FilePatternStore(directory: directory)
        let url = directory.appendingPathComponent(PatternStoreConstants.fileName)
        try "{\"version\":1,\"patterns\":{\"shazam-1\":\"ring\",\"shazam-2\":\"wave\"}}"
            .write(to: url, atomically: true, encoding: .utf8)
        let book = PatternBook(store: store)
        // Not remembered: the stage observes the song again.
        XCTAssertNil(book.recall("shazam-1"))
        book.remember("shazam-1", .tatewaku)
        // The file now holds the new choice under the current version, and
        // nothing from the old rules.
        let written = parsed(try String(contentsOf: url, encoding: .utf8))
        XCTAssertEqual(written["version"] as? Int, PatternRules.version)
        XCTAssertEqual(written["patterns"] as? [String: String], ["shazam-1": "tatewaku"])
    }

    func testSerializeDropsMalformedEntries() {
        let object = parsed(serializePatternEntries(["shazam-1": .ring, "": .bars]))
        XCTAssertEqual(object["patterns"] as? [String: String], ["shazam-1": "ring"])
    }

    func testParseDropsMalformedContentAndUnknownKeys() {
        XCTAssertEqual(parsePatternEntries("{not json"), [:])
        XCTAssertEqual(parsePatternEntries("null"), [:])
        XCTAssertEqual(parsePatternEntries("{\"version\":5,\"patterns\":[]}"), [:])
        XCTAssertEqual(
            parsePatternEntries("{\"version\":5,\"patterns\":{\"a\":\"wave\",\"b\":\"mandala\",\"c\":3,\"\":\"bars\"}}"),
            ["a": .wave]
        )
    }

    func testFileStoreRoundTrip() {
        let store = FilePatternStore(directory: directory)
        XCTAssertEqual(store.load(), [:])
        XCTAssertTrue(store.save(["a": .wave]))
        XCTAssertEqual(store.load(), ["a": .wave])
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: directory.appendingPathComponent(PatternStoreConstants.fileName).path
        ))
        // The written content is exactly the serialized form.
        let text = try? String(
            contentsOf: directory.appendingPathComponent(PatternStoreConstants.fileName),
            encoding: .utf8
        )
        XCTAssertEqual(text, serializePatternEntries(["a": .wave]))
    }

    func testFileStoreFailureIsNotFatal() throws {
        // A path whose parent is a regular file can neither be read nor written.
        let blocker = directory.appendingPathComponent("blocker")
        try "x".write(to: blocker, atomically: true, encoding: .utf8)
        let store = FilePatternStore(fileURL: blocker.appendingPathComponent("patterns.json"))
        XCTAssertEqual(store.load(), [:])
        XCTAssertFalse(store.save(["a": .wave]))
    }

    // MARK: PatternBook

    func testBookRemembersAndWrites() {
        let store = MemoryPatternStore()
        let book = PatternBook(store: store)
        XCTAssertNil(book.recall("shazam-1"))
        book.remember("shazam-1", .tatewaku)
        XCTAssertEqual(book.recall("shazam-1"), .tatewaku)
        let saved = parsed(store.saved ?? "")
        XCTAssertEqual(saved["version"] as? Int, PatternRules.version)
        XCTAssertEqual(saved["patterns"] as? [String: String], ["shazam-1": "tatewaku"])
    }

    func testBookRecallsAfterRestart() {
        let store = MemoryPatternStore()
        let first = PatternBook(store: store)
        first.remember("shazam-1", .ring)
        let second = PatternBook(store: store)
        XCTAssertEqual(second.recall("shazam-1"), .ring)
    }

    func testSessionChoiceOverridesStoredAndKeepsOthers() {
        let store = MemoryPatternStore(initial: ["shazam-1": .ring, "shazam-2": .stipple])
        let book = PatternBook(store: store)
        book.remember("shazam-1", .wave)
        XCTAssertEqual(book.recall("shazam-1"), .wave)
        XCTAssertEqual(book.recall("shazam-2"), .stipple)
        let saved = parsed(store.saved ?? "")
        XCTAssertEqual(
            saved["patterns"] as? [String: String],
            ["shazam-1": "wave", "shazam-2": "stipple"]
        )
    }

    func testBookKeepsMostRecentUpToLimit() {
        let book = PatternBook(store: MemoryPatternStore(), limit: 2)
        book.remember("a", .wave)
        book.remember("b", .ring)
        _ = book.recall("a")
        book.remember("c", .tatewaku)
        XCTAssertNil(book.recall("b"))
        XCTAssertEqual(book.recall("a"), .wave)
        XCTAssertEqual(book.recall("c"), .tatewaku)
    }

    func testBookDefaultLimitIsPatternMemoryLimit() {
        XCTAssertEqual(PatternStoreConstants.memoryLimit, 256)
        let book = PatternBook(store: MemoryPatternStore())
        for i in 0...PatternStoreConstants.memoryLimit {
            book.remember("track-\(i)", .wave)
        }
        XCTAssertNil(book.recall("track-0"))
        XCTAssertEqual(book.recall("track-\(PatternStoreConstants.memoryLimit)"), .wave)
    }

    func testBookRefusesEmptyTrackId() {
        let book = PatternBook(store: MemoryPatternStore())
        book.remember("", .wave)
        XCTAssertNil(book.recall(""))
    }
}
