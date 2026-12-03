import Foundation
import XCTest
@testable import MusicageCore

// Ports of src/sync/__tests__/lineScheduler.test.ts and lyricClock.test.ts
// (Expo repo, branch feat/auto-follow-sync; design spec §10.1, §10.3), case
// for case with the Expo tests' own inputs and expected values.
// LyricClockAndSchedulerTests in RecognitionTests.swift checks some of the
// same rules with other inputs.

private let schedulerLines = [
    LyricLine(startMs: 0, text: "a"),
    LyricLine(startMs: 2_000, text: ""),
    LyricLine(startMs: 4_000, text: "b"),
]
/// The Expo tests' `noBeat`: no grid, not silent.
private let noBeat = BeatState()
private let prev0 = ScheduledLine(index: 0, startedAtMs: 0, isEmpty: false)

private func beatAt(_ nextBeatAtMs: Double?, confidence: Double) -> BeatState {
    BeatState(confidence: confidence, nextBeatAtMs: nextBeatAtMs)
}

private func schedule(
    _ positionMs: Double, _ beat: BeatState, _ nowMonotonicMs: Double, _ previous: ScheduledLine?,
    lines: [LyricLine] = schedulerLines
) -> ScheduledLine {
    scheduleLine(
        lines: lines, positionMs: positionMs, beat: beat,
        nowMonotonicMs: nowMonotonicMs, previous: previous
    )
}

final class LineSchedulerExpoTests: XCTestCase {
    func testConstants() {
        XCTAssertEqual(alignWindowMs, 80)
        XCTAssertEqual(landingWindowMs, 250)
        XCTAssertEqual(outroMs, 15_000)
    }

    func testSwitchesToTheLineWhoseStartHasPassed() {
        XCTAssertEqual(
            schedule(4_100, noBeat, 5_000, prev0),
            ScheduledLine(index: 2, startedAtMs: 5_000, isEmpty: false)
        )
    }

    func testKeepsThePreviousLineWhenTheLineIsUnchanged() {
        XCTAssertEqual(schedule(1_000, noBeat, 5_000, prev0), prev0)
    }

    func testEmptyTextLineYieldsIsEmptyTrue() {
        XCTAssertEqual(
            schedule(2_500, noBeat, 5_000, prev0),
            ScheduledLine(index: 1, startedAtMs: 5_000, isEmpty: true)
        )
    }

    func testPositionBeforeTheFirstLineYieldsIndexMinusOne() {
        let s = schedule(500, noBeat, 100, nil, lines: [LyricLine(startMs: 1_000, text: "a")])
        XCTAssertEqual(s.index, -1)
        XCTAssertTrue(s.isEmpty)
    }

    func testWaitsForAPredictedBeatWithin80MsWhenConfidenceIsHigh() {
        let beat = beatAt(10_060, confidence: 0.8)
        let s = schedule(4_000, beat, 10_000, prev0)
        XCTAssertEqual(s.index, 0)
        let after = schedule(4_060, beat, 10_060, s)
        XCTAssertEqual(after.index, 2)
        XCTAssertEqual(after.startedAtMs, 10_060)
    }

    func testDoesNotWaitForABeatMoreThan80MsAway() {
        XCTAssertEqual(schedule(4_000, beatAt(10_081, confidence: 0.8), 10_000, prev0).index, 2)
    }

    func testWaitsForABeatExactly80MsAway() {
        XCTAssertEqual(schedule(4_000, beatAt(10_080, confidence: 0.8), 10_000, prev0), prev0)
    }

    func testIgnoresBeatsWhenConfidenceIsBelowHalf() {
        XCTAssertEqual(schedule(4_000, beatAt(10_050, confidence: 0.49), 10_000, prev0).index, 2)
    }

    // MARK: landsAtMs (lookahead landing on a beat 80-250 ms ahead)

    private func landingBeat(_ untilMs: Double, confidence: Double = 0.8) -> BeatState {
        beatAt(10_000 + untilMs, confidence: confidence)
    }

    func testConfirmsTheLineAtOnceAndAnnotatesTheBeatHead150MsAhead() {
        XCTAssertEqual(
            schedule(4_000, landingBeat(150), 10_000, prev0),
            ScheduledLine(index: 2, startedAtMs: 10_000, isEmpty: false, landsAtMs: 10_150)
        )
    }

    func testAnnotatesABeatExactly250MsAheadButNotOneFurtherOut() {
        XCTAssertEqual(schedule(4_000, landingBeat(250), 10_000, prev0).landsAtMs, 10_250)
        let far = schedule(4_000, landingBeat(251), 10_000, prev0)
        XCTAssertEqual(far.index, 2)
        XCTAssertNil(far.landsAtMs)
    }

    func testABeat81MsAheadLandsInsteadOfWaiting() {
        let s = schedule(4_000, landingBeat(81), 10_000, prev0)
        XCTAssertEqual(s.index, 2)
        XCTAssertEqual(s.landsAtMs, 10_081)
    }

    func testDoesNotLookAheadWhenConfidenceIsBelowHalf() {
        let s = schedule(4_000, landingBeat(150, confidence: 0.49), 10_000, prev0)
        XCTAssertEqual(s.index, 2)
        XCTAssertNil(s.landsAtMs)
    }

    func testDoesNotAnnotateARewindEvenWithABeatInTheLandingWindow() {
        let prev = ScheduledLine(index: 2, startedAtMs: 10_000, isEmpty: false)
        let s = schedule(500, landingBeat(150), 10_000, prev)
        XCTAssertEqual(s.index, 0)
        XCTAssertNil(s.landsAtMs)
    }

    func testNoAnnotationWithoutAPredictedBeat() {
        let s = schedule(4_000, beatAt(nil, confidence: 0.9), 10_000, prev0)
        XCTAssertEqual(s.index, 2)
        XCTAssertNil(s.landsAtMs)
    }

    // MARK: beats behind, rewinds

    func testDoesNotWaitForABeatThatIsAlreadyPast() {
        XCTAssertEqual(schedule(4_000, beatAt(9_990, confidence: 0.9), 10_000, prev0).index, 2)
    }

    func testRewindsToAnEarlierLineAndRestartsItsEntranceWhenThePositionJumpsBack() {
        let prev = ScheduledLine(index: 2, startedAtMs: 10_000, isEmpty: false)
        let s = schedule(500, noBeat, 12_000, prev)
        XCTAssertEqual(s.index, 0)
        XCTAssertEqual(s.startedAtMs, 12_000)
    }

    func testRewindIsNotDelayedByANearbyBeat() {
        let prev = ScheduledLine(index: 2, startedAtMs: 10_000, isEmpty: false)
        XCTAssertEqual(schedule(500, beatAt(12_050, confidence: 0.9), 12_000, prev).index, 0)
    }

    // MARK: the end of the lyrics

    func testIsPastOutroIsTrueFifteenSecondsAfterTheLastLine() {
        XCTAssertFalse(isPastOutro(lines: schedulerLines, positionMs: 4_000 + outroMs))
        XCTAssertTrue(isPastOutro(lines: schedulerLines, positionMs: 4_000 + outroMs + 1))
        XCTAssertFalse(isPastOutro(lines: [], positionMs: 999_999))
    }

    func testIsPastLastLineIsTrueEightSecondsAfterTheLastLineStarts() {
        XCTAssertLessThan(lastLineTailMs, outroMs)
        XCTAssertEqual(lastLineTailMs, 8_000)
        XCTAssertFalse(isPastLastLine(lines: schedulerLines, positionMs: 4_000 + lastLineTailMs))
        XCTAssertTrue(isPastLastLine(lines: schedulerLines, positionMs: 4_000 + lastLineTailMs + 1))
        XCTAssertFalse(isPastLastLine(lines: [], positionMs: 999_999))
    }

    // MARK: a song recognized part-way

    func testASongRecognizedPartWayStartsOnTheLineBeingSung() {
        // No previous line (a first recognition): the position alone picks
        // the line.
        let s = schedule(4_500, noBeat, 20_000, nil)
        XCTAssertEqual(s.index, 2)
        XCTAssertEqual(s.startedAtMs, 20_000)
        XCTAssertFalse(s.isEmpty)
    }
}

final class LyricClockExpoTests: XCTestCase {
    func testSongPositionAdvancesByTheMonotonicDelta() {
        let anchor = LyricAnchor(offsetMs: 30_000, anchoredAtMonotonicMs: 1_000)
        XCTAssertEqual(songPositionMs(anchor: anchor, nowMonotonicMs: 2_500), 31_500)
    }

    func testSongPositionEqualsTheOffsetAtTheAnchorInstant() {
        let anchor = LyricAnchor(offsetMs: 12_345, anchoredAtMonotonicMs: 777)
        XCTAssertEqual(songPositionMs(anchor: anchor, nowMonotonicMs: 777), 12_345)
    }

    func testAnchorFromMatchMapsOffsetAndMatchedTime() {
        XCTAssertEqual(
            anchorFromMatch(currentOffsetMs: 30_000, matchedAtMonotonicMs: 1_000),
            LyricAnchor(offsetMs: 30_000, anchoredAtMonotonicMs: 1_000)
        )
    }

    func testAMatchPartWayThroughASongPutsTheClockAtThatPlace() {
        // Matched at 1:23.400 of the song at monotonic 50_000; the lyrics
        // arrived 1_800 ms later (the lookup), and the clock is read then.
        let anchor = anchorFromMatch(currentOffsetMs: 83_400, matchedAtMonotonicMs: 50_000)
        XCTAssertEqual(songPositionMs(anchor: anchor, nowMonotonicMs: 51_800), 85_200)
    }

    func testAResyncReplacesTheAnchor() {
        let first = anchorFromMatch(currentOffsetMs: 10_000, matchedAtMonotonicMs: 1_000)
        // By the re-sync the record had run 600 ms ahead of the first
        // anchor's clock.
        let again = anchorFromMatch(currentOffsetMs: 70_600, matchedAtMonotonicMs: 61_000)
        XCTAssertEqual(songPositionMs(anchor: first, nowMonotonicMs: 61_000), 70_000)
        XCTAssertEqual(songPositionMs(anchor: again, nowMonotonicMs: 61_000), 70_600)
        XCTAssertEqual(songPositionMs(anchor: again, nowMonotonicMs: 62_000), 71_600)
    }
}
