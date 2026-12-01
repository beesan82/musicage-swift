import MusicageEar
import Observation
import SwiftUI

/// Spike 3: the ear on its own. Starts the microphone tap and shows the
/// 20 ms features (RMS and three bands, already mapped to 0...1) and how many
/// frames arrive per second (50 expected: 48 kHz / 960-sample hop).
/// "曲を当てる" runs ShazamKit matching on the same tap and mirrors a match
/// (title / artist) to the watch companion.
@Observable
final class EarSpikeModel {
    var frame: EarFrame?
    var framesPerSecond: Int?
    var listening = false
    var lastError: String?

    // ShazamKit matching (the Expo app's listenForMatch, 20 s timeout as in
    // useEarRecognition's MATCH_TIMEOUT_MS).
    var matching = false
    var matchedTitle: String?
    var matchedArtist: String?
    var matchError: String?

    @ObservationIgnored private let listener = EarListener()
    @ObservationIgnored private var bucketStart: Double?
    @ObservationIgnored private var bucketFrames = 0

    func start() {
        guard !listening else { return }
        listening = true
        PhoneWatchBridge.shared.sendNowPlaying(WatchNowPlaying(state: "listening"))
        lastError = nil
        bucketStart = nil
        bucketFrames = 0
        listener.start(
            onFrame: { [weak self] frame in self?.receive(frame) },
            onError: { [weak self] code in
                self?.lastError = code.rawValue
                if code != .interrupted { self?.listening = false }
            }
        )
    }

    func stop() {
        listener.stop()
        listening = false
        matching = false
        framesPerSecond = nil
        PhoneWatchBridge.shared.sendNowPlaying(WatchNowPlaying(state: "idle"))
    }

    func startMatch() {
        guard listening, !matching else { return }
        matching = true
        matchError = nil
        listener.startMatching(
            timeoutMs: 20_000,
            onMatch: { [weak self] match in
                guard let self else { return }
                self.matching = false
                self.matchedTitle = match.title
                self.matchedArtist = match.artist
                // The watch shows the track (its lyric line stays empty:
                // SHMediaItem carries no lyrics; the Expo app fetches them
                // from LRCLIB by title/artist, which the spike does not).
                PhoneWatchBridge.shared.sendNowPlaying(
                    WatchNowPlaying(state: "matched", title: match.title, artist: match.artist)
                )
            },
            onMatchError: { [weak self] code in
                self?.matching = false
                self?.matchError = code.rawValue
            }
        )
    }

    func cancelMatch() {
        listener.cancelMatching()
        matching = false
    }

    private func receive(_ frame: EarFrame) {
        self.frame = frame
        // Mirror a thinned copy to the watch companion (the bridge gates
        // this to ~8/s and to a reachable watch; see WATCH.md).
        PhoneWatchBridge.shared.sendFeatures(
            WatchFeatures(
                rms: Double(frame.rms), low: Double(frame.low),
                mid: Double(frame.mid), high: Double(frame.high)
            )
        )
        // Count on the frames' own host time, so main-thread delays do not skew it.
        if let start = bucketStart {
            bucketFrames += 1
            if frame.hostTimeSeconds - start >= 1 {
                framesPerSecond = bucketFrames
                bucketStart = frame.hostTimeSeconds
                bucketFrames = 0
            }
        } else {
            bucketStart = frame.hostTimeSeconds
        }
    }
}

struct EarSpikeView: View {
    @State private var model = EarSpikeModel()

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                meter("RMS", model.frame?.rms)
                meter("低（<200Hz）", model.frame?.low)
                meter("中（200Hz–2kHz）", model.frame?.mid)
                meter("高（>2kHz）", model.frame?.high)

                Text("フレーム/秒 \(model.framesPerSecond.map { "\($0)" } ?? "—")（50 が正常）")
                    .font(.system(size: 13, design: .monospaced))
                if let t = model.frame?.hostTimeSeconds {
                    Text("hostTime \(String(format: "%.3f", t)) s")
                        .font(.system(size: 13, design: .monospaced))
                }
                if let error = model.lastError {
                    Text("エラー：\(error)").foregroundStyle(.orange)
                }

                Button(model.listening ? "止める" : "聴く") {
                    model.listening ? model.stop() : model.start()
                }
                .buttonStyle(.borderedProminent)

                if model.listening {
                    Button(model.matching ? "照合中…（やめる）" : "曲を当てる") {
                        model.matching ? model.cancelMatch() : model.startMatch()
                    }
                    .buttonStyle(.bordered)
                }
                if let title = model.matchedTitle {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("認識：\(title)").bold()
                        if let artist = model.matchedArtist, !artist.isEmpty {
                            Text(artist).foregroundStyle(.secondary)
                        }
                    }
                }
                if let matchError = model.matchError {
                    Text("照合エラー：\(matchError)").foregroundStyle(.orange)
                }

                Text("音声は端末の外に出さず、記録もしない。値は 0〜1（-72〜-12 dBFS を直線にしてから平方根）。曲の照合では ShazamKit のフィンガープリントだけが Apple に送られる（Expo 版と同じ）。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding()
            .navigationTitle("耳（単体）")
        }
        .onDisappear { model.stop() }
    }

    private func meter(_ label: String, _ value: Float?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label)
                Spacer()
                Text(value.map { String(format: "%.3f", $0) } ?? "—")
                    .font(.system(size: 13, design: .monospaced))
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.12))
                    Capsule().fill(.white.opacity(0.85))
                        .frame(width: geo.size.width * CGFloat(min(max(value ?? 0, 0), 1)))
                }
            }
            .frame(height: 8)
        }
    }
}
