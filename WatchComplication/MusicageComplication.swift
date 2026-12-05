import SwiftUI
import WidgetKit

/// The watch-face complication: a launcher and nothing more (WATCH.md).
///
/// It puts the MUSICAGE name on the face; a tap opens the watch app,
/// which is what WidgetKit does for an accessory widget that carries no
/// link of its own. It reads no song state and no lyrics: there is no
/// App Group, and the single entry never changes.
///
/// The look follows the watch app's nameplate: the system serif, some
/// air around it, one colour. The face decides the colour (tint), so
/// nothing here names one.
@main
struct MusicageComplication: Widget {
    /// Stored by the system per placed complication; do not rename.
    private let kind = "MusicageLauncher"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: LauncherProvider()) { _ in
            LauncherView()
        }
        .configurationDisplayName("MUSICAGE")
        .description("MUSICAGE を開きます。")
        .supportedFamilies([
            .accessoryCircular,
            .accessoryRectangular,
            .accessoryInline,
        ])
    }
}

struct LauncherEntry: TimelineEntry {
    let date: Date
}

/// One static entry; the timeline never reloads.
struct LauncherProvider: TimelineProvider {
    func placeholder(in context: Context) -> LauncherEntry {
        LauncherEntry(date: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping (LauncherEntry) -> Void) {
        completion(LauncherEntry(date: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LauncherEntry>) -> Void) {
        completion(Timeline(entries: [LauncherEntry(date: Date())], policy: .never))
    }
}

struct LauncherView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        content
            // Required since watchOS 10; an accessory widget has no
            // background of its own to show.
            .containerBackground(for: .widget) {
                Color.clear
            }
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryCircular:
            circular
        case .accessoryRectangular:
            rectangular
        case .accessoryInline:
            // The face sets the inline font; only the word is ours.
            Text("MUSICAGE")
        default:
            // Not in supportedFamilies; kept so the switch is total.
            Text("MUSICAGE")
        }
    }

    /// The small slot: the wordmark does not fit a circle, so the
    /// initial stands for it, on the system's accessory backdrop.
    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            Text("M")
                .font(.system(size: 24, weight: .medium, design: .serif))
                .minimumScaleFactor(0.6)
                .widgetAccentable()
        }
    }

    /// The large slot: the wordmark, letterspaced, with a short rule
    /// under it and the rest left empty.
    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("MUSICAGE")
                .font(.system(size: 19, weight: .medium, design: .serif))
                .tracking(2.5)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .widgetAccentable()
            Rectangle()
                .frame(width: 26, height: 1)
                .opacity(0.5)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}
