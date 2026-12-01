import Foundation
import XCTest
@testable import MusicageCore

final class SettingsStoreTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("musicage-settings-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testDefaultsWhenNoFile() {
        XCTAssertEqual(SettingsStore.load(directory: directory), .defaults)
        XCTAssertTrue(MusicageSettings.defaults.autoRecognize)
    }

    func testRoundTrip() {
        let settings = MusicageSettings(autoRecognize: false, texturePreference: .void, sizeScale: 1.1, showContextLines: false)
        XCTAssertTrue(SettingsStore.save(settings, directory: directory))
        XCTAssertEqual(SettingsStore.load(directory: directory), settings)
    }

    func testExpoShapedFileLoads() {
        // The Expo app's file has only autoRecognize; the rest defaults.
        let url = directory.appendingPathComponent(SettingsStore.fileName)
        try! #"{"autoRecognize": false}"#.write(to: url, atomically: true, encoding: .utf8)
        let loaded = SettingsStore.load(directory: directory)
        XCTAssertFalse(loaded.autoRecognize)
        XCTAssertEqual(loaded.texturePreference, .auto)
        XCTAssertEqual(loaded.sizeScale, 1.0)
        XCTAssertTrue(loaded.showContextLines)
    }

    func testMalformedFileIsDefaults() {
        let url = directory.appendingPathComponent(SettingsStore.fileName)
        try! "not json".write(to: url, atomically: true, encoding: .utf8)
        XCTAssertEqual(SettingsStore.load(directory: directory), .defaults)
        try! #"{"autoRecognize": "yes", "sizeScale": 99}"#.write(to: url, atomically: true, encoding: .utf8)
        let loaded = SettingsStore.load(directory: directory)
        XCTAssertTrue(loaded.autoRecognize)
        XCTAssertEqual(loaded.sizeScale, MusicageSettings.sizeScaleRange.upperBound)
    }

    func testTexturePreferenceMapping() {
        XCTAssertNil(TexturePreference.auto.texture)
        XCTAssertNil(TexturePreference.none.texture)
        XCTAssertEqual(TexturePreference.scan.texture, .scan)
    }
}
