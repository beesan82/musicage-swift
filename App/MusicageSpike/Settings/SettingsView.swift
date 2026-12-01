import MusicageCore
import SwiftUI

/// The settings tab. Every value persists through the same JSON store
/// the Expo version uses (Documents/musicage-settings.json).
struct SettingsView: View {
    @Bindable var settings: SettingsModel

    var body: some View {
        NavigationStack {
            Form {
                Section("認識") {
                    Toggle("曲の自動読み取り", isOn: $settings.settings.autoRecognize)
                    Text("オンにすると、アプリを開いている間、流れている曲を自動で読み取ります。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("舞台") {
                    Picker("質感", selection: $settings.settings.texturePreference) {
                        Text("自動（曲に合わせる）").tag(TexturePreference.auto)
                        Text("なし").tag(TexturePreference.none)
                        Text("紙").tag(TexturePreference.paper)
                        Text("粒子").tag(TexturePreference.grain)
                        Text("闇").tag(TexturePreference.void)
                        Text("走査").tag(TexturePreference.scan)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("文字の大きさ")
                            Spacer()
                            Text("\(Int(settings.settings.sizeScale * 100))%")
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $settings.settings.sizeScale, in: 0.8...1.25, step: 0.05)
                    }
                    Toggle("前後の行を表示", isOn: $settings.settings.showContextLines)
                }

                Section {
                    Text("音声そのものは端末の外に出ません。曲の照合には Shazam のフィンガープリントだけを使い、歌詞は LRCLIB から曲名で取得します。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("設定")
        }
    }
}
