import Foundation

// Port of src/direction/validateDirection.ts (Expo repo, commit 63e4e68),
// adapted to a typed SongDirection: the enum/type checks of the original
// are the type system's here, so what remains is the value-level contract —
// colour formats, the line count, emphasis bounds, the two-font and
// three-xl budgets, and the no-adjacent-scatter/shake rules. One break
// rejects the whole direction (nil), as in the original.

private let maxFonts = 2
private let maxXlLines = 3
private let maxEmphasis = 3

private func isHexColor(_ value: String) -> Bool {
    guard value.count == 7, value.hasPrefix("#") else { return false }
    return value.dropFirst().allSatisfy { $0.isHexDigit }
}

/// Validates a direction (fixture or future external input) against the
/// song's line texts. Returns the direction, or nil if any constraint is
/// broken.
public func validateSongDirection(_ direction: SongDirection, lineTexts: [String]) -> SongDirection? {
    let palette = direction.palette
    guard isHexColor(palette.background), isHexColor(palette.ink), isHexColor(palette.accent) else { return nil }
    if let accentHigh = palette.accentHigh, !isHexColor(accentHigh) { return nil }
    if let light = palette.light, !isHexColor(light) { return nil }

    guard direction.lines.count == lineTexts.count else { return nil }
    for (i, line) in direction.lines.enumerated() {
        let length = lineTexts[i].unicodeScalars.count
        if line.emphasis.count > maxEmphasis { return nil }
        for index in line.emphasis where index < 0 || index >= length { return nil }
    }

    if Set(direction.lines.map(\.font)).count > maxFonts { return nil }
    if direction.lines.filter({ $0.size == .xl }).count > maxXlLines { return nil }
    // `1..<count` traps when there are no lines (a song without lyrics
    // still has a direction): walk the pairs instead.
    for (prev, cur) in zip(direction.lines, direction.lines.dropFirst()) {
        if cur.entrance == .scatter && prev.entrance == .scatter { return nil }
        if cur.hold == .shake && prev.hold == .shake { return nil }
    }

    return direction
}
