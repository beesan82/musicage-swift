import Foundation

// The two lines a small screen (the watch, standalone or companion) shows:
// the line being sung and the one that follows. Built on the same
// activeLyricIndex the stage's scheduler uses, with one small-screen rule
// on top: LRC files carry empty-text lines for instrumental breaks, and a
// wrist display skips them — the current line falls back to the most recent
// sung line and the next line is the next sung one, so the face never goes
// blank mid-song.

public struct LyricWindow: Equatable, Sendable {
    public var current: String?
    public var next: String?

    public init(current: String?, next: String?) {
        self.current = current
        self.next = next
    }

    public static let empty = LyricWindow(current: nil, next: nil)
}

/// The window at a song position. Before the first line the current line
/// is nil and the first sung line is already the "next".
public func lyricWindow(lines: [LyricLine], positionMs: Double) -> LyricWindow {
    let active = activeLyricIndex(lines: lines, positionMs: positionMs)

    var current: String?
    if active >= 0 {
        var index = active
        while index >= 0 {
            if !lines[index].text.isEmpty {
                current = lines[index].text
                break
            }
            index -= 1
        }
    }

    var next: String?
    var index = active + 1
    while index < lines.count {
        if !lines[index].text.isEmpty {
            next = lines[index].text
            break
        }
        index += 1
    }

    return LyricWindow(current: current, next: next)
}

/// The static window for plain (untimed) lyrics: the first two non-empty
/// lines. There is no clock to follow, so this never changes.
public func plainLyricWindow(text: String) -> LyricWindow {
    let lines = text
        .components(separatedBy: .newlines)
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty }
    return LyricWindow(
        current: lines.first,
        next: lines.count > 1 ? lines[1] : nil
    )
}
