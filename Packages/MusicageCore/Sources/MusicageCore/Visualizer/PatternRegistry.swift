import Foundation

// Port of the data half of src/visualizer/registry.tsx (Expo repo, as of
// build 15b step 2): which patterns have a renderer, and each one's worst
// case at the standard presence and on the nameplate, so the brightness
// caps stay checked by the tests. The drawing itself is PatternScene.swift
// (what to draw) and the app's StageRenderer (how). Every key has a renderer
// since BRIEF25 drew `stipple` (Expo c6539cd). The fallback stays for a key
// that loses its entry: a pattern without a renderer is drawn as `bars`
// (planStageVisualizer; on the nameplate as its stand-in).

public struct PatternRenderer: Equatable, Sendable {
    /// Its worst case at the standard presence.
    public var budget: VisualizerBudget
    /// Its worst case on the nameplate.
    public var plateBudget: VisualizerBudget
}

public enum PatternRegistry {
    /// PATTERN_RENDERERS: the drawn patterns and their budgets.
    public static let renderers: [VisualizerKey: PatternRenderer] = [
        .bars: PatternRenderer(budget: meterBudget(.bars), plateBudget: meterBudget(.bars, .plate)),
        .barsBold: PatternRenderer(budget: meterBudget(.barsBold), plateBudget: meterBudget(.barsBold, .plate)),
        .wave: PatternRenderer(budget: waveBudget(), plateBudget: waveBudget(430, .plate)),
        .ripple: PatternRenderer(budget: rippleBudget(), plateBudget: rippleBudget(.plate)),
        .rain: PatternRenderer(budget: rainBudget(), plateBudget: rainBudget(.plate)),
        .lantern: PatternRenderer(budget: lanternBudget(), plateBudget: lanternBudget(.plate)),
        .stipple: PatternRenderer(budget: stippleBudget(), plateBudget: stippleBudget(.plate)),
        .tatewaku: PatternRenderer(budget: tatewakuBudget(), plateBudget: tatewakuBudget(430, 932, .plate)),
        .ring: PatternRenderer(budget: ringBudget(), plateBudget: ringBudget(430, 932, .plate)),
        .landscape: PatternRenderer(budget: landscapeBudget(), plateBudget: landscapeBudget(430, 932, .plate)),
    ]

    /// Whether the pattern has a renderer yet. (isDrawable.)
    public static func isDrawable(_ key: VisualizerKey) -> Bool {
        renderers[key] != nil
    }

    /// The key whose renderer draws `key`: itself, or `bars` while it has
    /// none. (rendererFor.)
    public static func rendererKey(_ key: VisualizerKey) -> VisualizerKey {
        isDrawable(key) ? key : VisualizerPatterns.defaultPattern
    }
}
