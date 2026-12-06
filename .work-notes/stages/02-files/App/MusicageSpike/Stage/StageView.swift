import MusicageCore
import SwiftUI

/// The stage: the product's main screen, and now its only screen
/// (src/app/MusicageApp.tsx). A full-bleed Canvas (texture ground, the
/// current lyric line or the idle clock, the band meter, the caption row)
/// with the nameplate / plain lyric sheet as overlays when the recognized
/// song has no timed lyrics, the wordmark row at the top, and the
/// controls stack at the bottom. Tapping the empty stage hides the
/// bottom controls so the object can sit next to a record with nothing
/// but the picture and the words.
struct StageView: View {
    let model: StageModel
    let settings: SettingsModel

    @State private var renderer = StageRenderer()
    @State private var controlsVisible = true
    @State private var settingsVisible = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let theme = chromeTheme(palette: model.direction?.palette ?? .defaultPalette)
        GeometryReader { geo in
            ZStack {
                // The toggle lives on the stage layer itself, under the
                // chrome: taps on the controls reach the buttons, taps on
                // the empty stage reach this.
                TimelineView(.animation) { timeline in
                    Canvas { context, size in
                        renderer.draw(
                            model: model,
                            settings: settings.settings,
                            in: &context,
                            size: size,
                            insets: geo.safeAreaInsets,
                            date: timeline.date,
                            reduceMotion: reduceMotion
                        )
                    }
                }
                .onTapGesture {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        controlsVisible.toggle()
                    }
                }
                overlay(size: geo.size, insets: geo.safeAreaInsets)
                VStack(spacing: 0) {
                    WordmarkRow(model: model, theme: theme)
                        .padding(.top, geo.safeAreaInsets.top)
                    Spacer()
                    ControlsStackView(model: model, theme: theme) {
                        settingsVisible = true
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, geo.safeAreaInsets.bottom + 18)
                    .opacity(controlsVisible ? 1 : 0)
                    .disabled(!controlsVisible)
                }
            }
        }
        .ignoresSafeArea()
        // An open app listens: the mic starts with the stage and again
        // whenever the app comes back to the front (a no-op while it is
        // already listening; after a refusal it asks once more, which is
        // how a permission granted in the Settings app is picked up).
        .onAppear { model.start() }
        .onChange(of: scenePhase) {
            if scenePhase == .active { model.start() }
        }
        .sheet(isPresented: $settingsVisible) {
            SettingsView(settings: settings, theme: theme, model: model, stageDiagnostic: renderer.clockDiagnostic)
                .presentationBackground(theme.surface)
        }
    }

    @ViewBuilder
    private func overlay(size: CGSize, insets: EdgeInsets) -> some View {
        switch stageSourceKind(model: model) {
        case .unsynced:
            if let track = model.recognition.result?.track {
                NameplateView(track: track, direction: model.direction, width: size.width)
                    .padding(.top, insets.top)
                    .padding(.bottom, insets.bottom)
            }
        case .plain:
            if let result = model.recognition.result, case .plain(let track, let text) = result {
                PlainSheetView(track: track, text: text, direction: model.direction, width: size.width)
                    .padding(.top, insets.top + 24)
                    .padding(.bottom, insets.bottom + 56)
                    .padding(.horizontal, size.width * 0.06)
            }
        case .idle, .synced:
            EmptyView()
        }
    }
}

/// The nameplate for a song whose lyrics could not be synced: the title
/// and artist, named plainly, over the meter and the caption note.
private struct NameplateView: View {
    let track: Track
    let direction: SongDirection?
    let width: Double

    var body: some View {
        let palette = direction?.palette ?? .defaultPalette
        let fontKey = direction?.lines.first?.font ?? .gothic
        VStack(spacing: 14) {
            Spacer()
            Text(track.title)
                .font(stageFont(fontKey, size: width * DirectionSize.l.ratio))
                .foregroundStyle(color(palette.ink))
                .multilineTextAlignment(.center)
            Rectangle()
                .fill(color(palette.accent))
                .frame(width: 12, height: 2)
            Text(track.artist)
                .font(stageFont(.gothic, size: width * DirectionSize.s.ratio))
                .foregroundStyle(color(palette.ink))
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

/// The plain lyric sheet: the whole unsynced text under the song's name,
/// with the caption note the Canvas draws at the foot.
private struct PlainSheetView: View {
    let track: Track
    let text: String
    let direction: SongDirection?
    let width: Double

    var body: some View {
        let palette = direction?.palette ?? .defaultPalette
        let fontKey = direction?.lines.first?.font ?? .gothic
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(track.title)
                    .font(stageFont(fontKey, size: width * DirectionSize.s.ratio))
                    .foregroundStyle(color(palette.ink))
                Text(track.artist)
                    .font(stageFont(.gothic, size: width * DirectionSize.xs.ratio))
                    .foregroundStyle(color(palette.ink))
                Rectangle()
                    .fill(color(palette.accent))
                    .frame(width: 12, height: 2)
                Text(text)
                    .font(stageFont(fontKey, size: width * DirectionSize.s.ratio))
                    .foregroundStyle(color(palette.ink))
                    .lineSpacing(6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The song's face as a SwiftUI font, via the registered bundled files.
private func stageFont(_ key: FontKey, size: Double) -> Font {
    let file = SpikeFont.file(fontKey: key.rawValue, weight: FontWeight.regular.rawValue)
    if let name = SpikeFontLoader.postScriptName(forFile: file) {
        return .custom(name, size: size)
    }
    return .system(size: size)
}

private func color(_ hex: String) -> Color {
    guard let rgb = hexToRgb01(hex) else { return .white }
    return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
}
