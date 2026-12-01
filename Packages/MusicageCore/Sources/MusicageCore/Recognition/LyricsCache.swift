import Foundation

// Port of src/recognition/lyricsCache.ts (Expo repo, commit 63e4e68): what
// LRCLIB answered for each recognized track this session, by trackId — the
// record, or nil (LRCLIB has none). A record nobody could fetch is never
// stored, so the next recognition asks again. In memory only.

/// How many tracks a session remembers; the one used longest ago is forgotten first.
public let lyricsCacheLimit = 64

public final class LyricsCache {
    private let limit: Int
    private var entries: [String: LrclibLyricsRecord?] = [:]
    /// Insertion order, least recently used first (re-inserted on every use).
    private var order: [String] = []

    public init(limit: Int = lyricsCacheLimit) {
        self.limit = limit
    }

    /// The stored answer: a record, nil (LRCLIB has none), or the
    /// `known == false` case (not asked yet).
    public func get(_ trackId: String) -> (known: Bool, record: LrclibLyricsRecord?) {
        guard !trackId.isEmpty, order.contains(trackId) else { return (false, nil) }
        // The subscript's outer optional is key presence (guaranteed by
        // `order`); the inner one is the stored answer itself.
        let record: LrclibLyricsRecord? = entries[trackId] ?? nil
        order.removeAll { $0 == trackId }
        order.append(trackId)
        return (true, record)
    }

    public func set(_ trackId: String, record: LrclibLyricsRecord?) {
        if trackId.isEmpty { return }
        order.removeAll { $0 == trackId }
        order.append(trackId)
        entries[trackId] = .some(record)
        while order.count > max(1, limit) {
            let oldest = order.removeFirst()
            entries.removeValue(forKey: oldest)
        }
    }
}
