import MusicageCore
import SwiftUI

/// The watch face: a small typographic object, not a dashboard.
///
/// Two sources, one face (standalone spike, SPIKE.md §8.9):
/// - the standalone ear (WatchStandaloneEar) — the wrist recognizing on
///   its own. Whenever it is running or holding a result it owns the
///   face: state, track title, the current lyric line and the next one.
/// - the phone companion (WatchSession) — the original display-only
///   feed, now the fallback shown while the standalone ear is idle:
///   the lyric line if the phone sent one, otherwise the track
///   title / artist, otherwise the listening state, over the band meter.
///
/// The「腕で読み取る」button starts the standalone ear from either face.
struct WatchContentView: View {
    @State private var session = WatchSession.shared
    @State private var ear = WatchStandaloneEar()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text("M U S I C A G E")
                    .font(.system(size: 9, weight: .semibold, design: .serif))
                    .foregroundStyle(.secondary)

                if ear.isActive {
                    standaloneContent
                } else {
                    phoneContent
                }

                if !ear.isActive {
                    meterBlock
                }

                standaloneControls
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
        }
    }

    // MARK: - Standalone (the wrist on its own)

    @ViewBuilder
    private var standaloneContent: some View {
        switch ear.phase {
        case .idle:
            EmptyView()
        case .listening:
            Text("聴き取り中")
                .font(.system(size: 15, weight: .medium, design: .serif))
            Text("腕のマイクで聞いています")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        case .resolving:
            trackNameplate
            Text("歌詞を探しています")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        case .matched:
            trackNameplate
            lyricLines
            diagnosticLine
        case .noMatch:
            Text("分かりませんでした")
                .font(.system(size: 14, weight: .medium, design: .serif))
                .foregroundStyle(.secondary)
        case .failed:
            Text("読み取れませんでした")
                .font(.system(size: 14, weight: .medium, design: .serif))
                .foregroundStyle(.secondary)
            diagnosticLine
        }
    }

    /// The current line and the next one. The ear keeps no "current
    /// line" of its own: each time this TimelineView draws, the window
    /// is computed from the lyric anchor and the clock, so a face that
    /// was not drawn for a while (wrist down, app suspended) is on the
    /// right line the moment it is drawn again.
    private var lyricLines: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { _ in
            let window = ear.currentWindow()
            VStack(alignment: .leading, spacing: 6) {
                if let line = window.current, !line.isEmpty {
                    Text(line)
                        .font(.system(size: 15, weight: .medium, design: .serif))
                        .lineLimit(3)
                }
                if let next = window.next, !next.isEmpty {
                    Text(next)
                        .font(.system(size: 12, design: .serif))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
    }

    @ViewBuilder
    private var trackNameplate: some View {
        if let track = ear.track {
            VStack(alignment: .leading, spacing: 1) {
                Text(track.title)
                    .font(.system(size: 14, weight: .medium, design: .serif))
                    .lineLimit(2)
                if !track.artist.isEmpty {
                    Text(track.artist)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }

    @ViewBuilder
    private var diagnosticLine: some View {
        if let diagnostic = ear.diagnostic, !diagnostic.isEmpty {
            Text(diagnostic)
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
    }

    @ViewBuilder
    private var standaloneControls: some View {
        if ear.isBusy {
            Button("止める") { ear.stop() }
                .font(.system(size: 13, weight: .semibold))
        } else {
            Button("腕で読み取る") { ear.start() }
                .font(.system(size: 13, weight: .semibold))
            if ear.isActive {
                Button("閉じる") { ear.stop() }
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Phone companion (fallback)

    @ViewBuilder
    private var phoneContent: some View {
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
    }

    private var meterBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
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
