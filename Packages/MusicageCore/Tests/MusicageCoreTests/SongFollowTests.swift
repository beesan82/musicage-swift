import Foundation
import XCTest
@testable import MusicageCore

// Ports of src/recognition/__tests__/songShift.test.ts,
// songFollow.test.ts and autoRecognition.test.ts, and of
// src/app/__tests__/useTransientControls.test.tsx (Expo repo, branch
// feat/auto-follow-sync; the patrol cases from commit acc7be9,
// 2026-12-05): the expected values are the Expo tests'. The
// sounds are made up. The lineScheduler and lyricClock ports are in
// LineSchedulerTailTests.swift.

private struct Sound {
    var lowDb: Double
    var midDb: Double
    var highDb: Double
    var levelDb: Double
}

// Two made-up sounds: B's low band sits 12 dB further over its mid band.
private let soundA = Sound(lowDb: -50, midDb: -55, highDb: -65, levelDb: -50)
private let soundB = Sound(lowDb: -40, midDb: -57, highDb: -67, levelDb: -50)
private let soundLoud = Sound(lowDb: -34, midDb: -39, highDb: -49, levelDb: -34)

private func shiftFrame(_ timestampMs: Double, _ sound: Sound?) -> SongShiftFrame {
    guard let sound else {
        return SongShiftFrame(timestampMs: timestampMs, energy: 0, low: 0, mid: 0, high: 0, silence: true)
    }
    return SongShiftFrame(
        timestampMs: timestampMs,
        energy: earLevelFromDb(sound.levelDb),
        low: earLevelFromDb(sound.lowDb),
        mid: earLevelFromDb(sound.midDb),
        high: earLevelFromDb(sound.highDb),
        silence: false
    )
}

/// Plays `sound` (nil = silence) from `fromMs` for `forMs`; the times it
/// fired at.
@discardableResult
private func play(_ watch: SongShiftWatch, _ sound: Sound?, _ fromMs: Double, _ forMs: Double) -> [Double] {
    var fired: [Double] = []
    var t = fromMs
    while t < fromMs + forMs {
        if watch.push(shiftFrame(t, sound)) { fired.append(t) }
        t += 20
    }
    return fired
}

final class SongShiftTests: XCTestCase {
    func testConstantsAreTheExpoValues() {
        XCTAssertEqual(shiftReferenceMs, 20_000)
        XCTAssertEqual(shiftRecentTauMs, 4_000)
        XCTAssertEqual(shiftHoldMs, 6_000)
        XCTAssertEqual(shiftBalanceDb, 6)
        XCTAssertEqual(shiftLevelDb, 12)
    }

    func testASteadySoundNeverReportsAChange() {
        let watch = SongShiftWatch()
        XCTAssertEqual(play(watch, soundA, 0, 180_000), [])
    }

    func testASustainedChangeOfTheBandBalanceIsReportedOnceAfterTheHold() {
        let watch = SongShiftWatch()
        XCTAssertEqual(play(watch, soundA, 0, 30_000), [])

        let fired = play(watch, soundB, 30_000, 60_000)
        XCTAssertEqual(fired.count, 1)
        guard let first = fired.first else { return }
        let afterMs = first - 30_000
        XCTAssertGreaterThanOrEqual(afterMs, shiftHoldMs)
        XCTAssertLessThan(afterMs, 16_000)
    }

    func testASustainedChangeOfTheLevelAloneIsReportedToo() {
        let watch = SongShiftWatch()
        play(watch, soundA, 0, 30_000)
        XCTAssertEqual(play(watch, soundLoud, 30_000, 30_000).count, 1)
    }

    func testAChangeThatDoesNotLastIsNotReported() {
        let watch = SongShiftWatch()
        play(watch, soundA, 0, 30_000)
        XCTAssertEqual(play(watch, soundB, 30_000, 3_000), [])
        XCTAssertEqual(play(watch, soundA, 33_000, 60_000), [])
    }

    func testNothingIsReportedBeforeTheReferenceHasHeardEnough() {
        let watch = SongShiftWatch()
        play(watch, soundA, 0, 5_000)
        // B from 5 s on: by the time the reference is trusted it is mostly B.
        XCTAssertEqual(play(watch, soundB, 5_000, shiftReferenceMs - 5_000), [])
    }

    func testSilenceIsNeitherHeardNorCounted() {
        let watch = SongShiftWatch()
        // Silence does not build the reference.
        play(watch, nil, 0, 60_000)
        play(watch, soundA, 60_000, 10_000)
        XCTAssertEqual(play(watch, soundB, 70_000, 9_000), [])

        // A long silence in the middle of the song is not a change of sound.
        let other = SongShiftWatch()
        play(other, soundA, 0, 30_000)
        XCTAssertEqual(play(other, nil, 30_000, 30_000), [])
        XCTAssertEqual(play(other, soundA, 60_000, 30_000), [])
    }

    func testAfterAReportTheWatchLearnsTheNewSoundBeforeItCanReportAgain() {
        let watch = SongShiftWatch()
        play(watch, soundA, 0, 30_000)
        XCTAssertEqual(play(watch, soundB, 30_000, 20_000).count, 1)
        // The same sound going on is not a second change...
        XCTAssertEqual(play(watch, soundB, 50_000, 120_000), [])
        // ...and a change back is reported against the new reference.
        XCTAssertEqual(play(watch, soundA, 170_000, 30_000).count, 1)
    }

    func testResetForgetsTheReference() {
        let watch = SongShiftWatch()
        play(watch, soundA, 0, 30_000)
        watch.reset()
        XCTAssertEqual(play(watch, soundB, 30_000, 15_000), [])
    }

    func testBrokenValuesAndTimestampsNeitherCrashNorReport() {
        let watch = SongShiftWatch()
        play(watch, soundA, 0, 30_000)
        for _ in 0..<2_000 {
            let broken = SongShiftFrame(
                timestampMs: .nan, energy: .nan, low: .infinity, mid: -1, high: .nan, silence: false
            )
            XCTAssertFalse(watch.push(broken))
        }
        // A frame after a long stall counts for one capped step, not for
        // the stall.
        XCTAssertFalse(watch.push(shiftFrame(900_000, soundB)))
    }
}

private let stepMs: Double = 20

private func at(
    _ nowMs: Double,
    silence: Bool = false,
    pastOutro: Bool = false,
    afterLyrics: Bool = false,
    shiftCount: Int = 0,
    trackId: String? = "t1",
    answers: Int = 0,
    recognizing: Bool = false,
    enabled: Bool = true
) -> SongFollowInput {
    SongFollowInput(
        nowMs: nowMs, silence: silence, pastOutro: pastOutro, afterLyrics: afterLyrics,
        shiftCount: shiftCount, trackId: trackId, answers: answers,
        recognizing: recognizing, enabled: enabled
    )
}

private struct Fired: Equatable {
    var ms: Double
    var cue: FollowCue
}

/// The cues that came from a sign of a change. These runs never answer a
/// cue (no match is simulated), so the patrol keeps asking at its base
/// interval beside them; it has its own tests (SongFollowPatrolTests).
private func signs(_ fired: [Fired]) -> [Fired] {
    fired.filter { $0.cue != .patrol }
}

/// Pushes every stepMs in [fromMs, toMs) with `make`; the cues it fired,
/// with their times.
@discardableResult
private func drive(
    _ follower: SongFollower, _ fromMs: Double, _ toMs: Double,
    _ make: (Double) -> SongFollowInput = { at($0) }
) -> [Fired] {
    var fired: [Fired] = []
    var ms = fromMs
    while ms < toMs {
        if let cue = follower.push(make(ms)) { fired.append(Fired(ms: ms, cue: cue)) }
        ms += stepMs
    }
    return fired
}

/// A silence of `quietMs` starting at `fromMs`, then the first sound; what
/// that sound fired. `make` builds the input for a time and a silence flag.
@discardableResult
private func gap(
    _ follower: SongFollower, _ fromMs: Double, _ quietMs: Double,
    _ make: (Double, Bool) -> SongFollowInput = { at($0, silence: $1) }
) -> FollowCue? {
    let quiet = drive(follower, fromMs, fromMs + quietMs) { make($0, true) }
    XCTAssertEqual(quiet, [])
    return follower.push(make(fromMs + quietMs, false))
}

final class SongFollowTests: XCTestCase {
    /// A follower whose first sound has been answered: the launch fired,
    /// and the song `t1` was confirmed at 20 ms (so guesses are allowed
    /// from 20 + followSettleMs).
    private func following() -> SongFollower {
        let follower = SongFollower()
        XCTAssertEqual(follower.push(at(0, trackId: nil)), .soundReturned)
        XCTAssertNil(follower.push(at(stepMs)))
        return follower
    }

    private let settledMs = stepMs + followSettleMs

    // MARK: the sure reasons (as before)

    func testTheFirstSoundFiresWhenNothingIsRecognizedYet() {
        let follower = SongFollower()
        XCTAssertNil(follower.push(at(0, silence: true, trackId: nil)))
        XCTAssertEqual(follower.push(at(20, trackId: nil)), .soundReturned)
        // Music going on without a result is not asked about again on a
        // timer (the Expo follower; the Swift app adds its retry rule).
        XCTAssertEqual(drive(follower, 40, 600_000) { at($0, trackId: nil) }, [])
    }

    func testSoundReturningAfterFourSecondsOfSilenceFiresAlsoWithASongOnStage() {
        let follower = following()
        XCTAssertEqual(gap(follower, 40, silenceRearmMs + 100), .soundReturned)
    }

    func testTheOutroEdgeFiresOnceWhileSoundContinues() {
        let follower = following()
        XCTAssertEqual(follower.push(at(40, pastOutro: true, afterLyrics: true)), .outro)
        XCTAssertNil(follower.push(at(60, pastOutro: true, afterLyrics: true)))
    }

    func testNeverFiresWhenDisabledOrWhileAMatchIsUnderWay() {
        let disabled = SongFollower()
        XCTAssertEqual(drive(disabled, 0, 5_000) { at($0, trackId: nil, enabled: false) }, [])

        let busy = following()
        XCTAssertEqual(
            drive(busy, 40, 120_000) {
                at($0, pastOutro: true, afterLyrics: true, shiftCount: 3, recognizing: true)
            },
            []
        )
    }

    // MARK: a short gap between tracks

    func testAGapInTheMiddleOfASongIsAGuess() {
        let follower = following()
        XCTAssertEqual(drive(follower, 40, 30_000), [])
        XCTAssertEqual(gap(follower, 30_000, 1_000), .gap)
    }

    func testARestShorterThanTheMinimumIsNotAGap() {
        let follower = following()
        drive(follower, 40, 30_000)
        XCTAssertNil(gap(follower, 30_000, followGapMinMs - stepMs))
        XCTAssertEqual(signs(drive(follower, 30_500, 90_000)), [])
    }

    func testWithoutASongOnStageSoundAfterAnySilenceIsTheSureCase() {
        let follower = SongFollower()
        _ = follower.push(at(0, trackId: nil))
        drive(follower, 20, 30_000) { at($0, trackId: nil) }
        XCTAssertEqual(
            gap(follower, 30_000, 1_000) { at($0, silence: $1, trackId: nil) },
            .soundReturned
        )
    }

    func testAGapJustAfterAConfirmationWaitsForTheSettleTime() {
        let follower = following()
        drive(follower, 40, 5_000)
        XCTAssertNil(gap(follower, 5_000, 1_000))
        XCTAssertEqual(drive(follower, 6_020, 40_000), [Fired(ms: settledMs, cue: .gap)])
    }

    func testTheFirstGapAfterTheLastLyricLineFiresAtOnce() {
        let follower = following()
        drive(follower, 40, 25_000)
        XCTAssertEqual(gap(follower, 25_000, 1_000), .gap)
        // 2 s later the lyrics are over and there is another gap: no waiting.
        drive(follower, 26_020, 27_000) { at($0, afterLyrics: true) }
        XCTAssertEqual(
            gap(follower, 27_000, 800) { at($0, silence: $1, afterLyrics: true) },
            .tailGap
        )
        // Only the first one is privileged: the next waits like any guess.
        drive(follower, 27_820, 29_000) { at($0, afterLyrics: true) }
        XCTAssertNil(gap(follower, 29_000, 800) { at($0, silence: $1, afterLyrics: true) })
    }

    // MARK: a sustained change of the sound

    func testANewReportFromTheShiftWatchIsAGuess() {
        let follower = following()
        XCTAssertEqual(drive(follower, 40, 40_000), [])
        XCTAssertEqual(follower.push(at(40_000, shiftCount: 1)), .shift)
        // The same count again is not a new report.
        XCTAssertEqual(signs(drive(follower, 40_020, 200_000) { at($0, shiftCount: 1) }), [])
    }

    func testTheCountStartingOverIsNotAReport() {
        let follower = following()
        drive(follower, 40, 40_000)
        _ = follower.push(at(40_000, shiftCount: 2))
        XCTAssertEqual(signs(drive(follower, 40_020, 200_000) { at($0, shiftCount: 0) }), [])
        XCTAssertEqual(follower.push(at(200_000, shiftCount: 1)), .shift)
    }

    // MARK: the limits on guesses

    func testSoundGoingOnPastTheOutroIsAskedAboutAtADoublingInterval() {
        let follower = following()
        XCTAssertEqual(follower.push(at(40, pastOutro: true, afterLyrics: true)), .outro)

        let fired = signs(drive(follower, 60, 1_800_000) { at($0, pastOutro: true, afterLyrics: true) })
        XCTAssertTrue(fired.allSatisfy { $0.cue == .outroRetry })
        let times = fired.map(\.ms)
        XCTAssertEqual(times.first, 40 + followSettleMs)
        let intervals = zip(times.dropFirst(), times).map { $0 - $1 }
        XCTAssertEqual(intervals, [30_000, 60_000, 120_000, 240_000, 480_000, 480_000])
        XCTAssertEqual(followBaseIntervalMs, 30_000)
        XCTAssertEqual(followMaxIntervalMs, 480_000)
        // The rate limit as the spec states it: at most 5 guesses in the
        // first 10 minutes.
        XCTAssertEqual(times.filter { $0 < 600_000 }.count, 5)
    }

    func testAQuietSongFullOfRestsIsAskedAboutNoMoreOftenThanTheIntervalAllows() {
        let follower = following()
        // A 1 s rest every 5 s for 10 minutes.
        let fired = drive(follower, 40, 600_000) {
            at($0, silence: $0.truncatingRemainder(dividingBy: 5_000) < 1_000)
        }
        let gaps = signs(fired)
        XCTAssertLessThanOrEqual(gaps.count, 5)
        XCTAssertTrue(gaps.allSatisfy { $0.cue == .gap })
        // With the patrol beside them, still never more than one cue per
        // patrol interval plus those 5.
        XCTAssertLessThanOrEqual(fired.count, 5 + Int((600_000 / followPatrolMs).rounded(.up)))
    }

    func testAGuessThatHasToWaitIsActedOnWhenTheIntervalOpens() {
        let follower = following()
        drive(follower, 40, 30_000)
        XCTAssertEqual(gap(follower, 30_000, 1_000), .gap) // at 31_000; next guess from 61_000
        drive(follower, 31_020, 40_000)
        XCTAssertNil(gap(follower, 40_000, 1_000))
        XCTAssertEqual(drive(follower, 41_020, 70_000), [Fired(ms: 61_000, cue: .gap)])
    }

    func testAGuessThatWaitedLongerThanThePendingTimeIsForgotten() {
        let follower = following()
        drive(follower, 40, 30_000)
        gap(follower, 30_000, 1_000) // fired at 31_000
        drive(follower, 31_020, 61_000)
        _ = follower.push(at(61_000, shiftCount: 1)) // fired: next guess from 121_000
        drive(follower, 61_020, 62_000) { at($0, shiftCount: 1) }
        XCTAssertNil(gap(follower, 62_000, 1_000) { at($0, silence: $1, shiftCount: 1) })
        XCTAssertLessThan(63_000 + followPendingMs, 121_000)
        XCTAssertEqual(signs(drive(follower, 63_020, 300_000) { at($0, shiftCount: 1) }), [])
    }

    func testNoGuessIsMadeDuringSilence() {
        let follower = following()
        drive(follower, 40, 30_000)
        gap(follower, 30_000, 1_000) // fired at 31_000; next guess from 61_000
        drive(follower, 31_020, 50_000)
        // A shift is reported while the interval is closed, and the room is
        // silent when it opens: the guess waits for sound.
        XCTAssertNil(follower.push(at(50_000, shiftCount: 1)))
        drive(follower, 50_020, 60_000) { at($0, shiftCount: 1) }
        XCTAssertEqual(drive(follower, 60_000, 63_000) { at($0, silence: true, shiftCount: 1) }, [])
        XCTAssertEqual(follower.push(at(63_000, shiftCount: 1)), .gap)
    }

    func testANewSongStartsTheLimitsOver() {
        let follower = following()
        _ = follower.push(at(40, pastOutro: true, afterLyrics: true))
        // Several retries: the interval has grown.
        drive(follower, 60, 300_000) { at($0, pastOutro: true, afterLyrics: true) }

        // t2 is confirmed at 300_000.
        XCTAssertEqual(drive(follower, 300_000, 300_000 + followSettleMs) { at($0, trackId: "t2") }, [])
        let from = 300_000 + followSettleMs
        XCTAssertEqual(follower.push(at(from, shiftCount: 1, trackId: "t2")), .shift)
        drive(follower, from + stepMs, from + 10_000) { at($0, shiftCount: 1, trackId: "t2") }
        XCTAssertNil(gap(follower, from + 10_000, 1_000) { at($0, silence: $1, shiftCount: 1, trackId: "t2") })
        XCTAssertEqual(
            drive(follower, from + 11_020, from + 60_000) { at($0, shiftCount: 1, trackId: "t2") },
            [Fired(ms: from + followBaseIntervalMs, cue: .gap)]
        )
    }

    func testTheSameSongFoundAgainAtAnEarlierPlaceStartsTheLimitsOverToo() {
        let follower = following()
        _ = follower.push(at(40, pastOutro: true, afterLyrics: true))
        drive(follower, 60, 300_000) { at($0, pastOutro: true, afterLyrics: true) }

        // Re-anchored at its beginning: the clock is no longer past the
        // lyrics.
        XCTAssertEqual(drive(follower, 300_000, 300_000 + followSettleMs), [])
        XCTAssertEqual(follower.push(at(300_000 + followSettleMs, shiftCount: 1)), .shift)
    }

    func testResetForgetsEverything() {
        let follower = following()
        drive(follower, 40, 30_000)
        follower.reset()
        XCTAssertNil(follower.push(at(30_000, silence: true, trackId: nil)))
        XCTAssertEqual(follower.push(at(30_020, trackId: nil)), .soundReturned)
    }

    // MARK: the Swift app's retry rule riding on the follower

    func testWithTheRetryRuleAnUnconfirmedRoomIsAskedAboutAgainAfterTheDelay() {
        let follower = SongFollower(retryUnconfirmedAfterMs: unconfirmedRetryDelayMs)
        XCTAssertEqual(follower.push(at(0, trackId: nil)), .soundReturned)
        // No attempt shows up as running (it failed to start): the next
        // one comes the delay after the fire.
        let fired = drive(follower, 20, 12_000) { at($0, trackId: nil) }
        XCTAssertEqual(fired, [
            Fired(ms: unconfirmedRetryDelayMs, cue: .unconfirmedRetry),
            Fired(ms: 2 * unconfirmedRetryDelayMs, cue: .unconfirmedRetry),
        ])
    }

    func testWithTheRetryRuleAConfirmedSongIsStillOnlyGuessedAbout() {
        let follower = SongFollower(retryUnconfirmedAfterMs: unconfirmedRetryDelayMs)
        XCTAssertEqual(follower.push(at(0, trackId: nil)), .soundReturned)
        XCTAssertNil(follower.push(at(stepMs)))
        // A confirmed song that plays on is left alone...
        XCTAssertEqual(drive(follower, 40, 30_000), [])
        // ...and a gap in it is the rate-limited guess, not the retry.
        XCTAssertEqual(gap(follower, 30_000, 1_000), .gap)
    }

    func testTheCuesSortIntoSureReasonsAndGuesses() {
        XCTAssertFalse(FollowCue.soundReturned.isGuess)
        XCTAssertFalse(FollowCue.outro.isGuess)
        XCTAssertFalse(FollowCue.unconfirmedRetry.isGuess)
        XCTAssertTrue(FollowCue.tailGap.isGuess)
        XCTAssertTrue(FollowCue.gap.isGuess)
        XCTAssertTrue(FollowCue.shift.isGuess)
        XCTAssertTrue(FollowCue.outroRetry.isGuess)
        // The patrol is neither: its own pace, outside the guesses' limits,
        // but like a guess it asks about the song on stage.
        XCTAssertFalse(FollowCue.patrol.isGuess)
        XCTAssertTrue(FollowCue.patrol.asksAboutTheSongOnStage)
        XCTAssertTrue(FollowCue.gap.asksAboutTheSongOnStage)
        XCTAssertFalse(FollowCue.soundReturned.asksAboutTheSongOnStage)
        XCTAssertFalse(FollowCue.outro.asksAboutTheSongOnStage)
        XCTAssertFalse(FollowCue.unconfirmedRetry.asksAboutTheSongOnStage)
    }
}

// Port of the patrol cases added to songFollow.test.ts in Expo commit
// acc7be9 (2026-12-05): a song change that gives no sign (continuous
// playback). The track ids are made up.
final class SongFollowPatrolTests: XCTestCase {
    private enum Outcome {
        /// The same song is found again (re-anchored).
        case same
        /// The match ends without an answer (timeout, failure).
        case unanswered
        /// Another song is confirmed.
        case other(String)
    }

    private let matchMs: Double = 4_000

    private func following(_ follower: SongFollower = SongFollower()) -> SongFollower {
        XCTAssertEqual(follower.push(at(0, trackId: nil)), .soundReturned)
        XCTAssertNil(follower.push(at(stepMs)))
        return follower
    }

    /// Unbroken sound from `fromMs` to `toMs` after `following()`: no gap,
    /// no shift, the clock inside the lyrics. Every cue starts a match that
    /// takes `matchMs` and ends as `outcome` says, as the app's recognition
    /// would report it (recognizing, then the answer count and the
    /// trackId).
    private func play(
        _ follower: SongFollower, _ fromMs: Double, _ toMs: Double, _ matchMs: Double,
        _ outcome: (Double) -> Outcome
    ) -> (fired: [Fired], trackId: String) {
        var fired: [Fired] = []
        var trackId = "t1"
        var answers = 0
        var match: (endsAtMs: Double, outcome: Outcome)?
        var ms = fromMs
        while ms < toMs {
            if let running = match, ms >= running.endsAtMs {
                switch running.outcome {
                case .unanswered: break
                case .same: answers += 1
                case .other(let id):
                    answers += 1
                    trackId = id
                }
                match = nil
            }
            let cue = follower.push(at(ms, trackId: trackId, answers: answers, recognizing: match != nil))
            if let cue {
                fired.append(Fired(ms: ms, cue: cue))
                match = (endsAtMs: ms + matchMs, outcome: outcome(ms))
            }
            ms += stepMs
        }
        return (fired, trackId)
    }

    /// The waits between the end of one match and the next ask.
    private func waits(_ fired: [Fired], afterMatchOf matchMs: Double) -> [Double] {
        let times = fired.map(\.ms)
        return zip(times.dropFirst(), times).map { $0 - ($1 + matchMs) }
    }

    func testThePatrolIntervalIsTheExpoValue() {
        XCTAssertEqual(followPatrolMs, 45_000)
        XCTAssertEqual(followMaxIntervalMs, 480_000)
    }

    func testAnotherTrackStartingWithNoGapAndTheSameSoundIsFoundWithinOnePatrolInterval() {
        let follower = following()
        // The made-up track t2 replaces t1 at 100 s, in the middle of t1's
        // lyrics.
        let changeMs: Double = 100_000
        let (fired, trackId) = play(follower, 40, 200_000, matchMs) { askedAtMs in
            askedAtMs >= changeMs ? .other("t2") : .same
        }
        XCTAssertGreaterThan(fired.count, 0)
        XCTAssertTrue(fired.allSatisfy { $0.cue == .patrol })
        XCTAssertEqual(trackId, "t2")
        guard let found = fired.first(where: { $0.ms >= changeMs }) else {
            return XCTFail("no ask after the change")
        }
        // Asked no later than one patrol interval (plus a match that was
        // just ending) after the change.
        XCTAssertLessThanOrEqual(found.ms - changeMs, followPatrolMs + matchMs)
    }

    func testTheFirstPatrolComesOneIntervalAfterTheConfirmationNotBefore() {
        let follower = following()
        let (fired, _) = play(follower, 40, 60_000, matchMs) { _ in .same }
        XCTAssertEqual(fired, [Fired(ms: stepMs + followPatrolMs, cue: .patrol)])
    }

    func testWhileTheSameSongKeepsBeingFoundItAsksOncePerIntervalFromTheEndOfTheLastMatch() {
        let follower = following()
        let (fired, trackId) = play(follower, 40, 600_000, matchMs) { _ in .same }
        XCTAssertEqual(trackId, "t1")
        let times = fired.map(\.ms)
        let intervals = zip(times.dropFirst(), times).map { $0 - $1 }
        XCTAssertGreaterThan(intervals.count, 0)
        // It does not back off (detection must not stop while a song
        // plays)...
        XCTAssertEqual(Set(intervals), [matchMs + followPatrolMs])
        // ...and it does not ask more often than the interval.
        XCTAssertLessThanOrEqual(times.count, Int((600_000 / followPatrolMs).rounded(.up)))
    }

    func testMatchesThatEndWithoutAnAnswerDoubleTheWaitUpToTheCeiling() {
        let follower = following()
        let timeoutMs: Double = 20_000
        let (fired, _) = play(follower, 40, 1_800_000, timeoutMs) { _ in .unanswered }
        XCTAssertEqual(waits(fired, afterMatchOf: timeoutMs), [
            followPatrolMs * 2,
            followPatrolMs * 4,
            followPatrolMs * 8,
            followMaxIntervalMs,
            followMaxIntervalMs,
        ])
    }

    func testAnAnswerBringsTheWaitBackToTheBaseInterval() {
        let follower = following()
        let timeoutMs: Double = 20_000
        var asked = 0
        let (fired, _) = play(follower, 40, 230_000, timeoutMs) { _ in
            defer { asked += 1 }
            return asked == 0 ? .unanswered : .same
        }
        XCTAssertEqual(waits(fired, afterMatchOf: timeoutMs), [followPatrolMs * 2, followPatrolMs])
    }

    func testAMatchAskedForByHandPushesThePatrolBack() {
        let follower = following()
        XCTAssertEqual(drive(follower, 40, 30_000), [])
        // Another reason's match: 4 s of matching, the same song found
        // again at 34 s.
        XCTAssertEqual(drive(follower, 30_000, 34_000) { at($0, recognizing: true) }, [])
        XCTAssertEqual(drive(follower, 34_000, 34_000 + followPatrolMs) { at($0, answers: 1) }, [])
        XCTAssertEqual(follower.push(at(34_000 + followPatrolMs, answers: 1)), .patrol)
    }

    func testItDoesNotAskDuringSilenceWhenDisabledOrWithoutASong() {
        let quiet = following()
        XCTAssertEqual(drive(quiet, 40, 45_000), [])
        XCTAssertEqual(drive(quiet, 45_000, 48_000) { at($0, silence: true) }, [])

        let disabled = following()
        XCTAssertEqual(drive(disabled, 40, 300_000) { at($0, enabled: false) }, [])

        let nothing = SongFollower()
        XCTAssertEqual(nothing.push(at(0, trackId: nil)), .soundReturned)
        XCTAssertEqual(drive(nothing, 20, 300_000) { at($0, trackId: nil) }, [])
    }

    func testItDoesNotAskWhileAMatchIsUnderWay() {
        let busy = following()
        // A match that runs past the interval (the lyrics lookup is slow):
        // nothing is asked on top of it...
        XCTAssertEqual(drive(busy, 40, 120_000) { at($0, recognizing: true) }, [])
        // ...and the interval counts from its end (answered: the base).
        XCTAssertEqual(drive(busy, 120_000, 120_000 + followPatrolMs) { at($0, answers: 1) }, [])
        XCTAssertEqual(busy.push(at(120_000 + followPatrolMs, answers: 1)), .patrol)
    }

    func testASignOfAChangeIsStillActedOnBetweenPatrols() {
        let follower = following()
        let (fired, _) = play(follower, 40, 60_000, matchMs) { _ in .same }
        XCTAssertEqual(fired.count, 1) // the patrol at 45_020, answered at 49_020
        // 11 s after that answer the shift watch reports: no waiting for the
        // patrol.
        XCTAssertEqual(drive(follower, 60_000, 60_020) { at($0, answers: 1) }, [])
        XCTAssertEqual(follower.push(at(60_020, shiftCount: 1, answers: 1)), .shift)
    }

    // MARK: Swift: the patrol beside the app's retry rule

    func testWithTheRetryRuleUnansweredPatrolsStillBackOff() {
        // The phone's follower carries the retry rule. A patrol that ends
        // unanswered leaves the song confirmed (StageModel keeps the track
        // for a cue that asks about the song on stage), so the rule never
        // fires and the patrol doubles as without it.
        let follower = following(SongFollower(retryUnconfirmedAfterMs: unconfirmedRetryDelayMs))
        let timeoutMs: Double = 20_000
        let (fired, _) = play(follower, 40, 1_800_000, timeoutMs) { _ in .unanswered }
        XCTAssertTrue(fired.allSatisfy { $0.cue == .patrol })
        XCTAssertEqual(waits(fired, afterMatchOf: timeoutMs), [
            followPatrolMs * 2,
            followPatrolMs * 4,
            followPatrolMs * 8,
            followMaxIntervalMs,
            followMaxIntervalMs,
        ])
    }

    func testAfterTheRetryRuleFindsASongTheFirstPatrolComesOneIntervalLater() {
        // An unconfirmed room retried by the rule, then confirmed: the
        // first patrol comes one interval after the confirmation.
        let follower = SongFollower(retryUnconfirmedAfterMs: unconfirmedRetryDelayMs)
        XCTAssertEqual(follower.push(at(0, trackId: nil)), .soundReturned)
        XCTAssertEqual(
            drive(follower, 20, unconfirmedRetryDelayMs + stepMs) { at($0, trackId: nil) },
            [Fired(ms: unconfirmedRetryDelayMs, cue: .unconfirmedRetry)]
        )
        let confirmedMs = unconfirmedRetryDelayMs + stepMs
        XCTAssertEqual(drive(follower, confirmedMs, confirmedMs + followPatrolMs) { at($0, answers: 1) }, [])
        XCTAssertEqual(follower.push(at(confirmedMs + followPatrolMs, answers: 1)), .patrol)
    }
}

// Ports of src/recognition/__tests__/autoRecognition.test.ts, case for
// case with the Expo tests' own inputs (AutoRecognitionTests in
// RecognitionTests.swift checks the same rules with other inputs). The
// default trigger is the Expo rule set.
final class AutoRecognitionExpoTests: XCTestCase {
    private func input(
        _ nowMs: Double, silence: Bool = false, pastOutro: Bool = false,
        hasResult: Bool = false, recognizing: Bool = false, enabled: Bool = true
    ) -> AutoRecognitionInput {
        AutoRecognitionInput(
            nowMs: nowMs, silence: silence, pastOutro: pastOutro,
            hasResult: hasResult, recognizing: recognizing, enabled: enabled
        )
    }

    func testFiresOnTheFirstSoundWhenNothingIsRecognizedYet() {
        let t = AutoRecognitionTrigger()
        XCTAssertFalse(t.push(input(0, silence: true)))
        XCTAssertTrue(t.push(input(20)))
    }

    func testDoesNotFireAgainWhileRecognizingOrWhileTheResultStands() {
        let t = AutoRecognitionTrigger()
        XCTAssertTrue(t.push(input(0)))
        XCTAssertFalse(t.push(input(20, recognizing: true)))
        XCTAssertFalse(t.push(input(40, hasResult: true)))
    }

    func testRearmsAfterFourSecondsOfSilenceAndFiresWhenSoundReturns() {
        let t = AutoRecognitionTrigger()
        _ = t.push(input(0))
        _ = t.push(input(20, hasResult: true))
        var ms: Double = 40
        while ms < 3_900 {
            XCTAssertFalse(t.push(input(ms, silence: true, hasResult: true)))
            ms += 20
        }
        XCTAssertFalse(t.push(input(3_920, hasResult: true)))
        ms = 4_000
        while ms <= 8_100 {
            _ = t.push(input(ms, silence: true, hasResult: true))
            ms += 20
        }
        XCTAssertTrue(t.push(input(8_120, hasResult: true)))
    }

    func testFiresOnceOnTheOutroEdgeWhileSoundContinues() {
        let t = AutoRecognitionTrigger()
        _ = t.push(input(0))
        _ = t.push(input(20, hasResult: true))
        XCTAssertTrue(t.push(input(40, pastOutro: true, hasResult: true)))
        XCTAssertFalse(t.push(input(60, pastOutro: true, hasResult: true)))
    }

    func testNeverFiresWhenDisabledAndResetForgetsTheArming() {
        let t = AutoRecognitionTrigger()
        XCTAssertFalse(t.push(input(0, enabled: false)))
        XCTAssertFalse(t.push(input(20, enabled: false)))

        let u = AutoRecognitionTrigger()
        _ = u.push(input(0))
        _ = u.push(input(20, hasResult: true))
        u.reset()
        XCTAssertFalse(u.push(input(40, silence: true)))
        XCTAssertTrue(u.push(input(60)))
    }

    func testAfterAFailedAttemptItWaitsForTheNextSilenceToSoundEdgeNotATimer() {
        let t = AutoRecognitionTrigger()
        _ = t.push(input(0))
        var ms: Double = 20
        while ms < 25_000 {
            XCTAssertFalse(t.push(input(ms, recognizing: ms < 20_000)))
            ms += 20
        }
        _ = t.push(input(25_020, silence: true))
        XCTAssertTrue(t.push(input(25_040)))
    }
}

// Ports of src/app/__tests__/useTransientControls.test.tsx (design spec
// §10.2). The hook's fake timers become explicit times.
final class TransientControlsTests: XCTestCase {
    func testATapBringsTheControlsUpFromHiddenOrLeavingAndSendsShownOnesAway() {
        XCTAssertEqual(nextControlsPhase(.hidden, event: .tap, leaveMs: 320), .shown)
        XCTAssertEqual(nextControlsPhase(.leaving, event: .tap, leaveMs: 320), .shown)
        XCTAssertEqual(nextControlsPhase(.shown, event: .tap, leaveMs: 320), .leaving)
        XCTAssertEqual(nextControlsPhase(.shown, event: .tap, leaveMs: 0), .hidden)
    }

    func testTheTimeoutOnlySendsShownControlsAway() {
        XCTAssertEqual(nextControlsPhase(.shown, event: .timeout, leaveMs: 320), .leaving)
        XCTAssertEqual(nextControlsPhase(.shown, event: .timeout, leaveMs: 0), .hidden)
        XCTAssertEqual(nextControlsPhase(.hidden, event: .timeout, leaveMs: 320), .hidden)
        XCTAssertEqual(nextControlsPhase(.leaving, event: .timeout, leaveMs: 320), .leaving)
    }

    func testConstantsAreTheExpoValues() {
        XCTAssertEqual(controlsHoldMs, 5_000)
        XCTAssertEqual(controlsLeaveMs, 320)
        XCTAssertEqual(controlsEnterMs, 180)
    }

    func testStartsHiddenAndStaysHiddenUntilATap() {
        var controls = TransientControls()
        XCTAssertEqual(controls.phase, .hidden)
        XCTAssertNil(controls.deadlineMs)
        controls.advance(nowMs: 60_000)
        XCTAssertEqual(controls.phase, .hidden)
    }

    func testATapShowsTheControlsAndTheyLeaveByThemselvesAfterTheHoldTime() {
        var controls = TransientControls()
        controls.toggle(nowMs: 1_000)
        XCTAssertEqual(controls.phase, .shown)
        XCTAssertEqual(controls.deadlineMs, 1_000 + controlsHoldMs)

        controls.advance(nowMs: 1_000 + controlsHoldMs - 1)
        XCTAssertEqual(controls.phase, .shown)
        controls.advance(nowMs: 1_000 + controlsHoldMs)
        XCTAssertEqual(controls.phase, .leaving)
        controls.advance(nowMs: 1_000 + controlsHoldMs + controlsLeaveMs)
        XCTAssertEqual(controls.phase, .hidden)
        XCTAssertNil(controls.deadlineMs)
    }

    func testWithoutALeaveTimeTheyAreGoneAtOnce() {
        var controls = TransientControls(leaveMs: 0)
        controls.toggle(nowMs: 0)
        controls.advance(nowMs: controlsHoldMs)
        XCTAssertEqual(controls.phase, .hidden)
    }

    func testASecondTapSendsThemAwayWithoutWaiting() {
        var controls = TransientControls(leaveMs: 0)
        controls.toggle(nowMs: 0)
        controls.toggle(nowMs: 1_000)
        XCTAssertEqual(controls.phase, .hidden)
    }

    func testATapWhileTheyAreLeavingBringsThemBackForAFullHoldTime() {
        var controls = TransientControls()
        controls.toggle(nowMs: 0)
        controls.advance(nowMs: controlsHoldMs)
        XCTAssertEqual(controls.phase, .leaving)

        controls.toggle(nowMs: controlsHoldMs + 100)
        XCTAssertEqual(controls.phase, .shown)
        controls.advance(nowMs: controlsHoldMs + 100 + controlsHoldMs - 1)
        XCTAssertEqual(controls.phase, .shown)
    }

    func testATouchOnAControlStartsTheHoldTimeOver() {
        var controls = TransientControls(leaveMs: 0)
        controls.toggle(nowMs: 0)
        controls.keep(nowMs: controlsHoldMs - 500)
        controls.advance(nowMs: 2 * controlsHoldMs - 1_000)
        XCTAssertEqual(controls.phase, .shown)
        controls.advance(nowMs: 2 * controlsHoldMs - 500)
        XCTAssertEqual(controls.phase, .hidden)
    }

    func testPinnedControlsDoNotTimeOutAndUnpinnedTheHoldTimeStartsOver() {
        var controls = TransientControls(leaveMs: 0)
        controls.toggle(nowMs: 0)
        controls.setPinned(true, nowMs: 100)
        controls.advance(nowMs: 60_100)
        XCTAssertEqual(controls.phase, .shown)

        controls.setPinned(false, nowMs: 60_100)
        controls.advance(nowMs: 60_100 + controlsHoldMs - 1)
        XCTAssertEqual(controls.phase, .shown)
        controls.advance(nowMs: 60_100 + controlsHoldMs)
        XCTAssertEqual(controls.phase, .hidden)
    }

    func testACustomHoldTimeIsRespected() {
        var controls = TransientControls(holdMs: 200, leaveMs: 0)
        controls.toggle(nowMs: 0)
        controls.advance(nowMs: 199)
        XCTAssertEqual(controls.phase, .shown)
        controls.advance(nowMs: 200)
        XCTAssertEqual(controls.phase, .hidden)
    }

    func testALongStallRunsEveryDeadlineItSleptThrough() {
        // The app was suspended past both the hold and the fade: one
        // advance lands on hidden.
        var controls = TransientControls()
        controls.toggle(nowMs: 0)
        controls.advance(nowMs: 3_600_000)
        XCTAssertEqual(controls.phase, .hidden)
    }
}
