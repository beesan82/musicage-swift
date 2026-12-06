import Foundation
import XCTest
@testable import MusicageCore

// The complication's snapshot, its store, the rule for when the app
// writes, and the timeline built from it. Invented text and invented
// track values only.
final class ComplicationSnapshotTests: XCTestCase {
    private let trackA = Track(trackId: "track-a", title: "かりのきょく", artist: "かりのひと")
    private let trackB = Track(trackId: "track-b", title: "べつのきょく", artist: "べつのひと")
    private let lines = [
        LyricLine(startMs: 1_000, text: "いちぎょうめ"),
        LyricLine(startMs: 5_000, text: "にぎょうめ"),
        LyricLine(startMs: 9_000, text: ""),
        LyricLine(startMs: 13_000, text: "さんぎょうめ"),
        LyricLine(startMs: 70_000, text: "よんぎょうめ"),
    ]
    /// An arbitrary wall-clock moment; only differences matter.
    private let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func at(_ seconds: Double) -> Date {
        t0.addingTimeInterval(seconds)
    }

    private func following(positionMs: Double, savedAt: Date? = nil) -> ComplicationSnapshot {
        ComplicationSnapshot(
            state: .following, title: "かりのきょく", artist: "かりのひと",
            lines: lines.map { ComplicationSnapshot.Line(startMs: $0.startMs, text: $0.text) },
            positionMs: positionMs, savedAt: savedAt ?? t0
        )
    }

    private func unsynced(title: String = "かりのきょく", savedAt: Date? = nil) -> ComplicationSnapshot {
        ComplicationSnapshot(
            state: .unsynced, title: title, artist: "かりのひと",
            lines: [], positionMs: 30_000, savedAt: savedAt ?? t0
        )
    }

    private func line(_ text: String) -> ComplicationContent {
        .line(title: "かりのきょく", text: text)
    }

    // MARK: - The snapshot of a session

    func testNoSongIsIdle() {
        let session = LyricFollowSession()
        XCTAssertEqual(session.complicationSnapshot(nowMs: 1_000, savedAt: t0), .idle(savedAt: t0))
    }

    func testAHeldSongWithoutLinesIsUnsyncedWithItsTitle() {
        let session = LyricFollowSession()
        session.observe(track: trackA, offsetMs: 6_000, observedAtMs: 100_000)

        // The lookup has not landed.
        let waiting = session.complicationSnapshot(nowMs: 101_000, savedAt: t0)
        XCTAssertEqual(waiting.state, .unsynced)
        XCTAssertEqual(waiting.title, "かりのきょく")
        XCTAssertEqual(waiting.artist, "かりのひと")
        XCTAssertEqual(waiting.lines, [])
        XCTAssertEqual(waiting.positionMs, 7_000)

        // Plain lyrics: still no line to follow, and the text is not shared.
        session.setPlainText("いちぎょうめ\nにぎょうめ", forTrackId: "track-a")
        let plain = session.complicationSnapshot(nowMs: 101_000, savedAt: t0)
        XCTAssertEqual(plain.state, .unsynced)
        XCTAssertEqual(plain.lines, [])
    }

    func testAFollowedSongCarriesItsLinesAndThePositionNow() {
        let session = LyricFollowSession()
        session.observe(track: trackA, offsetMs: 2_000, observedAtMs: 100_000)
        session.setLines(lines, forTrackId: "track-a")

        let snapshot = session.complicationSnapshot(nowMs: 103_500, savedAt: t0)

        XCTAssertEqual(snapshot, following(positionMs: 5_500))
    }

    func testAFollowedSongPastItsOutroIsIdle() {
        let session = LyricFollowSession()
        session.observe(track: trackA, offsetMs: 70_000, observedAtMs: 100_000)
        session.setLines(lines, forTrackId: "track-a")

        XCTAssertEqual(session.complicationSnapshot(nowMs: 100_000 + outroMs, savedAt: t0).state, .following)
        XCTAssertEqual(session.complicationSnapshot(nowMs: 100_000 + outroMs + 1, savedAt: t0), .idle(savedAt: t0))
    }

    // MARK: - Times

    func testPositionAndDateAreTwoReadingsOfTheSameFixedPoint() {
        let snapshot = following(positionMs: 5_500)
        XCTAssertEqual(snapshot.positionMs(at: at(4)), 9_500)
        XCTAssertEqual(snapshot.positionMs(at: at(-2)), 3_500)
        XCTAssertEqual(snapshot.date(ofPositionMs: 13_000), at(7.5))
    }

    func testEndsAt() {
        // Last line at 70 s, saved at 5.5 s: 64.5 s to it, then the outro.
        XCTAssertEqual(following(positionMs: 5_500).endsAt, at(64.5 + outroMs / 1_000))
        XCTAssertEqual(unsynced().endsAt, at(complicationUnsyncedHoldMs / 1_000))
        XCTAssertNil(ComplicationSnapshot.idle(savedAt: t0).endsAt)
        XCTAssertTrue(ComplicationSnapshot.idle(savedAt: t0).hasEnded(at: t0))
        XCTAssertFalse(unsynced().hasEnded(at: at(299)))
        XCTAssertTrue(unsynced().hasEnded(at: at(300)))
    }

    // MARK: - The store

    private func throwawayDefaults() -> (UserDefaults, String) {
        let name = "musicage.tests.complication.\(UUID().uuidString)"
        return (UserDefaults(suiteName: name)!, name)
    }

    func testTheStoreReturnsWhatWasWritten() {
        let (defaults, name) = throwawayDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let store = ComplicationSnapshotStore(defaults: defaults)

        XCTAssertNil(store.read())

        let snapshot = following(positionMs: 5_500)
        XCTAssertTrue(store.write(snapshot))
        XCTAssertEqual(store.read(), snapshot)

        // A second store on the same suite (the other process) reads it.
        XCTAssertEqual(ComplicationSnapshotStore(defaults: defaults).read(), snapshot)

        XCTAssertTrue(store.write(.idle(savedAt: at(90))))
        XCTAssertEqual(store.read(), .idle(savedAt: at(90)))

        store.clear()
        XCTAssertNil(store.read())
    }

    func testUnreadableDataReadsAsNothing() {
        let (defaults, name) = throwawayDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(Data("こわれたデータ".utf8), forKey: complicationSnapshotKey)

        XCTAssertNil(ComplicationSnapshotStore(defaults: defaults).read())
    }

    // MARK: - When the app writes

    func testNothingStoredOnlyASongIsWritten() {
        XCTAssertFalse(ComplicationSnapshot.idle(savedAt: t0).needsWrite(over: nil))
        XCTAssertTrue(unsynced().needsWrite(over: nil))
        XCTAssertTrue(following(positionMs: 5_500).needsWrite(over: nil))
    }

    func testANewSongIsWritten() {
        let other = ComplicationSnapshot(
            state: .unsynced, title: "べつのきょく", artist: "べつのひと",
            lines: [], positionMs: 500, savedAt: at(30)
        )
        XCTAssertTrue(other.needsWrite(over: following(positionMs: 5_500)))
        XCTAssertTrue(other.needsWrite(over: unsynced()))
    }

    func testLyricsLandingIsWritten() {
        // Title only while the lookup was out, lines one second later.
        XCTAssertTrue(following(positionMs: 31_000, savedAt: at(1)).needsWrite(over: unsynced()))
    }

    /// The rule the brief names: a line going by writes nothing. The
    /// anchor has not moved, so a snapshot taken later is exactly what
    /// the stored one predicts.
    func testTimePassingAloneIsNotWritten() {
        let stored = following(positionMs: 2_000)
        for seconds in [0.25, 3.5, 11.0, 60.0] {
            let later = following(positionMs: 2_000 + seconds * 1_000, savedAt: at(seconds))
            XCTAssertFalse(later.needsWrite(over: stored), "after \(seconds) s")
        }
    }

    func testAReanchorIsWrittenAndASmallDisagreementIsNot() {
        let stored = following(positionMs: 2_000)
        // 3 s later the stored one predicts 5.0 s.
        XCTAssertTrue(following(positionMs: 6_000, savedAt: at(3)).needsWrite(over: stored))
        XCTAssertTrue(following(positionMs: 4_000, savedAt: at(3)).needsWrite(over: stored))
        XCTAssertTrue(following(positionMs: 5_000 + complicationDriftToleranceMs, savedAt: at(3)).needsWrite(over: stored))
        XCTAssertFalse(following(positionMs: 5_300, savedAt: at(3)).needsWrite(over: stored))
        // Every re-anchor of the follower is over the tolerance.
        XCTAssertLessThan(complicationDriftToleranceMs, lyricReanchorThresholdMs)
    }

    func testDifferentLinesForTheSameSongAreWritten() {
        var next = following(positionMs: 5_000, savedAt: at(3))
        next.lines[1].text = "あたらしいぎょう"
        XCTAssertTrue(next.needsWrite(over: following(positionMs: 2_000)))
    }

    func testTheSameTitleAgainIsNotWrittenUntilTheHoldHasRunOut() {
        // The lookup came back with nothing to follow, a second later.
        XCTAssertFalse(unsynced(savedAt: at(1)).needsWrite(over: unsynced()))
        XCTAssertFalse(unsynced(savedAt: at(299)).needsWrite(over: unsynced()))
        // The title has left the face; the song was heard again.
        XCTAssertTrue(unsynced(savedAt: at(300)).needsWrite(over: unsynced()))
    }

    func testIdleIsWrittenOnceAfterASong() {
        let idle = ComplicationSnapshot.idle(savedAt: at(90))
        XCTAssertTrue(idle.needsWrite(over: following(positionMs: 5_500)))
        XCTAssertTrue(idle.needsWrite(over: unsynced()))
        XCTAssertFalse(idle.needsWrite(over: .idle(savedAt: t0)))
    }

    func testASongAfterIdleOrAfterTheEndIsWritten() {
        XCTAssertTrue(following(positionMs: 2_000, savedAt: at(5)).needsWrite(over: .idle(savedAt: t0)))
        // The same song, started again after the stored one's end, at the
        // very position the stored one would predict: the face is on the
        // launcher by then, so it is written all the same.
        let stored = following(positionMs: 60_000)
        let again = following(positionMs: 60_000 + 40_000, savedAt: at(40))
        XCTAssertTrue(stored.hasEnded(at: at(40)))
        XCTAssertTrue(again.needsWrite(over: stored))
    }

    // MARK: - The timeline

    func testNoSnapshotIsOneLauncherEntry() {
        let plan = complicationPlan(snapshot: nil, now: t0)
        XCTAssertEqual(plan.entries, [ComplicationPlanEntry(date: t0, content: .launcher)])
        XCTAssertNil(plan.reloadAt)
    }

    func testIdleIsOneLauncherEntry() {
        let plan = complicationPlan(snapshot: .idle(savedAt: t0), now: at(10))
        XCTAssertEqual(plan.entries, [ComplicationPlanEntry(date: at(10), content: .launcher)])
        XCTAssertNil(plan.reloadAt)
    }

    /// Entry date = saved time + (line start − saved position).
    func testAFollowedSongGetsOneEntryPerSungLine() {
        // Saved at 2.0 s into the song; the timeline is asked 0.5 s later.
        let plan = complicationPlan(snapshot: following(positionMs: 2_000), now: at(0.5))

        XCTAssertEqual(plan.entries, [
            ComplicationPlanEntry(date: at(0.5), content: line("いちぎょうめ")),
            ComplicationPlanEntry(date: at(3), content: line("にぎょうめ")),
            // The empty line at 9 s (a break) gets no entry.
            ComplicationPlanEntry(date: at(11), content: line("さんぎょうめ")),
            ComplicationPlanEntry(date: at(68), content: line("よんぎょうめ")),
            // After the last line's outro the launcher comes back.
            ComplicationPlanEntry(date: at(68 + outroMs / 1_000), content: .launcher),
        ])
        XCTAssertNil(plan.reloadAt)
    }

    func testBeforeTheFirstLineTheTitleStandsAlone() {
        let plan = complicationPlan(snapshot: following(positionMs: 200), now: t0)

        XCTAssertEqual(plan.entries.first, ComplicationPlanEntry(
            date: t0, content: .title(title: "かりのきょく", artist: "かりのひと")
        ))
        XCTAssertEqual(plan.entries[1], ComplicationPlanEntry(date: at(0.8), content: line("いちぎょうめ")))
    }

    /// A timeline asked for late (a reload by the system, long after the
    /// save) starts on the line the song has reached.
    func testATimelineAskedLaterStartsOnTheLineTheSongIsAt() {
        let plan = complicationPlan(snapshot: following(positionMs: 2_000), now: at(12))

        XCTAssertEqual(plan.entries, [
            ComplicationPlanEntry(date: at(12), content: line("さんぎょうめ")),
            ComplicationPlanEntry(date: at(68), content: line("よんぎょうめ")),
            ComplicationPlanEntry(date: at(68 + outroMs / 1_000), content: .launcher),
        ])
    }

    func testDuringABreakTheLastSungLineStays() {
        // 10 s into the song: inside the empty line that starts at 9 s.
        let plan = complicationPlan(snapshot: following(positionMs: 10_000), now: t0)
        XCTAssertEqual(plan.entries.first, ComplicationPlanEntry(date: t0, content: line("にぎょうめ")))
        XCTAssertEqual(plan.entries[1], ComplicationPlanEntry(date: at(3), content: line("さんぎょうめ")))
    }

    func testASnapshotPastTheSongsEndIsTheLauncher() {
        let snapshot = following(positionMs: 2_000)
        let end = 68 + outroMs / 1_000

        XCTAssertEqual(complicationPlan(snapshot: snapshot, now: at(end - 1)).entries.first?.content, line("よんぎょうめ"))

        for seconds in [end, end + 1, 86_400] {
            let plan = complicationPlan(snapshot: snapshot, now: at(seconds))
            XCTAssertEqual(plan.entries, [ComplicationPlanEntry(date: at(seconds), content: .launcher)])
            XCTAssertNil(plan.reloadAt)
        }
    }

    func testAnUnsyncedSongShowsItsTitleUntilTheHoldRunsOut() {
        let plan = complicationPlan(snapshot: unsynced(), now: at(2))

        XCTAssertEqual(plan.entries, [
            ComplicationPlanEntry(date: at(2), content: .title(title: "かりのきょく", artist: "かりのひと")),
            ComplicationPlanEntry(date: at(complicationUnsyncedHoldMs / 1_000), content: .launcher),
        ])
        XCTAssertNil(plan.reloadAt)

        let late = complicationPlan(snapshot: unsynced(), now: at(301))
        XCTAssertEqual(late.entries, [ComplicationPlanEntry(date: at(301), content: .launcher)])
    }

    func testASongWithoutATitleHasNothingToShowAlone() {
        let plan = complicationPlan(snapshot: unsynced(title: ""), now: t0)
        XCTAssertEqual(plan.entries, [ComplicationPlanEntry(date: t0, content: .launcher)])
    }

    /// 200 lines, 2 s apart, each with its own text.
    private func longSong(positionMs: Double) -> ComplicationSnapshot {
        ComplicationSnapshot(
            state: .following, title: "かりのきょく", artist: "かりのひと",
            lines: (0..<200).map {
                ComplicationSnapshot.Line(startMs: Double($0) * 2_000, text: "ぎょう\($0)")
            },
            positionMs: positionMs, savedAt: t0
        )
    }

    func testTheEntryCountIsCappedAndTheNextTimelineCarriesOn() {
        let snapshot = longSong(positionMs: 500)
        let plan = complicationPlan(snapshot: snapshot, now: t0)

        // 59 line entries; the 60th place is kept for a closing entry,
        // which a cut-short timeline does not have.
        XCTAssertEqual(plan.entries.count, complicationMaxEntries - 1)
        XCTAssertEqual(plan.entries.first?.content, line("ぎょう0"))
        XCTAssertEqual(plan.entries.last, ComplicationPlanEntry(date: at(115.5), content: line("ぎょう58")))
        XCTAssertFalse(plan.entries.contains { $0.content == .launcher })
        XCTAssertEqual(plan.reloadAt, at(115.5))

        // Asked again at that moment, from the same snapshot.
        let next = complicationPlan(snapshot: snapshot, now: at(115.5))
        XCTAssertEqual(next.entries.first, ComplicationPlanEntry(date: at(115.5), content: line("ぎょう58")))
        XCTAssertEqual(next.entries[1], ComplicationPlanEntry(date: at(117.5), content: line("ぎょう59")))
    }

    func testEntriesAreStrictlyInDateOrder() {
        let plan = complicationPlan(snapshot: longSong(positionMs: 500), now: t0)
        for (earlier, later) in zip(plan.entries, plan.entries.dropFirst()) {
            XCTAssertLessThan(earlier.date, later.date)
        }
    }

    func testNoEntryIsDatedPastTheHorizon() {
        // Lines one minute apart: the 15-minute horizon comes first.
        let snapshot = ComplicationSnapshot(
            state: .following, title: "かりのきょく", artist: "かりのひと",
            lines: (0..<40).map {
                ComplicationSnapshot.Line(startMs: Double($0) * 60_000, text: "ぎょう\($0)")
            },
            positionMs: 1_000, savedAt: t0
        )
        let plan = complicationPlan(snapshot: snapshot, now: t0)

        // Now, then the lines at 1…15 minutes (59 s, 119 s, … 899 s away).
        XCTAssertEqual(plan.entries.count, 16)
        XCTAssertEqual(plan.entries.last, ComplicationPlanEntry(date: at(899), content: line("ぎょう15")))
        XCTAssertEqual(plan.reloadAt, at(complicationHorizonMs / 1_000))
    }

    func testAShortSongEndsWithTheLauncherAndNeverReloads() {
        let plan = complicationPlan(snapshot: following(positionMs: 2_000), now: t0)
        XCTAssertEqual(plan.entries.last?.content, .launcher)
        XCTAssertNil(plan.reloadAt)
    }

    func testARepeatedLineGetsNoEntryOfItsOwn() {
        let snapshot = ComplicationSnapshot(
            state: .following, title: "かりのきょく", artist: "かりのひと",
            lines: [
                ComplicationSnapshot.Line(startMs: 1_000, text: "くりかえし"),
                ComplicationSnapshot.Line(startMs: 4_000, text: "くりかえし"),
                ComplicationSnapshot.Line(startMs: 7_000, text: "つぎのぎょう"),
            ],
            positionMs: 2_000, savedAt: t0
        )
        let plan = complicationPlan(snapshot: snapshot, now: t0)

        XCTAssertEqual(plan.entries, [
            ComplicationPlanEntry(date: t0, content: line("くりかえし")),
            ComplicationPlanEntry(date: at(5), content: line("つぎのぎょう")),
            ComplicationPlanEntry(date: at(5 + outroMs / 1_000), content: .launcher),
        ])
    }

    func testATinyCapStillMovesForward() {
        let plan = complicationPlan(snapshot: longSong(positionMs: 500), now: t0, maxEntries: 1)
        XCTAssertEqual(plan.entries.count, 2)
        XCTAssertEqual(plan.reloadAt, at(1.5))
        XCTAssertGreaterThan(plan.reloadAt!, t0)
    }
}
