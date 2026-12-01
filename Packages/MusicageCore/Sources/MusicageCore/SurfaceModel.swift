import Foundation

// Port of src/textures/surfaceModel.ts (Expo repo, commit 63e4e68): the TS
// twin of the texture shader prelude's lit surface, with the same constants
// (SURFACE_CONSTANTS in src/textures/textureShader.ts), plus the lamp's
// follower helpers. The Metal port of the `paper` texture
// (App/MusicageSpike/Glyph/TextureShaders.metal) computes the same numbers
// per pixel; this twin is what the tests hold to the spec's targets and what
// the app uses to drive the lamp uniform.
//
// Coordinates are uv (0..1, y down); colours are plain sRGB 0..1 numbers —
// the original never linearises, and neither does this port.

public struct Rgb01: Equatable, Sendable {
    public var r: Double
    public var g: Double
    public var b: Double

    public init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    public static func + (a: Rgb01, b: Rgb01) -> Rgb01 { Rgb01(r: a.r + b.r, g: a.g + b.g, b: a.b + b.b) }
    public static func * (c: Rgb01, s: Double) -> Rgb01 { Rgb01(r: c.r * s, g: c.g * s, b: c.b * s) }
    public static func * (c: Rgb01, o: Rgb01) -> Rgb01 { Rgb01(r: c.r * o.r, g: c.g * o.g, b: c.b * o.b) }
}

public struct UvPoint: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public enum SurfaceModel {
    // SURFACE_CONSTANTS (textureShader.ts).
    public static let lampRadius: Double = 1.0
    public static let lampGain: Double = 0.0375
    public static let lampBase: Double = 0.08
    public static let frameDark: Double = 0.45
    public static let pulseLift: Double = 0.02

    /// VOID_LAMP (void.ts): the void's sharper lamp.
    public static let voidLampBase: Double = 0.09
    public static let voidLampPower: Double = 1.6

    /// Where the lamp rests with no line on stage: centred, a little high.
    public static let idleFocus = UvPoint(x: 0.5, y: 0.42)

    /// Time constants of the lamp's slow followers.
    public static let lampTauMs: Double = 800
    public static let focusTauMs: Double = 600
    public static let colorTauMs: Double = 400

    static func clamp01(_ v: Double) -> Double { v < 0 ? 0 : (v > 1 ? 1 : v) }

    static func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
        let t = clamp01((x - edge0) / (edge1 - edge0))
        return t * t * (3 - 2 * t)
    }

    /// The pool: 1 at the focus, falling to 0 at lampRadius screen widths.
    /// `aspect` is height / width, so the pool is round on screen.
    public static func lampPool(uv: UvPoint, focus: UvPoint, aspect: Double) -> Double {
        let dx = uv.x - focus.x
        let dy = (uv.y - focus.y) * aspect
        return 1 - smoothstep(0, lampRadius, (dx * dx + dy * dy).squareRoot())
    }

    /// The pool centre's strength: base with the lamp shut, plus lampGain open.
    public static func lampStrength(base: Double, lamp: Double) -> Double {
        base + lampGain * clamp01(lamp)
    }

    /// The surface: the ground plus the lamp's colour in its pool.
    public static func surface(uv: UvPoint, focus: UvPoint, aspect: Double, background: Rgb01, light: Rgb01, lamp: Double) -> Rgb01 {
        background + light * (lampPool(uv: uv, focus: focus, aspect: aspect) * lampStrength(base: lampBase, lamp: lamp))
    }

    /// The void's surface: the pool gathered to its centre, a stronger base.
    public static func voidSurface(uv: UvPoint, focus: UvPoint, aspect: Double, background: Rgb01, light: Rgb01, lamp: Double) -> Rgb01 {
        let pool = pow(lampPool(uv: uv, focus: focus, aspect: aspect), voidLampPower)
        return background + light * (pool * lampStrength(base: voidLampBase, lamp: lamp))
    }

    /// The frame: the corners sink by frameDark so the sheet has an edge.
    public static func frame(uv: UvPoint) -> Double {
        let dx = uv.x - 0.5
        let dy = uv.y - 0.5
        let d = (dx * dx + dy * dy).squareRoot()
        return 1 - smoothstep(0.35, 0.8, d) * frameDark
    }

    /// The beat's lift: inside the pool only, gated by the confidence.
    public static func beatLift(uv: UvPoint, focus: UvPoint, aspect: Double, light: Rgb01, pulse: Double, confidence: Double) -> Rgb01 {
        let gate = clamp01(pulse * confidence)
        return light * (lampPool(uv: uv, focus: focus, aspect: aspect) * gate * pulseLift)
    }

    public enum LitKind: Sendable {
        case surface
        case void
    }

    /// A texture's colour before its material (material = 1): surface (or the
    /// void's), plus the beat lift, times the frame.
    public static func litColor(
        uv: UvPoint,
        focus: UvPoint,
        aspect: Double,
        background: Rgb01,
        light: Rgb01,
        lamp: Double,
        pulse: Double = 0,
        confidence: Double = 0,
        kind: LitKind = .surface
    ) -> Rgb01 {
        let base = kind == .void
            ? voidSurface(uv: uv, focus: focus, aspect: aspect, background: background, light: light, lamp: lamp)
            : surface(uv: uv, focus: focus, aspect: aspect, background: background, light: light, lamp: lamp)
        let lift = beatLift(uv: uv, focus: focus, aspect: aspect, light: light, pulse: pulse, confidence: confidence)
        return (base + lift) * frame(uv: uv)
    }

    /// Where the lamp's opening heads: shut in silence, otherwise 0.3
    /// opening to 1 with the energy. `silence` is 1 for silence, 0 for sound.
    public static func lampTarget(silence: Double, energy: Double) -> Double {
        if silence >= 0.5 { return 0 }
        return 0.3 + 0.7 * clamp01(energy)
    }

    /// One step of a first-order follower toward `target` over `dtMs`.
    public static func followToward(current: Double, target: Double, dtMs: Double, tauMs: Double) -> Double {
        if dtMs <= 0 { return current }
        return current + (target - current) * (1 - exp(-dtMs / tauMs))
    }
}
