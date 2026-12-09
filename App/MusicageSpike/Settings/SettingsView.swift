import MusicageCore
import SwiftUI

/// The settings sheet (src/components/SettingsSheet.tsx). A bottom sheet:
/// the heading, the stage preferences the Swift product already had, a
/// development block with the doorway to the measurement surface, and a
/// close button. The Expo sheet's auto-recognition row is gone: with no
/// recognize button, reading the song is always automatic (the stored
/// `autoRecognize` value is kept in the file and ignored). Sizes are
/// the Expo sheet's: 24pt padding (40pt at the foot), 14pt gaps, heading
/// 15pt / tracking 2, label 14pt, description 12pt / 19pt line height,
/// development heading 10pt / tracking 1 over a hairline rule. The
/// sheet's ground is the palette's surface colour, set by the caller.
struct SettingsView: View {
    @Bindable var settings: SettingsModel
    let theme: ChromeTheme
    /// The stage model and the renderer's clock diagnostic, for the
    /// development block's pattern reading (patternReading.ts) and stage
    /// triage lines. Optional so previews and other callers can omit them.
    var model: StageModel? = nil
    var stageDiagnostic: String? = nil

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
                    if let model {
                        // The build 15c line parts tried over the song in
                        // turn (LinePartsSampler.swift); from the next line on.
                        Toggle("15c の部品を順に試す", isOn: Binding(
                            get: { model.linePartsSampler },
                            set: { model.linePartsSampler = $0 }
                        ))
                        .font(chromeFont(weight: .regular, size: 14))
                        .foregroundStyle(theme.ink)
                        .tint(theme.accent)
                        // BRIEF15's device tools, off by default and never
                        // saved: the numbers overlay, the pattern override
                        // and drawing as if Reduce Motion were off.
                        Toggle("診断オーバーレイ", isOn: Binding(
                            get: { model.diagnosticsOverlay },
                            set: { model.diagnosticsOverlay = $0 }
                        ))
                        .font(chromeFont(weight: .regular, size: 14))
                        .foregroundStyle(theme.ink)
                        .tint(theme.accent)
                        HStack {
                            Text("パターン")
                                .font(chromeFont(weight: .regular, size: 14))
                                .foregroundStyle(theme.ink)
                            Spacer()
                            Picker("パターン", selection: Binding(
                                get: { model.patternOverride },
                                set: { model.patternOverride = $0 }
                            )) {
                                Text("自動").tag(VisualizerKey?.none)
                                ForEach(VisualizerKey.allCases, id: \.self) { key in
                                    Text(key.rawValue).tag(VisualizerKey?.some(key))
                                }
                            }
                            .pickerStyle(.menu)
                            .tint(theme.ink)
                        }
                        Toggle("視差効果を減らすを無視", isOn: Binding(
                            get: { model.ignoreSystemReduceMotion },
                            set: { model.ignoreSystemReduceMotion = $0 }
                        ))
                        .font(chromeFont(weight: .regular, size: 14))
                        .foregroundStyle(theme.ink)
                        .tint(theme.accent)
                        // The pattern reading (patternReading.ts): why the
                        // stage's visualizer pattern is what it is.
                        ForEach(patternReadingLines(model.patternReading), id: \.self) { line in
                            Text(line)
                                .font(chromeFont(weight: .regular, size: 12))
                                .foregroundStyle(theme.inkMuted)
                        }
                    }
                    if let stageDiagnostic {
                        Text(stageDiagnostic)
                            .font(chromeFont(weight: .regular, size: 12))
                            .foregroundStyle(theme.inkMuted)
                    }
                    if let cue = model?.lastFollowCue {
                        // Which of the follower's rules asked ShazamKit
                        // last (songFollow.ts cues).
                        Text("追従の合図: \(cue)")
                            .font(chromeFont(weight: .regular, size: 12))
                            .foregroundStyle(theme.inkMuted)
                    }
                    if let diagnostic = model?.matchDiagnostic {
                        Text("照合の詳細: \(diagnostic)")
                            .font(chromeFont(weight: .regular, size: 12))
                            .foregroundStyle(theme.inkMuted)
                    }
                    ChromeButton(label: "閉じる", theme: theme) { dismiss() }
                }
                .padding(24)
                .padding(.bottom, 16)
            }
        }
    }
}
