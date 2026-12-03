import MusicageCore
import SwiftUI

/// One frame's texture inputs, as TextureBackground feeds the Expo stage's
/// shaders. Colours are the palette's background and lamp colour; `focus`
/// is the lamp's target centre in uv (the current line's bounds centre, or
/// the idle rest point); `timeSeconds` is the stage clock in seconds, held
/// at 0 under reduced motion (the grain then freezes, as in the original).
struct TextureUniforms {
    var pulse: Double = 0
    var energy: Double = 0
    var low: Double = 0
    var mid: Double = 0
    var high: Double = 0
    var confidence: Double = 0
    var drop: Double = 0
    var background: Rgb01 = Rgb01(r: 0.043, g: 0.043, b: 0.047)
    var light: Rgb01 = Rgb01(r: 0.85, g: 0.80, b: 0.68)
    var focus: UvPoint = SurfaceModel.idleFocus
    /// 1 while the room is silent (the lamp shuts), 0 with sound.
    var silence: Double = 1
    var timeSeconds: Double = 0
}

/// Drives all four Metal textures (TextureShaders.metal) for the stage:
/// the lamp, focus and colour followers of SurfaceModel (taus 800 / 600 /
/// 400 ms), updated once per drawn frame like the frame probes. The lab
/// view keeps its own PaperTextureDriver; this one serves the product
/// stage, where the beat, the palette and the drop are real.
final class TextureDriver {
    private var lamp: Double = 0
    private var focus: UvPoint = SurfaceModel.idleFocus
    private var background: Rgb01?
    private var light: Rgb01?
    private var lastDate: Date?

    /// `reducedMotion`: the lamp is held at `reducedMotionLamp` and the
    /// focus and the two colours jump to their targets instead of
    /// following them (TextureBackground.tsx under reduced motion).
    func shader(
        kind: TextureKind, size: CGSize, date: Date, uniforms u: TextureUniforms,
        reducedMotion: Bool = false
    ) -> Shader {
        let dtMs = lastDate.map { date.timeIntervalSince($0) * 1000 } ?? 0
        lastDate = date
        if reducedMotion {
            lamp = reducedMotionLamp
            focus = u.focus
            background = u.background
            light = u.light
        } else {
            lamp = SurfaceModel.followToward(
                current: lamp,
                target: SurfaceModel.lampTarget(silence: u.silence, energy: u.energy),
                dtMs: dtMs,
                tauMs: SurfaceModel.lampTauMs
            )
            focus = UvPoint(
                x: SurfaceModel.followToward(current: focus.x, target: u.focus.x, dtMs: dtMs, tauMs: SurfaceModel.focusTauMs),
                y: SurfaceModel.followToward(current: focus.y, target: u.focus.y, dtMs: dtMs, tauMs: SurfaceModel.focusTauMs)
            )
            background = followColor(background ?? u.background, toward: u.background, dtMs: dtMs)
            light = followColor(light ?? u.light, toward: u.light, dtMs: dtMs)
        }
        let bg = background ?? u.background
        let li = light ?? u.light
        let focusPoint = CGPoint(x: focus.x, y: focus.y)

        switch kind {
        case .paper:
            return ShaderLibrary.paperTexture(
                .float2(size),
                .float(Float(u.pulse)),
                .float(Float(u.energy)),
                .float(Float(u.low)),
                .float(Float(u.confidence)),
                .float(Float(u.drop)),
                .float(Float(bg.r)), .float(Float(bg.g)), .float(Float(bg.b)),
                .float(Float(li.r)), .float(Float(li.g)), .float(Float(li.b)),
                .float2(focusPoint),
                .float(Float(lamp))
            )
        case .grain:
            return ShaderLibrary.grainTexture(
                .float2(size),
                .float(Float(u.timeSeconds)),
                .float(Float(u.pulse)),
                .float(Float(u.energy)),
                .float(Float(u.high)),
                .float(Float(u.confidence)),
                .float(Float(u.drop)),
                .float(Float(bg.r)), .float(Float(bg.g)), .float(Float(bg.b)),
                .float(Float(li.r)), .float(Float(li.g)), .float(Float(li.b)),
                .float2(focusPoint),
                .float(Float(lamp))
            )
        case .void:
            return ShaderLibrary.voidTexture(
                .float2(size),
                .float(Float(u.timeSeconds)),
                .float(Float(u.pulse)),
                .float(Float(u.energy)),
                .float(Float(u.confidence)),
                .float(Float(u.drop)),
                .float(Float(bg.r)), .float(Float(bg.g)), .float(Float(bg.b)),
                .float(Float(li.r)), .float(Float(li.g)), .float(Float(li.b)),
                .float2(focusPoint),
                .float(Float(lamp))
            )
        case .scan:
            return ShaderLibrary.scanTexture(
                .float2(size),
                .float(Float(u.timeSeconds)),
                .float(Float(u.pulse)),
                .float(Float(u.energy)),
                .float(Float(u.mid)),
                .float(Float(u.confidence)),
                .float(Float(u.drop)),
                .float(Float(bg.r)), .float(Float(bg.g)), .float(Float(bg.b)),
                .float(Float(li.r)), .float(Float(li.g)), .float(Float(li.b)),
                .float2(focusPoint),
                .float(Float(lamp))
            )
        }
    }

    private func followColor(_ current: Rgb01, toward target: Rgb01, dtMs: Double) -> Rgb01 {
        Rgb01(
            r: SurfaceModel.followToward(current: current.r, target: target.r, dtMs: dtMs, tauMs: SurfaceModel.colorTauMs),
            g: SurfaceModel.followToward(current: current.g, target: target.g, dtMs: dtMs, tauMs: SurfaceModel.colorTauMs),
            b: SurfaceModel.followToward(current: current.b, target: target.b, dtMs: dtMs, tauMs: SurfaceModel.colorTauMs)
        )
    }
}

/// dropDip in textureShader.ts: the recognition drop's dip, 0..1, `sinceMs`
/// after the drop fired — sinks to black within 80 ms, recovers linearly by
/// 500 ms, 0 before and after.
public func dropDipAmount(sinceMs: Double) -> Double {
    if sinceMs <= 0 || sinceMs >= 500 { return 0 }
    if sinceMs < 80 { return sinceMs / 80 }
    return 1 - (sinceMs - 80) / 420
}
