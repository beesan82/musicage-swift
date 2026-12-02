import SwiftUI

/// The chrome's single button (src/components/ChromeButton.tsx): a ruled
/// field on the stage, not a pill. Min height 48, 18pt side padding,
/// 14pt corner radius, 1pt rule (accent for the primary action, border
/// otherwise), 12pt bold label with 1.5 tracking in ink at 90%.
struct ChromeButtonStyle: ButtonStyle {
    let theme: ChromeTheme
    let primary: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(chromeFont(weight: .bold, size: 12))
            .tracking(1.5)
            .foregroundStyle(theme.ink.opacity(0.9))
            .frame(minHeight: 48)
            .padding(.horizontal, 18)
            .background(configuration.isPressed ? theme.pressed : theme.scrim)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(primary ? theme.accent : theme.border, lineWidth: 1)
            )
    }
}

struct ChromeButton: View {
    let label: String
    var primary = false
    var disabled = false
    let theme: ChromeTheme
    let action: () -> Void

    var body: some View {
        Button(label, action: action)
            .buttonStyle(ChromeButtonStyle(theme: theme, primary: primary))
            .disabled(disabled)
            .opacity(disabled ? 0.4 : 1)
    }
}
