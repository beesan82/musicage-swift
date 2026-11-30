import SwiftUI

@main
struct MusicageWatchApp: App {
    init() {
        WatchSession.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            WatchContentView()
                .preferredColorScheme(.dark)
        }
    }
}
