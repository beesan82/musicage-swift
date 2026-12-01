import Foundation

// Port of src/recognition/lrc.ts (Expo repo, commit 63e4e68): LRC parsing.
// Timestamps are [mm:ss] or [mm:ss.f(f)(f)]; a line may carry several; the
// text is what remains after timestamps and [metadata] tags are removed.

private let timestampRegex = try! NSRegularExpression(pattern: "\\[(\\d+):(\\d{2})(?:\\.(\\d{1,3}))?\\]")
private let metadataRegex = try! NSRegularExpression(pattern: "\\[[a-zA-Z][^\\]]*\\]")

private func parseTimestamp(minutes: String, seconds: String, fraction: String?) -> Double? {
    guard let minutes = Int(minutes), let seconds = Int(seconds), seconds < 60 else { return nil }
    var fractionMs: Double = 0
    if let fraction {
        let padded = fraction + String(repeating: "0", count: 3 - fraction.count)
        fractionMs = Double(Int(padded) ?? 0)
    }
    return Double(minutes) * 60_000 + Double(seconds) * 1_000 + fractionMs
}

public func parseLrc(_ source: String) -> [LyricLine] {
    var indexed: [(startMs: Double, text: String, index: Int)] = []
    var index = 0

    for rawLine in source.components(separatedBy: .newlines) {
        let nsLine = rawLine as NSString
        let fullRange = NSRange(location: 0, length: nsLine.length)
        let matches = timestampRegex.matches(in: rawLine, range: fullRange)
        var text = timestampRegex.stringByReplacingMatches(in: rawLine, range: fullRange, withTemplate: "")
        text = metadataRegex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
        text = text.trimmingCharacters(in: .whitespaces)

        for match in matches {
            guard match.numberOfRanges >= 4 else { continue }
            let minutes = nsLine.substring(with: match.range(at: 1))
            let seconds = nsLine.substring(with: match.range(at: 2))
            let fraction = match.range(at: 3).location != NSNotFound ? nsLine.substring(with: match.range(at: 3)) : nil
            if let startMs = parseTimestamp(minutes: minutes, seconds: seconds, fraction: fraction) {
                indexed.append((startMs, text, index))
                index += 1
            }
        }
    }

    return indexed
        .sorted { ($0.startMs, $0.index) < ($1.startMs, $1.index) }
        .map { LyricLine(startMs: $0.startMs, text: $0.text) }
}

/// The index of the line active at `positionMs`, or -1 before the first.
public func activeLyricIndex(lines: [LyricLine], positionMs: Double) -> Int {
    var activeIndex = -1
    for (index, line) in lines.enumerated() {
        if line.startMs > positionMs { break }
        activeIndex = index
    }
    return activeIndex
}
