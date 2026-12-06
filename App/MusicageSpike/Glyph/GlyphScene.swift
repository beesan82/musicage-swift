import CoreGraphics
import CoreText
import MusicageCore
import MusicageTypeset
import SwiftUI

/// Invented test lines (no real song text, by product rule).
enum SpikeLines {
    static let horizontal = [
        "てすとの　ぎょう　ＡＢＣ　０１２",
        "かなカナ漢字ー（かっこ）、まる。",
        "ためし　ためし　ためしの　ぎょう",
        "ABCxyz 0123 「かぎ」",
    ]
    static let vertical = [
        "ためしの「たてぐみ」ー、いち。",
        "かなカナ漢字ＡＢ１２",
        "ぎょうの　ためし　（に）",
        "たて、よこ、ためし。",
    ]
    /// Glyph indexes drawn as emphasized (pulse amplitude x1.6), per line.
    static let emphasizedIndexes: Set<Int> = [2, 3]
}

/// The stage's script: invented lines (no real song text, by product rule)
/// that the stage presentation shows one at a time, each entering with the
/// chosen entrance and leaving with the exit derived from it, like the
/// Expo stage's line rotation (LyricStage + lineScheduler) in miniature.
enum StageScript {
    static let lines = [
        "あさひの　まち　ひかりの　うた",
        "かぜが　わたる　ほしの　みち",
        "よるの　しずく　つきの　ふね",
        "はるの　こえ　とおく　ひびく",
        "ゆきの　あしあと　しろい　あさ",
        "うみの　そこ　ひかる　いし",
        "もりの　おく　かくれた　へや",
        "そらの　はて　とぶ　とり",
    ]
}

enum StageMode: String, CaseIterable, Identifiable {
    case horizontal = "横"
    case vertical = "縦"
    case both = "両方"
    var id: String { rawValue }
}

struct SceneKey: Equatable {
    var size: CGSize
    var mode: StageMode
    var fontIndex: Int
    var sizePx: Double
    var lineCount: Int
    /// Stage presentation: the index into StageScript.lines of the line on
    /// stage (nil = the grid presentation, which lays the test lines out in
    /// rows / columns as before).
    var stageLineIndex: Int? = nil
}

/// One glyph ready to draw: outline cached once, placement from SpikeLayout.
struct DrawGlyph {
    let path: Path
    let x: Double
    let y: Double
    let rotateDeg: Double
    /// Scale pivot in the glyph's own coordinates (centre of its advance x
    /// ascent-descent box). Only the glyph spike reads it; the stage turns
    /// and scales about the baseline origin, as the Expo stage does.
    let pivot: CGPoint
    let index: Int
    let count: Int
    let emphasized: Bool
    /// The glyph's size in px (PlacedGlyph.sizePx): the stage's body
    /// gradient runs over it (bodyTop...bodyFoot glyph sizes from the
    /// baseline). 0 where nothing reads it (the glyph spike).
    var sizePx: Double = 0
    /// The build 15c line parts' per-glyph geometry (LineParts.withLineParts):
    /// where track-in / track-out start, the breathe hold's letter-spacing,
    /// condense's way to the block's centre line. Nil when the line uses none.
    var part: GlyphPart? = nil
}

struct GlyphScene {
    let glyphs: [DrawGlyph]
    /// True when the chosen bundled file was not found and a system face is drawn instead.
    let usedFallbackFont: Bool
}

/// Builds the scene for a key and keeps the last one; the renderer asks every
/// frame, so the outlines are only rebuilt when a setting or the size changes.
final class GlyphSceneBuilder {
    private var lastKey: SceneKey?
    private var lastScene = GlyphScene(glyphs: [], usedFallbackFont: false)

    var glyphCount: Int { lastScene.glyphs.count }
    var usedFallbackFont: Bool { lastScene.usedFallbackFont }

    func scene(for key: SceneKey) -> GlyphScene {
        if key == lastKey { return lastScene }
        lastScene = build(key)
        lastKey = key
        return lastScene
    }

    private func build(_ key: SceneKey) -> GlyphScene {
        let spikeFont = SpikeFont.all[min(max(key.fontIndex, 0), SpikeFont.all.count - 1)]
        let bundled = SpikeFontLoader.descriptor(forFile: spikeFont.file)
        let descriptor = bundled ?? SpikeFontLoader.fallbackDescriptor()
        var measure = CoreTextMeasure(descriptor: descriptor)
        let ctFont = measure.font(size: key.sizePx)
        let glyphMeasure = measure.glyphMeasure()

        let full = SpikeRect(x: 0, y: 0, width: Double(key.size.width), height: Double(key.size.height))
        var areas: [(SpikeRect, LineOrientation)] = []
        if let stageIndex = key.stageLineIndex {
            // One line, centred on the whole stage. In "both" mode the
            // orientation alternates with the line, as a song's lines do.
            let orientation: LineOrientation
            switch key.mode {
            case .horizontal: orientation = .horizontal
            case .vertical: orientation = .vertical
            case .both: orientation = stageIndex % 2 == 0 ? .horizontal : .vertical
            }
            areas.append((full, orientation))
            return buildAreas(areas, stageLineIndex: stageIndex, glyphMeasure: glyphMeasure, ctFont: ctFont, key: key, bundled: bundled)
        }
        switch key.mode {
        case .horizontal:
            for r in rows(in: full, count: key.lineCount) { areas.append((r, LineOrientation.horizontal)) }
        case .vertical:
            for c in columns(in: full, count: key.lineCount) { areas.append((c, LineOrientation.vertical)) }
        case .both:
            let top = SpikeRect(x: full.x, y: full.y, width: full.width, height: full.height * 0.35)
            let bottom = SpikeRect(x: full.x, y: full.y + top.height, width: full.width, height: full.height - top.height)
            for r in rows(in: top, count: key.lineCount) { areas.append((r, LineOrientation.horizontal)) }
            for c in columns(in: bottom, count: key.lineCount) { areas.append((c, LineOrientation.vertical)) }
        }

        return buildAreas(areas, stageLineIndex: nil, glyphMeasure: glyphMeasure, ctFont: ctFont, key: key, bundled: bundled)
    }

    private func buildAreas(
        _ areas: [(SpikeRect, LineOrientation)],
        stageLineIndex: Int?,
        glyphMeasure: GlyphMeasure,
        ctFont: CTFont,
        key: SceneKey,
        bundled: CTFontDescriptor?
    ) -> GlyphScene {
        var paths: [Unicode.Scalar: Path] = [:]
        var glyphs: [DrawGlyph] = []
        var horizontalLine = 0
        var verticalLine = 0
        for (area, orientation) in areas {
            let text: String
            if let stageLineIndex {
                text = StageScript.lines[stageLineIndex % StageScript.lines.count]
            } else if orientation == .horizontal {
                text = SpikeLines.horizontal[horizontalLine % SpikeLines.horizontal.count]
                horizontalLine += 1
            } else {
                text = SpikeLines.vertical[verticalLine % SpikeLines.vertical.count]
                verticalLine += 1
            }
            let placed = SpikeLayout.layoutLine(text, sizePx: key.sizePx, orientation: orientation, area: area, measure: glyphMeasure)
            for g in placed {
                let path: Path
                if let cached = paths[g.scalar] {
                    path = cached
                } else {
                    let glyph = CoreTextMeasure.measure(g.scalar, font: ctFont).glyph
                    path = GlyphOutline.path(for: glyph, font: ctFont).map { Path($0) } ?? Path()
                    paths[g.scalar] = path
                }
                glyphs.append(DrawGlyph(
                    path: path,
                    x: g.x,
                    y: g.y,
                    rotateDeg: g.rotateDeg,
                    pivot: CGPoint(x: g.metrics.advance / 2, y: (g.metrics.ascent + g.metrics.descent) / 2),
                    index: g.index,
                    count: placed.count,
                    emphasized: SpikeLines.emphasizedIndexes.contains(g.index)
                ))
            }
        }
        return GlyphScene(glyphs: glyphs, usedFallbackFont: bundled == nil)
    }

    private func rows(in area: SpikeRect, count: Int) -> [SpikeRect] {
        let n = max(count, 1)
        let h = area.height / Double(n)
        return (0..<n).map { SpikeRect(x: area.x, y: area.y + h * Double($0), width: area.width, height: h) }
    }

    /// Columns right to left, as vertical Japanese reads.
    private func columns(in area: SpikeRect, count: Int) -> [SpikeRect] {
        let n = max(count, 1)
        let w = area.width / Double(n)
        return (0..<n).map { SpikeRect(x: area.x + area.width - w * Double($0 + 1), y: area.y, width: w, height: area.height) }
    }
}
