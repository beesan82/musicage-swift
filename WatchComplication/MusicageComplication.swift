import MusicageCore
import SwiftUI
import WidgetKit

/// The watch-face complication: the song the watch app is following, and
/// the launcher when there is none (WATCH.md).
///
/// While the watch app follows a song with timed lyrics, the large slot
/// shows the title, small, over the line being sung, and the inline slot
/// shows the title. A song without timed lines shows its title only. With
/// no song — and always in the small round slot — it is the launcher it
/// was before: the MUSICAGE mark. A tap opens the watch app, which is
/// what WidgetKit does for an accessory widget that carries no link of
/// its own.
///
/// How the lines move: the watch app writes a snapshot into the App
/// Group's UserDefaults (the song's timed lines, and the song position at
/// one wall-clock moment) and asks for a reload. The provider turns that
/// into one timeline entry per line, each dated when the line starts, so
/// the system advances the face by itself. Nothing reloads per line. The
/// rules — entry dates, the cap, the closing launcher entry — are
/// `complicationPlan` in MusicageCore, where they are tested.
///
/// The look of the launcher: the app's band meter as a still mark
/// (upright bars of different heights, drawn as a shape), with the
/// wordmark in the system serif where there is room for it. The face
/// decides the colour (tint), so nothing here names one.
@main
struct MusicageComplication: Widget {
    /// Stored by the system per placed complication; do not rename. (It
    /// dates from when this was only a launcher.)
    private let kind = "MusicageLauncher"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FaceProvider()) { entry in
            FaceView(content: entry.content)
        }
        .configurationDisplayName("MUSICAGE")
        .description("再生中の曲名と歌詞を表示します。")
        .supportedFamilies([
            .accessoryCircular,
            .accessoryRectangular,
            .accessoryInline,
        ])
    }
}

struct FaceEntry: TimelineEntry {
    let date: Date
    let content: ComplicationContent
}

/// Builds the timeline from the snapshot the watch app left in the App
/// Group. With no snapshot (or no App Group) every answer is the launcher.
struct FaceProvider: TimelineProvider {
    func placeholder(in context: Context) -> FaceEntry {
        FaceEntry(date: Date(), content: .launcher)
    }

    func getSnapshot(in context: Context, completion: @escaping (FaceEntry) -> Void) {
        let now = Date()
        // The picker's preview shows the mark, not whatever is playing.
        guard !context.isPreview else {
            completion(FaceEntry(date: now, content: .launcher))
            return
        }
        let plan = complicationPlan(snapshot: ComplicationSnapshotStore().read(), now: now)
        completion(FaceEntry(date: now, content: plan.entries.first?.content ?? .launcher))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FaceEntry>) -> Void) {
        let plan = complicationPlan(snapshot: ComplicationSnapshotStore().read(), now: Date())
        let entries = plan.entries.map { FaceEntry(date: $0.date, content: $0.content) }
        // A timeline that holds the whole rest of the song never reloads
        // by itself: the watch app reloads when the snapshot changes. One
        // that was cut short (entry cap or horizon) asks for the next.
        let policy: TimelineReloadPolicy
        if let reloadAt = plan.reloadAt {
            policy = .after(reloadAt)
        } else {
            policy = .never
        }
        completion(Timeline(entries: entries, policy: policy))
    }
}

struct FaceView: View {
    let content: ComplicationContent
    @Environment(\.widgetFamily) private var family

    var body: some View {
        familyContent
            // Required since watchOS 10; an accessory widget has no
            // background of its own to show.
            .containerBackground(for: .widget) {
                Color.clear
            }
    }

    @ViewBuilder
    private var familyContent: some View {
        switch family {
        case .accessoryCircular:
            // The small slot stays the mark whatever is playing.
            circular
        case .accessoryRectangular:
            rectangular
        case .accessoryInline:
            // The face sets the inline font; only the words are ours.
            Text(inlineText)
        default:
            // Not in supportedFamilies; kept so the switch is total.
            Text("MUSICAGE")
        }
    }

    /// The inline slot: the title while a song is on, else the wordmark.
    private var inlineText: String {
        switch content {
        case .launcher:
            return "MUSICAGE"
        case .title(let title, _):
            return title.isEmpty ? "MUSICAGE" : title
        case .line(let title, _):
            return title.isEmpty ? "MUSICAGE" : title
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

    @ViewBuilder
    private var rectangular: some View {
        switch content {
        case .launcher:
            launcherRectangular
        case .title(let title, let artist):
            titleRectangular(title: title, artist: artist)
        case .line(let title, let text):
            lineRectangular(title: title, text: text)
        }
    }

    /// The large slot with no song: the meter bars, then the wordmark,
    /// letterspaced; the rest is left empty. The bars take the face's
    /// accent and the word stays in the face's plain tone.
    private var launcherRectangular: some View {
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

    /// The large slot while a line is being sung: the title, small and in
    /// the face's accent, over the line in the app's serif. The line may
    /// take two rows and shrinks a little before it is cut.
    private func lineRectangular(title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            if !title.isEmpty {
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .widgetAccentable()
            }
            Text(text)
                .font(.system(size: 15, weight: .medium, design: .serif))
                .lineLimit(2)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    /// The large slot for a song with no line to show (no timed lyrics,
    /// or the first line has not started): the title, and the artist
    /// under it in small print.
    private func titleRectangular(title: String, artist: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.system(size: 15, weight: .medium, design: .serif))
                .lineLimit(2)
                .minimumScaleFactor(0.75)
            if !artist.isEmpty {
                Text(artist)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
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
