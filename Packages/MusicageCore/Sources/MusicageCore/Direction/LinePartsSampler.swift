import Foundation

// A development aid, not a director rule: the build 15c line parts tried over
// a real song's directions, so they can be seen on the device.
//
// Neither the Expo rule director (ruleBasedDirector.ts) nor its Swift port
// ever picks a 15c part: in Expo they are seen only through the dev fixture
// song (src/dev/fixture/fixtureSong.ts), which tries them on chosen lines.
// The Swift app has no fixture playback, so this overlays the same parts on
// the recognized song instead: the k-th non-empty line takes sample k mod 8.
// Only motion, ornament, exit and camera fields are changed; the text's
// font, size, orientation, emphasis and accent stay the rules'. Off unless
// the settings sheet's development block turns it on.

public enum LinePartsSample: Int, CaseIterable, Sendable {
    /// The hanging scroll let down over the line.
    case kakejiku
    /// The letter-spacing breathing with the scale.
    case breathe
    /// The block swaying from a thread like a wind chime's strip.
    case furin
    /// Folded into one vertical rule as it leaves.
    case condense
    /// The letter-spacing closing in; the colophon in the far corner.
    case trackInColophon
    /// The seigaiha in the far corner, under the beat-breath camera.
    case seigaiha
    /// Struck out like a proof correction, under the camera.
    case proofDelete
    /// The letter-spacing opening out, under the camera.
    case trackOut

    /// The sample applied to one line's direction.
    public func apply(to line: LineDirection, glyphCount: Int) -> LineDirection {
        var d = line
        // The tracking entrances suit short lines only (design spec §9.3).
        let fitsTracking = glyphCount <= LineParts.trackMaxGlyphs
        switch self {
        case .kakejiku:
            d.entrance = .kakejiku
            d.hold = .still
        case .breathe:
            d.hold = .breathe
        case .furin:
            d.hold = .furin
        case .condense:
            d.hold = .breathe
            d.exit = .condense
        case .trackInColophon:
            if fitsTracking { d.entrance = .trackIn }
            d.hold = .still
            d.placement = .topLeft
            d.ornament = .colophon
        case .seigaiha:
            d.ornament = .seigaiha
            d.camera = .beatBreath
        case .proofDelete:
            d.exit = .proofDelete
            d.camera = .beatBreath
        case .trackOut:
            if fitsTracking { d.entrance = .trackOut }
            d.hold = .still
            d.camera = .beatBreath
        }
        return d
    }
}

/// `direction` with the build 15c parts tried on its non-empty lines, in
/// turn. `lines` are the song's line texts, in the same order as
/// `direction.lines`.
public func sampleLineParts(_ direction: SongDirection, lines: [String]) -> SongDirection {
    var sampled = direction
    var k = 0
    for i in sampled.lines.indices {
        let text = i < lines.count ? lines[i].trimmingCharacters(in: .whitespacesAndNewlines) : ""
        if text.isEmpty { continue }
        let sample = LinePartsSample.allCases[k % LinePartsSample.allCases.count]
        let glyphs = text.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }.count
        sampled.lines[i] = sample.apply(to: sampled.lines[i], glyphCount: glyphs)
        k += 1
    }
    return sampled
}
