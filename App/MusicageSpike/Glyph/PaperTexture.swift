import MusicageCore
import SwiftUI

/// Drives the `paper` texture (TextureShaders.metal, the Metal port of the
/// Expo app's paper + shader prelude) from the glyph tab's simulated beat.
///
/// Uniform sources, against the Expo app's TextureBackground:
/// - pulse / low: the spike's simulated beat (120 BPM grid, slow sine low
///   band) — the same values the glyph motion already uses.
/// - energy: the same sine stands in for the beat engine's energy follower
///   (the spike has no engine); it drives both the calm/lively crossfade
///   and the lamp's target.
/// - lamp: a first-order follower (SurfaceModel.followToward, tau 800 ms)
///   toward SurfaceModel.lampTarget, updated once per drawn frame, in the
///   same spirit as the frame probes.
/// - focus: SurfaceModel.idleFocus (the stage has no line bounds to centre
///   on yet).
/// - background / light: the tab's ground colour and a warm lamp colour,
///   held to the surface model's numeric targets by SurfaceModelTests.
/// - drop: always 0 (no recognition drop on this tab).
final class PaperTextureDriver {
    private var lamp: Double = 0
    private var lastDate: Date?

    static let background = Rgb01(r: 0.05, g: 0.045, b: 0.04)
    static let light = Rgb01(r: 0.92, g: 0.80, b: 0.58)

    func shader(size: CGSize, date: Date, pulse: Double, energy: Double, low: Double) -> Shader {
        let dtMs = lastDate.map { date.timeIntervalSince($0) * 1000 } ?? 0
        lastDate = date
        lamp = SurfaceModel.followToward(
            current: lamp,
            target: SurfaceModel.lampTarget(silence: 0, energy: energy),
            dtMs: dtMs,
            tauMs: SurfaceModel.lampTauMs
        )
        let bg = Self.background
        let li = Self.light
        let focus = SurfaceModel.idleFocus
        return ShaderLibrary.paperTexture(
            .float2(size),
            .float(Float(pulse)),
            .float(Float(energy)),
            .float(Float(low)),
            .float(1), // confidence: the simulated grid is sure of itself
            .float(0), // drop
            .float(Float(bg.r)), .float(Float(bg.g)), .float(Float(bg.b)),
            .float(Float(li.r)), .float(Float(li.g)), .float(Float(li.b)),
            .float2(CGPoint(x: focus.x, y: focus.y)),
            .float(Float(lamp))
        )
    }
}
