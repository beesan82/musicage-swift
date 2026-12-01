import Foundation

// Port of src/recognition/resolveLyrics.ts (Expo repo, commit 63e4e68):
// what a LRCLIB record (or its absence) means for the stage.

public func resolveLyrics(track: Track, record: LrclibLyricsRecord?, anchor: LyricAnchor) -> LyricResult {
    guard let record else {
        return .lyricsUnavailable(track: track)
    }
    if record.instrumental {
        return .instrumental(track: track)
    }
    let lines = parseLrc(record.syncedLyrics ?? "")
    if !lines.isEmpty {
        return .timestamped(track: track, lines: lines, anchor: anchor)
    }
    let plain = record.plainLyrics ?? lines.map(\.text).joined(separator: "\n")
    let text = plain.trimmingCharacters(in: .whitespacesAndNewlines)
    return text.isEmpty ? .lyricsUnavailable(track: track) : .plain(track: track, text: text)
}
