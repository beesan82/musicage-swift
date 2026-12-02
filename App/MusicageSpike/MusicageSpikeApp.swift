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

/// The product's root: one screen, the stage (src/app/MusicageApp.tsx).
/// The ear and the settings are reached from the stage's bottom controls;
/// the development measurement surface is reached from the settings sheet.
struct RootView: View {
    let stageModel: StageModel
    let settingsModel: SettingsModel

    var body: some View {
        StageView(model: stageModel, settings: settingsModel)
    }
}
