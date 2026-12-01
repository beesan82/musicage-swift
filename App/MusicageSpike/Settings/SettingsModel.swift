import MusicageCore
import Observation

/// The app's settings: MusicageSettings (MusicageCore) loaded from the
/// documents directory, saved on every change. `ready` flips when the load
/// lands; the auto-recognition must not fire before it (the Expo app's
/// settingsState guard: a not-yet-loaded default ON must not start a match
/// the user had actually turned off).
@MainActor
@Observable
final class SettingsModel {
    private(set) var ready = false
    var settings: MusicageSettings = .defaults {
        didSet {
            guard ready else { return }
            SettingsStore.save(settings)
        }
    }

    init() {
        Task { @MainActor in
            let loaded = SettingsStore.load()
            // Assign before `ready` so the load itself does not re-save.
            settings = loaded
            ready = true
        }
    }
}
