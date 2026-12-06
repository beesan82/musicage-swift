import Foundation
import XCTest
@testable import MusicageCore

// Mirrors the Expo recognition suites (lrc / lrclibClient / lyricsCache /
// resolveLyrics / lineScheduler / autoRecognition / useEarRecognition) on
// invented text only — no real song titles or lyrics anywhere.
final class LrcTests: XCTestCase {
    func testParseTagsFractionsAndMultiTagLines() {
        let lines = parseLrc("""
        [ti:てすと]
        [00:01.00]いちぎょうめ
        [00:05.5][00:07.25]くりかえし
        [01:00]ふんの ぎょう
        [00:03.123]あいだの ぎょう
        """)
        XCTAssertEqual(lines.map(\.startMs), [1_000, 3_123, 5_500, 7_250, 60_000])
        XCTAssertEqual(lines[0].text, "いちぎょうめ")
        XCTAssertEqual(lines[2].text, "くりかえし")
        XCTAssertEqual(lines[3].text, "くりかえし")
    }

    func testInvalidTimestampsAreDropped() {
        let lines = parseLrc("[00:75.00]だめな ぎょう\n[00:10.00]よい ぎょう")
        XCTAssertEqual(lines.count, 1)
        XCTAssertEqual(lines[0].startMs, 10_000)
    }

    func testActiveIndex() {
        let lines = parseLrc("[00:01.00]あ\n[00:05.00]い\n[00:09.00]う")
        XCTAssertEqual(activeLyricIndex(lines: lines, positionMs: 0), -1)
        XCTAssertEqual(activeLyricIndex(lines: lines, positionMs: 1_000), 0)
        XCTAssertEqual(activeLyricIndex(lines: lines, positionMs: 8_999), 1)
        XCTAssertEqual(activeLyricIndex(lines: lines, positionMs: 90_000), 2)
    }
}

final class LyricClockAndSchedulerTests: XCTestCase {
    func testAnchorMath() {
        let anchor = LyricAnchor(offsetMs: 30_000, anchoredAtMonotonicMs: 100_000)
        XCTAssertEqual(songPositionMs(anchor: anchor, nowMonotonicMs: 100_000), 30_000)
        XCTAssertEqual(songPositionMs(anchor: anchor, nowMonotonicMs: 105_500), 35_500)
    }

    private let lines = [
        LyricLine(startMs: 0, text: "あ"),
        LyricLine(startMs: 10_000, text: "い"),
        LyricLine(startMs: 20_000, text: "う"),
    ]

    func testForwardSwitchWithinAlignWindowWaitsForTheBeat() {
        let beat = BeatState(bpm: 120, confidence: 0.9, nextBeatAtMs: 1_050)
        let previous = ScheduledLine(index: 0, startedAtMs: 0, isEmpty: false)
        let next = scheduleLine(lines: lines, positionMs: 10_000, beat: beat, nowMonotonicMs: 1_000, previous: previous)
        XCTAssertEqual(next.index, 0)
    }

    func testForwardSwitchWithinLandingWindowAnnotatesTheBeatHead() {
        let beat = BeatState(bpm: 120, confidence: 0.9, nextBeatAtMs: 1_200)
        let previous = ScheduledLine(index: 0, startedAtMs: 0, isEmpty: false)
        let next = scheduleLine(lines: lines, positionMs: 10_000, beat: beat, nowMonotonicMs: 1_000, previous: previous)
        XCTAssertEqual(next.index, 1)
        XCTAssertEqual(next.landsAtMs, 1_200)
    }

    func testLowConfidenceSwitchesAtOnce() {
        let beat = BeatState(bpm: 120, confidence: 0.4, nextBeatAtMs: 1_050)
        let previous = ScheduledLine(index: 0, startedAtMs: 0, isEmpty: false)
        let next = scheduleLine(lines: lines, positionMs: 10_000, beat: beat, nowMonotonicMs: 1_000, previous: previous)
        XCTAssertEqual(next.index, 1)
        XCTAssertNil(next.landsAtMs)
    }

    func testRewindLandsImmediately() {
        let beat = BeatState(bpm: 120, confidence: 0.9, nextBeatAtMs: 1_050)
        let previous = ScheduledLine(index: 2, startedAtMs: 0, isEmpty: false)
        let next = scheduleLine(lines: lines, positionMs: 0, beat: beat, nowMonotonicMs: 1_000, previous: previous)
        XCTAssertEqual(next.index, 0)
        XCTAssertNil(next.landsAtMs)
    }

    func testOutro() {
        XCTAssertFalse(isPastOutro(lines: lines, positionMs: 35_000))
        XCTAssertTrue(isPastOutro(lines: lines, positionMs: 35_001))
        XCTAssertFalse(isPastOutro(lines: [], positionMs: 999_999))
    }
}

final class LyricsCacheTests: XCTestCase {
    func testUnknownRecordAndNoneAreDistinct() {
        let cache = LyricsCache()
        XCTAssertFalse(cache.get("a").known)
        cache.set("a", record: nil)
        let got = cache.get("a")
        XCTAssertTrue(got.known)
        XCTAssertNil(got.record)
        let record = LrclibLyricsRecord(instrumental: true)
        cache.set("b", record: record)
        XCTAssertEqual(cache.get("b").record, record)
        XCTAssertFalse(cache.get("").known)
    }

    func testLruEviction() {
        let cache = LyricsCache(limit: 2)
        cache.set("a", record: nil)
        cache.set("b", record: nil)
        _ = cache.get("a")
        cache.set("c", record: nil)
        XCTAssertTrue(cache.get("a").known)
        XCTAssertFalse(cache.get("b").known)
        XCTAssertTrue(cache.get("c").known)
    }
}

final class LrclibLogicTests: XCTestCase {
    func testNormalizeName() {
        XCTAssertEqual(normalizeName("Ｔｅｓｔ Ｓｏｎｇ (Remastered)"), "testsong")
        XCTAssertEqual(normalizeName("A・B!"), "ab")
        XCTAssertEqual(normalizeName("(だけ)"), "だけ")
    }

    private func candidate(_ title: String, _ artist: String, synced: String? = "[00:01.00]あ", duration: Double? = nil) -> LrclibSearchCandidate {
        LrclibSearchCandidate(
            record: LrclibLyricsRecord(instrumental: false, syncedLyrics: synced),
            trackName: title, artistName: artist, durationMs: duration
        )
    }

    func testPickByNameWithoutDuration() {
        let track = Track(trackId: "1", title: "てすと", artist: "だれか")
        let picked = pickSearchCandidate(track: track, candidates: [
            candidate("べつもの", "だれか"),
            candidate("てすと", "だれか"),
        ])
        XCTAssertNotNil(picked)
        XCTAssertNil(pickSearchCandidate(track: track, candidates: [candidate("てすと", "ほかのひと")]))
    }

    func testPickByDurationWhenKnown() {
        let track = Track(trackId: "1", title: "てすと", artist: "だれか", durationMs: 200_000)
        let near = candidate("なまえちがい", "だれか", duration: 201_000)
        let far = candidate("てすと", "だれか", duration: 210_000)
        XCTAssertEqual(pickSearchCandidate(track: track, candidates: [far, near])?.syncedLyrics, near.record.syncedLyrics)
        XCTAssertNil(pickSearchCandidate(track: track, candidates: [far]))
    }

    func testResolveLyricsKinds() {
        let track = Track(trackId: "1", title: "てすと", artist: "だれか")
        let anchor = LyricAnchor(offsetMs: 0, anchoredAtMonotonicMs: 0)
        XCTAssertEqual(resolveLyrics(track: track, record: nil, anchor: anchor), .lyricsUnavailable(track: track))
        XCTAssertEqual(
            resolveLyrics(track: track, record: LrclibLyricsRecord(instrumental: true), anchor: anchor),
            .instrumental(track: track)
        )
        let synced = resolveLyrics(
            track: track,
            record: LrclibLyricsRecord(instrumental: false, syncedLyrics: "[00:01.00]あ"),
            anchor: anchor
        )
        guard case .timestamped(_, let lines, _) = synced else { return XCTFail("expected timestamped") }
        XCTAssertEqual(lines.count, 1)
        XCTAssertEqual(
            resolveLyrics(track: track, record: LrclibLyricsRecord(instrumental: false, plainLyrics: " ぷれいん "), anchor: anchor),
            .plain(track: track, text: "ぷれいん")
        )
    }
}

/// A fake LRCLIB transport: answers by URL path from a table.
final class FakeTransport: LrclibTransport, @unchecked Sendable {
    var responses: [String: (status: Int, body: String)] = [:]
    var requestedUrls: [String] = []

    func fetch(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = request.url!.absoluteString
        requestedUrls.append(url)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Lrclib-Client"), lrclibClientHeader)
        let key = url.contains("/api/get") ? "get" : "search"
        let response = responses[key] ?? (404, "")
        return (
            Data(response.body.utf8),
            HTTPURLResponse(url: request.url!, statusCode: response.status, httpVersion: nil, headerFields: nil)!
        )
    }
}

final class LrclibClientTests: XCTestCase {
    private let track = Track(trackId: "1", title: "てすと", artist: "だれか")

    func testGetHit() async throws {
        let transport = FakeTransport()
        transport.responses["get"] = (200, #"{"id": 7, "instrumental": false, "syncedLyrics": "[00:01.00]あ", "plainLyrics": "あ"}"#)
        let record = try await LrclibClient(transport: transport).lookup(track: track)
        XCTAssertEqual(record?.recordId, 7)
        XCTAssertEqual(record?.syncedLyrics, "[00:01.00]あ")
        XCTAssertEqual(transport.requestedUrls.count, 1)
    }

    func testGet404FallsBackToSearch() async throws {
        let transport = FakeTransport()
        transport.responses["get"] = (404, "")
        transport.responses["search"] = (200, #"[{"id": 9, "instrumental": false, "syncedLyrics": "[00:02.00]い", "plainLyrics": null, "trackName": "てすと", "artistName": "だれか", "duration": 200}]"#)
        let record = try await LrclibClient(transport: transport).lookup(track: track)
        XCTAssertEqual(record?.recordId, 9)
        XCTAssertEqual(transport.requestedUrls.count, 2)
    }

    // The exact match has words but no timing (device report, build 9:
    // the wrist showed the first lines of such a text and never moved).

    func testPlainOnlyGetAsksTheSearchForTimedLines() async throws {
        let transport = FakeTransport()
        transport.responses["get"] = (200, #"{"id": 7, "instrumental": false, "syncedLyrics": null, "plainLyrics": "あ\nい"}"#)
        transport.responses["search"] = (200, #"[{"id": 7, "instrumental": false, "syncedLyrics": null, "plainLyrics": "あ\nい", "trackName": "てすと", "artistName": "だれか", "duration": 200}, {"id": 9, "instrumental": false, "syncedLyrics": "[00:02.00]あ\n[00:06.00]い", "plainLyrics": "あ\nい", "trackName": "てすと", "artistName": "だれか", "duration": 201}]"#)
        let record = try await LrclibClient(transport: transport).lookup(track: track)
        XCTAssertEqual(record?.recordId, 9)
        XCTAssertEqual(transport.requestedUrls.count, 2)
    }

    func testPlainOnlyGetStandsWhenTheSearchHasNoTimedLines() async throws {
        let transport = FakeTransport()
        transport.responses["get"] = (200, #"{"id": 7, "instrumental": false, "syncedLyrics": null, "plainLyrics": "あ"}"#)
        transport.responses["search"] = (200, #"[{"id": 8, "instrumental": false, "syncedLyrics": null, "plainLyrics": "べつ", "trackName": "てすと", "artistName": "だれか", "duration": 200}]"#)
        let record = try await LrclibClient(transport: transport).lookup(track: track)
        XCTAssertEqual(record?.recordId, 7)
        XCTAssertEqual(record?.plainLyrics, "あ")
    }

    func testPlainOnlyGetIgnoresTimedLinesFiledUnderOtherNames() async throws {
        let transport = FakeTransport()
        transport.responses["get"] = (200, #"{"id": 7, "instrumental": false, "syncedLyrics": null, "plainLyrics": "あ"}"#)
        transport.responses["search"] = (200, #"[{"id": 9, "instrumental": false, "syncedLyrics": "[00:02.00]あ", "plainLyrics": null, "trackName": "てすと", "artistName": "ほかのひと", "duration": 200}]"#)
        let record = try await LrclibClient(transport: transport).lookup(track: track)
        XCTAssertEqual(record?.recordId, 7)
    }

    func testPlainOnlyGetStandsWhenTheSearchFails() async throws {
        let transport = FakeTransport()
        transport.responses["get"] = (200, #"{"id": 7, "instrumental": false, "syncedLyrics": null, "plainLyrics": "あ"}"#)
        transport.responses["search"] = (500, "")
        let record = try await LrclibClient(transport: transport).lookup(track: track)
        XCTAssertEqual(record?.recordId, 7)
    }

    /// Synced text with no readable timestamp is plain text in effect.
    func testUntimedSyncedTextCountsAsPlain() async throws {
        let transport = FakeTransport()
        transport.responses["get"] = (200, #"{"id": 7, "instrumental": false, "syncedLyrics": "あ", "plainLyrics": "あ"}"#)
        transport.responses["search"] = (200, #"[{"id": 9, "instrumental": false, "syncedLyrics": "[00:02.00]あ", "plainLyrics": null, "trackName": "てすと", "artistName": "だれか", "duration": 200}]"#)
        let record = try await LrclibClient(transport: transport).lookup(track: track)
        XCTAssertEqual(record?.recordId, 9)
    }

    func testInstrumentalGetDoesNotSearch() async throws {
        let transport = FakeTransport()
        transport.responses["get"] = (200, #"{"id": 7, "instrumental": true, "syncedLyrics": null, "plainLyrics": null}"#)
        let record = try await LrclibClient(transport: transport).lookup(track: track)
        XCTAssertEqual(record?.instrumental, true)
        XCTAssertEqual(transport.requestedUrls.count, 1)
    }

    func testBothEmptyMeansUnavailable() async throws {
        let transport = FakeTransport()
        transport.responses["get"] = (404, "")
        transport.responses["search"] = (200, "[]")
        let record = try await LrclibClient(transport: transport).lookup(track: track)
        XCTAssertNil(record)
    }

    func testRateLimited() async {
        let transport = FakeTransport()
        transport.responses["get"] = (429, "")
        do {
            _ = try await LrclibClient(transport: transport).lookup(track: track)
            XCTFail("expected a throw")
        } catch let error as LrclibRequestError {
            XCTAssertEqual(error.kind, .rateLimited)
        } catch {
            XCTFail("wrong error \(error)")
        }
    }

    func testMalformed() async {
        let transport = FakeTransport()
        transport.responses["get"] = (200, #"{"instrumental": "yes"}"#)
        do {
            _ = try await LrclibClient(transport: transport).lookup(track: track)
            XCTFail("expected a throw")
        } catch let error as LrclibRequestError {
            XCTAssertEqual(error.kind, .malformed)
        } catch {
            XCTFail("wrong error \(error)")
        }
    }
}

final class AutoRecognitionTests: XCTestCase {
    private func input(now: Double, silence: Bool, outro: Bool = false, hasResult: Bool = true, recognizing: Bool = false, enabled: Bool = true) -> AutoRecognitionInput {
        AutoRecognitionInput(nowMs: now, silence: silence, pastOutro: outro, hasResult: hasResult, recognizing: recognizing, enabled: enabled)
    }

    func testSoundReturningAfterLongSilenceFiresOnce() {
        let trigger = AutoRecognitionTrigger()
        XCTAssertFalse(trigger.push(input(now: 0, silence: true)))
        XCTAssertFalse(trigger.push(input(now: 5_000, silence: true)))
        XCTAssertTrue(trigger.push(input(now: 5_100, silence: false)))
        // Not again on the next frame: it disarmed itself.
        XCTAssertFalse(trigger.push(input(now: 5_200, silence: false)))
    }

    func testShortSilenceDoesNotRearm() {
        let trigger = AutoRecognitionTrigger()
        _ = trigger.push(input(now: 0, silence: false))
        _ = trigger.push(input(now: 100, silence: true))
        XCTAssertFalse(trigger.push(input(now: 200, silence: false, hasResult: true)))
    }

    func testOutroEdgeFires() {
        let trigger = AutoRecognitionTrigger()
        // The very first audible frame fires (armed from the start, as at
        // app launch); the outro edge is a separate, later trigger.
        _ = trigger.push(input(now: 0, silence: false, outro: false))
        XCTAssertFalse(trigger.push(input(now: 100, silence: false, outro: false)))
        XCTAssertTrue(trigger.push(input(now: 200, silence: false, outro: true)))
        XCTAssertFalse(trigger.push(input(now: 300, silence: false, outro: true)))
    }

    func testDisabledOrBusyNeverFires() {
        let trigger = AutoRecognitionTrigger()
        _ = trigger.push(input(now: 0, silence: true))
        _ = trigger.push(input(now: 5_000, silence: true))
        XCTAssertFalse(trigger.push(input(now: 5_100, silence: false, enabled: false)))
        let trigger2 = AutoRecognitionTrigger()
        _ = trigger2.push(input(now: 0, silence: true))
        _ = trigger2.push(input(now: 5_000, silence: true))
        XCTAssertFalse(trigger2.push(input(now: 5_100, silence: false, recognizing: true)))
    }

    func testNoResultIsAlwaysArmed() {
        let trigger = AutoRecognitionTrigger()
        _ = trigger.push(input(now: 0, silence: true))
        XCTAssertTrue(trigger.push(input(now: 100, silence: false, hasResult: false)))
    }
}

@MainActor
final class RecognitionControllerTests: XCTestCase {
    private func makeController(transport: FakeTransport) -> RecognitionController {
        RecognitionController(client: LrclibClient(transport: transport))
    }

    private func match(trackId: String = "1", offset: Double = 12_000, at: Double = 100_000) -> RecognitionMatchInfo {
        RecognitionMatchInfo(trackId: trackId, title: "てすと", artist: "だれか", currentOffsetMs: offset, matchedAtMonotonicMs: at)
    }

    func testMatchResolvesThroughLrclib() async {
        let transport = FakeTransport()
        transport.responses["get"] = (200, #"{"id": 7, "instrumental": false, "syncedLyrics": "[00:01.00]あ", "plainLyrics": null}"#)
        let controller = makeController(transport: transport)
        controller.setListening(true)
        var started = false
        controller.startMatchHandler = { started = true }
        controller.recognize()
        XCTAssertTrue(started)
        XCTAssertEqual(controller.state.phase, .listening)
        controller.handleMatch(match())
        XCTAssertEqual(controller.state.phase, .resolvingLyrics)
        // Let the lookup task land.
        for _ in 0..<50 where controller.state.phase == .resolvingLyrics {
            await Task.yield()
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(controller.state.phase, .idle)
        guard case .timestamped(let track, let lines, let anchor) = controller.state.result else {
            return XCTFail("expected timestamped, got \(String(describing: controller.state.result))")
        }
        XCTAssertEqual(track.trackId, "1")
        XCTAssertEqual(lines.count, 1)
        XCTAssertEqual(anchor.offsetMs, 12_000)
    }

    func testSameTrackMatchOnlyReanchors() async {
        let transport = FakeTransport()
        transport.responses["get"] = (200, #"{"id": 7, "instrumental": false, "syncedLyrics": "[00:01.00]あ", "plainLyrics": null}"#)
        let controller = makeController(transport: transport)
        controller.setListening(true)
        controller.recognize()
        controller.handleMatch(match())
        for _ in 0..<50 where controller.state.phase == .resolvingLyrics {
            await Task.yield()
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        let requestsBefore = transport.requestedUrls.count
        controller.recognize()
        controller.handleMatch(match(offset: 30_000, at: 200_000))
        XCTAssertEqual(controller.state.phase, .idle)
        XCTAssertEqual(transport.requestedUrls.count, requestsBefore)
        guard case .timestamped(_, _, let anchor) = controller.state.result else { return XCTFail("expected timestamped") }
        XCTAssertEqual(anchor.offsetMs, 30_000)
    }

    func testMatchErrorKeepsPreviousResult() async {
        let transport = FakeTransport()
        transport.responses["get"] = (200, #"{"id": 7, "instrumental": false, "syncedLyrics": "[00:01.00]あ", "plainLyrics": null}"#)
        let controller = makeController(transport: transport)
        controller.setListening(true)
        controller.recognize()
        controller.handleMatch(match())
        for _ in 0..<50 where controller.state.phase == .resolvingLyrics {
            await Task.yield()
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        controller.recognize()
        controller.handleMatchError(code: "match_timeout")
        XCTAssertEqual(controller.state.phase, .idle)
        XCTAssertEqual(controller.state.message, RecognitionCopy.matchTimeout)
        XCTAssertTrue(controller.state.retryable)
        XCTAssertNotNil(controller.state.result)
        // Codes outside the three are ignored.
        controller.recognize()
        controller.handleMatchError(code: "microphone_denied")
        XCTAssertEqual(controller.state.phase, .listening)
    }

    func testLrclibFailureConfirmsTrackAsUnavailable() async {
        let transport = FakeTransport()
        transport.responses["get"] = (500, "")
        let controller = makeController(transport: transport)
        controller.setListening(true)
        controller.recognize()
        controller.handleMatch(match())
        for _ in 0..<50 where controller.state.phase == .resolvingLyrics {
            await Task.yield()
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        guard case .lyricsUnavailable = controller.state.result else {
            return XCTFail("expected lyricsUnavailable, got \(String(describing: controller.state.result))")
        }
        XCTAssertEqual(controller.state.message, RecognitionCopy.lyricsFailed)
        XCTAssertTrue(controller.state.retryable)
    }

    /// BRIEF12 (Expo acc7be9): the patrol's answer count moves with every
    /// new result a match puts into the state, and with nothing else.
    func testAnswersCountEveryNewResultAndNothingElse() async {
        let transport = FakeTransport()
        transport.responses["get"] = (200, #"{"id": 7, "instrumental": false, "syncedLyrics": "[00:01.00]あ", "plainLyrics": null}"#)
        let controller = makeController(transport: transport)
        controller.setListening(true)
        var seenAtChange: [Int] = []
        controller.onStateChange = { [weak controller] _ in
            if let controller { seenAtChange.append(controller.answers) }
        }
        XCTAssertEqual(controller.answers, 0)

        // A song confirmed through LRCLIB: one answer.
        controller.recognize()
        controller.handleMatch(match())
        XCTAssertEqual(controller.answers, 0) // still resolving
        for _ in 0..<50 where controller.state.phase == .resolvingLyrics {
            await Task.yield()
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(controller.answers, 1)
        // The count has moved before the state change is reported.
        XCTAssertEqual(seenAtChange.last, 1)

        // The same song re-anchored: an answer too.
        controller.recognize()
        controller.handleMatch(match(offset: 30_000, at: 200_000))
        XCTAssertEqual(controller.answers, 2)

        // A timeout, a failure, a failure to start and a cancel: none.
        controller.recognize()
        controller.handleMatchError(code: "match_timeout")
        controller.recognize()
        controller.handleMatchError(code: "match_failed")
        controller.recognize()
        controller.handleMatchStartFailure()
        controller.recognize()
        controller.cancel()
        XCTAssertEqual(controller.answers, 2)

        // A song LRCLIB already answered for (the cache): an answer.
        controller.recognize()
        controller.handleMatch(match(trackId: "2", offset: 1_000, at: 300_000))
        for _ in 0..<50 where controller.state.phase == .resolvingLyrics {
            await Task.yield()
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(controller.answers, 3)
        controller.recognize()
        controller.handleMatch(match(trackId: "1", offset: 5_000, at: 400_000))
        XCTAssertEqual(controller.state.phase, .idle) // from the cache, no lookup
        XCTAssertEqual(controller.answers, 4)
    }

    func testALyricsFailureIsStillAnAnswer() async {
        let transport = FakeTransport()
        transport.responses["get"] = (500, "")
        let controller = makeController(transport: transport)
        controller.setListening(true)
        controller.recognize()
        controller.handleMatch(match())
        for _ in 0..<50 where controller.state.phase == .resolvingLyrics {
            await Task.yield()
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        guard case .lyricsUnavailable = controller.state.result else {
            return XCTFail("expected lyricsUnavailable")
        }
        XCTAssertEqual(controller.answers, 1)
    }

    func testMatchWhileNotListeningIsIgnored() {
        let controller = makeController(transport: FakeTransport())
        controller.recognize()
        controller.handleMatch(match())
        XCTAssertEqual(controller.state.phase, .listening)
        XCTAssertNil(controller.state.result)
    }

    func testLeavingListeningCancelsTheAttempt() {
        let controller = makeController(transport: FakeTransport())
        controller.setListening(true)
        var cancelled = false
        controller.cancelMatchHandler = { cancelled = true }
        controller.recognize()
        controller.setListening(false)
        XCTAssertTrue(cancelled)
        XCTAssertEqual(controller.state.phase, .idle)
    }
}
