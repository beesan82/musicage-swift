import MusicageCore
import SwiftUI

/// The stage's chrome (src/app/MusicageApp.tsx in the Expo repo):
/// the wordmark row at the top and the bottom controls stack. Every
/// colour and size is taken from the Expo code: wordmark 12pt / tracking
/// 5 in ink at 85%, status 10pt / tracking 2.5 in inkMuted, status group
/// gap 6, a fixed 10px ring holding a 6px dot, controls gap 16.

enum StatusMark {
    case hollow
    case filled
    case ringed
}

/// Idle (and a stopped or failed mic) is hollow, listening is filled,
/// a match in progress is ringed.
func statusMark(listening: Bool, phase: RecognitionPhase) -> StatusMark {
    if phase == .listening || phase == .resolvingLyrics { return .ringed }
    return listening ? .filled : .hollow
}

func statusLabel(listening: Bool, phase: RecognitionPhase, micDenied: Bool, micError: Bool) -> String {
    if phase == .listening { return "MATCHING" }
    if phase == .resolvingLyrics { return "LYRICS" }
    if listening { return "LISTENING" }
    if micDenied { return "MIC OFF" }
    if micError { return "MIC ERROR" }
    return "IDLE"
}

/// A still 6px dot in the spot colour, inside a fixed 10px box so the
/// word does not shift when the ring appears. It never blinks.
struct StatusDot: View {
    let mark: StatusMark
    let theme: ChromeTheme

    var body: some View {
        ZStack {
            Circle()
                .stroke(mark == .ringed ? theme.accent : Color.clear, lineWidth: 1)
                .frame(width: 10, height: 10)
            if mark == .hollow {
                Circle()
                    .stroke(theme.accent, lineWidth: 1)
                    .frame(width: 6, height: 6)
            } else {
                Circle()
                    .fill(theme.accent)
                    .frame(width: 6, height: 6)
            }
        }
        .frame(width: 10, height: 10)
    }
}

/// The top row: MUSICAGE on the left, the status dot and word on the
/// right. 24pt side padding, 12pt top padding (plus the safe area,
/// applied by the caller).
struct WordmarkRow: View {
    let model: StageModel
    let theme: ChromeTheme

    var body: some View {
        HStack {
            Text("MUSICAGE")
                .font(chromeFont(weight: .bold, size: 12))
                .tracking(5)
                .foregroundStyle(theme.ink.opacity(0.85))
            Spacer()
            HStack(spacing: 6) {
                StatusDot(
                    mark: statusMark(listening: model.listening, phase: model.recognition.phase),
                    theme: theme
                )
                Text(statusLabel(
                    listening: model.listening,
                    phase: model.recognition.phase,
                    micDenied: model.micDenied,
                    micError: model.micError
                ))
                .font(chromeFont(weight: .regular, size: 10))
                .tracking(2.5)
                .foregroundStyle(theme.inkMuted)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
    }
}

/// The bottom controls (src/components/RecognitionControls.tsx +
/// src/components/ListeningControls.tsx): the recognize button and the
/// settings button, then the microphone button. Left-aligned, 16pt gap.
struct ControlsStackView: View {
    let model: StageModel
    let theme: ChromeTheme
    let onOpenSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            RecognitionControlsView(model: model, theme: theme, onOpenSettings: onOpenSettings)
            ListeningControlsView(model: model, theme: theme)
        }
    }
}

struct RecognitionControlsView: View {
    let model: StageModel
    let theme: ChromeTheme
    let onOpenSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let message = model.recognition.message {
                Text(message)
                    .font(chromeFont(weight: .regular, size: 13))
                    .lineSpacing(7)
                    .foregroundStyle(theme.inkMuted)
                    .frame(maxWidth: 300, alignment: .leading)
            }
            // Diagnostic only (not part of the Expo chrome): how the last
            // match attempt ended, so a device report can tell a refused
            // ShazamKit session from a song that was not found.
            if model.recognition.message != nil, let diagnostic = model.matchDiagnostic {
                Text(diagnostic)
                    .font(chromeFont(weight: .regular, size: 10))
                    .foregroundStyle(theme.inkMuted.opacity(0.7))
                    .frame(maxWidth: 300, alignment: .leading)
            }
            HStack(spacing: 10) {
                ChromeButton(label: recognizeLabel, primary: true, disabled: recognizeDisabled, theme: theme) {
                    if model.recognition.phase == .listening {
                        model.cancelRecognition()
                    } else {
                        model.recognize()
                    }
                }
                ChromeButton(label: "設定", theme: theme, action: onOpenSettings)
            }
        }
    }

    private var recognizeLabel: String {
        switch model.recognition.phase {
        case .listening:
            return "聴き取り中…"
        case .resolvingLyrics:
            return "歌詞を探しています…"
        case .unavailable:
            return "曲を読み取る"
        case .error:
            return "もう一度読み取る"
        case .idle:
            let retries = model.recognition.result == .notRecognized
                || model.recognition.message != nil
            return retries ? "もう一度読み取る" : "曲を読み取る"
        }
    }

    private var recognizeDisabled: Bool {
        model.recognition.phase == .resolvingLyrics
            || model.recognition.phase == .unavailable
    }
}

struct ListeningControlsView: View {
    let model: StageModel
    let theme: ChromeTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.micDenied {
                Text("マイクを許可すると、音に反応する映像が動きます。")
                    .font(chromeFont(weight: .regular, size: 13))
                    .lineSpacing(7)
                    .foregroundStyle(theme.inkMuted)
                    .frame(maxWidth: 280, alignment: .leading)
            } else if let error = model.lastError {
                Text(error)
                    .font(chromeFont(weight: .regular, size: 13))
                    .lineSpacing(7)
                    .foregroundStyle(theme.inkMuted)
                    .frame(maxWidth: 280, alignment: .leading)
            }
            ChromeButton(label: micLabel, theme: theme) {
                if model.listening {
                    model.stop()
                } else {
                    model.start()
                }
            }
        }
    }

    private var micLabel: String {
        if model.listening { return "マイクを止める" }
        if model.micDenied { return "マイクをもう一度試す" }
        return "マイクを開始する"
    }
}
