import MusicageCore
import SwiftUI

/// The face while the wrist follows timed lyrics (BRIEF24): one screen,
/// no scrolling. The line being sung is set across the whole stage, a
/// different way line by line (WatchComposition, MusicageCore); the track
/// title is one small line above it, the next line a small one in a corner
/// of the stage, the song position and the meter one small row below.
///
/// The stage keeps no "current line": every draw asks the ear for the face
/// at the clock, so a face that was not drawn for a while (wrist down) is
/// on the right line, already finished, the moment it is drawn again.
///
/// Reduce Motion does not hold the entrance (the owner's standing rule,
/// BRIEF18: it always moves). A dimmed screen (always-on) and an app that
/// is not in front get the finished line.
struct WatchLyricStage: View {
    let ear: WatchStandaloneEar

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isLuminanceReduced) private var luminanceReduced

    var body: some View {
        let still = luminanceReduced || scenePhase != .active
        TimelineView(WatchLyricSchedule(
            anchor: still ? nil : ear.lyricEntranceAnchor,
            frames: still ? [] : ear.lyricEntranceFrames
        )) { context in
            face(ear.currentFace(), still: still || context.cadence != .live)
        }
    }

    @ViewBuilder
    private func face(_ shown: LyricFace, still: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if case .followed(let window, let positionMs) = shown {
                let singing = window.current?.isEmpty == false
                Group {
                    if singing {
                        if let track = ear.track {
                            Text(track.title)
                                .font(.system(size: 10, weight: .medium, design: .serif))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    } else {
                        // Before the first line: the nameplate as it was.
                        WatchTrackNameplate(track: ear.track)
                    }
                }
                .padding(.horizontal, 6)

                GeometryReader { geometry in
                    stage(window: window, positionMs: positionMs, size: geometry.size, still: still)
                }

                footer(positionMs: positionMs)
                    .padding(.horizontal, 6)
            } else {
                // Past the outro: the nameplate alone.
                WatchTrackNameplate(track: ear.track)
                    .padding(.horizontal, 6)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func stage(window: LyricWindow, positionMs: Double, size: CGSize, still: Bool) -> some View {
        let width = max(1, size.width)
        let line = ear.lyricStage(at: positionMs, aspect: Double(size.height / width))
        let nextWidth = line?.composition.nextWidth ?? 0.92
        let leading = (line?.composition.nextCorner ?? .bottomLeading) == .bottomLeading
        // Beside a narrow pillar the next line has the column's height to
        // itself; under the other settings it has the strip at the foot.
        let beside = nextWidth <= WatchTypeConstants.nextWidthBesidePillar
        return ZStack {
            if let line {
                WatchLineCanvas(
                    composition: line.composition,
                    strong: line.plan.strong,
                    elapsedMs: still ? .infinity : line.elapsedMs
                )
                .accessibilityElement()
                .accessibilityLabel(Text(window.current ?? ""))
            }
            if let next = window.next, !next.isEmpty {
                Text(next)
                    .font(.system(size: max(10, width * 0.066), design: .serif))
                    .foregroundStyle(WatchStageInk.type.opacity(0.55))
                    .lineLimit(beside ? 2 : 1)
                    .multilineTextAlignment(leading ? .leading : .trailing)
                    .frame(
                        width: width * CGFloat(nextWidth),
                        alignment: leading ? .leading : .trailing
                    )
                    .frame(
                        maxWidth: .infinity, maxHeight: .infinity,
                        alignment: leading ? .bottomLeading : .bottomTrailing
                    )
                    .padding(.horizontal, width * 0.04)
            }
        }
    }

    /// Where the clock believes the song is, and the room's level. Small
    /// print for the device check, as before.
    @ViewBuilder
    private func footer(positionMs: Double) -> some View {
        if let diagnostic = ear.diagnostic, !diagnostic.isEmpty {
            Text(diagnostic)
                .font(.system(size: 8, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        HStack(alignment: .bottom, spacing: 8) {
            Text(songPositionLabel(positionMs: positionMs))
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(.secondary)
                .fixedSize()
            ListeningMeterView(ear: ear, compact: true)
        }
    }
}

/// The type's ink on the dark face: unbleached (kinari), never pure white.
enum WatchStageInk {
    static let type = Color(red: 0.96, green: 0.93, blue: 0.86)
}

/// One composed line, drawn glyph by glyph. The composition is in stage
/// widths; the canvas's own width is the unit, so nothing here knows which
/// watch it is on. Glyphs on their way in are cut by the stage's edge.
private struct WatchLineCanvas: View {
    let composition: WatchComposition
    let strong: Bool
    /// `.infinity` draws the finished line.
    let elapsedMs: Double

    var body: some View {
        Canvas { context, size in
            let unit = Double(size.width)
            for glyph in composition.glyphs {
                let move = watchGlyphTransform(glyph, elapsedMs: elapsedMs)
                guard move.opacity > 0.001 else { continue }
                let weight: Font.Weight = glyph.hero
                    ? (strong ? .black : .bold)
                    : (strong ? .semibold : .medium)
                let text = Text(glyph.text)
                    .font(.system(size: CGFloat(glyph.size * unit), weight: weight, design: .serif))
                    .foregroundColor(WatchStageInk.type)
                var layer = context
                layer.opacity = move.opacity
                layer.translateBy(
                    x: CGFloat((glyph.x + move.dx) * unit),
                    y: CGFloat((glyph.y + move.dy) * unit)
                )
                layer.rotate(by: .degrees(move.rotateDeg))
                layer.scaleBy(x: CGFloat(move.scale), y: CGFloat(move.scale))
                layer.draw(text, at: .zero, anchor: .center)
            }
        }
    }
}

/// The track's title and artist, as the wrist names a held song.
struct WatchTrackNameplate: View {
    let track: Track?

    var body: some View {
        if let track {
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
}

/// Four updates a second, plus a burst of frames on the lyric clock while
/// a line makes its entrance (`frames` are song positions, ms).
struct WatchLyricSchedule: TimelineSchedule {
    let anchor: LyricAnchor?
    let frames: [Double]

    func entries(from startDate: Date, mode: Mode) -> AnySequence<Date> {
        let periodic = PeriodicTimelineSchedule(from: startDate, by: 0.25)
        if case .lowFrequency = mode { return AnySequence(periodic.entries(from: startDate, mode: mode)) }
        guard let anchor, !frames.isEmpty else {
            return AnySequence(periodic.entries(from: startDate, mode: mode))
        }

        let nowMs = MonotonicClock.nowMs()
        let position = songPositionMs(anchor: anchor, nowMonotonicMs: nowMs)
        let reference = Date()
        let firstFrame = frames.firstIndex { $0 >= position + startDate.timeIntervalSince(reference) * 1_000 }
            ?? frames.endIndex
        return AnySequence<Date> {
            var frame = firstFrame
            var periodic = startDate
            return AnyIterator<Date> {
                if frame < frames.endIndex {
                    let date = reference.addingTimeInterval((frames[frame] - position) / 1_000)
                    if date < periodic {
                        frame += 1
                        return date
                    }
                    if date == periodic { frame += 1 }
                }
                let date = periodic
                periodic = periodic.addingTimeInterval(0.25)
                return date
            }
        }
    }
}
