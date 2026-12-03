import Foundation

// Port of react-native-reanimated's interpolateColor on its default path
// (colour space RGB, gamma 2.2), the mix every colour in the Expo
// stage's surgeColors.ts goes through (node_modules/react-native-reanimated/
// src/interpolateColor.ts, read in the Expo repo): each channel is taken
// to linear light with gamma 2.2, mixed there, and brought back with
// Math.round(pow(x, 1 / 2.2) * 255). The palette's own mixHex (sRGB values
// mixed as they are) stays for what Expo mixes with palettes.ts mixHex:
// the lamp colour and the chrome.

/// The gamma reanimated's interpolateColor uses by default.
public let colorMixGamma: Double = 2.2

/// `from` at t = 0, `to` at t = 1, mixed in gamma 2.2 (interpolateColor(t,
/// [0, 1], [from, to])). t is clamped to 0...1 (Extrapolation.CLAMP).
/// Both colours are '#RRGGBB'; the result is '#RRGGBB', upper case.
public func interpolateColorGamma(_ t: Double, from: String, to: String) -> String {
    let progress = t.isNaN ? 0 : min(1, max(0, t))
    let a = hexToRgb255(from)
    let b = hexToRgb255(to)
    let pairs = [(a.0, b.0), (a.1, b.1), (a.2, b.2)]
    let channels = pairs.map { pair -> Double in
        let la = pow(Double(pair.0) / 255, colorMixGamma)
        let lb = pow(Double(pair.1) / 255, colorMixGamma)
        let linear = la + (lb - la) * progress
        // Math.round: half up. Every value here is >= 0, where Swift's
        // .rounded() (half away from zero) gives the same.
        return (pow(linear, 1 / colorMixGamma) * 255).rounded()
    }
    return rgb255ToHex(channels)
}
