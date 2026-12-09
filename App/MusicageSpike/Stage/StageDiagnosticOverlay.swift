import MusicageCore
import SwiftUI

/// The development diagnostic overlay (BRIEF15; the settings sheet's
/// development block, off by default, never saved): a small block of
/// numbers at the stage's top-left edge, ten times a second. Whether the
/// ear is alive (rms / low / mid / high, each with its dBFS), what the beat
/// engine and the surge read, which pattern is asked for and drawn and why,
/// the stage kind, and whether Reduce Motion is in force. Numbers only:
/// no audio and no lyric text are shown or kept. It never takes a touch,
/// and it sits beside the 15c line-parts sampler (that one only changes
/// the direction), so both can be on at once.
@MainActor
struct StageDiagnosticOverlay: View {
    let model: StageModel
    let renderer: StageRenderer
    /// Reduce Motion as the stage applies it (after the development
    /// switch that ignores the system setting).
    let reduceMotion: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
            let lines = stageDiagnosticLines(readout())
            VStack(alignment: .leading, spacing: 1) {
                ForEach(lines.indices, id: \.self) { i in
                    Text(lines[i])
                }
            }
            .font(.system(size: 9, weight: .regular, design: .monospaced))
            .foregroundStyle(Color.white.opacity(0.92))
            .padding(6)
            .background(Color.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 4))
        }
        .allowsHitTesting(false)
    }

    private func readout() -> StageDiagnosticReadout {
        let now = MonotonicClock.nowMs()
        let frame = model.latestFrame
        let beat = model.latestBeat
        let plan = renderer.lastPlan
        return StageDiagnosticReadout(
            rms: frame.map { Double($0.rms) } ?? 0,
            low: frame.map { Double($0.low) } ?? 0,
            mid: frame.map { Double($0.mid) } ?? 0,
            high: frame.map { Double($0.high) } ?? 0,
            energy: beat.energy,
            surge: model.surgeValue,
            confidence: beat.confidence,
            bpm: beat.bpm,
            silence: beat.silence,
            pulse: Motion.derivePulse(timeMs: now, lastOnsetAtMs: model.lastOnsetAtMs),
            frameAgeMs: frame.map { now - $0.hostTimeSeconds * 1_000 },
            stage: stageWord(stageSourceKind(model: model)),
            requested: plan?.requested ?? VisualizerPatterns.defaultPattern,
            drawn: plan?.key ?? VisualizerPatterns.defaultPattern,
            source: model.patternSource,
            overridden: model.patternOverride != nil,
            reduceMotion: reduceMotion
        )
    }

    private func stageWord(_ kind: StageSourceKind) -> String {
        switch kind {
        case .idle: return "idle（時計）"
        case .synced: return "synced（同期）"
        case .interlude: return "interlude（間奏）"
        case .plain: return "plain（歌詞カード）"
        case .unsynced: return "unsynced（銘板）"
        }
    }
}
