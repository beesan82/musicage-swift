import Foundation

/// Payloads exchanged between the iPhone spike app and the watch companion
/// over WatchConnectivity. Compiled into both targets (see project.yml).
///
/// Rules (same privacy stance as the ear):
/// - No audio samples, no ShazamKit objects — only the 0...1 feature values
///   and display strings.
/// - Track strings are whatever the phone side already shows; this file
///   contains no real track names or lyrics.
public enum WatchPayload {
    public static let featuresType = "features"
    public static let nowPlayingType = "nowPlaying"
}

/// A thinned feature frame for the watch meter. The ear produces 50 frames/s;
/// the phone bridge forwards at most ~8/s (WatchConnectivity is not a
/// streaming channel), and the watch smooths locally for display.
public struct WatchFeatures: Codable, Equatable {
    public var rms: Double
    public var low: Double
    public var mid: Double
    public var high: Double

    public init(rms: Double, low: Double, mid: Double, high: Double) {
        self.rms = rms
        self.low = low
        self.mid = mid
        self.high = high
    }

    public var dictionary: [String: Any] {
        [
            "type": WatchPayload.featuresType,
            "rms": rms, "low": low, "mid": mid, "high": high,
        ]
    }

    public init?(dictionary: [String: Any]) {
        guard (dictionary["type"] as? String) == WatchPayload.featuresType,
              let rms = dictionary["rms"] as? Double,
              let low = dictionary["low"] as? Double,
              let mid = dictionary["mid"] as? Double,
              let high = dictionary["high"] as? Double
        else { return nil }
        self.init(rms: rms, low: low, mid: mid, high: high)
    }
}

/// The latest now-playing state, sent with updateApplicationContext
/// (latest-wins, delivered even if the watch app is not running) and also
/// via sendMessage when the watch is reachable.
public struct WatchNowPlaying: Codable, Equatable {
    /// "idle" | "listening" | "matched"
    public var state: String
    public var title: String?
    public var artist: String?
    /// The current lyric line as plain display text, when the phone has one.
    public var lyricLine: String?

    public init(state: String, title: String? = nil, artist: String? = nil, lyricLine: String? = nil) {
        self.state = state
        self.title = title
        self.artist = artist
        self.lyricLine = lyricLine
    }

    public var dictionary: [String: Any] {
        var dict: [String: Any] = [
            "type": WatchPayload.nowPlayingType,
            "state": state,
        ]
        if let title { dict["title"] = title }
        if let artist { dict["artist"] = artist }
        if let lyricLine { dict["lyricLine"] = lyricLine }
        return dict
    }

    public init?(dictionary: [String: Any]) {
        guard (dictionary["type"] as? String) == WatchPayload.nowPlayingType,
              let state = dictionary["state"] as? String
        else { return nil }
        self.init(
            state: state,
            title: dictionary["title"] as? String,
            artist: dictionary["artist"] as? String,
            lyricLine: dictionary["lyricLine"] as? String
        )
    }
}
