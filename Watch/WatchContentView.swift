import SwiftUI

/// The watch companion face: a small typographic object, not a dashboard.
///
/// Layout (top to bottom):
/// - the word MUSICAGE, letterspaced, as the nameplate;
/// - the current lyric line if the phone sent one, otherwise the track
///   title / artist, otherwise the listening state;
/// - three vertical band bars (low / mid / high) over an RMS baseline bar,
///   driven by the thinned feature frames from the phone's ear.
struct WatchContentView: View {
    @State private var session = WatchSession.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("M U S I C A G E")
                .font(.system(size: 9, weight: .semibold, design: .serif))
                .foregroundStyle(.secondary)

            if let line = session.nowPlaying.lyricLine, !line.isEmpty {
                Text(line)
                    .font(.system(size: 15, weight: .medium, design: .serif))
                    .lineLimit(3)
            } else if let title = session.nowPlaying.title, !title.isEmpty {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 14, weight: .medium, design: .serif))
                        .lineLimit(2)
                    if let artist = session.nowPlaying.artist, !artist.isEmpty {
                        Text(artist)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            } else {
                Text(session.hasReceived ? "聴き取り中" : "待機中")
                    .font(.system(size: 14, weight: .medium, design: .serif))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 2)

            HStack(alignment: .bottom, spacing: 5) {
                bandBar(session.features.low)
                bandBar(session.features.mid)
                bandBar(session.features.high)
                Spacer()
                Text(String(format: "%.2f", session.features.rms))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .frame(height: 34)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.15))
                    Capsule().fill(.white.opacity(0.9))
                        .frame(width: geo.size.width * CGFloat(clamp(session.features.rms)))
                }
            }
            .frame(height: 4)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
    }

    private func bandBar(_ value: Double) -> some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 2).fill(.white.opacity(0.15))
            RoundedRectangle(cornerRadius: 2).fill(.white.opacity(0.9))
                .frame(height: max(3, 34 * CGFloat(clamp(value))))
        }
        .frame(width: 12, height: 34)
    }

    private func clamp(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }
}
