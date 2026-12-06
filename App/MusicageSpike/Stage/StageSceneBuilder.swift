import CoreGraphics
import CoreText
import MusicageCore
import MusicageTypeset
import SwiftUI

/// Builds the stage's drawable glyphs: Core Text outlines (cached per font
/// file / scalar / size) placed by MusicageCore's StageLayout. Used for
/// lyric lines and for the idle clock; the nameplate and the plain lyric
/// sheet are SwiftUI text instead.
final class StageSceneBuilder {
    private var measures: [String: CoreTextMeasure] = [:]
    private var paths: [String: Path] = [:]
    private(set) var usedFallbackFont = false

    func fontFile(_ fontKey: FontKey, _ weight: FontWeight) -> String {
        SpikeFont.file(fontKey: fontKey.rawValue, weight: weight.rawValue)
    }

    private func measure(file: String) -> CoreTextMeasure {
        if let cached = measures[file] { return cached }
        let descriptor = SpikeFontLoader.descriptor(forFile: file) ?? SpikeFontLoader.fallbackDescriptor()
        if SpikeFontLoader.descriptor(forFile: file) == nil { usedFallbackFont = true }
        let created = CoreTextMeasure(descriptor: descriptor)
        measures[file] = created
        return created
    }

    func glyphMeasure(file: String) -> GlyphMeasure {
        measure(file: file).glyphMeasure()
    }

    func metrics(file: String, scalar: Unicode.Scalar, sizePx: Double) -> GlyphMetrics {
        glyphMeasure(file: file)(scalar, sizePx)
    }

    /// The outline of one glyph at one size, cached.
    func path(file: String, scalar: Unicode.Scalar, sizePx: Double) -> Path {
        let key = "\(file)|\(scalar.value)|\(sizePx)"
        if let cached = paths[key] { return cached }
        var measure = measure(file: file)
        let ctFont = measure.font(size: sizePx)
        let glyph = CoreTextMeasure.measure(scalar, font: ctFont).glyph
        let path = GlyphOutline.path(for: glyph, font: ctFont).map { Path($0) } ?? Path()
        paths[key] = path
        return path
    }

    /// DrawGlyphs for an already laid-out line.
    func drawGlyphs(layout: StageLayout.LineLayout, file: String) -> [DrawGlyph] {
        // `index` is the glyph's order among the placed glyphs, not its
        // code-point index (GlyphLayer.tsx `order`): spaces are not placed,
        // so the motion's stagger must not count them.
        layout.glyphs.enumerated().map { order, g in
            DrawGlyph(
                path: path(file: file, scalar: g.scalar, sizePx: g.sizePx),
                x: g.x,
                y: g.y,
                rotateDeg: g.rotateDeg,
                pivot: CGPoint(x: g.metrics.advance / 2, y: (g.metrics.ascent + g.metrics.descent) / 2),
                index: order,
                count: layout.glyphs.count,
                emphasized: layout.emphasized.contains(g.index),
                sizePx: g.sizePx,
                part: g.part
            )
        }
    }

    /// Lays one synced lyric line out in the print area and builds its
    /// glyphs (LyricStage.tsx scene): micro typesetting on (design spec §9.3
    /// rule 6, the synced line only), then the build 15c line parts'
    /// per-glyph geometry when the direction uses one. `layout` is returned
    /// too: the proof-delete slashes are cut from its placed glyphs.
    func lineScene(
        text: String,
        direction: LineDirection,
        viewportWidth: Double,
        area: PrintArea
    ) -> (glyphs: [DrawGlyph], bounds: SpikeRect, sizePx: Double, layout: StageLayout.LineLayout) {
        let file = fontFile(direction.font, direction.weight)
        let layout = LineParts.withLineParts(
            StageLayout.layoutLine(
                text: text,
                direction: direction,
                viewportWidth: viewportWidth,
                measure: glyphMeasure(file: file),
                area: area,
                micro: true
            ),
            direction: direction,
            area: area
        )
        return (drawGlyphs(layout: layout, file: file), layout.bounds, layout.sizePx, layout)
    }
}
