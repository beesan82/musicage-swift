import Foundation
import XCTest
@testable import MusicageCore

// The watch's follow session: the window is computed from the anchor and
// the clock when it is asked for, never advanced by a timer. Invented
// text and invented track values only.
final class LyricFollowSessionTests: XCTestCase {
    private let trackA = Track(trackId: "track-a", title: "かりのきょく", artist: "かりのひと")
    private let trackB = Track(trackId: "track-b", title: "べつのきょく", artist: "べつのひと")
    private let lines = [
        LyricLine(startMs: 1_000, text: "いちぎょうめ"),
        LyricLine(startMs: 5_000, text: "にぎょうめ"),
        LyricLine(startMs: 9_000, text: ""),
        LyricLine(startMs: 13_000, text: "さんぎょうめ"),
        LyricLine(startMs: 70_000, text: "よんぎょうめ"),
    ]

    private func followingTrackA(offsetMs: Double, observedAtMs: Double) -> LyricFollowSession {
        let session = LyricFollowSession()
        session.observe(track: trackA, offsetMs: offsetMs, observedAtMs: observedAtMs)
        session.setLines(lines, forTrackId: "track-a")
        return session
    }

    func testEmptyBeforeAnyObservation() {
        let session = LyricFollowSession()
        XCTAssertNil(session.track)
        XCTAssertNil(session.positionMs(nowMs: 1_000))
        XCTAssertEqual(session.window(nowMs: 1_000), .empty)
        XCTAssertFalse(session.pastOutro(nowMs: 1_000))
    }

    func testFirstObservationTakesTheTrackAndWaitsForLines() {
        let session = LyricFollowSession()
        let outcome = session.observe(track: trackA, offsetMs: 6_000, observedAtMs: 100_000)

        XCTAssertEqual(outcome, .anchored)
        XCTAssertEqual(session.track, trackA)
        XCTAssertEqual(session.trackId, "track-a")
        // The lookup has not landed yet: a position, but no window.
        XCTAssertEqual(session.positionMs(nowMs: 100_000), 6_000)
        XCTAssertEqual(session.window(nowMs: 100_000), .empty)
    }

    func testWindowFollowsTheClockWithoutBeingTicked() {
        let session = followingTrackA(offsetMs: 2_000, observedAtMs: 100_000)

        XCTAssertEqual(session.window(nowMs: 100_000), LyricWindow(current: "いちぎょうめ", next: "にぎょうめ"))
        // Nothing is called in between: asking later is all it takes.
        XCTAssertEqual(session.window(nowMs: 103_500), LyricWindow(current: "にぎょうめ", next: "さんぎょうめ"))
        XCTAssertEqual(session.window(nowMs: 112_000), LyricWindow(current: "さんぎょうめ", next: "よんぎょうめ"))
    }

    /// The device report this session answers: the display was not drawn
    /// for a long while (the wrist was down, the device slept) and the
    /// song played on. The first draw afterwards must be on the line the
    /// song has reached, not on the line it was showing before.
    func testWindowJumpsOverAGapOfAnyLength() {
        let session = followingTrackA(offsetMs: 2_000, observedAtMs: 100_000)
        XCTAssertEqual(session.window(nowMs: 100_500).current, "いちぎょうめ")

        // 70 s later, with no draw and no observation in between.
        XCTAssertEqual(session.positionMs(nowMs: 170_500), 72_500)
        XCTAssertEqual(session.window(nowMs: 170_500), LyricWindow(current: "よんぎょうめ", next: nil))
    }

    func testSameTrackUnderTheThresholdMovesNothing() {
        let session = followingTrackA(offsetMs: 2_000, observedAtMs: 100_000)

        // At 103 s the clock says 5.0 s; the matcher says 5.3 s.
        let outcome = session.observe(track: trackA, offsetMs: 5_300, observedAtMs: 103_000)

        XCTAssertEqual(outcome, .ignored)
        XCTAssertEqual(session.positionMs(nowMs: 103_000), 5_000)
        XCTAssertEqual(session.lines, lines)
    }

    func testSameTrackOverTheThresholdReanchorsAndKeepsTheLines() {
        let session = followingTrackA(offsetMs: 2_000, observedAtMs: 100_000)

        // At 103 s the clock says 5 s; the song is really at 14 s.
        let outcome = session.observe(track: trackA, offsetMs: 14_000, observedAtMs: 103_000)

        XCTAssertEqual(outcome, .reanchored(deltaMs: 9_000))
        XCTAssertEqual(session.lines, lines)
        XCTAssertEqual(session.window(nowMs: 103_000), LyricWindow(current: "さんぎょうめ", next: "よんぎょうめ"))
    }

    func testBackwardJumpReanchorsToo() {
        let session = followingTrackA(offsetMs: 14_000, observedAtMs: 100_000)
        XCTAssertEqual(session.window(nowMs: 100_000).current, "さんぎょうめ")

        // The record was put back to its start.
        let outcome = session.observe(track: trackA, offsetMs: 1_500, observedAtMs: 104_000)

        XCTAssertEqual(outcome, .reanchored(deltaMs: -16_500))
        XCTAssertEqual(session.window(nowMs: 104_000), LyricWindow(current: "いちぎょうめ", next: "にぎょうめ"))
    }

    func testDifferentTrackReplacesTheSongAndDropsItsLines() {
        let session = followingTrackA(offsetMs: 2_000, observedAtMs: 100_000)

        let outcome = session.observe(track: trackB, offsetMs: 500, observedAtMs: 130_000)

        XCTAssertEqual(outcome, .trackChanged)
        XCTAssertEqual(session.track, trackB)
        XCTAssertEqual(session.lines, [])
        XCTAssertEqual(session.window(nowMs: 130_000), .empty)
        XCTAssertEqual(session.positionMs(nowMs: 131_000), 1_500)
    }

    /// A lookup that finishes after the room moved on must not put the
    /// old song's words under the new song's name.
    func testLinesForATrackNoLongerFollowedAreRefused() {
        let session = LyricFollowSession()
        session.observe(track: trackA, offsetMs: 2_000, observedAtMs: 100_000)
        session.observe(track: trackB, offsetMs: 500, observedAtMs: 110_000)

        XCTAssertFalse(session.setLines(lines, forTrackId: "track-a"))
        XCTAssertEqual(session.lines, [])

        XCTAssertTrue(session.setLines(lines, forTrackId: "track-b"))
        XCTAssertEqual(session.window(nowMs: 111_000).current, "いちぎょうめ")
    }

    func testLinesBeforeAnyObservationAreRefused() {
        let session = LyricFollowSession()
        XCTAssertFalse(session.setLines(lines, forTrackId: "track-a"))
    }

    func testPastTheOutroTheWindowIsEmpty() {
        let session = followingTrackA(offsetMs: 70_000, observedAtMs: 100_000)

        // Last line at 70 s; the outro lasts outroMs after it.
        XCTAssertFalse(session.pastOutro(nowMs: 100_000 + outroMs))
        XCTAssertEqual(session.window(nowMs: 100_000 + outroMs).current, "よんぎょうめ")

        XCTAssertTrue(session.pastOutro(nowMs: 100_000 + outroMs + 1))
        XCTAssertEqual(session.window(nowMs: 100_000 + outroMs + 1), .empty)
    }

    // MARK: - The face (device report, build 9: recognized mid-song, the
    // face stayed on the very first line)

    /// A match in the middle of the song starts the face on the line the
    /// song is at, not on the first one.
    func testAMidSongMatchStartsOnTheLineTheSongIsAt() {
        let session = followingTrackA(offsetMs: 14_000, observedAtMs: 100_000)

        XCTAssertEqual(
            session.face(nowMs: 100_000),
            .followed(
                window: LyricWindow(current: "さんぎょうめ", next: "よんぎょうめ"),
                positionMs: 14_000
            )
        )
    }

    /// The lookup takes a while; the song does not wait for it. The
    /// offset stays the one heard at the match, and the time the lookup
    /// took is part of the elapsed time when the lines land.
    func testTheOffsetSurvivesALookupThatLandsLater() {
        let session = LyricFollowSession()
        session.observe(track: trackA, offsetMs: 2_000, observedAtMs: 100_000)
        XCTAssertEqual(session.face(nowMs: 102_000), .none)

        // 3.5 s later the lines arrive: the song is at 5.5 s.
        session.setLines(lines, forTrackId: "track-a")

        XCTAssertEqual(
            session.face(nowMs: 103_500),
            .followed(
                window: LyricWindow(current: "にぎょうめ", next: "さんぎょうめ"),
                positionMs: 5_500
            )
        )
    }

    /// The microphone session closes (the wrist dropped) and nothing is
    /// observed any more: the held song goes on by the clock alone.
    func testTheFaceGoesOnWithNoFurtherObservation() {
        let session = followingTrackA(offsetMs: 2_000, observedAtMs: 100_000)

        var seen: [String] = []
        for nowMs in stride(from: 100_000.0, through: 112_000.0, by: 250.0) {
            guard case .followed(let window, _) = session.face(nowMs: nowMs),
                  let current = window.current
            else { return XCTFail("expected a followed line at \(nowMs)") }
            if seen.last != current { seen.append(current) }
        }

        XCTAssertEqual(seen, ["いちぎょうめ", "にぎょうめ", "さんぎょうめ"])
    }

    func testPastTheOutroTheFaceIsEmpty() {
        let session = followingTrackA(offsetMs: 70_000, observedAtMs: 100_000)
        XCTAssertEqual(session.face(nowMs: 100_000 + outroMs + 1), .none)
    }

    /// Plain lyrics are not a window. However much time passes, the face
    /// says "unsynced" with the whole text — it never puts the first
    /// lines into the current/next slots, which is what looked like a
    /// song stuck on its first line.
    func testPlainTextIsNeverDressedAsAFollowedLine() {
        let session = LyricFollowSession()
        session.observe(track: trackA, offsetMs: 60_000, observedAtMs: 100_000)
        XCTAssertTrue(session.setPlainText("いちぎょうめ\nにぎょうめ\nさんぎょうめ", forTrackId: "track-a"))

        for nowMs in [100_000.0, 130_000.0, 400_000.0] {
            XCTAssertEqual(session.face(nowMs: nowMs), .unsynced(text: "いちぎょうめ\nにぎょうめ\nさんぎょうめ"))
            XCTAssertEqual(session.window(nowMs: nowMs), .empty)
        }
    }

    func testPlainTextForATrackNoLongerFollowedIsRefused() {
        let session = LyricFollowSession()
        XCTAssertFalse(session.setPlainText("いちぎょうめ", forTrackId: "track-a"))

        session.observe(track: trackA, offsetMs: 2_000, observedAtMs: 100_000)
        session.observe(track: trackB, offsetMs: 500, observedAtMs: 110_000)

        XCTAssertFalse(session.setPlainText("いちぎょうめ", forTrackId: "track-a"))
        XCTAssertNil(session.plainText)
        XCTAssertEqual(session.face(nowMs: 111_000), .none)
    }

    func testANewSongDropsThePlainText() {
        let session = LyricFollowSession()
        session.observe(track: trackA, offsetMs: 2_000, observedAtMs: 100_000)
        session.setPlainText("いちぎょうめ", forTrackId: "track-a")

        session.observe(track: trackB, offsetMs: 500, observedAtMs: 130_000)

        XCTAssertNil(session.plainText)
        XCTAssertEqual(session.face(nowMs: 130_000), .none)
    }

    /// A song has timed lines or plain text, never both.
    func testTimedLinesAndPlainTextReplaceEachOther() {
        let session = LyricFollowSession()
        session.observe(track: trackA, offsetMs: 2_000, observedAtMs: 100_000)

        session.setPlainText("いちぎょうめ", forTrackId: "track-a")
        session.setLines(lines, forTrackId: "track-a")
        XCTAssertNil(session.plainText)
        XCTAssertEqual(session.window(nowMs: 100_000).current, "いちぎょうめ")

        session.setPlainText("べつのことば", forTrackId: "track-a")
        XCTAssertEqual(session.lines, [])
        XCTAssertEqual(session.face(nowMs: 100_000), .unsynced(text: "べつのことば"))
    }

    func testSongPositionLabel() {
        XCTAssertEqual(songPositionLabel(positionMs: 0), "0:00")
        XCTAssertEqual(songPositionLabel(positionMs: -500), "0:00")
        XCTAssertEqual(songPositionLabel(positionMs: 9_999), "0:09")
        XCTAssertEqual(songPositionLabel(positionMs: 83_400), "1:23")
        XCTAssertEqual(songPositionLabel(positionMs: 600_000), "10:00")
        XCTAssertEqual(songPositionLabel(positionMs: .nan), "0:00")
    }

    func testResetForgetsEverything() {
        let session = followingTrackA(offsetMs: 2_000, observedAtMs: 100_000)
        session.reset()

        XCTAssertNil(session.track)
        XCTAssertNil(session.trackId)
        XCTAssertNil(session.anchor)
        XCTAssertEqual(session.lines, [])
        XCTAssertEqual(session.window(nowMs: 101_000), .empty)
        XCTAssertEqual(session.observe(track: trackA, offsetMs: 0, observedAtMs: 200_000), .anchored)
    }
}

// Moving an ear frame's stamp from mach_absolute_time onto the
// continuous clock every anchor is on.
final class MonotonicClockRebaseTests: XCTestCase {
    func testADeviceThatNeverSleptKeepsItsStamps() {
        XCTAssertEqual(
            MonotonicClock.rebase(absoluteTicks: 5_000, absoluteNow: 9_000, continuousNow: 9_000),
            5_000
        )
    }

    func testTheSleptTimeIsAddedToTheStamp() {
        // The continuous clock is 2_500 ticks ahead: the device slept
        // that long since boot.
        XCTAssertEqual(
            MonotonicClock.rebase(absoluteTicks: 5_000, absoluteNow: 9_000, continuousNow: 11_500),
            7_500
        )
    }

    func testAStampTakenNowLandsOnTheContinuousNow() {
        XCTAssertEqual(
            MonotonicClock.rebase(absoluteTicks: 9_000, absoluteNow: 9_000, continuousNow: 11_500),
            11_500
        )
    }

    func testAContinuousReadingBehindTheAbsoluteOneAddsNothing() {
        // The two clocks are read one after the other; the reading
        // order must never produce a negative shift.
        XCTAssertEqual(
            MonotonicClock.rebase(absoluteTicks: 5_000, absoluteNow: 9_000, continuousNow: 8_999),
            5_000
        )
    }

    func testRebasedNowAgreesWithNowMs() {
        let before = MonotonicClock.nowMs()
        let rebased = MonotonicClock.ms(
            fromTicks: MonotonicClock.continuousTicks(fromAbsoluteTicks: mach_absolute_time())
        )
        let after = MonotonicClock.nowMs()
        // The stamp was taken between the two reads; allow the scheduler
        // a generous second on a busy build host.
        XCTAssertGreaterThanOrEqual(rebased, before - 1_000)
        XCTAssertLessThanOrEqual(rebased, after + 1_000)
    }
}
