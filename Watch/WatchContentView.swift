import MusicageCore
import SwiftUI

/// The watch face: a small typographic object, not a dashboard.
///
/// Two sources, one face (standalone spike, SPIKE.md §8.9):
/// - the standalone ear (WatchStandaloneEar) — the wrist recognizing on
///   its own: its state, and once it holds a song the track title, the
///   current lyric line and the next one.
/// - the phone companion (WatchSession) — the original display-only
///   feed, the fallback shown under the ear's state while the wrist holds
///   no song of its own: the lyric line if the phone sent one, otherwise
///   the track title / artist, over the band meter.
///
/// There are no buttons (the owner's design, 2026-12-02: an open app is
/// already listening). The ear listens while the app is in front; the
/// view only reports the scene's phase and the ear decides (it stops a
/// few seconds after the app stops being active, at once in the
/// background).
struct WatchContentView: View {
    @State private var session = WatchSession.shared
    @State private var ear = WatchStandaloneEar()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text("M U S I C A G E")
                    .font(.system(size: 9, weight: .semibold, design: .serif))
                    .foregroundStyle(.secondary)

                standaloneContent

                if ear.track == nil, session.hasReceived {
                    phoneContent
                    meterBlock
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
        }
        .onAppear {
            // The scene can already be active when the view appears, in
            // which case no change arrives.
            ear.setPresence(presence(of: scenePhase))
        }
        .onChange(of: scenePhase) {
            // Every phase is reported, .inactive too: the ear closes the
            // microphone a few seconds after the app stops being active
            // even when .background never arrives (the Digital Crown
            // report, 2026-12-03). The rule is ListenPresenceGate.
            ear.setPresence(presence(of: scenePhase))
        }
    }

    private func presence(of phase: ScenePhase) -> AppPresence {
        switch phase {
        case .active:
            return .active
        case .inactive:
            return .inactive
        case .background:
            return .background
        @unknown default:
            // A phase this build does not know is not "in front".
            return .background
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
            // The last failure's small print, while the retry runs.
            diagnosticLine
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
            Text("もう一度聞き取ります")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        case .failed:
            Text("読み取れませんでした")
                .font(.system(size: 14, weight: .medium, design: .serif))
                .foregroundStyle(.secondary)
            diagnosticLine
        }
    }

    /// The lyrics under the nameplate.
    ///
    /// Timed lyrics: the current line and the next one. The ear keeps no
    /// "current line" of its own: each time this TimelineView draws, the
    /// face is computed from the lyric anchor and the clock, so a face
    /// that was not drawn for a while (wrist down, app suspended) is on
    /// the right line the moment it is drawn again. The TimelineView is
    /// what keeps the lines moving; it does not need the microphone
    /// session, which may long be closed.
    ///
    /// Plain lyrics (no timing): the whole text under a note that says
    /// so, scrolled by hand. They are never put into the current/next
    /// slots — two lines that do not move read as a song stuck on its
    /// first line (device report, build 9).
    @ViewBuilder
    private var lyricLines: some View {
        if let text = ear.plainLyrics, !text.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                Text(RecognitionCopy.lyricsPlainSheet)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Text(text)
                    .font(.system(size: 12, design: .serif))
            }
        } else {
            TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                followedLines(ear.currentFace())
            }
        }
    }

    @ViewBuilder
    private func followedLines(_ face: LyricFace) -> some View {
        if case .followed(let window, let positionMs) = face {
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
                // Where the clock believes the song is. Small print for
                // the device check: it starts at the heard offset and
                // counts on, whatever the lines above do.
                Text(songPositionLabel(positionMs: positionMs))
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.secondary)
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

    // MARK: - Phone companion (fallback)

    /// What the phone last sent, when it sent a song. Its bare listening
    /// state is not repeated here: the ear's own state is already above.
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
