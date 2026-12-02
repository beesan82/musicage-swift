import MusicageCore
import SwiftUI

/// The chrome theme (src/theme/chrome.ts in the Expo repo): every colour
/// comes from the stage palette so the chrome is printed with the same
/// ink and spot colour as the stage.
struct ChromeTheme {
    /// Wordmark, button text, sheet heading and labels.
    var ink: Color
    /// Status word, messages, descriptions.
    var inkMuted: Color
    /// Button and sheet rules.
    var border: Color
    /// Status dot, primary button rule, Switch.
    var accent: Color
    /// Settings sheet ground.
    var surface: Color
    /// Button ground and modal veil.
    var scrim: Color
    /// Pressed button ground.
    var pressed: Color
}

func chromeTheme(palette: Palette) -> ChromeTheme {
    ChromeTheme(
        ink: chromeColor(palette.ink),
        inkMuted: chromeColor(mixHex(palette.ink, palette.background, 0.45)),
        border: chromeColor(mixHex(palette.ink, palette.background, 0.65)),
        accent: chromeColor(palette.accent),
        surface: chromeColor(mixHex(palette.background, palette.ink, 0.06)),
        scrim: chromeColor(palette.background).opacity(0.6),
        pressed: chromeColor(palette.accent).opacity(0.18)
    )
}

/// '#RRGGBB' -> Color (hexToRgb01 in MusicageCore).
func chromeColor(_ hex: String) -> Color {
    guard let rgb = hexToRgb01(hex) else { return .white }
    return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
}

/// The gothic face at a weight (chromeFont in chrome.ts): the bundled
/// ZenKakuGothicNew, or the system font at the matching weight until then.
func chromeFont(weight: FontWeight, size: Double) -> Font {
    let file = SpikeFont.file(fontKey: FontKey.gothic.rawValue, weight: weight.rawValue)
    if let name = SpikeFontLoader.postScriptName(forFile: file) {
        return .custom(name, size: size)
    }
    return .system(size: size, weight: weight == .bold ? .bold : .regular)
}
