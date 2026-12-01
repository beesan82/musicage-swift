import Foundation

// Port of src/recognition/recognitionCopy.ts (Expo repo, commit 63e4e68):
// the words the recognition side is allowed to say. One adaptation: the
// `unavailable` line named the Expo development build; here it says the
// same thing for this app's own environment.

public enum RecognitionCopy {
    public static let unavailable = "この環境では曲を読み取れません。"
    public static let matchTimeout = "曲が分かりませんでした。スピーカーに近づけてもう一度。"
    public static let matchFailed = "曲の照合に失敗しました。通信を確認してもう一度。"
    public static let invalidMatch = "曲の位置を読めませんでした。もう一度。"
    public static let lyricsFailed = "歌詞を取得できませんでした。もう一度。"
    /// The stage's small note under a recognised song it cannot follow.
    public static let lyricsUnavailable = "歌詞が見つかりませんでした"
    public static let lyricsUnsynced = "時刻つきの歌詞が見つかりませんでした"
    /// Under the lyric sheet (plain text without times).
    public static let lyricsPlainSheet = "同期情報のない歌詞です"
    public static let instrumental = "歌のない曲として登録されています"

    /// The copy for a match error code (match_timeout / match_failed /
    /// invalid_match), or nil for codes the recognition side ignores.
    public static func forMatchError(code: String) -> String? {
        switch code {
        case "match_timeout": return matchTimeout
        case "match_failed": return matchFailed
        case "invalid_match": return invalidMatch
        default: return nil
        }
    }
}

/// The note the stage prints under a confirmed track it cannot follow.
public func unsyncedNote(_ kind: UnsyncedKind) -> String {
    switch kind {
    case .plain: return RecognitionCopy.lyricsUnsynced
    case .instrumental: return RecognitionCopy.instrumental
    case .lyricsUnavailable: return RecognitionCopy.lyricsUnavailable
    }
}
