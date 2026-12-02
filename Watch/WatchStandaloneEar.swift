import Foundation
import MusicageCore
import Observation
import ShazamKit

/// The watch's own ear (standalone spike, SPIKE.md §8.9): the wrist is no
/// longer only a display for the phone. SHManagedSession records and
/// matches on the watch itself, LRCLIB is fetched over the watch's own
/// connection, and the current lyric line is followed locally.
///
/// Shape notes (API verified against Apple's SHManagedSession
/// documentation and WWDC23 session 10051):
/// - `SHManagedSession()` matches against the Shazam catalog; it performs
///   all recording and signature generation itself and asks for the
///   microphone on first use, presenting the app's
///   NSMicrophoneUsageDescription. No AVAudioEngine plumbing here.
/// - Results come from the `results` async sequence (continuous mode);
///   `cancel()` stops recording and ends the sequence. A `.noMatch` is a
///   transient miss — keep listening, exactly as the phone ear treats a
///   nil-error didNotFind. The 20 s cap mirrors the phone's match timeout:
///   when it fires we cancel, the sequence ends, and the run lands on
///   `.noMatch`.
/// - The match's media item is read exactly as the phone's EarListener
///   reads it (shazamID / title / artist / predictedCurrentMatchOffset,
///   falling back to matchOffset), and the offset anchors a LyricClock so
///   the displayed line advances with the song.
///
/// Foreground only, by design: watchOS suspends the app when the wrist
/// drops, the session stops, and the last state simply stays on screen —
/// the same hold-last-state behaviour the companion display already has.
@MainActor
@Observable
final class WatchStandaloneEar {
    enum Phase: Equatable {
        /// Nothing standalone is running or held; the phone's companion
        /// display is the face.
        case idle
        case listening
        /// Matched; the lyrics lookup is in flight.
        case resolving
        case matched
        case noMatch
        case failed
    }

    private(set) var phase: Phase = .idle
    private(set) var track: Track?
    private(set) var window: LyricWindow = .empty
    /// Failure detail for the small print (ShazamKit domain/code, or the
    /// LRCLIB error kind when only the lyrics fetch failed). The headline
    /// copy stays plain; this is the §8.8-style diagnostic, on the wrist.
    private(set) var diagnostic: String?

    var isActive: Bool { phase != .idle }
    var isBusy: Bool { phase == .listening || phase == .resolving }
    var currentLine: String? { window.current }
    var nextLine: String? { window.next }

    private var session: SHManagedSession?
    private var runTask: Task<Void, Never>?
    private var tickerTask: Task<Void, Never>?
    private var lines: [LyricLine] = []
    private var anchor: LyricAnchor?

    private static let matchTimeout: Duration = .seconds(20)

    // MARK: - Controls

    func start() {
        cancelRun()
        phase = .listening
        track = nil
        diagnostic = nil
        lines = []
        anchor = nil
        window = .empty

        let session = SHManagedSession()
        self.session = session
        runTask = Task { [weak self] in
            await self?.run(session: session)
        }
    }

    /// Back to the companion face: stop everything and drop the result.
    func stop() {
        cancelRun()
        phase = .idle
        track = nil
        diagnostic = nil
        lines = []
        anchor = nil
        window = .empty
    }

    private func cancelRun() {
        runTask?.cancel()
        runTask = nil
        tickerTask?.cancel()
        tickerTask = nil
        session?.cancel()
        session = nil
    }

    // MARK: - The run

    private func run(session: SHManagedSession) async {
        await session.prepare()

        let timeout = Task {
            try? await Task.sleep(for: Self.matchTimeout)
            session.cancel()
        }
        defer { timeout.cancel() }

        var matched: (track: Track, offsetMs: Double, matchedAtMs: Double)?
        for await result in session.results {
            switch result {
            case .match(let match):
                if let values = Self.values(from: match) {
                    matched = values
                } else {
                    diagnostic = "照合結果に曲情報がありませんでした"
                    phase = .failed
                }
                session.cancel()
            case .noMatch:
                continue
            case .error(let error, _):
                let nsError = error as NSError
                diagnostic = "\(nsError.domain) \(nsError.code)"
                phase = .failed
                session.cancel()
            }
            if matched != nil || phase == .failed { break }
        }

        // A stop() (or a newer start()) supersedes this run.
        guard !Task.isCancelled, self.session === session else { return }
        self.session = nil

        guard let matched else {
            if phase == .listening { phase = .noMatch }
            return
        }

        phase = .resolving
        track = matched.track

        let record: LrclibLyricsRecord?
        do {
            record = try await LrclibClient().lookup(track: matched.track)
        } catch let error as LrclibRequestError {
            diagnostic = "歌詞取得: \(error.kind.rawValue)"
            record = nil
        } catch {
            diagnostic = "歌詞取得: network"
            record = nil
        }
        guard !Task.isCancelled else { return }

        let anchor = anchorFromMatch(
            currentOffsetMs: matched.offsetMs,
            matchedAtMonotonicMs: matched.matchedAtMs
        )
        switch resolveLyrics(track: matched.track, record: record, anchor: anchor) {
        case .timestamped(_, let syncedLines, let lyricAnchor):
            lines = syncedLines
            self.anchor = lyricAnchor
            phase = .matched
            refreshWindow()
            startTicker()
        case .plain(_, let text):
            window = plainLyricWindow(text: text)
            phase = .matched
        case .instrumental, .lyricsUnavailable:
            window = .empty
            phase = .matched
        case .notRecognized:
            phase = .noMatch
        }
    }

    /// The same reading of a match the phone's EarListener performs
    /// (EarMatcher.swift): first media item, its Shazam ID, and the
    /// predicted current offset with matchOffset as the fallback.
    private static func values(from match: SHMatch) -> (track: Track, offsetMs: Double, matchedAtMs: Double)? {
        guard let item = match.mediaItems.first,
              let trackId = item.shazamID, !trackId.isEmpty
        else { return nil }
        let predicted = item.predictedCurrentMatchOffset
        let offsetSeconds = predicted.isFinite ? predicted : item.matchOffset
        guard offsetSeconds.isFinite, offsetSeconds >= 0 else { return nil }
        let track = Track(trackId: trackId, title: item.title ?? "", artist: item.artist ?? "")
        return (track, offsetSeconds * 1_000, ProcessInfo.processInfo.systemUptime * 1_000)
    }

    // MARK: - Following the line

    private func startTicker() {
        tickerTask?.cancel()
        tickerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, self.phase == .matched, self.anchor != nil else { return }
                self.refreshWindow()
            }
        }
    }

    private func refreshWindow() {
        guard let anchor else { return }
        let nowMs = ProcessInfo.processInfo.systemUptime * 1_000
        window = lyricWindow(
            lines: lines,
            positionMs: songPositionMs(anchor: anchor, nowMonotonicMs: nowMs)
        )
    }
}
