import Foundation
import XCTest
@testable import MusicageCore

// Port of the Expo test src/typesetting/__tests__/microType.test.ts (design
// spec §9.3 rule 6): microTypeset itself, and layoutLine with micro
// typesetting (the size step judged on the micro-typeset glyphs). Fictional
// lyric fragments only, as in the original. layout.test.ts has no micro
// typesetting cases of its own. jest's default toBeCloseTo (2 digits) is
// ported as accuracy 0.005.
// Unverified: this VM has no Swift toolchain; these run first on Codemagic.

private func chars(_ text: String) -> [Unicode.Scalar] { Array(text.unicodeScalars) }

private func microScales(_ text: String, _ emphasis: [Int] = []) -> [Double] {
    microTypeset(chars(text), emphasized: { emphasis.contains($0) }).map(\.scale)
}

private func microTracks(_ text: String) -> [Double] {
    microTypeset(chars(text), emphasized: { _ in false }).map(\.track)
}

private func microLeads(_ text: String) -> [Double] {
    microTypeset(chars(text), emphasized: { _ in false }).map(\.leadEm)
}

private let microViewport = StageViewport(width: 390, height: 844, insetTop: 59, insetBottom: 34)
private let microMeasure: GlyphMeasure = { _, size in
    GlyphMetrics(advance: size, ascent: -size * 0.88, descent: size * 0.12)
}
private let microArea = StageLayout.printArea(
    viewport: microViewport, captionAscent: -390 * DirectionSize.xs.ratio * 0.88
)
private let microM: Double = 390 * DirectionSize.m.ratio
private let microXs: Double = 390 * DirectionSize.xs.ratio
private let closeTo: Double = 0.005

private func microDirection(
    orientation: LineOrientationX = .vertical, size: DirectionSize = .m, emphasis: [Int] = []
) -> LineDirection {
    LineDirection(
        font: .mincho, weight: .regular, size: size, orientation: orientation,
        entrance: .cut, hold: .still, emphasis: emphasis, accent: false, ornament: .none
    )
}

private func microLayout(
    _ text: String, _ direction: LineDirection, area: PrintArea = microArea, micro: Bool
) -> StageLayout.LineLayout {
    StageLayout.layoutLine(
        text: text, direction: direction, viewportWidth: microViewport.width,
        measure: microMeasure, area: area, micro: micro
    )
}

final class MicroTypeTests: XCTestCase {
    // MARK: - microTypeset (design spec §9.3 rule 6)

    func testKanaAdvanceTighterKanjiAndLatinUntouched() {
        let k = MicroTypeConstants.self
        XCTAssertEqual(microTracks("灯っコーヒ"), [1, k.smallKanaTrack, k.kanaTrack, k.choonpuTrack, k.kanaTrack] as [Double])
        XCTAssertEqual(microTracks("ゃュ"), [k.smallKanaTrack, k.smallKanaTrack])
        XCTAssertEqual(microTracks("Ab"), [1, 1] as [Double])
    }

    func testAParticleAfterKanjiOrKatakanaIsSetAt0_78() {
        let particle = MicroTypeConstants.particleScale
        // 灯 の 港 ／ 窓 を 拭く ／ ランプ が
        XCTAssertEqual(microScales("灯の港")[1], particle)
        XCTAssertEqual(microScales("窓を拭く")[1], particle)
        XCTAssertEqual(microScales("ランプが")[3], particle)
        XCTAssertEqual(microScales("「月」を")[3], particle)
        // At the line's end too.
        XCTAssertEqual(microScales("白い灯は")[3], particle)
    }

    func testTheSameKanaInsideAHiraganaWordIsLeftAlone() {
        // と in ひとつ, の in きのう, は in はるか (head), に in かにかま
        XCTAssertEqual(microScales("ひとつ"), [MicroTypeConstants.headScale, 1, 1] as [Double])
        XCTAssertEqual(microScales("きのう")[1], 1)
        XCTAssertEqual(microScales("かにかま")[1], 1)
    }

    func testDeThatRunsOnIntoHiraganaIsReadAsOkuriganaNotAParticle() {
        XCTAssertEqual(microScales("髪を撫でる")[3], 1)
        XCTAssertEqual(microScales("港で待つ")[1], MicroTypeConstants.particleScale)
    }

    func testTheHeadGlyphOfALineOfThreeGlyphsOrMoreIsSetAt1_18IfKanjiOrKana() {
        XCTAssertEqual(microScales("灯の港")[0], MicroTypeConstants.headScale)
        XCTAssertEqual(microScales("灯港")[0], 1)
        XCTAssertEqual(microScales("「灯の港」")[0], 1)
        // Leading spaces do not count: the first glyph is the head.
        XCTAssertEqual(microTypeset(chars("  かもめ"), emphasized: { _ in false })[2].scale, MicroTypeConstants.headScale)
    }

    func testLatinIsSetAt1_08With0_2emWhereItMeetsJapaneseEitherWayRound() {
        let k = MicroTypeConstants.self
        XCTAssertEqual(
            microScales("夜にLumo"),
            [k.headScale, k.particleScale, k.latinScale, k.latinScale, k.latinScale, k.latinScale]
        )
        XCTAssertEqual(
            microLeads("夜にLumoの灯"),
            [0, 0, k.latinBoundaryEm, 0, 0, 0, k.latinBoundaryEm, 0] as [Double]
        )
        // A space already parts them: no extra room.
        XCTAssertEqual(microLeads("夜に Lumo"), [0, 0, 0, 0, 0, 0, 0] as [Double])
    }

    func testEmphasisWinsNoParticleShrinkNoHeadOrLatinEnlargement() {
        XCTAssertEqual(microScales("灯の港", [1])[1], 1)
        XCTAssertEqual(microScales("灯の港", [0])[0], 1)
        XCTAssertEqual(microScales("灯の港", [0])[1], MicroTypeConstants.particleScale)
        XCTAssertEqual(microScales("夜にLumo", [2])[2], 1)
    }

    func testIsDeterministicFromTheTextAndEmphasisAlone() {
        let a = microTypeset(chars("波の音がLumoに溶ける"), emphasized: { $0 == 5 })
        let b = microTypeset(chars("波の音がLumoに溶ける"), emphasized: { $0 == 5 })
        XCTAssertEqual(a, b)
    }

    // MARK: - layoutLine with micro typesetting

    func testWithoutTheOptionNothingChanges() {
        let base = microDirection()
        let plain = StageLayout.layoutLine(
            text: "灯の港", direction: base, viewportWidth: microViewport.width, measure: microMeasure, area: microArea
        )
        XCTAssertEqual(plain.glyphs.count, 3)
        for g in plain.glyphs { XCTAssertEqual(g.sizePx, microM, accuracy: closeTo) }
        XCTAssertEqual(microLayout("灯の港", base, micro: false), plain)
    }

    func testVerticalSizesPerGlyphColumnsStayCentredKanaStepDownByTheirTightenedPitch() {
        let k = MicroTypeConstants.self
        let l = microLayout("灯のかもめ", microDirection(), micro: true)
        XCTAssertEqual(l.sizePx, microM, accuracy: closeTo)
        let sizes: [Double] = [microM * k.headScale, microM * k.particleScale, microM, microM, microM]
        XCTAssertEqual(l.glyphs.count, sizes.count)
        for (g, v) in zip(l.glyphs, sizes) { XCTAssertEqual(g.sizePx, v, accuracy: closeTo) }
        // Every upright glyph is centred on the column.
        for g in l.glyphs {
            XCTAssertEqual(g.x + g.sizePx / 2, (microArea.left + microArea.right) / 2, accuracy: closeTo)
        }
        // Cell tops: 灯 at the top; の after 灯's full cell; then each kana by its own pitch.
        let tops = l.glyphs.map { $0.y - $0.sizePx * 0.88 }
        XCTAssertEqual(tops[0], microArea.top, accuracy: closeTo)
        XCTAssertEqual(tops[1] - tops[0], microM * k.headScale, accuracy: closeTo)
        XCTAssertEqual(tops[2] - tops[1], microM * k.particleScale * k.kanaTrack, accuracy: closeTo)
        XCTAssertEqual(tops[3] - tops[2], microM * k.kanaTrack, accuracy: closeTo)
        XCTAssertEqual(tops[4] - tops[3], microM * k.kanaTrack, accuracy: closeTo)
    }

    func testHorizontalKanaAdvanceTighterAndLatinKeeps0_2emFromJapanese() {
        let k = MicroTypeConstants.self
        let l = microLayout("夜にLu", microDirection(orientation: .horizontal), micro: true)
        XCTAssertEqual(l.glyphs.count, 4)
        let yo = l.glyphs[0]
        let ni = l.glyphs[1]
        let latinL = l.glyphs[2]
        let u = l.glyphs[3]
        XCTAssertEqual(ni.x - yo.x, microM * k.headScale, accuracy: closeTo)
        XCTAssertEqual(
            latinL.x - ni.x, microM * k.particleScale * k.kanaTrack + k.latinBoundaryEm * microM, accuracy: closeTo
        )
        XCTAssertEqual(u.x - latinL.x, microM * k.latinScale, accuracy: closeTo)
        // All on one baseline.
        XCTAssertEqual(Set(l.glyphs.map(\.y)).count, 1)
    }

    func testATightenedLineFitsMoreGlyphsToAColumnBeforeWrapping() {
        // Enough kana that the classic pitch needs a second column but the tightened one does not.
        // Classic: 10 cells of M in 9.5M. Micro: 1.18M (head) + 8 · 0.9M + M ≈ 9.26M.
        var area = microArea
        area.bottom = microArea.top + microM * 9.5
        let text = String(repeating: "あ", count: 10)
        XCTAssertEqual(microLayout(text, microDirection(), area: area, micro: false).columns, 2)
        XCTAssertEqual(microLayout(text, microDirection(), area: area, micro: true).columns, 1)
    }

    func testTheSizeStepIsJudgedOnTheMicroTypesetGlyphsAndEveryGlyphStaysInTheArea() {
        let texts = [
            "灯の港にLumoが来る夜をひとつ数えて",
            String(repeating: "かもめ", count: 12),
            String(repeating: "窓をAbcで拭く", count: 4),
        ]
        let directions = [
            microDirection(),
            microDirection(orientation: .horizontal),
            microDirection(size: .xl),
        ]
        for text in texts {
            for direction in directions {
                let l = microLayout(text, direction, micro: true)
                XCTAssertTrue(l.columns <= 2 || l.sizePx == microXs)
                if l.sizePx > microXs {
                    XCTAssertGreaterThanOrEqual(l.bounds.x, microArea.left - 1e-6)
                    XCTAssertGreaterThanOrEqual(l.bounds.y, microArea.top - 1e-6)
                    XCTAssertLessThanOrEqual(l.bounds.x + l.bounds.width, microArea.right + 1e-6)
                    XCTAssertLessThanOrEqual(l.bounds.y + l.bounds.height, microArea.bottom + 1e-6)
                }
            }
        }
    }

    func testEmphasisKeepsItsOneStepUpSizeUnderMicroTypesetting() {
        let l = microLayout("灯の港", microDirection(emphasis: [0, 1]), micro: true)
        let large = 390 * DirectionSize.l.ratio
        XCTAssertEqual(l.glyphs[0].sizePx, large, accuracy: closeTo)
        XCTAssertEqual(l.glyphs[1].sizePx, large, accuracy: closeTo)
        XCTAssertEqual(l.glyphs[2].sizePx, microM, accuracy: closeTo)
    }
}
