import CoreGraphics
import MusicageCore
import SwiftUI

/// What the stage shows, decided from the model's state (useStageSource's
/// source selection): a synced line, the plain lyric sheet, the unsynced
/// nameplate, or the idle clock.
enum StageSourceKind: Equatable {
    case idle
    case synced
    case plain
    case unsynced(UnsyncedKind)
}

@MainActor
func stageSourceKind(model: StageModel) -> StageSourceKind {
    let result = model.recognition.result
    if let schedule = model.schedule, schedule.index >= 0,
       case .timestamped = result {
        return .synced
    }
    if let result, let kind = result.unsyncedKind, let track = result.track,
       model.confirmedTrackId == track.trackId, !model.roomQuiet {
        if kind == .plain, case .plain(_, let text) = result, isPrintablePlain(text) {
            return .plain
        }
        return .unsynced(kind)
    }
    return .idle
}

/// plainParagraphs (plainSheet.ts) reduced to the printability question:
/// any line with non-blank content.
func isPrintablePlain(_ text: String) -> Bool {
    text.components(separatedBy: .newlines).contains {
        !$0.trimmingCharacters(in: .whitespaces).isEmpty
    }
}

/// Draws the stage's Canvas: the texture ground, the current lyric line
/// (with the previous line's exit), the idle clock, the band meter and the
/// caption row. Scene state (built glyph layouts, the exiting line, the
/// drop's bookkeeping) lives here, rebuilt only when the schedule changes.
@MainActor
final class StageRenderer {
    private let builder = StageSceneBuilder()
    private let textureDriver = TextureDriver()

    private struct LineScene {
        var identity: String
        var glyphs: [DrawGlyph]
        var direction: LineDirection
        var bounds: SpikeRect
        var sizePx: Double
        var startedAtMs: Double
        var anchorMs: Double?
        var isDropLine: Bool
        var seed: Double
    }

    private struct ExitingScene {
        var glyphs: [DrawGlyph]
        var entrance: Entrance
        var exitStartMs: Double
        var seed: Double
    }

    private var current: LineScene?
    private var exiting: ExitingScene?
    private var idleExiting: ExitingScene?
    private var lastDropAtMs: Double?
    private var dropConsumed = false
    private var clockSecond: Int?
    private var clockGlyphs: [ClockGlyph] = []
    private var clockFocus = SurfaceModel.idleFocus
    /// What the last idle draw built, for the settings sheet's development
    /// block: the clock's glyph count and whether the scene builder fell
    /// back to a system font. A black idle stage can be told apart with
    /// this (no glyphs built / fallback font / glyphs built but unseen).
    private(set) var clockDiagnostic = "時計はまだ描かれていません"

    // The visualizer's meter state (bandMeter.ts): the three band
    // followers, the bars-bold peaks, and the pattern crossfade.
    private var meterLow: Double = 0
    private var meterMid: Double = 0
    private var meterHigh: Double = 0
    private var meterLastTs: Double?
    private var meterPeaks: [Double] = []
    private var vizKey: VisualizerKey = .bars
    private var vizLeaving: (key: VisualizerKey, atMs: Double)?

    private struct ClockGlyph {
        var glyph: DrawGlyph
        var role: Role
        enum Role { case time, seconds, date, weekday }
    }

    // MARK: - Frame

    func draw(
        model: StageModel,
        settings: MusicageSettings,
        in context: inout GraphicsContext,
        size: CGSize,
        insets: EdgeInsets,
        date: Date,
        reduceMotion: Bool
    ) {
        let now = StageModel.nowMs()
        let beat = model.latestBeat
        let palette = model.direction?.palette ?? .defaultPalette
        let kind = stageSourceKind(model: model)

        let viewport = StageViewport(
            width: Double(size.width), height: Double(size.height),
            insetTop: Double(insets.top), insetBottom: Double(insets.bottom)
        )
        let captionAscent = builder.metrics(
            file: builder.fontFile(.gothic, .regular),
            scalar: "0".unicodeScalars.first!, sizePx: viewport.width * DirectionSize.xs.ratio
        ).ascent
        let area = StageLayout.printArea(viewport: viewport, captionAscent: captionAscent)

        handleDrop(model: model)

        // The ground: the palette's colour, textured unless the settings
        // pin it off. The texture kind is the direction's, or the pinned
        // one; idle without a song falls back to grain (the Expo rule).
        let bgColor = color(palette.background)
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(bgColor))

        let focus = focusPoint(model: model, kind: kind, area: area, size: size)
        if let textureKind = textureKind(model: model, settings: settings, kind: kind) {
            let uniforms = TextureUniforms(
                pulse: Motion.derivePulse(timeMs: now, lastOnsetAtMs: model.lastOnsetAtMs),
                energy: beat.energy,
                low: model.envelopeLow, mid: model.envelopeMid, high: model.envelopeHigh,
                confidence: beat.confidence,
                drop: model.dropAtMs.map { dropDipAmount(sinceMs: now - $0) } ?? 0,
                background: hexToRgb01(palette.background) ?? Rgb01(r: 0.04, g: 0.04, b: 0.05),
                light: hexToRgb01(lightHexFor(palette)) ?? Rgb01(r: 0.85, g: 0.8, b: 0.68),
                focus: focus,
                silence: beat.silence ? 1 : 0,
                timeSeconds: reduceMotion ? 0 : now / 1_000
            )
            let shader = textureDriver.shader(kind: textureKind, size: size, date: date, uniforms: uniforms)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .shader(shader))
        }

        // Burn-in drift: ±8 px on two slow cycles (73 s / 113 s). The
        // ground itself does not drift.
        let t = date.timeIntervalSinceReferenceDate
        context.translateBy(x: 8 * sin(2 * .pi * t / 73), y: 8 * sin(2 * .pi * t / 113))

        switch kind {
        case .synced:
            // The visualizer sits behind the line (StageVisualizer).
            drawVisualizer(model: model, kind: kind, in: &context, area: area, palette: palette, now: now)
            drawSynced(model: model, settings: settings, in: &context, area: area, viewport: viewport, palette: palette, now: now, reduceMotion: reduceMotion)
        case .idle:
            drawIdle(model: model, in: &context, area: area, viewport: viewport, palette: palette, now: now, date: date)
            drawVisualizer(model: model, kind: kind, in: &context, area: area, palette: palette, now: now)
        case .plain, .unsynced:
            // The sheet / nameplate themselves are SwiftUI overlays; the
            // Canvas carries the meter and the caption note.
            if idleExiting != nil {
                drawIdleExit(model: model, in: &context, palette: palette, now: now)
            }
            drawVisualizer(model: model, kind: kind, in: &context, area: area, palette: palette, now: now)
            if let note = captionNote(model: model, kind: kind) {
                drawCaption(note, in: &context, area: area, viewport: viewport, palette: palette)
            }
        }

        if kind == .idle, let track = model.recognition.result?.track {
            drawCaption("\(track.artist) — \(track.title)", in: &context, area: area, viewport: viewport, palette: palette)
        }
    }

    // MARK: - Drop bookkeeping

    private func handleDrop(model: StageModel) {
        guard let dropAt = model.dropAtMs, dropAt != lastDropAtMs else { return }
        lastDropAtMs = dropAt
        dropConsumed = false
        // The idle clock scatters out on the drop's beat head, whichever
        // composition the drop lands on.
        if !clockGlyphs.isEmpty, let dropBeat = model.dropBeat {
            let head = Motion.dropHeadMs(
                fireAtMs: dropAt, nextBeatAtMs: dropBeat.nextBeatAtMs,
                periodMs: dropBeat.periodMs, confidence: dropBeat.confidence
            )
            idleExiting = ExitingScene(
                glyphs: clockGlyphs.map(\.glyph), entrance: .scatter, exitStartMs: head, seed: 1
            )
        }
    }

    private func textureKind(model: StageModel, settings: MusicageSettings, kind: StageSourceKind) -> TextureKind? {
        switch settings.texturePreference {
        case .none: return nil
        case .auto: return model.direction?.texture ?? .grain
        default: return settings.texturePreference.texture
        }
    }

    private func focusPoint(model: StageModel, kind: StageSourceKind, area: PrintArea, size: CGSize) -> UvPoint {
        if kind == .synced, let current {
            return UvPoint(
                x: (current.bounds.x + current.bounds.width / 2) / Double(size.width),
                y: (current.bounds.y + current.bounds.height / 2) / Double(size.height)
            )
        }
        if kind == .idle { return clockFocus }
        return SurfaceModel.idleFocus
    }

    private func captionNote(model: StageModel, kind: StageSourceKind) -> String? {
        switch kind {
        case .plain: return RecognitionCopy.lyricsPlainSheet
        case .unsynced(let unsyncedKind): return unsyncedNote(unsyncedKind)
        default: return nil
        }
    }

    // MARK: - Synced lines

    private func drawSynced(
        model: StageModel,
        settings: MusicageSettings,
        in context: inout GraphicsContext,
        area: PrintArea,
        viewport: StageViewport,
        palette: Palette,
        now: Double,
        reduceMotion: Bool
    ) {
        guard let schedule = model.schedule,
              case .timestamped(_, let lines, _) = model.recognition.result,
              let direction = model.direction,
              schedule.index >= 0, schedule.index < lines.count,
              schedule.index < direction.lines.count
        else { return }
        let lineDirection = direction.lines[schedule.index]
        let identity = "\(lines[schedule.index].text)|\(schedule.index)|\(schedule.startedAtMs)|\(settings.sizeScale)"

        if current?.identity != identity {
            if let old = current {
                exiting = ExitingScene(
                    glyphs: old.glyphs, entrance: old.direction.entrance,
                    exitStartMs: schedule.startedAtMs, seed: old.seed
                )
            }
            // The settings' size scale enters as a wider layout viewport:
            // SIZE_RATIO is a share of the width, so the glyph size grows
            // with it while the print area stays put.
            let scene = builder.lineScene(
                text: lines[schedule.index].text,
                direction: lineDirection,
                viewportWidth: viewport.width * settings.sizeScale,
                area: area
            )
            var anchor: Double?
            var isDropLine = false
            if let landsAt = schedule.landsAtMs {
                anchor = landsAt
            } else if let dropAt = model.dropAtMs, !dropConsumed, dropAt <= schedule.startedAtMs + 1 {
                // The first line of a newly recognized song drops in on the
                // beat head the drop was aimed at.
                if let dropBeat = model.dropBeat {
                    anchor = Motion.dropHeadMs(
                        fireAtMs: dropAt, nextBeatAtMs: dropBeat.nextBeatAtMs,
                        periodMs: dropBeat.periodMs, confidence: dropBeat.confidence
                    )
                } else {
                    anchor = dropAt
                }
                isDropLine = true
                dropConsumed = true
            }
            current = LineScene(
                identity: identity, glyphs: scene.glyphs, direction: lineDirection,
                bounds: scene.bounds, sizePx: scene.sizePx,
                startedAtMs: schedule.startedAtMs, anchorMs: anchor,
                isDropLine: isDropLine, seed: Double(schedule.index + 1)
            )
        }
        guard let scene = current else { return }
        let beat = model.latestBeat

        // The idle clock scattering out under the drop's first line.
        if idleExiting != nil {
            drawIdleExit(model: model, in: &context, palette: palette, now: now)
        }

        // The exiting previous line.
        if let exiting {
            let duration = Motion.exitDurationMs(exiting.entrance, glyphCount: exiting.glyphs.count, periodMs: beat.periodMs ?? 0)
            let elapsed = now - exiting.exitStartMs
            if duration > 0, elapsed < duration {
                drawGlyphs(
                    exiting.glyphs, in: &context, color: color(surgeInk(palette, surge: model.surgeValue)),
                    input: { glyph in
                        MotionInput(
                            entrance: exiting.entrance, hold: .still, elapsedMs: elapsed,
                            glyphIndex: glyph.index, glyphCount: exiting.glyphs.count,
                            emphasized: glyph.emphasized, timeMs: now,
                            lastOnsetAtMs: model.lastOnsetAtMs, nextBeatAtMs: beat.nextBeatAtMs ?? 0,
                            periodMs: beat.periodMs ?? 0, low: model.envelopeLow,
                            feel: direction.tempoFeel.factor, confidence: beat.confidence,
                            reducedMotion: reduceMotion, silent: beat.silence,
                            seed: exiting.seed, exiting: true
                        )
                    }
                )
            } else if elapsed >= duration {
                self.exiting = nil
            }
        }

        // Context lines: the neighbours, small and still (28 px away, half
        // shadow ink), never while the current line is xl.
        if settings.showContextLines, lineDirection.size != .xl {
            drawContextLine(
                index: schedule.index - 1, lines: lines, in: &context, area: area,
                viewport: viewport, palette: palette, anchorY: scene.bounds.y - 28, above: true
            )
            drawContextLine(
                index: schedule.index + 1, lines: lines, in: &context, area: area,
                viewport: viewport, palette: palette, anchorY: scene.bounds.y + scene.bounds.height + 28, above: false
            )
        }

        drawOrnament(scene.direction.ornament, bounds: scene.bounds, in: &context, palette: palette, surge: model.surgeValue)

        // The surge glow on the emphasized glyphs (at most three).
        let pulse = Motion.derivePulse(timeMs: now, lastOnsetAtMs: model.lastOnsetAtMs)
        let amount = glowAmount(pulse: pulse, surge: model.surgeValue, confidence: beat.confidence)
        if amount > 0 {
            let emphasized = scene.glyphs.filter(\.emphasized).prefix(glowMaxGlyphs)
            if !emphasized.isEmpty {
                context.drawLayer { layer in
                    layer.addFilter(.blur(radius: glowRadiusPx(amount)))
                    layer.opacity = glowOpacity(amount)
                    let accent = color(surgeAccent(palette, surge: model.surgeValue))
                    for glyph in emphasized {
                        drawOne(glyph, in: &layer, color: accent, transform: .identity)
                    }
                }
            }
        }

        let ink = color(surgeInk(palette, surge: model.surgeValue))
        let elapsed = scene.anchorMs.map { now - $0 } ?? (now - scene.startedAtMs)
        let anticipation = scene.anchorMs.map { $0 - scene.startedAtMs } ?? 0
        drawGlyphs(
            scene.glyphs, in: &context, color: ink,
            input: { glyph in
                MotionInput(
                    entrance: scene.isDropLine ? .drop : scene.direction.entrance,
                    hold: scene.direction.hold,
                    elapsedMs: elapsed,
                    glyphIndex: glyph.index, glyphCount: scene.glyphs.count,
                    emphasized: glyph.emphasized, timeMs: now,
                    lastOnsetAtMs: model.lastOnsetAtMs, nextBeatAtMs: beat.nextBeatAtMs ?? 0,
                    periodMs: beat.periodMs ?? 0, low: model.envelopeLow,
                    feel: direction.tempoFeel.factor, bar: beat.bar,
                    confidence: beat.confidence, reducedMotion: reduceMotion,
                    silent: beat.silence, seed: scene.seed,
                    anticipationMs: anticipation
                )
            }
        )
    }

    private func drawContextLine(
        index: Int, lines: [LyricLine], in context: inout GraphicsContext,
        area: PrintArea, viewport: StageViewport, palette: Palette,
        anchorY: Double, above: Bool
    ) {
        guard index >= 0, index < lines.count else { return }
        let text = lines[index].text
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        let sizePx = viewport.width * DirectionSize.xs.ratio
        let subArea = PrintArea(
            left: area.left, right: area.right,
            top: above ? anchorY - sizePx * 1.4 : anchorY,
            bottom: above ? anchorY : anchorY + sizePx * 1.4,
            captionBaseline: area.captionBaseline
        )
        let contextDirection = LineDirection(
            font: .gothic, weight: .regular, size: .xs, orientation: .horizontal,
            entrance: .cut, hold: .still, emphasis: [], accent: false, ornament: .none
        )
        let scene = builder.lineScene(
            text: text, direction: contextDirection,
            viewportWidth: viewport.width, area: subArea
        )
        var c = context
        c.opacity = 0.5
        let ink = color(contextInk(ink: surgeInk(palette, surge: 0), light: lightHexFor(palette)))
        for glyph in scene.glyphs {
            drawOne(glyph, in: &c, color: ink, transform: .identity)
        }
    }

    private func drawOrnament(_ ornament: Ornament, bounds: SpikeRect, in context: inout GraphicsContext, palette: Palette, surge: Double) {
        let accent = color(surgeAccent(palette, surge: surge))
        switch ornament {
        case .frame:
            let rect = CGRect(
                x: bounds.x - 12, y: bounds.y - 12,
                width: bounds.width + 24, height: bounds.height + 24
            )
            context.stroke(Path(roundedRect: rect, cornerRadius: 4), with: .color(accent), lineWidth: 1.5)
        case .circle:
            let rect = CGRect(
                x: bounds.x - 16, y: bounds.y - 16,
                width: bounds.width + 32, height: bounds.height + 32
            )
            context.stroke(Path(ellipseIn: rect), with: .color(accent), lineWidth: 1.5)
        case .rule:
            let rect = CGRect(x: bounds.x, y: bounds.y - 10, width: bounds.width, height: 2)
            context.fill(Path(rect), with: .color(accent))
        case .none, .grid, .numeral:
            break // the rules only ever produce frame / circle / rule
        }
    }

    // MARK: - Idle clock

    private func drawIdle(
        model: StageModel, in context: inout GraphicsContext,
        area: PrintArea, viewport: StageViewport, palette: Palette,
        now: Double, date: Date
    ) {
        buildClockIfNeeded(area: area, viewport: viewport, date: date)
        clockDiagnostic = "時計グリフ \(clockGlyphs.count) 字"
            + (builder.usedFallbackFont ? "（フォント代替あり）" : "（同梱フォント）")
        let ink = color(palette.ink)
        let accent = color(palette.accent)

        if idleExiting != nil {
            drawIdleExit(model: model, in: &context, palette: palette, now: now)
        } else {
            for clockGlyph in clockGlyphs {
                var c = context
                switch clockGlyph.role {
                case .time:
                    drawOne(clockGlyph.glyph, in: &c, color: ink, transform: .identity)
                case .seconds:
                    c.opacity = 0.55
                    drawOne(clockGlyph.glyph, in: &c, color: ink, transform: .identity)
                case .date:
                    c.opacity = 0.75
                    drawOne(clockGlyph.glyph, in: &c, color: ink, transform: .identity)
                case .weekday:
                    c.opacity = 0.75
                    drawOne(clockGlyph.glyph, in: &c, color: accent, transform: .identity)
                }
            }
        }
    }

    /// The wall clock (idleComposition.ts): HH:MM in mincho-old fitted to
    /// 94% of the print width, :SS in gothic at 0.32 of its size on the
    /// same baseline, the date below with only the weekday in the accent.
    /// Digits sit in fixed cells so a changing digit never shifts the row.
    private func buildClockIfNeeded(area: PrintArea, viewport: StageViewport, date: Date) {
        let calendar = Calendar.current
        let second = calendar.component(.second, from: date)
        if clockSecond == second, !clockGlyphs.isEmpty { return }
        clockSecond = second

        let timeFile = builder.fontFile(.minchoOld, .regular)
        let textFile = builder.fontFile(.gothic, .regular)
        let components = calendar.dateComponents([.hour, .minute, .second, .month, .day, .weekday], from: date)
        let hhmm = String(format: "%02d:%02d", components.hour ?? 0, components.minute ?? 0)
        let ss = String(format: ":%02d", components.second ?? 0)

        // Fit: advances are linear in size, so measure at 100 px and scale.
        let reference: Double = 100
        let digitScalars: [Unicode.Scalar] = Array("0123456789".unicodeScalars)
        func digitCell(_ file: String, _ sizePx: Double) -> Double {
            digitScalars.map { builder.metrics(file: file, scalar: $0, sizePx: sizePx).advance }.max() ?? 0
        }
        func runWidth(_ text: String, file: String, sizePx: Double) -> Double {
            let cell = digitCell(file, sizePx)
            return text.unicodeScalars.reduce(0) { sum, scalar in
                sum + (scalar == ":" ? builder.metrics(file: file, scalar: scalar, sizePx: sizePx).advance : cell)
            }
        }
        let secondsRatio = 0.32
        let widthAtReference = runWidth(hhmm, file: timeFile, sizePx: reference)
            + runWidth(ss, file: textFile, sizePx: reference * secondsRatio)
        let fit = reference * (0.94 * area.width) / max(widthAtReference, 1)
        let timePx = min(168, max(48, fit))
        let secondsPx = timePx * secondsRatio
        let baseline = area.top + 0.38 * area.height
        let totalWidth = runWidth(hhmm, file: timeFile, sizePx: timePx) + runWidth(ss, file: textFile, sizePx: secondsPx)

        var glyphs: [ClockGlyph] = []
        var x = area.left + (area.width - totalWidth) / 2
        var index = 100
        let timeCell = digitCell(timeFile, timePx)
        for scalar in hhmm.unicodeScalars {
            let m = builder.metrics(file: timeFile, scalar: scalar, sizePx: timePx)
            let cell = scalar == ":" ? m.advance : timeCell
            glyphs.append(ClockGlyph(
                glyph: DrawGlyph(
                    path: builder.path(file: timeFile, scalar: scalar, sizePx: timePx),
                    x: x + (cell - m.advance) / 2, y: baseline, rotateDeg: 0,
                    pivot: CGPoint(x: m.advance / 2, y: (m.ascent + m.descent) / 2),
                    index: index, count: 0, emphasized: false
                ),
                role: .time
            ))
            x += cell
            index += 1
        }
        clockFocus = UvPoint(x: 0.5, y: baseline / viewport.height)
        index = 200
        let secondsCell = digitCell(textFile, secondsPx)
        for scalar in ss.unicodeScalars {
            let m = builder.metrics(file: textFile, scalar: scalar, sizePx: secondsPx)
            let cell = scalar == ":" ? m.advance : secondsCell
            glyphs.append(ClockGlyph(
                glyph: DrawGlyph(
                    path: builder.path(file: textFile, scalar: scalar, sizePx: secondsPx),
                    x: x + (cell - m.advance) / 2, y: baseline, rotateDeg: 0,
                    pivot: CGPoint(x: m.advance / 2, y: (m.ascent + m.descent) / 2),
                    index: index, count: 0, emphasized: false
                ),
                role: .seconds
            ))
            x += cell
            index += 1
        }

        // The date row: M月D日（曜）, centred, the weekday kanji in the
        // accent. Built in segments so the role never depends on matching
        // characters (日 appears both in the day and as a weekday).
        let weekdays = ["日", "月", "火", "水", "木", "金", "土"]
        let weekday = weekdays[((components.weekday ?? 1) - 1 + 7) % 7]
        let segments: [(String, ClockGlyph.Role)] = [
            ("\(components.month ?? 0)月\(components.day ?? 0)日（", .date),
            (weekday, .weekday),
            ("）", .date),
        ]
        let datePx = viewport.width * 0.066
        let dateBaseline = baseline + 0.55 * timePx + 28
        let dateWidth = segments.reduce(0) { sum, segment in
            sum + segment.0.unicodeScalars.reduce(0) {
                $0 + builder.metrics(file: textFile, scalar: $1, sizePx: datePx).advance
            }
        }
        var dx = area.left + (area.width - dateWidth) / 2
        var dateIndex = 0
        for (segmentText, role) in segments {
            for scalar in segmentText.unicodeScalars {
                let m = builder.metrics(file: textFile, scalar: scalar, sizePx: datePx)
                glyphs.append(ClockGlyph(
                    glyph: DrawGlyph(
                        path: builder.path(file: textFile, scalar: scalar, sizePx: datePx),
                        x: dx, y: dateBaseline, rotateDeg: 0,
                        pivot: CGPoint(x: m.advance / 2, y: (m.ascent + m.descent) / 2),
                        index: dateIndex, count: 0, emphasized: false
                    ),
                    role: role
                ))
                dx += m.advance
                dateIndex += 1
            }
        }
        clockGlyphs = glyphs
    }

    /// The idle clock's scatter exit, shared by every composition the
    /// drop can land on. Clears itself when the exit has run its course.
    private func drawIdleExit(model: StageModel, in context: inout GraphicsContext, palette: Palette, now: Double) {
        guard let idleExiting else { return }
        let beat = model.latestBeat
        let duration = Motion.exitDurationMs(.scatter, glyphCount: idleExiting.glyphs.count, periodMs: beat.periodMs ?? 0)
        let elapsed = now - idleExiting.exitStartMs
        if elapsed < duration {
            drawGlyphs(
                idleExiting.glyphs, in: &context, color: color(palette.ink),
                input: { glyph in
                    MotionInput(
                        entrance: .scatter, elapsedMs: elapsed,
                        glyphIndex: glyph.index, glyphCount: idleExiting.glyphs.count,
                        timeMs: now, periodMs: beat.periodMs ?? 0,
                        seed: idleExiting.seed, exiting: true
                    )
                }
            )
        } else {
            self.idleExiting = nil
        }
    }

    // MARK: - Meter and caption

    /// The stage's visualizer (src/visualizer + bandMeter.ts): the plan
    /// for this stage (patterns.ts) — the clock and, until a song's
    /// pattern is chosen, every stage draws `bars`; the plain sheet draws
    /// `bars-bold`; a song's chosen pattern is drawn where it has a
    /// renderer and falls back to `bars` where it does not (the Expo
    /// registry likewise only draws the two foot patterns today). A
    /// pattern change crossfades over 1200 ms. The three band followers
    /// (meterFollow over meterTarget at the visualizer gain) are shared
    /// by both variants; Expo runs one BandMeter per stage mount.
    private func drawVisualizer(
        model: StageModel, kind: StageSourceKind,
        in context: inout GraphicsContext, area: PrintArea, palette: Palette, now: Double
    ) {
        let stage: VisualizerStage
        switch kind {
        case .idle: stage = .clock
        case .plain: stage = .sheet
        case .unsynced: stage = .nameplate
        case .synced: stage = .synced
        }
        let plan = planStageVisualizer(stage: stage, songPattern: model.songPattern) {
            $0 == .bars || $0 == .barsBold
        }

        // The followers run once per draw, whichever variant is shown.
        let dt = meterLastTs.map { now - $0 } ?? 16
        meterLastTs = now
        let silence = model.latestBeat.silence ? 1.0 : 0.0
        meterLow = meterFollow(current: meterLow, target: meterTarget(band: model.envelopeLow, silence: silence), dtMs: dt)
        meterMid = meterFollow(current: meterMid, target: meterTarget(band: model.envelopeMid, silence: silence), dtMs: dt)
        meterHigh = meterFollow(current: meterHigh, target: meterTarget(band: model.envelopeHigh, silence: silence), dtMs: dt)

        if plan.key != vizKey {
            vizLeaving = (key: vizKey, atMs: now)
            vizKey = plan.key
        }
        var rows: [(key: VisualizerKey, fade: Double)] = []
        if let leaving = vizLeaving {
            let f = crossfadeIn(now - leaving.atMs)
            if f >= 1 {
                vizLeaving = nil
                rows.append((vizKey, 1))
            } else {
                rows.append((leaving.key, 1 - f))
                rows.append((vizKey, f))
            }
        } else {
            rows.append((vizKey, 1))
        }
        for row in rows where row.fade > 0 {
            drawMeterRow(
                key: row.key, opacityScale: plan.opacityScale * row.fade,
                model: model, in: &context, area: area, palette: palette,
                dtMs: dt, silence: silence, now: now
            )
        }
    }

    /// One meter row at the foot of the print area: the rules, and for
    /// `bars-bold` the peak ticks and the kick's accent on the low side
    /// (bandMeter.ts / BandMeter.tsx).
    private func drawMeterRow(
        key: VisualizerKey, opacityScale: Double,
        model: StageModel, in context: inout GraphicsContext,
        area: PrintArea, palette: Palette,
        dtMs: Double, silence: Double, now: Double
    ) {
        let variant: MeterVariant = key == .barsBold ? .barsBold : .bars
        let count = meterRuleCount(variant)
        let baseline = area.bottom
        let ink = color(palette.ink)
        let bold = variant == .barsBold
        var flash: Double = 0
        if bold {
            if meterPeaks.count != count {
                meterPeaks = [Double](repeating: 0, count: count)
            }
            flash = meterKickFlash(
                pulse: Motion.derivePulse(timeMs: now, lastOnsetAtMs: model.lastOnsetAtMs),
                low: meterLow, silence: silence
            )
        }
        for i in 0..<count {
            let p = count <= 1 ? 0 : Double(i) / Double(count - 1)
            let shape = meterShape(index: i, count: count)
            let value = meterBandAt(p, low: meterLow, mid: meterMid, high: meterHigh)
            let height = meterRuleHeight(value: value, shape: shape)
            let x = meterRuleX(index: i, count: count, x: area.left, width: area.width)
            var c = context
            c.opacity = MeterConstants.opacity * opacityScale
            c.fill(
                Path(CGRect(x: x, y: baseline - height, width: MeterConstants.ruleWidth, height: height)),
                with: .color(ink)
            )
            if bold {
                let peak = meterPeakFollow(peak: meterPeaks[i], value: value * shape, dtMs: dtMs)
                meterPeaks[i] = peak
                let top = meterPeakTop(peak: peak, baseline: baseline)
                c.fill(
                    Path(CGRect(x: x, y: top, width: MeterConstants.ruleWidth, height: MeterConstants.peakHeight)),
                    with: .color(ink)
                )
                if flash > 0, meterKickSide(index: i, count: count) {
                    var lit = context
                    lit.opacity = MeterConstants.opacity * flash * opacityScale
                    lit.fill(
                        Path(CGRect(x: x, y: top, width: MeterConstants.ruleWidth, height: MeterConstants.peakHeight)),
                        with: .color(color(palette.accent))
                    )
                }
            }
        }
    }

    private func drawCaption(_ text: String, in context: inout GraphicsContext, area: PrintArea, viewport: StageViewport, palette: Palette) {
        let sizePx = viewport.width * DirectionSize.xs.ratio
        let file = builder.fontFile(.gothic, .regular)
        var x = area.left
        let ink = color(palette.ink)
        for scalar in text.unicodeScalars {
            let m = builder.metrics(file: file, scalar: scalar, sizePx: sizePx)
            let glyph = DrawGlyph(
                path: builder.path(file: file, scalar: scalar, sizePx: sizePx),
                x: x, y: area.captionBaseline, rotateDeg: 0,
                pivot: CGPoint(x: m.advance / 2, y: (m.ascent + m.descent) / 2),
                index: 0, count: 0, emphasized: false
            )
            drawOne(glyph, in: &context, color: ink, transform: .identity)
            x += m.advance
        }
    }

    // MARK: - Glyph drawing

    private func drawGlyphs(
        _ glyphs: [DrawGlyph],
        in context: inout GraphicsContext,
        color: Color,
        input: (DrawGlyph) -> MotionInput
    ) {
        for glyph in glyphs {
            let transform = Motion.glyphTransform(input(glyph))
            if transform.opacity <= 0 { continue }
            var c = context
            c.opacity = transform.opacity
            drawOne(glyph, in: &c, color: color, transform: transform)
        }
    }

    private func drawOne(_ glyph: DrawGlyph, in context: inout GraphicsContext, color: Color, transform: GlyphTransform) {
        var c = context
        c.translateBy(x: glyph.x + transform.dx, y: glyph.y + transform.dy)
        if glyph.rotateDeg != 0 {
            c.rotate(by: .degrees(glyph.rotateDeg))
        }
        if transform.rotateDeg != 0 {
            c.translateBy(x: glyph.pivot.x, y: glyph.pivot.y)
            c.rotate(by: .degrees(transform.rotateDeg))
            c.translateBy(x: -glyph.pivot.x, y: -glyph.pivot.y)
        }
        if transform.scale != 1 {
            c.translateBy(x: glyph.pivot.x, y: glyph.pivot.y)
            c.scaleBy(x: transform.scale, y: transform.scale)
            c.translateBy(x: -glyph.pivot.x, y: -glyph.pivot.y)
        }
        c.fill(glyph.path, with: .color(color))
    }

    private func color(_ hex: String) -> Color {
        guard let rgb = hexToRgb01(hex) else { return .white }
        return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
    }
}
