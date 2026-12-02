import MusicageCore
import SwiftUI

/// The settings sheet (src/components/SettingsSheet.tsx). A bottom sheet:
/// the heading, the auto-recognition row and its description, the stage
/// preferences the Swift product already had, a development block with
/// the doorway to the measurement surface, and a close button. Sizes are
/// the Expo sheet's: 24pt padding (40pt at the foot), 14pt gaps, heading
/// 15pt / tracking 2, label 14pt, description 12pt / 19pt line height,
/// development heading 10pt / tracking 1 over a hairline rule. The
/// sheet's ground is the palette's surface colour, set by the caller.
struct SettingsView: View {
    @Bindable var settings: SettingsModel
    let theme: ChromeTheme

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("設定")
                        .font(chromeFont(weight: .bold, size: 15))
                        .tracking(2)
                        .foregroundStyle(theme.ink)
                    HStack {
                        Text("曲の自動読み取り")
                            .font(chromeFont(weight: .regular, size: 14))
                            .foregroundStyle(theme.ink)
                        Spacer()
                        Toggle("", isOn: $settings.settings.autoRecognize)
                            .labelsHidden()
                            .tint(theme.accent)
                    }
                    Text("曲が終わった後や無音のあとに音が戻ったとき、自動で曲を読み取ります。")
                        .font(chromeFont(weight: .regular, size: 12))
                        .lineSpacing(7)
                        .foregroundStyle(theme.inkMuted)
                    HStack {
                        Text("質感")
                            .font(chromeFont(weight: .regular, size: 14))
                            .foregroundStyle(theme.ink)
                        Spacer()
                        Picker("質感", selection: $settings.settings.texturePreference) {
                            Text("自動（曲に合わせる）").tag(TexturePreference.auto)
                            Text("なし").tag(TexturePreference.none)
                            Text("紙").tag(TexturePreference.paper)
                            Text("粒子").tag(TexturePreference.grain)
                            Text("闇").tag(TexturePreference.void)
                            Text("走査").tag(TexturePreference.scan)
                        }
                        .pickerStyle(.menu)
                        .tint(theme.ink)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("文字の大きさ")
                                .font(chromeFont(weight: .regular, size: 14))
                                .foregroundStyle(theme.ink)
                            Spacer()
                            Text("\(Int(settings.settings.sizeScale * 100))%")
                                .font(chromeFont(weight: .regular, size: 14))
                                .foregroundStyle(theme.inkMuted)
                        }
                        Slider(value: $settings.settings.sizeScale, in: 0.8...1.25, step: 0.05)
                            .tint(theme.accent)
                    }
                    Toggle("前後の行を表示", isOn: $settings.settings.showContextLines)
                        .font(chromeFont(weight: .regular, size: 14))
                        .foregroundStyle(theme.ink)
                        .tint(theme.accent)
                    Rectangle()
                        .fill(theme.border)
                        .frame(height: 0.5)
                        .padding(.top, 10)
                    Text("開発用")
                        .font(chromeFont(weight: .regular, size: 10))
                        .tracking(1)
                        .foregroundStyle(theme.inkMuted)
                    NavigationLink {
                        MeasureSpikeView()
                    } label: {
                        HStack {
                            Text("計測")
                                .font(chromeFont(weight: .regular, size: 14))
                                .foregroundStyle(theme.ink)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(theme.inkMuted)
                        }
                    }
                    ChromeButton(label: "閉じる", theme: theme) { dismiss() }
                }
                .padding(24)
                .padding(.bottom, 16)
            }
        }
    }
}
