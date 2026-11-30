import XCTest
@testable import MusicageCore

final class FrameRateWindowTests: XCTestCase {
    func testSteady60() {
        var w = FrameRateWindow()
        for i in 0...600 { w.record(Double(i) / 60) }
        let s = w.snapshot
        XCTAssertEqual(s.averageFps ?? 0, 60, accuracy: 1e-6)
        XCTAssertEqual(s.worstInstantFps ?? 0, 60, accuracy: 1e-6)
        XCTAssertEqual(s.longFrames, 0)
        XCTAssertEqual(s.lastSecondFps ?? 0, 60, accuracy: 0.5)
        XCTAssertEqual(s.worstSecondFps ?? 0, 60, accuracy: 0.5)
    }

    func testOneHitchShowsInLongestAndCount() {
        var w = FrameRateWindow()
        var t = 0.0
        for _ in 0..<120 { w.record(t); t += 1.0 / 60 }
        t += 0.1 // one 100 ms frame on top of the regular interval
        for _ in 0..<120 { w.record(t); t += 1.0 / 60 }
        let s = w.snapshot
        XCTAssertEqual(s.longestFrameMs ?? 0, 1000.0 / 60 + 100, accuracy: 1e-6)
        XCTAssertEqual(s.longFrames, 1)
        XCTAssertLessThan(s.averageFps ?? 99, 60)
    }

    func testWindowDropsOldFrames() {
        var w = FrameRateWindow(windowSeconds: 1)
        var t = 0.0
        for _ in 0..<60 { w.record(t); t += 1.0 / 30 } // 2 s at 30 fps
        for _ in 0..<120 { w.record(t); t += 1.0 / 60 } // then 2 s at 60 fps
        XCTAssertEqual(w.snapshot.averageFps ?? 0, 60, accuracy: 1e-6)
        XCTAssertEqual(w.snapshot.worstSecondFps ?? 0, 30, accuracy: 1)
    }

    func testResetForgetsTheGap() {
        var w = FrameRateWindow()
        for i in 0..<60 { w.record(Double(i) / 60) }
        w.reset()
        for i in 0..<60 { w.record(100 + Double(i) / 60) }
        XCTAssertEqual(w.snapshot.longestFrameMs ?? 0, 1000.0 / 60, accuracy: 1e-6)
    }
}
