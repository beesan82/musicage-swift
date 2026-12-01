import Foundation

// Port of src/recognition/types.ts (Expo repo, commit 63e4e68): the track,
// the lyric results the stage can be in, and the recognition view state.

public struct Track: Equatable, Sendable {
    public var trackId: String
    public var title: String
    public var artist: String
    public var album: String?
    public var artworkUrl: String?
    /// The track's length in ms when the recognizer knows it, else nil.
    /// ShazamKit reports none, so this is nil in practice today.
    public var durationMs: Double?

    public init(trackId: String, title: String, artist: String, album: String? = nil, artworkUrl: String? = nil, durationMs: Double? = nil) {
        self.trackId = trackId
        self.title = title
        self.artist = artist
        self.album = album
        self.artworkUrl = artworkUrl
        self.durationMs = durationMs
    }
}

public struct LyricLine: Equatable, Sendable {
    public var startMs: Double
    public var text: String

    public init(startMs: Double, text: String) {
        self.startMs = startMs
        self.text = text
    }
}

public enum LyricResult: Equatable, Sendable {
    case timestamped(track: Track, lines: [LyricLine], anchor: LyricAnchor)
    case plain(track: Track, text: String)
    case instrumental(track: Track)
    case lyricsUnavailable(track: Track)
    case notRecognized

    /// The confirmed track, for every kind but notRecognized.
    public var track: Track? {
        switch self {
        case .timestamped(let track, _, _): return track
        case .plain(let track, _): return track
        case .instrumental(let track): return track
        case .lyricsUnavailable(let track): return track
        case .notRecognized: return nil
        }
    }

    public var isUnsynced: Bool { unsyncedKind != nil }

    /// The unsynced kind (plain / instrumental / lyricsUnavailable), if any.
    public var unsyncedKind: UnsyncedKind? {
        switch self {
        case .plain: return .plain
        case .instrumental: return .instrumental
        case .lyricsUnavailable: return .lyricsUnavailable
        case .timestamped, .notRecognized: return nil
        }
    }
}

/// A confirmed track the stage cannot follow line by line.
public enum UnsyncedKind: String, Sendable {
    case plain
    case instrumental
    case lyricsUnavailable = "lyrics_unavailable"
}

public enum RecognitionPhase: String, Sendable {
    case idle
    case listening
    case resolvingLyrics = "resolving_lyrics"
    case error
    case unavailable
}

public struct RecognitionViewState: Equatable, Sendable {
    public var phase: RecognitionPhase
    public var result: LyricResult?
    public var message: String?
    public var retryable: Bool

    public init(phase: RecognitionPhase, result: LyricResult? = nil, message: String? = nil, retryable: Bool = false) {
        self.phase = phase
        self.result = result
        self.message = message
        self.retryable = retryable
    }

    public static let idle = RecognitionViewState(phase: .idle)
}
