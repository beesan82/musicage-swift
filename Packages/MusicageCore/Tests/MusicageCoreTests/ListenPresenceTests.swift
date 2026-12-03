import XCTest
@testable import MusicageCore

// The watch's microphone rule: open only while the app is in front, with
// a short grace when it stops being active without reaching the
// background (the Digital Crown report, 2026-12-03).
final class ListenPresenceTests: XCTestCase {
    func testNothingListensBeforeTheAppIsActive() {
        let gate = ListenPresenceGate()
        XCTAssertEqual(gate.presence, .background)
        XCTAssertFalse(gate.mayListen(nowMs: 0))
        XCTAssertNil(gate.waitUntilStopMs(nowMs: 0))
    }

    func testAnActiveAppListensWithNoEnd() {
        var gate = ListenPresenceGate()
        gate.note(.active, nowMs: 1_000)
        XCTAssertTrue(gate.mayListen(nowMs: 1_000))
        XCTAssertTrue(gate.mayListen(nowMs: 3_600_000))
        XCTAssertNil(gate.waitUntilStopMs(nowMs: 1_000))
    }

    func testTheBackgroundStopsAtOnce() {
        var gate = ListenPresenceGate()
        gate.note(.active, nowMs: 0)
        gate.note(.background, nowMs: 10_000)
        XCTAssertFalse(gate.mayListen(nowMs: 10_000))
        XCTAssertNil(gate.waitUntilStopMs(nowMs: 10_000))
    }

    /// The reported case: the Crown takes the watch to its face and the
    /// scene stays inactive. The microphone must close by itself.
    func testInactiveAfterActiveListensForTheGraceOnly() {
        var gate = ListenPresenceGate()
        gate.note(.active, nowMs: 0)
        gate.note(.inactive, nowMs: 10_000)
        XCTAssertTrue(gate.mayListen(nowMs: 10_000))
        XCTAssertEqual(gate.waitUntilStopMs(nowMs: 10_000), 5_000)
        XCTAssertTrue(gate.mayListen(nowMs: 14_999))
        XCTAssertEqual(gate.waitUntilStopMs(nowMs: 13_500), 1_500)
        XCTAssertFalse(gate.mayListen(nowMs: 15_000))
        XCTAssertNil(gate.waitUntilStopMs(nowMs: 15_000))
        // And it stays closed however long the scene stays inactive.
        XCTAssertFalse(gate.mayListen(nowMs: 3_600_000))
    }

    func testComingBackWithinTheGraceKeepsListening() {
        var gate = ListenPresenceGate()
        gate.note(.active, nowMs: 0)
        gate.note(.inactive, nowMs: 10_000)
        gate.note(.active, nowMs: 12_000)
        XCTAssertTrue(gate.mayListen(nowMs: 12_000))
        // The old grace is gone: nothing ends at 15 s.
        XCTAssertTrue(gate.mayListen(nowMs: 15_000))
        XCTAssertNil(gate.waitUntilStopMs(nowMs: 12_000))
    }

    func testEachTimeTheAppStopsBeingActiveTheGraceStartsAgain() {
        var gate = ListenPresenceGate()
        gate.note(.active, nowMs: 0)
        gate.note(.inactive, nowMs: 10_000)
        gate.note(.active, nowMs: 12_000)
        gate.note(.inactive, nowMs: 20_000)
        XCTAssertTrue(gate.mayListen(nowMs: 24_999))
        XCTAssertFalse(gate.mayListen(nowMs: 25_000))
    }

    func testRepeatingInactiveDoesNotExtendTheGrace() {
        var gate = ListenPresenceGate()
        gate.note(.active, nowMs: 0)
        gate.note(.inactive, nowMs: 10_000)
        gate.note(.inactive, nowMs: 14_000)
        XCTAssertEqual(gate.waitUntilStopMs(nowMs: 14_000), 1_000)
        XCTAssertFalse(gate.mayListen(nowMs: 15_000))
        // Nor does it reopen a grace that has run out.
        gate.note(.inactive, nowMs: 16_000)
        XCTAssertFalse(gate.mayListen(nowMs: 16_000))
        XCTAssertNil(gate.waitUntilStopMs(nowMs: 16_000))
    }

    func testTheBackgroundEndsTheGraceEarly() {
        var gate = ListenPresenceGate()
        gate.note(.active, nowMs: 0)
        gate.note(.inactive, nowMs: 10_000)
        gate.note(.background, nowMs: 11_000)
        XCTAssertFalse(gate.mayListen(nowMs: 11_000))
        XCTAssertNil(gate.waitUntilStopMs(nowMs: 11_000))
    }

    /// On the way back (background, inactive, active) only the last step
    /// opens the microphone.
    func testInactiveOnTheWayBackFromTheBackgroundDoesNotListen() {
        var gate = ListenPresenceGate()
        gate.note(.active, nowMs: 0)
        gate.note(.background, nowMs: 10_000)
        gate.note(.inactive, nowMs: 60_000)
        XCTAssertFalse(gate.mayListen(nowMs: 60_000))
        XCTAssertNil(gate.waitUntilStopMs(nowMs: 60_000))
        gate.note(.active, nowMs: 60_200)
        XCTAssertTrue(gate.mayListen(nowMs: 60_200))
    }

    func testInactiveAtLaunchDoesNotListen() {
        var gate = ListenPresenceGate()
        gate.note(.inactive, nowMs: 0)
        XCTAssertFalse(gate.mayListen(nowMs: 0))
        XCTAssertFalse(gate.mayListen(nowMs: 1_000))
    }

    /// The caller's timer can fire long after the grace ended (the app
    /// was suspended): the answer comes from the clock, not the timer.
    func testALateTimerStillReadsNo() {
        var gate = ListenPresenceGate()
        gate.note(.active, nowMs: 0)
        gate.note(.inactive, nowMs: 10_000)
        XCTAssertFalse(gate.mayListen(nowMs: 900_000))
        XCTAssertNil(gate.waitUntilStopMs(nowMs: 900_000))
    }

    func testAZeroGraceStopsOnTheFirstInactive() {
        var gate = ListenPresenceGate(graceMs: 0)
        gate.note(.active, nowMs: 0)
        gate.note(.inactive, nowMs: 10_000)
        XCTAssertFalse(gate.mayListen(nowMs: 10_000))
        XCTAssertNil(gate.waitUntilStopMs(nowMs: 10_000))
    }

    func testABrokenGraceIsTreatedAsNone() {
        XCTAssertEqual(ListenPresenceGate(graceMs: -1).graceMs, 0)
        XCTAssertEqual(ListenPresenceGate(graceMs: .nan).graceMs, 0)
        XCTAssertEqual(ListenPresenceGate(graceMs: .infinity).graceMs, 0)
    }

    func testTheWatchsGraceIsFiveSeconds() {
        XCTAssertEqual(inactiveListenGraceMs, 5_000)
        XCTAssertEqual(ListenPresenceGate().graceMs, 5_000)
    }
}
