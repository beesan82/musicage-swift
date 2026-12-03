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
                    // While the ear is still starting (Expo's 'requesting')
                    // the mark is hollow and the word is IDLE.
                    mark: statusMark(listening: model.hearing, phase: model.recognition.phase),
                    theme: theme
                )
                Text(statusLabel(
                    listening: model.hearing,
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
/// src/components/ListeningControls.tsx), without the Expo chrome's two
/// action buttons (the owner's design, 2026-12-02: opening the app is
/// asking it to listen and read the song, so there is no recognize
/// button and no mic stop button). What stays: the recognition status
/// and failure lines, the settings button, and the mic's refusal / error
/// line with a retry. Left-aligned, 16pt gap.
struct ControlsStackView: View {
    let model: StageModel
    let theme: ChromeTheme
    /// A touch on a control: the stage restarts the controls' hold time
    /// (useTransientControls.ts `keep`).
    let onTouch: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            RecognitionControlsView(model: model, theme: theme, onTouch: onTouch, onOpenSettings: onOpenSettings)
            ListeningControlsView(model: model, theme: theme, onTouch: onTouch)
        }
    }
}

struct RecognitionControlsView: View {
    let model: StageModel
    let theme: ChromeTheme
    let onTouch: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // What the app is doing right now, in the words the old
            // button carried while it was busy.
            if let progress = progressLabel {
                Text(progress)
                    .font(chromeFont(weight: .regular, size: 13))
                    .lineSpacing(7)
                    .foregroundStyle(theme.ink.opacity(0.9))
                    .frame(maxWidth: 300, alignment: .leading)
            }
            // How the last attempt failed (the Expo copy). It stays up
            // while the automatic retry runs and goes when a song is
            // matched.
            if let message = failureText {
                Text(message)
                    .font(chromeFont(weight: .regular, size: 13))
                    .lineSpacing(7)
                    .foregroundStyle(theme.inkMuted)
                    .frame(maxWidth: 300, alignment: .leading)
            }
            // Diagnostic only (not part of the Expo chrome): how the last
            // match attempt ended, so a device report can tell a refused
            // ShazamKit session from a song that was not found.
            if failureText != nil, let diagnostic = model.matchDiagnostic {
                Text(diagnostic)
                    .font(chromeFont(weight: .regular, size: 10))
                    .foregroundStyle(theme.inkMuted.opacity(0.7))
                    .frame(maxWidth: 300, alignment: .leading)
            }
            ChromeButton(label: "設定", theme: theme) {
                onTouch()
                onOpenSettings()
            }
        }
    }

    private var progressLabel: String? {
        switch model.recognition.phase {
        case .listening:
            return "聴き取り中…"
        case .resolvingLyrics:
            return "歌詞を探しています…"
        case .idle, .error, .unavailable:
            return nil
        }
    }

    private var failureText: String? {
        model.recognition.message ?? model.failureMessage
    }
}

struct ListeningControlsView: View {
    let model: StageModel
    let theme: ChromeTheme
    let onTouch: () -> Void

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
            // No stop control: an open app listens. The one button left is
            // the way back after the mic was refused or failed to start.
            if model.micDenied || model.micError {
                ChromeButton(label: "マイクをもう一度試す", theme: theme) {
                    onTouch()
                    model.start()
                }
            }
        }
    }
}
