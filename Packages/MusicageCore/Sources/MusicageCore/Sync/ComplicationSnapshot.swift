import Foundation

// What the watch-face complication shows, and how it gets there.
//
// The complication is a WidgetKit extension: a separate process that
// cannot see the watch app's memory. The app therefore writes a small
// snapshot ("what the face should show from now on") into the App Group's
// UserDefaults, and the extension turns it into a timeline.
//
// The snapshot is not "the current line". It is the song's timed lines
// plus one fixed point: the song position at the moment of saving and the
// wall-clock time of that moment. From those two the extension computes
// when each line starts, and gives WidgetKit one entry per line, dated in
// advance. The app writes again only when the fixed point or the lines
// stop being true (a new song, lyrics landed, a re-anchor, the song
// over) — never because a line went by. That is what keeps the
// complication inside watchOS's reload budget.
//
// Wall-clock time is used here, and only here: a timeline entry is dated
// with a Date, and the two processes share no monotonic epoch that
// survives a reboot. The app converts at the moment of saving (position
// from MonotonicClock, `savedAt` from Date()).
//
// Only display strings and times are shared. No audio, no signature.

/// The App Group both the watch app and the complication belong to.
public let complicationAppGroupId = "group.com.musicage.app.swift"

/// The UserDefaults key the snapshot is stored under (JSON data).
public let complicationSnapshotKey = "complication.snapshot.v1"

/// How long a song without timed lines keeps its title on the face after
/// it was last saved. Such a song has no last line to count an end from
/// (ShazamKit reports no duration), so the title is simply let go after
/// this long; a later match of the same song puts it back.
public let complicationUnsyncedHoldMs: Double = 300_000

/// The most entries one timeline carries.
public let complicationMaxEntries = 60

/// How far ahead one timeline reaches.
public let complicationHorizonMs: Double = 900_000

/// How far a new snapshot's position may differ from what the stored one
/// predicts before it counts as a different fixed point. Half the
/// follower's re-anchor threshold: a re-anchor (at or over the threshold)
/// always passes, and a snapshot taken again from an unmoved anchor
/// (difference zero) never does.
public let complicationDriftToleranceMs: Double = lyricReanchorThresholdMs / 2

public struct ComplicationSnapshot: Codable, Equatable, Sendable {
    public enum State: String, Codable, Sendable {
        /// Timed lyrics, followed by the clock: the face advances by line.
        case following
        /// A song is held but has no timed lines (plain lyrics, no lyrics,
        /// or the lookup has not landed): the face shows the title only.
        case unsynced
        /// Nothing is playing: the face is the launcher.
        case idle
    }

    public struct Line: Codable, Equatable, Sendable {
        public var startMs: Double
        public var text: String

        public init(startMs: Double, text: String) {
            self.startMs = startMs
            self.text = text
        }
    }

    public var state: State
    public var title: String
    public var artist: String
    /// The timed lines, in song order. Empty unless `state` is following.
    public var lines: [Line]
    /// The song position at `savedAt`.
    public var positionMs: Double
    /// The wall-clock moment `positionMs` was true.
    public var savedAt: Date

    public init(state: State, title: String, artist: String, lines: [Line], positionMs: Double, savedAt: Date) {
        self.state = state
        self.title = title
        self.artist = artist
        self.lines = lines
        self.positionMs = positionMs
        self.savedAt = savedAt
    }

    public static func idle(savedAt: Date) -> ComplicationSnapshot {
        ComplicationSnapshot(state: .idle, title: "", artist: "", lines: [], positionMs: 0, savedAt: savedAt)
    }

    /// The song position at a wall-clock moment, by the saved fixed point.
    public func positionMs(at date: Date) -> Double {
        positionMs + date.timeIntervalSince(savedAt) * 1_000
    }

    /// The wall-clock moment the song reaches a position.
    public func date(ofPositionMs target: Double) -> Date {
        savedAt.addingTimeInterval((target - positionMs) / 1_000)
    }

    /// When the face goes back to the launcher on its own: the last
    /// line's start plus the outro for a followed song (the scheduler's
    /// rule, `outroMs`), the hold for a song without timed lines. Nil
    /// when there is nothing to end (idle, or following with no lines).
    public var endsAt: Date? {
        switch state {
        case .following:
            guard let last = lines.last else { return nil }
            return date(ofPositionMs: last.startMs + outroMs)
        case .unsynced:
            return savedAt.addingTimeInterval(complicationUnsyncedHoldMs / 1_000)
        case .idle:
            return nil
        }
    }

    /// True when the face shows the launcher at `date` whatever the
    /// snapshot once said.
    public func hasEnded(at date: Date) -> Bool {
        guard let endsAt else { return true }
        return date >= endsAt
    }

    /// Whether this snapshot has to replace `previous` (the one in the
    /// store, nil when there is none). False when the stored one already
    /// leads to the same face, so that nothing is written — and no
    /// timeline is reloaded — for a match that changed nothing.
    public func needsWrite(over previous: ComplicationSnapshot?) -> Bool {
        guard let previous else { return state != .idle }
        if state == .idle { return previous.state != .idle }
        // The stored one shows the launcher by now; this one does not.
        if previous.state == .idle || previous.hasEnded(at: savedAt) { return true }
        guard state == previous.state, title == previous.title, artist == previous.artist else {
            return true
        }
        switch state {
        case .following:
            if lines != previous.lines { return true }
            let drift = positionMs - previous.positionMs(at: savedAt)
            return abs(drift) >= complicationDriftToleranceMs
        case .unsynced:
            // The title is already there and nothing on the face moves.
            return false
        case .idle:
            return false
        }
    }
}

extension LyricFollowSession {
    /// The snapshot of the song being followed, taken now. `nowMs`
    /// (MonotonicClock) and `savedAt` (wall clock) must be read together.
    /// No song, or a followed song past its outro, is idle.
    public func complicationSnapshot(nowMs: Double, savedAt: Date) -> ComplicationSnapshot {
        guard let track, let position = positionMs(nowMs: nowMs) else {
            return .idle(savedAt: savedAt)
        }
        if lines.isEmpty {
            return ComplicationSnapshot(
                state: .unsynced, title: track.title, artist: track.artist,
                lines: [], positionMs: position, savedAt: savedAt
            )
        }
        if isPastOutro(lines: lines, positionMs: position) {
            return .idle(savedAt: savedAt)
        }
        return ComplicationSnapshot(
            state: .following, title: track.title, artist: track.artist,
            lines: lines.map { ComplicationSnapshot.Line(startMs: $0.startMs, text: $0.text) },
            positionMs: position, savedAt: savedAt
        )
    }
}

// MARK: - The store

/// Reads and writes the snapshot in a UserDefaults suite (the App Group's
/// in the apps, a throwaway suite in tests).
public struct ComplicationSnapshotStore {
    private let defaults: UserDefaults?

    public init(suiteName: String = complicationAppGroupId) {
        defaults = UserDefaults(suiteName: suiteName)
    }

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    /// The stored snapshot, or nil when there is none or it cannot be
    /// read (the reader then shows the launcher).
    public func read() -> ComplicationSnapshot? {
        guard let data = defaults?.data(forKey: complicationSnapshotKey) else { return nil }
        return try? JSONDecoder().decode(ComplicationSnapshot.self, from: data)
    }

    /// Returns false when nothing could be stored.
    @discardableResult
    public func write(_ snapshot: ComplicationSnapshot) -> Bool {
        guard let defaults, let data = try? JSONEncoder().encode(snapshot) else { return false }
        defaults.set(data, forKey: complicationSnapshotKey)
        return true
    }

    public func clear() {
        defaults?.removeObject(forKey: complicationSnapshotKey)
    }
}

// MARK: - The timeline

/// What one complication entry shows.
public enum ComplicationContent: Equatable, Sendable {
    /// The launcher mark (bars and wordmark), as before any song.
    case launcher
    /// The song's title alone: no timed line to show.
    case title(title: String, artist: String)
    /// The title, small, over the line being sung.
    case line(title: String, text: String)
}

public struct ComplicationPlanEntry: Equatable, Sendable {
    public var date: Date
    public var content: ComplicationContent

    public init(date: Date, content: ComplicationContent) {
        self.date = date
        self.content = content
    }
}

/// A timeline as plain values: the entries in date order, and when the
/// system should ask for the next one (nil: never, the app will say).
public struct ComplicationPlan: Equatable, Sendable {
    public var entries: [ComplicationPlanEntry]
    public var reloadAt: Date?

    public init(entries: [ComplicationPlanEntry], reloadAt: Date?) {
        self.entries = entries
        self.reloadAt = reloadAt
    }
}

/// The timeline for a snapshot, asked at `now`.
///
/// - No snapshot, idle, or already ended: one launcher entry, no reload.
/// - A song without timed lines: its title now, the launcher when the
///   hold runs out.
/// - A followed song: the line being sung now (the title alone before
///   the first line), then one entry per later line, dated
///   `savedAt + (line start − saved position)`. Empty-text lines
///   (instrumental breaks) get no entry, so the last sung line stays, as
///   on the watch app's face. After the last line's outro, one launcher
///   entry closes the timeline.
/// - The entry count is capped at `maxEntries` (the closing entry
///   included) and no entry is dated past `now + horizonMs`. A timeline
///   cut short by either has no closing entry; it asks to be reloaded
///   instead (`reloadAt`: the last entry's date when the count ran out,
///   the horizon when that did), and the next timeline carries on from
///   the same snapshot.
public func complicationPlan(
    snapshot: ComplicationSnapshot?,
    now: Date,
    maxEntries: Int = complicationMaxEntries,
    horizonMs: Double = complicationHorizonMs
) -> ComplicationPlan {
    let launcherOnly = ComplicationPlan(
        entries: [ComplicationPlanEntry(date: now, content: .launcher)], reloadAt: nil
    )
    guard let snapshot, let endsAt = snapshot.endsAt, now < endsAt else { return launcherOnly }

    // A song with no title has nothing to put where the title goes.
    let titleContent: ComplicationContent = snapshot.title.isEmpty
        ? .launcher
        : .title(title: snapshot.title, artist: snapshot.artist)

    switch snapshot.state {
    case .idle:
        return launcherOnly

    case .unsynced:
        if titleContent == .launcher { return launcherOnly }
        return ComplicationPlan(
            entries: [
                ComplicationPlanEntry(date: now, content: titleContent),
                ComplicationPlanEntry(date: endsAt, content: .launcher),
            ],
            reloadAt: nil
        )

    case .following:
        let positionNow = snapshot.positionMs(at: now)
        let lines = snapshot.lines.map { LyricLine(startMs: $0.startMs, text: $0.text) }
        let current = lyricWindow(lines: lines, positionMs: positionNow).current
        let first: ComplicationContent
        if let current {
            first = .line(title: snapshot.title, text: current)
        } else {
            first = titleContent
        }
        var entries = [ComplicationPlanEntry(date: now, content: first)]

        // At least: now, one later line, the closing entry. With fewer a
        // cut-short timeline would ask to be reloaded at once, for ever.
        let cap = max(3, maxEntries)
        let horizon = now.addingTimeInterval(horizonMs / 1_000)
        for line in snapshot.lines where line.startMs > positionNow && !line.text.isEmpty {
            let date = snapshot.date(ofPositionMs: line.startMs)
            if date > horizon {
                return ComplicationPlan(entries: entries, reloadAt: horizon)
            }
            let content = ComplicationContent.line(title: snapshot.title, text: line.text)
            // The same words again (a repeated line) change nothing.
            if content == entries[entries.count - 1].content { continue }
            if entries.count >= cap - 1 {
                return ComplicationPlan(entries: entries, reloadAt: entries[entries.count - 1].date)
            }
            entries.append(ComplicationPlanEntry(date: date, content: content))
        }
        entries.append(ComplicationPlanEntry(date: endsAt, content: .launcher))
        return ComplicationPlan(entries: entries, reloadAt: nil)
    }
}
