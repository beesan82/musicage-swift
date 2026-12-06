import Foundation

// Port of src/sync/lineScheduler.ts (Expo repo, commit 63e4e68): which line
// is on stage, with the beat-head anchoring of forward switches. The lyric
// timing itself never moves; only the entrance's preparation is anchored.

public let alignWindowMs: Double = 80
/// A forward switch whose next beat head is further than alignWindowMs but
/// no further than this is confirmed at once and annotated with landsAtMs.
public let landingWindowMs: Double = 250
public let outroMs: Double = 15_000
private let minBeatConfidence: Double = 0.5

public struct ScheduledLine: Equatable, Sendable {
    public var index: Int
    public var startedAtMs: Double
    public var isEmpty: Bool
    /// Beat head this line's entrance lands on, when confirmed ahead of it.
    public var landsAtMs: Double?

    public init(index: Int, startedAtMs: Double, isEmpty: Bool, landsAtMs: Double? = nil) {
        self.index = index
        self.startedAtMs = startedAtMs
        self.isEmpty = isEmpty
        self.landsAtMs = landsAtMs
    }
}

public func scheduleLine(
    lines: [LyricLine],
    positionMs: Double,
    beat: BeatState,
    nowMonotonicMs: Double,
    previous: ScheduledLine?
) -> ScheduledLine {
    let index = activeLyricIndex(lines: lines, positionMs: positionMs)

    if let previous, previous.index == index {
        return previous
    }

    // Only forward switches wait for a beat; a rewind must land immediately.
    let isForward = previous.map { index > $0.index } ?? false
    var landsAtMs: Double?
    if isForward, beat.confidence >= minBeatConfidence, let nextBeat = beat.nextBeatAtMs {
        let untilBeat = nextBeat - nowMonotonicMs
        if untilBeat > 0 && untilBeat <= alignWindowMs {
            if let previous { return previous }
        }
        if untilBeat > alignWindowMs && untilBeat <= landingWindowMs {
            landsAtMs = nextBeat
        }
    }

    let text = index >= 0 && index < lines.count ? lines[index].text : ""
    return ScheduledLine(
        index: index,
        startedAtMs: nowMonotonicMs,
        isEmpty: text.trimmingCharacters(in: .whitespaces).isEmpty,
        landsAtMs: landsAtMs
    )
}

/// How long after the last line's start the lyrics count as over (Expo
/// design spec §10.1, lineScheduler.ts on feat/auto-follow-sync): from here
/// a short gap followed by sound reads as the next song.
public let lastLineTailMs: Double = 8_000

public func isPastLastLine(lines: [LyricLine], positionMs: Double) -> Bool {
    guard let last = lines.last else { return false }
    return positionMs > last.startMs + lastLineTailMs
}

public func isPastOutro(lines: [LyricLine], positionMs: Double) -> Bool {
    guard let last = lines.last else { return false }
    return positionMs > last.startMs + outroMs
}
