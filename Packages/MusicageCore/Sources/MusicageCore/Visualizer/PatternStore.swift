import Foundation

// Port of src/visualizer/patternStore.ts (Expo repo): the songs' chosen
// patterns, kept so the same song shows the same pattern when it is
// recognized again, in this session or after a restart. One file holding
// the pattern key per ShazamKit trackId and the version of the selection
// rules that chose them, nothing else: no feature values, no audio, no
// title or lyrics. A file written under other rules (or before versions,
// build 15a) reads as no patterns, so its songs are observed again under
// the current rules.
//
// Difference from the original, deliberate: the TypeScript store is
// Promise-based because the file read is asynchronous there. Here the file
// is small, so the load is synchronous: PatternBook reads the store once in
// its initializer. The merge rule is unchanged in meaning — because the
// stored keys are read before any save can happen, a song chosen in this
// session can never drop the stored entries (the original deferred saves
// until its `ready` promise resolved for exactly this reason).

public enum PatternStoreConstants {
    /// PATTERN_MEMORY_LIMIT: how many songs are remembered; the one chosen
    /// or recalled longest ago is forgotten first.
    public static let memoryLimit = 256
    /// PATTERN_FILE_NAME.
    public static let fileName = "musicage-patterns.json"
}

/// trackId → the song's pattern key. (PatternEntries.)
public typealias PatternEntries = [String: VisualizerKey]

public protocol PatternStore {
    func load() -> PatternEntries
    @discardableResult
    func save(_ entries: PatternEntries) -> Bool
}

/// Only well-formed entries written under `version` (the current rules by
/// default) survive: a string trackId to a known key. Anything else is
/// dropped; a file of another version, or without one, is no patterns.
public func parsePatternEntries(_ text: String, version: Int = PatternRules.version) -> PatternEntries {
    var out: PatternEntries = [:]
    guard let data = text.data(using: .utf8),
          let parsed = try? JSONSerialization.jsonObject(with: data),
          let content = parsed as? [String: Any],
          let fileVersion = content["version"] as? NSNumber,
          fileVersion.intValue == version,
          !(content["version"] is Bool),
          let patterns = content["patterns"] as? [String: Any]
    else { return out }
    for (trackId, rawKey) in patterns {
        if trackId != "", let keyString = rawKey as? String, let key = VisualizerKey(rawValue: keyString) {
            out[trackId] = key
        }
    }
    return out
}

/// The file's whole content: the rules' version and the keys by trackId,
/// nothing more. Keys are sorted so the output is deterministic.
public func serializePatternEntries(_ entries: PatternEntries, version: Int = PatternRules.version) -> String {
    var patterns: [String: String] = [:]
    for (trackId, key) in entries where trackId != "" {
        patterns[trackId] = key.rawValue
    }
    let object: [String: Any] = ["version": version, "patterns": patterns]
    guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
          let text = String(data: data, encoding: .utf8)
    else { return "{\"patterns\":{},\"version\":\(version)}" }
    return text
}

/// The store on the device: a JSON file at a URL the caller chooses (the
/// document directory, beside the settings, in the app). (filePatternStore.)
public struct FilePatternStore: PatternStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// The store's file inside `directory`, under PATTERN_FILE_NAME.
    public init(directory: URL) {
        self.fileURL = directory.appendingPathComponent(PatternStoreConstants.fileName)
    }

    public func load() -> PatternEntries {
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL),
              let text = String(data: data, encoding: .utf8)
        else { return [:] }
        return parsePatternEntries(text)
    }

    @discardableResult
    public func save(_ entries: PatternEntries) -> Bool {
        guard let data = serializePatternEntries(entries).data(using: .utf8) else { return false }
        do {
            try data.write(to: fileURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}

/// A store in memory only (the session's book when no device store is given,
/// and the tests'): `saved` is the last content written, as the file would
/// hold it. (memoryPatternStore.)
public final class MemoryPatternStore: PatternStore {
    public private(set) var saved: String?
    private var current: PatternEntries

    public init(initial: PatternEntries = [:]) {
        self.current = parsePatternEntries(serializePatternEntries(initial))
    }

    public func load() -> PatternEntries {
        current
    }

    @discardableResult
    public func save(_ entries: PatternEntries) -> Bool {
        let text = serializePatternEntries(entries)
        saved = text
        current = parsePatternEntries(text)
        return true
    }
}

/// The session's memory of the songs' patterns over a store. The stored keys
/// are read once at creation (synchronously, see the note at the top); a
/// song chosen in this session keeps its own choice over a stored one, and
/// saving never drops the stored keys. Persistence failures are not fatal:
/// the session still remembers. (createPatternBook / PatternBook.)
public final class PatternBook {
    private let store: any PatternStore
    private let limit: Int
    // Insertion order is recency: `order` runs oldest first, re-inserting on
    // use keeps the oldest first.
    private var order: [String] = []
    private var keys: [String: VisualizerKey] = [:]

    public init(store: any PatternStore, limit: Int = PatternStoreConstants.memoryLimit) {
        self.store = store
        self.limit = max(1, limit)
        for (trackId, key) in store.load() where trackId != "" {
            order.append(trackId)
            keys[trackId] = key
        }
        trim()
    }

    /// The remembered pattern of `trackId`, or nil.
    public func recall(_ trackId: String) -> VisualizerKey? {
        guard let key = keys[trackId] else { return nil }
        order.removeAll { $0 == trackId }
        order.append(trackId)
        return key
    }

    /// Remembers the song's pattern for the session and writes the keys to
    /// the store.
    public func remember(_ trackId: String, _ key: VisualizerKey) {
        if trackId == "" { return }
        order.removeAll { $0 == trackId }
        order.append(trackId)
        keys[trackId] = key
        trim()
        store.save(keys)
    }

    private func trim() {
        while order.count > limit {
            let oldest = order.removeFirst()
            keys.removeValue(forKey: oldest)
        }
    }
}
