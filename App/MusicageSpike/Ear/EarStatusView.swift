import MusicageCore
import SwiftUI

/// The ear / status tab: the listening controls, the recognition state
/// in words, the current song, and what the beat engine hears. The stage
/// model is shared with the stage tab.
struct EarStatusView: View {
    let model: StageModel
    @Bindable var settings: SettingsModel

    var body: some View {
        NavigationStack {
            Form {
                Section("聴き取り") {
                    Toggle("曲の自動読み取り", isOn: $settings.settings.autoRecognize)
                    HStack {
                        Button(model.listening ? "止める" : "聴く") {
                            if model.listening { model.stop() } else { model.start() }
                        }
                        .buttonStyle(.borderedProminent)
                        Spacer()
                        Button("曲を当てる") { model.recognize() }
                            .buttonStyle(.bordered)
                            .disabled(!model.listening || model.recognition.phase == .listening)
                    }
                    LabeledContent("状態", value: model.listening ? "聴き取り中" : "停止中")
                }

                Section("認識") {
                    LabeledContent("段階", value: phaseText)
                    if let track = model.recognition.result?.track {
                        LabeledContent("曲", value: track.title)
                        LabeledContent("アーティスト", value: track.artist)
                    }
                    if let message = model.recognition.message {
                        Text(message)
                            .foregroundStyle(.secondary)
                        if model.recognition.retryable {
                            Button("もう一度試す") { model.recognize() }
                        }
                    }
                    if let error = model.lastError {
                        Text(error)
                            .foregroundStyle(.red)
                    }
                }

                Section("拍") {
                    LabeledContent("テンポ", value: tempoText)
                    LabeledContent("小節", value: "\(model.beat.bar)")
                    LabeledContent("無音", value: model.beat.silence ? "はい" : "いいえ")
                    bandMeter
                }

                Section {
                    Text("音声そのものは端末の外に出ません。曲の照合には Shazam のフィンガープリントだけを使い、歌詞は LRCLIB から曲名で取得します。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("耳")
            .onAppear { model.start() }
        }
    }

    private var phaseText: String {
        switch model.recognition.phase {
        case .idle: return "待機中"
        case .listening: return "照合中…"
        case .resolvingLyrics: return "歌詞を探しています…"
        case .error: return "エラー"
        case .unavailable: return "利用不可"
        }
    }

    private var tempoText: String {
        guard let period = model.beat.periodMs, period > 0 else { return "—" }
        let bpm = 60_000 / period
        return String(format: "%.0f BPM（信頼度 %.0f%%）", bpm, model.beat.confidence * 100)
    }

    /// The three band levels the ear hears, as standing bars.
    private var bandMeter: some View {
        HStack(alignment: .bottom, spacing: 18) {
            bandBar("低", Double(model.frame?.low ?? 0))
            bandBar("中", Double(model.frame?.mid ?? 0))
            bandBar("高", Double(model.frame?.high ?? 0))
            Spacer()
        }
        .frame(height: 44)
    }

    private func bandBar(_ label: String, _ value: Double) -> some View {
        VStack(spacing: 4) {
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.secondary.opacity(0.2))
                    .frame(width: 26, height: 30)
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.accentColor)
                    .frame(width: 26, height: max(2, min(1, value * 4)) * 30)
            }
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}
