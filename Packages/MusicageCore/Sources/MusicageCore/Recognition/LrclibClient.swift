import Foundation

// Port of src/recognition/lrclibClient.ts (Expo repo, commit 63e4e68): the
// LRCLIB lookup. Only the track's names (and album) ever leave the device —
// never audio, never ids. The client header identifies this app honestly
// as the Swift client (the Expo app's string named the Expo client).

public let lrclibClientHeader = "MUSICAGE/0.1 (personal-use Swift client)"

/// When the recognizer knows the track's length, a search candidate counts
/// as the same recording only within this much of it.
public let searchDurationToleranceMs: Double = 3_000

public struct LrclibLyricsRecord: Equatable, Sendable {
    public var recordId: Double?
    public var instrumental: Bool
    public var syncedLyrics: String?
    public var plainLyrics: String?

    public init(recordId: Double? = nil, instrumental: Bool, syncedLyrics: String? = nil, plainLyrics: String? = nil) {
        self.recordId = recordId
        self.instrumental = instrumental
        self.syncedLyrics = syncedLyrics
        self.plainLyrics = plainLyrics
    }
}

/// One hit of /api/search: the record plus what it was filed under.
public struct LrclibSearchCandidate: Equatable, Sendable {
    public var record: LrclibLyricsRecord
    public var trackName: String
    public var artistName: String
    public var durationMs: Double?

    public init(record: LrclibLyricsRecord, trackName: String, artistName: String, durationMs: Double?) {
        self.record = record
        self.trackName = trackName
        self.artistName = artistName
        self.durationMs = durationMs
    }
}

public enum LrclibRequestErrorKind: String, Sendable {
    case aborted
    case http
    case malformed
    case network
    case rateLimited = "rate_limited"
}

public struct LrclibRequestError: Error, Equatable, Sendable {
    public var kind: LrclibRequestErrorKind
    public var retryAfterSeconds: Double?

    public init(kind: LrclibRequestErrorKind, retryAfterSeconds: Double? = nil) {
        self.kind = kind
        self.retryAfterSeconds = retryAfterSeconds
    }
}

/// The HTTP seam: the real one is URLSession; tests substitute a fake.
public protocol LrclibTransport: Sendable {
    func fetch(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionLrclibTransport: LrclibTransport {
    public init() {}

    public func fetch(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw LrclibRequestError(kind: .network)
        }
        return (data, http)
    }
}

public final class LrclibClient: Sendable {
    private let transport: LrclibTransport

    public init(transport: LrclibTransport = URLSessionLrclibTransport()) {
        self.transport = transport
    }

    // MARK: - Requests

    private enum JsonOutcome {
        case notFound
        case json(Any)
    }

    /// One GET with the client header; 404 is .notFound, every other
    /// failure an LrclibRequestError.
    private func requestJson(_ url: URL) async throws -> JsonOutcome {
        if Task.isCancelled { throw LrclibRequestError(kind: .aborted) }
        var request = URLRequest(url: url)
        request.setValue(lrclibClientHeader, forHTTPHeaderField: "Lrclib-Client")

        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await transport.fetch(request)
        } catch let error as LrclibRequestError {
            throw error
        } catch {
            throw LrclibRequestError(kind: Task.isCancelled || (error as NSError).code == NSURLErrorCancelled ? .aborted : .network)
        }

        if response.statusCode == 404 { return .notFound }
        if response.statusCode == 429 {
            throw LrclibRequestError(kind: .rateLimited, retryAfterSeconds: Self.parseRetryAfter(response))
        }
        guard (200..<300).contains(response.statusCode) else {
            throw LrclibRequestError(kind: .http)
        }
        do {
            return .json(try JSONSerialization.jsonObject(with: data))
        } catch {
            throw LrclibRequestError(kind: Task.isCancelled ? .aborted : .malformed)
        }
    }

    private static func parseRetryAfter(_ response: HTTPURLResponse) -> Double? {
        guard let value = response.value(forHTTPHeaderField: "Retry-After"),
              let seconds = Double(value), seconds.isFinite, seconds > 0
        else { return nil }
        return seconds
    }

    // MARK: - Lookup

    /// The track's lyrics record: the exact /api/get match, else the best
    /// /api/search hit, else nil (lyrics unavailable). With the track's
    /// length known, an exact match whose own length is more than the
    /// tolerance away is another recording filed under the same names and
    /// is passed over for the search.
    ///
    /// An exact match that has words but no timed lines is not the last
    /// word either (this is where the Swift client leaves the Expo port):
    /// /api/get answers with one record for the names, and LRCLIB often
    /// files the same song more than once — one entry with plain text only,
    /// another with timed lines. The stage and the wrist can only follow
    /// timed lines, so the search is asked for an entry that has them; if
    /// it has none, or the search fails, the exact match stands.
    public func lookup(track: Track) async throws -> LrclibLyricsRecord? {
        let outcome = try await requestJson(Self.buildLookupUrl(track: track))
        switch outcome {
        case .notFound:
            return try await search(track: track)
        case .json(let payload):
            guard let record = Self.toLyricsRecord(payload) else {
                throw LrclibRequestError(kind: .malformed)
            }
            if Self.lengthDisagrees(track: track, payload: payload) {
                return try await search(track: track)
            }
            if !record.instrumental, !hasTimedLines(record) {
                // The exact match is already an answer; a search that fails
                // must not turn it into an error.
                if let found = try? await search(track: track), hasTimedLines(found) {
                    return found
                }
            }
            return record
        }
    }

    /// /api/search for the track, resolved to one record by
    /// pickSearchCandidate, or nil when nothing fits.
    public func search(track: Track) async throws -> LrclibLyricsRecord? {
        if track.title.trimmingCharacters(in: .whitespaces).isEmpty { return nil }
        let outcome = try await requestJson(Self.buildSearchUrl(track: track))
        switch outcome {
        case .notFound:
            return nil
        case .json(let payload):
            guard let array = payload as? [Any] else {
                throw LrclibRequestError(kind: .malformed)
            }
            let candidates = array.compactMap(Self.toSearchCandidate)
            return pickSearchCandidate(track: track, candidates: candidates)
        }
    }

    // MARK: - URL building

    private static func buildLookupUrl(track: Track) -> URL {
        var components = URLComponents(string: "https://lrclib.net/api/get")!
        var items = [
            URLQueryItem(name: "track_name", value: track.title),
            URLQueryItem(name: "artist_name", value: track.artist),
        ]
        if let album = track.album, !album.isEmpty {
            items.append(URLQueryItem(name: "album_name", value: album))
        }
        components.queryItems = items
        return components.url!
    }

    /// The search sends the same two names and nothing else.
    private static func buildSearchUrl(track: Track) -> URL {
        var components = URLComponents(string: "https://lrclib.net/api/search")!
        var items = [URLQueryItem(name: "track_name", value: track.title)]
        if !track.artist.trimmingCharacters(in: .whitespaces).isEmpty {
            items.append(URLQueryItem(name: "artist_name", value: track.artist))
        }
        components.queryItems = items
        return components.url!
    }

    // MARK: - Payload reading

    /// nil for a value that is present but not a string; the field itself
    /// may be absent or null (both read as nil, marked by `valid`).
    private static func nullableString(_ value: Any?) -> (valid: Bool, value: String?) {
        guard let value, !(value is NSNull) else { return (true, nil) }
        if let string = value as? String { return (true, string) }
        return (false, nil)
    }

    private static func nullableRecordId(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, number.doubleValue.isFinite else { return nil }
        return number.doubleValue
    }

    private static func toLyricsRecord(_ payload: Any) -> LrclibLyricsRecord? {
        guard let record = payload as? [String: Any],
              let instrumental = record["instrumental"] as? Bool
        else { return nil }
        let synced = nullableString(record["syncedLyrics"])
        let plain = nullableString(record["plainLyrics"])
        guard synced.valid, plain.valid else { return nil }
        return LrclibLyricsRecord(
            recordId: nullableRecordId(record["id"]),
            instrumental: instrumental,
            syncedLyrics: synced.value,
            plainLyrics: plain.value
        )
    }

    /// A search hit; nil for an entry that is not a lyrics record (skipped, not fatal).
    private static func toSearchCandidate(_ payload: Any) -> LrclibSearchCandidate? {
        guard let record = toLyricsRecord(payload), let dict = payload as? [String: Any] else { return nil }
        let duration = dict["duration"] as? NSNumber
        return LrclibSearchCandidate(
            record: record,
            trackName: dict["trackName"] as? String ?? "",
            artistName: dict["artistName"] as? String ?? "",
            durationMs: duration.flatMap { $0.doubleValue.isFinite && $0.doubleValue > 0 ? $0.doubleValue * 1_000 : nil }
        )
    }

    private static func knownDurationMs(track: Track) -> Double? {
        guard let duration = track.durationMs, duration.isFinite, duration > 0 else { return nil }
        return duration
    }

    private static func lengthDisagrees(track: Track, payload: Any) -> Bool {
        guard let known = knownDurationMs(track: track),
              let dict = payload as? [String: Any],
              let duration = dict["duration"] as? NSNumber,
              duration.doubleValue.isFinite, duration.doubleValue > 0
        else { return false }
        return abs(duration.doubleValue * 1_000 - known) > searchDurationToleranceMs
    }
}

// MARK: - Name matching (normalizeName / pickSearchCandidate)

private let bracketRegex = try! NSRegularExpression(pattern: "\\s*[\\(\\[（【][^\\)\\]）】]*[\\)\\]）】]")
private let stripRegex = try! NSRegularExpression(pattern: "[\\s\\p{P}\\p{S}]+")

/// A name as LRCLIB and ShazamKit might each spell it: compatibility forms
/// folded, lower case, a bracketed suffix dropped unless the whole name is
/// the bracket, and every space, punctuation and symbol removed.
public func normalizeName(_ name: String) -> String {
    let folded = (name as NSString).precomposedStringWithCompatibilityMapping.lowercased()
    let unbracketed = bracketRegex.stringByReplacingMatches(
        in: folded, range: NSRange(folded.startIndex..., in: folded), withTemplate: ""
    )
    let base = unbracketed.trimmingCharacters(in: .whitespaces).isEmpty ? folded : unbracketed
    return stripRegex.stringByReplacingMatches(
        in: base, range: NSRange(base.startIndex..., in: base), withTemplate: ""
    )
}

/// True when the record's synced lyrics parse to at least one timed line —
/// the same reading resolveLyrics makes before calling a song timestamped.
public func hasTimedLines(_ record: LrclibLyricsRecord) -> Bool {
    guard !record.instrumental, let synced = record.syncedLyrics else { return false }
    return !parseLrc(synced).isEmpty
}

/// What a record is worth to the stage: synced lines first, then text,
/// then an instrumental mark.
private func lyricsRank(_ record: LrclibLyricsRecord) -> Int {
    func hasText(_ value: String?) -> Bool {
        guard let value else { return false }
        return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    if !record.instrumental && hasText(record.syncedLyrics) { return 3 }
    if !record.instrumental && hasText(record.plainLyrics) { return 2 }
    if record.instrumental { return 1 }
    return 0
}

/// The one search hit to treat as this track's record, or null.
/// - With the track's length known: the hit nearest in length, within the
///   tolerance; none in range means none at all.
/// - Without a length: the hits whose normalised title and artist both
///   equal the track's.
/// Ties go to synced lyrics, then plain text, then an instrumental mark,
/// then search order.
public func pickSearchCandidate(track: Track, candidates: [LrclibSearchCandidate]) -> LrclibLyricsRecord? {
    let usable = candidates.enumerated()
        .map { (candidate: $0.element, order: $0.offset, rank: lyricsRank($0.element.record)) }
        .filter { $0.rank > 0 }
    if usable.isEmpty { return nil }

    if let duration = track.durationMs, duration.isFinite, duration > 0 {
        let inRange = usable
            .compactMap { entry -> (candidate: LrclibSearchCandidate, order: Int, rank: Int, distance: Double)? in
                guard let candidateDuration = entry.candidate.durationMs else { return nil }
                return (entry.candidate, entry.order, entry.rank, abs(candidateDuration - duration))
            }
            .filter { $0.distance <= searchDurationToleranceMs }
            .sorted { ($0.distance, -$0.rank, $0.order) < ($1.distance, -$1.rank, $1.order) }
        return inRange.first?.candidate.record
    }

    let title = normalizeName(track.title)
    let artist = normalizeName(track.artist)
    if title.isEmpty { return nil }
    let named = usable
        .filter { normalizeName($0.candidate.trackName) == title && normalizeName($0.candidate.artistName) == artist }
        .sorted { (-$0.rank, $0.order) < (-$1.rank, $1.order) }
    return named.first?.candidate.record
}
