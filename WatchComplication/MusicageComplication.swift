import SwiftUI
import WidgetKit

/// The watch-face complication: a launcher and nothing more (WATCH.md).
///
/// It puts the MUSICAGE mark on the face; a tap opens the watch app,
/// which is what WidgetKit does for an accessory widget that carries no
/// link of its own. It reads no song state and no lyrics: there is no
/// App Group, and the single entry never changes.
///
/// The look: the app's band meter as a still mark (upright bars of
/// different heights, drawn as a shape), with the wordmark in the system
/// serif where there is room for it. The face decides the colour (tint),
/// so nothing here names one.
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

    /// The small slot: the wordmark does not fit a circle, so the meter
    /// bars stand for it, on the system's accessory backdrop. No letter.
    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            MeterBars()
                .frame(width: 24, height: 22)
                .widgetAccentable()
        }
    }

    /// The large slot: the meter bars, then the wordmark, letterspaced;
    /// the rest is left empty. The bars take the face's accent and the
    /// word stays in the face's plain tone.
    private var rectangular: some View {
        HStack(alignment: .center, spacing: 9) {
            MeterBars()
                .frame(width: 24, height: 24)
                .widgetAccentable()
            Text("MUSICAGE")
                .font(.system(size: 17, weight: .medium, design: .serif))
                .tracking(2)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// The mark: four upright bars of different heights standing on one
/// baseline, after the band meter of the app. It is a still drawing — it
/// shows no level and never moves.
///
/// The shape fills whatever frame it is given: the bars share the width
/// (a gap is 0.6 of a bar) and each height is a fraction of the frame's.
/// The heights are deliberately not in order, so the mark does not read
/// as a signal-strength or volume symbol. At the 24 pt width used above a
/// bar is about 4 pt wide and neighbouring bars differ by at least 7 pt
/// in height.
struct MeterBars: Shape {
    /// Bar heights as fractions of the frame's height, left to right.
    static let levels: [CGFloat] = [0.5, 1.0, 0.68, 0.36]
    /// A gap between two bars, as a fraction of a bar's width.
    static let gapRatio: CGFloat = 0.6

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let count = CGFloat(Self.levels.count)
        let barWidth = rect.width / (count + (count - 1) * Self.gapRatio)
        let step = barWidth * (1 + Self.gapRatio)
        let corner = barWidth * 0.3
        for (index, level) in Self.levels.enumerated() {
            let height = max(barWidth, rect.height * level)
            let bar = CGRect(
                x: rect.minX + CGFloat(index) * step,
                y: rect.maxY - height,
                width: barWidth,
                height: height
            )
            path.addRoundedRect(in: bar, cornerSize: CGSize(width: corner, height: corner))
        }
        return path
    }
}
