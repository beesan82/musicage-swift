import SwiftUI

@main
struct MusicageSpikeApp: App {
    @State private var stageModel: StageModel
    @State private var settingsModel: SettingsModel

    init() {
        // The bundled faces, registered for the sheet and nameplate text.
        SpikeFontLoader.registerAll()
        // Watch companion link (WATCH.md). No-op without a paired watch.
        PhoneWatchBridge.shared.activate()

        let settings = SettingsModel()
        _settingsModel = State(initialValue: settings)
        _stageModel = State(initialValue: StageModel(settingsModel: settings))
    }

    var body: some Scene {
        WindowGroup {
            RootView(stageModel: stageModel, settingsModel: settingsModel)
                .preferredColorScheme(.dark)
        }
    }
}

/// The product's tabs: the stage first, then the ear / status, the
/// settings, and the development measurement surface.
struct RootView: View {
    let stageModel: StageModel
    let settingsModel: SettingsModel

    var body: some View {
        TabView {
            StageView(model: stageModel, settings: settingsModel)
                .tabItem { Label("舞台", systemImage: "music.quarternote.3") }
            EarStatusView(model: stageModel, settings: settingsModel)
                .tabItem { Label("耳", systemImage: "ear") }
            SettingsView(settings: settingsModel)
                .tabItem { Label("設定", systemImage: "gearshape") }
            MeasureSpikeView()
                .tabItem { Label("計測", systemImage: "ruler") }
        }
    }
}
