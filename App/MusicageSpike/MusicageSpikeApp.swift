import SwiftUI

@main
struct MusicageSpikeApp: App {
    init() {
        // Watch companion link (WATCH.md). No-op without a paired watch.
        PhoneWatchBridge.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.dark)
        }
    }
}

/// Three spike screens (SPIKE.md): glyph animation + fps, Core Text
/// measurement against the golden file, and the ear on its own.
struct RootView: View {
    var body: some View {
        TabView {
            GlyphSpikeView()
                .tabItem { Label("字形", systemImage: "textformat") }
            MeasureSpikeView()
                .tabItem { Label("計測", systemImage: "ruler") }
            EarSpikeView()
                .tabItem { Label("耳", systemImage: "waveform") }
        }
    }
}
