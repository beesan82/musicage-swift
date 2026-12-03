import XCTest
@testable import MusicageCore

final class LyricFollowerTests: XCTestCase {
    func testFirstObservationAnchors() {
        let follower = LyricFollower()
        XCTAssertNil(follower.positionMs(nowMs: 10_000))

        let outcome = follower.observe(trackId: "track-a", offsetMs: 30_000, observedAtMs: 10_000)

        XCTAssertEqual(outcome, .anchored)
        XCTAssertEqual(follower.trackId, "track-a")
        XCTAssertEqual(follower.positionMs(nowMs: 10_000), 30_000)
        XCTAssertEqual(follower.positionMs(nowMs: 12_500), 32_500)
    }

    /// The build-5 device symptom: the wrist drops, the device sleeps,
    /// the song plays on. Because the clock basis counts the slept time
    /// (MonotonicClock), the position computed at display time jumps
    /// forward by the whole gap instead of staying behind it.
    func testPositionCountsTheWholeElapsedTimeIncludingSleptTime() {
        let follower = LyricFollower()
        follower.observe(trackId: "track-a", offsetMs: 30_000, observedAtMs: 10_000)

        // Sixty-five seconds pass with the device asleep for most of it.
        XCTAssertEqual(follower.positionMs(nowMs: 75_000), 95_000)
    }

    func testSmallDisagreementIsIgnored() {
        let follower = LyricFollower()
        follower.observe(trackId: "track-a", offsetMs: 30_000, observedAtMs: 10_000)

        // At 20 s the clock estimates 40 s; the new observation says
        // 40.4 s — under the threshold, the anchor must not move.
        let outcome = follower.observe(trackId: "track-a", offsetMs: 40_400, observedAtMs: 20_000)

        XCTAssertEqual(outcome, .ignored)
        XCTAssertEqual(follower.positionMs(nowMs: 20_000), 40_000)
        XCTAssertEqual(follower.positionMs(nowMs: 25_000), 45_000)
    }

    func testLargeDisagreementReanchors() {
        let follower = LyricFollower()
        follower.observe(trackId: "track-a", offsetMs: 30_000, observedAtMs: 10_000)

        // The clock estimates 40 s; the song is really at 45 s.
        let outcome = follower.observe(trackId: "track-a", offsetMs: 45_000, observedAtMs: 20_000)

        XCTAssertEqual(outcome, .reanchored(deltaMs: 5_000))
        XCTAssertEqual(follower.positionMs(nowMs: 20_000), 45_000)
        XCTAssertEqual(follower.positionMs(nowMs: 25_000), 50_000)
    }

    func testBackwardDisagreementReanchors() {
        let follower = LyricFollower()
        follower.observe(trackId: "track-a", offsetMs: 30_000, observedAtMs: 10_000)

        // The clock estimates 40 s; the song is heard back at 35 s
        // (a seek back, or a repeated chorus the first offset misread).
        let outcome = follower.observe(trackId: "track-a", offsetMs: 35_000, observedAtMs: 20_000)

        XCTAssertEqual(outcome, .reanchored(deltaMs: -5_000))
        XCTAssertEqual(follower.positionMs(nowMs: 20_000), 35_000)
    }

    func testDisagreementExactlyAtThresholdReanchors() {
        let follower = LyricFollower()
        follower.observe(trackId: "track-a", offsetMs: 30_000, observedAtMs: 10_000)

        let outcome = follower.observe(
            trackId: "track-a",
            offsetMs: 40_000 + lyricReanchorThresholdMs,
            observedAtMs: 20_000
        )

        XCTAssertEqual(outcome, .reanchored(deltaMs: lyricReanchorThresholdMs))
    }

    func testTrackChangeReplacesTheAnchor() {
        let follower = LyricFollower()
        follower.observe(trackId: "track-a", offsetMs: 30_000, observedAtMs: 10_000)

        let outcome = follower.observe(trackId: "track-b", offsetMs: 5_000, observedAtMs: 20_000)

        XCTAssertEqual(outcome, .trackChanged)
        XCTAssertEqual(follower.trackId, "track-b")
        XCTAssertEqual(follower.positionMs(nowMs: 20_000), 5_000)
        XCTAssertEqual(follower.positionMs(nowMs: 23_000), 8_000)
    }

    func testResetClears() {
        let follower = LyricFollower()
        follower.observe(trackId: "track-a", offsetMs: 30_000, observedAtMs: 10_000)
        follower.reset()

        XCTAssertNil(follower.trackId)
        XCTAssertNil(follower.anchor)
        XCTAssertNil(follower.positionMs(nowMs: 20_000))
        XCTAssertEqual(
            follower.observe(trackId: "track-a", offsetMs: 1_000, observedAtMs: 20_000),
            .anchored
        )
    }
}

final class MonotonicClockTests: XCTestCase {
    /// The basis the whole app stamps from: successive reads never go
    /// backwards (a wall clock could, after a time change).
    func testNowMsNeverGoesBackwards() {
        let first = MonotonicClock.nowMs()
        let second = MonotonicClock.nowMs()
        XCTAssertGreaterThanOrEqual(second, first)
        XCTAssertGreaterThan(first, 0)
    }
}
