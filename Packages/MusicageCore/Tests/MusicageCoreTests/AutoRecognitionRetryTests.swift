import XCTest
@testable import MusicageCore

// The button-less rule on top of the Expo trigger: while the room is
// unconfirmed (no result, or the song has run past its outro) and sound
// is playing, the trigger retries on its own after a wait. The Expo rule
// set itself (AutoRecognitionTests in RecognitionTests.swift) is the
// default and must not change.
final class AutoRecognitionRetryTests: XCTestCase {
    private func input(
        now: Double, silence: Bool = false, outro: Bool = false,
        hasResult: Bool = false, recognizing: Bool = false, enabled: Bool = true
    ) -> AutoRecognitionInput {
        AutoRecognitionInput(
            nowMs: now, silence: silence, pastOutro: outro,
            hasResult: hasResult, recognizing: recognizing, enabled: enabled
        )
    }

    /// The Expo rule: after a failed attempt, continuous sound alone
    /// never starts another one.
    func testDefaultTriggerDoesNotRetryAfterAFailure() {
        let trigger = AutoRecognitionTrigger()
        XCTAssertTrue(trigger.push(input(now: 0)))
        XCTAssertFalse(trigger.push(input(now: 100, recognizing: true)))
        XCTAssertFalse(trigger.push(input(now: 20_100)))
        XCTAssertFalse(trigger.push(input(now: 30_000)))
        XCTAssertFalse(trigger.push(input(now: 120_000)))
    }

    func testRetriesAfterTheWaitWhileNothingIsConfirmed() {
        let trigger = AutoRecognitionTrigger(retryUnconfirmedAfterMs: 5_000)
        XCTAssertTrue(trigger.push(input(now: 0)))
        XCTAssertFalse(trigger.push(input(now: 100, recognizing: true)))
        // The attempt ends at 20.1 s without a result: the wait starts.
        XCTAssertFalse(trigger.push(input(now: 20_100)))
        XCTAssertFalse(trigger.push(input(now: 25_000)))
        XCTAssertTrue(trigger.push(input(now: 25_100)))
    }

    /// An attempt that could not even start never reads as
    /// `recognizing`; the fire itself must hold the next one back.
    func testAFireThatNeverBecomesAnAttemptStillWaits() {
        let trigger = AutoRecognitionTrigger(retryUnconfirmedAfterMs: 5_000)
        XCTAssertTrue(trigger.push(input(now: 0)))
        XCTAssertFalse(trigger.push(input(now: 50)))
        XCTAssertFalse(trigger.push(input(now: 4_999)))
        XCTAssertTrue(trigger.push(input(now: 5_000)))
        XCTAssertFalse(trigger.push(input(now: 5_050)))
    }

    /// Sound was already playing when the trigger became enabled (the
    /// mic came up late): there is no silence-to-sound edge left to wait
    /// for, and it must still start.
    func testStartsWhenEnabledLateWithSoundAlreadyPlaying() {
        let trigger = AutoRecognitionTrigger(retryUnconfirmedAfterMs: 5_000)
        XCTAssertFalse(trigger.push(input(now: 0, enabled: false)))
        XCTAssertFalse(trigger.push(input(now: 50, enabled: false)))
        XCTAssertTrue(trigger.push(input(now: 100)))
    }

    func testNoRetryInSilence() {
        let trigger = AutoRecognitionTrigger(retryUnconfirmedAfterMs: 5_000)
        XCTAssertFalse(trigger.push(input(now: 0, silence: true)))
        XCTAssertFalse(trigger.push(input(now: 10_000, silence: true)))
        XCTAssertFalse(trigger.push(input(now: 60_000, silence: true)))
    }

    func testNoRetryWhileASongIsConfirmedAndRunning() {
        let trigger = AutoRecognitionTrigger(retryUnconfirmedAfterMs: 5_000)
        // The first audible frame fires, as in the Expo rule set.
        XCTAssertTrue(trigger.push(input(now: 0, hasResult: true)))
        XCTAssertFalse(trigger.push(input(now: 100, hasResult: true, recognizing: true)))
        XCTAssertFalse(trigger.push(input(now: 2_000, hasResult: true)))
        XCTAssertFalse(trigger.push(input(now: 10_000, hasResult: true)))
        XCTAssertFalse(trigger.push(input(now: 60_000, hasResult: true)))
    }

    func testRetriesWhileTheSongIsPastItsOutro() {
        let trigger = AutoRecognitionTrigger(retryUnconfirmedAfterMs: 5_000)
        XCTAssertTrue(trigger.push(input(now: 0, hasResult: true)))
        XCTAssertFalse(trigger.push(input(now: 100, hasResult: true, recognizing: true)))
        XCTAssertFalse(trigger.push(input(now: 2_000, hasResult: true)))
        // The outro edge is the Expo trigger.
        XCTAssertTrue(trigger.push(input(now: 10_000, outro: true, hasResult: true)))
        XCTAssertFalse(trigger.push(input(now: 10_050, outro: true, hasResult: true, recognizing: true)))
        // That attempt ends at 12 s with the old song still on stage.
        XCTAssertFalse(trigger.push(input(now: 12_000, outro: true, hasResult: true)))
        XCTAssertFalse(trigger.push(input(now: 16_999, outro: true, hasResult: true)))
        XCTAssertTrue(trigger.push(input(now: 17_000, outro: true, hasResult: true)))
    }

    func testNeverFiresWhileAnAttemptIsRunningOrDisabled() {
        let trigger = AutoRecognitionTrigger(retryUnconfirmedAfterMs: 5_000)
        XCTAssertFalse(trigger.push(input(now: 0, recognizing: true)))
        XCTAssertFalse(trigger.push(input(now: 60_000, recognizing: true)))
        let disabled = AutoRecognitionTrigger(retryUnconfirmedAfterMs: 5_000)
        XCTAssertFalse(disabled.push(input(now: 0, enabled: false)))
        XCTAssertFalse(disabled.push(input(now: 60_000, enabled: false)))
    }

    func testResetForgetsTheWait() {
        let trigger = AutoRecognitionTrigger(retryUnconfirmedAfterMs: 5_000)
        XCTAssertTrue(trigger.push(input(now: 0)))
        trigger.reset()
        XCTAssertTrue(trigger.push(input(now: 10)))
    }

    func testTheAppsDelayIsFiveSeconds() {
        XCTAssertEqual(unconfirmedRetryDelayMs, 5_000)
    }
}

// The watch's rule: an open app that is not hearing starts listening, and
// waits after a session that ended on its own.
final class AutoListenWaitTests: XCTestCase {
    func testAnOpenAppThatIsNotHearingStartsAtOnce() {
        XCTAssertEqual(autoListenWaitMs(active: true, hearing: false, lastEndedAtMs: nil, nowMs: 1_000), 0)
    }

    func testNothingStartsOffScreen() {
        XCTAssertNil(autoListenWaitMs(active: false, hearing: false, lastEndedAtMs: nil, nowMs: 1_000))
        XCTAssertNil(autoListenWaitMs(active: false, hearing: false, lastEndedAtMs: 0, nowMs: 60_000))
    }

    func testNothingStartsWhileAlreadyHearing() {
        XCTAssertNil(autoListenWaitMs(active: true, hearing: true, lastEndedAtMs: nil, nowMs: 1_000))
        XCTAssertNil(autoListenWaitMs(active: true, hearing: true, lastEndedAtMs: 0, nowMs: 60_000))
    }

    func testWaitsOutTheRestOfTheDelayAfterASessionEnded() {
        XCTAssertEqual(autoListenWaitMs(active: true, hearing: false, lastEndedAtMs: 10_000, nowMs: 10_000), 5_000)
        XCTAssertEqual(autoListenWaitMs(active: true, hearing: false, lastEndedAtMs: 10_000, nowMs: 13_500), 1_500)
        XCTAssertEqual(autoListenWaitMs(active: true, hearing: false, lastEndedAtMs: 10_000, nowMs: 15_000), 0)
    }

    func testALongGapNeverGivesANegativeWait() {
        XCTAssertEqual(autoListenWaitMs(active: true, hearing: false, lastEndedAtMs: 10_000, nowMs: 900_000), 0)
    }

    func testTheDelayCanBeSet() {
        XCTAssertEqual(
            autoListenWaitMs(active: true, hearing: false, lastEndedAtMs: 0, nowMs: 500, retryAfterMs: 2_000),
            1_500
        )
    }
}
