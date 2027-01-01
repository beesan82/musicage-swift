import CoreGraphics
import MusicageCore
import SwiftUI

/// What the stage shows, decided from the model's state (useStageSource's
/// source selection): a synced line, the synced song between its lines
/// (decision 5), the plain lyric sheet, the unsynced nameplate, or the idle
/// clock.
enum StageSourceKind: Equatable {
    case idle
    case synced
    /// The scheduled line is empty but the song goes on: an interlude, a
    /// blank line, the intro before the first line (Expo da8a87c,
    /// design spec §9.4 decision 5). The song's pattern stays; the clock
    /// fills the print area only under a foot pattern.
    case interlude
    case plain
    case unsynced(UnsyncedKind)
}

@MainActor
func stageSourceKind(model: StageModel) -> StageSourceKind {
    let result = model.recognition.result
    if let schedule = model.schedule, case .timestamped = result {
        if schedule.index >= 0 && !schedule.isEmpty { return .synced }
        // Quiet for 4 s or past the outro, the scheduler puts index -1 and
        // the stage gives way to the clock; otherwise an empty line is the
        // song's interlude.
        if model.scheduleGoesOn { return .interlude }
        if schedule.index >= 0 { return .synced }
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

/// Plain lyrics with something printable get the lyric sheet; blank text
/// stays the nameplate (useStageSource.ts `printablePlain`).
func isPrintablePlain(_ text: String) -> Bool {
    !plainParagraphs(text).isEmpty
}

/// Draws the stage's Canvas: the texture ground, the current lyric line
/// (with the previous line's exit, its context lines and its ornament),
/// the idle clock, the nameplate, the plain lyric sheet, the band meter
/// and the caption row. Scene state (built glyph layouts, the exiting line, the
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
        /// The line's hole in a back pattern (Cutout.swift), opening with
        /// its entrance; made once per line (the beat period read then).
        /// Nil for an empty line.
        var hole: CutoutHole?
        var sizePx: Double
        var startedAtMs: Double
        var anchorMs: Double?
        var entrance: Entrance
        var seed: Double
        /// When the line ends on the stage clock: its start plus the next
        /// line's song-time distance (LyricStage.tsx lineEndsAtMs); nil on
        /// the last line. Drives the emphasis colour migration.
        var endsAtMs: Double?
        /// Each glyph's rank among the emphasized (-1 if not), by order.
        var emphasisOrders: [Int]
        var emphasisCount: Int
        /// The neighbours, laid out once with the line (ContextLine.swift);
        /// nil for an xl line, a missing neighbour or a blank one.
        var prev: ContextScene?
        var next: ContextScene?
        /// The build 15c line parts, laid out once with the line
        /// (LyricStage.tsx, lineParts.ts). The placed glyphs: the
        /// proof-delete slashes are cut from them when the line leaves.
        var placed: [PlacedGlyph] = []
        var fontFile: String = ""
        /// How long the entrance runs (the beat period read once per line,
        /// as Expo's kakejikuMs / furinStartMs): the scroll's roll, and
        /// the start of the furin hold after it.
        var entranceMs: Double = 0
        /// furin: the thread up to the print area's top (nil without room).
        var furinThread: FurinThread?
        /// colophon / seigaiha in the corner away from the line; nil when
        /// that corner is not free (nothing is printed).
        var colophon: Colophon?
        var seigaiha: Seigaiha?
        var bouten: [SpikeRect] = []
        var kanjiFirstLeaders: [Bool] = []
    }

    /// A context line ready to draw: its glyphs and its accent rule.
    private struct ContextScene {
        var glyphs: [DrawGlyph]
        var rule: SpikeRect
    }

    private struct ExitingScene {
        var glyphs: [DrawGlyph]
        var entrance: Entrance
        var exitStartMs: Double
        var seed: Double
        /// The leaving line's accent flag and emphasis ranks: its
        /// emphasized glyphs leave in the accent, statically (a leaving
        /// layer has no line end).
        var lineAccent: Bool = false
        var emphasisOrders: [Int] = []
        var emphasisCount: Int = 0
        /// Set in a heavy face: the stroke twin leaves with it.
        var heavy: Bool = false
        /// Per glyph, by position: drawn in the accent outright (the
        /// clock's weekday) and its opacity multiplier (the seconds and
        /// the date). Empty for a lyric line.
        var glyphAccents: [Bool] = []
        var alphas: [Double] = []
        /// A leaving lyric line's hole in a back pattern, closing with its
        /// exit (Cutout.swift); nil for the clock and for an empty line.
        var hole: CutoutHole?
        /// The build 15c named exit (proof-delete, condense) or `auto`.
        var exit: LineExit = .auto
        /// The exit's length, fixed when it begins (LyricStage.tsx reads
        /// the period once, as the leaving hole does).
        var durationMs: Double = 0
        var bounds: SpikeRect = SpikeRect(x: 0, y: 0, width: 0, height: 0)
        /// proof-delete: one slash per glyph, struck from the head.
        var slashes: [ProofSlash] = []
        /// to-dot: where each glyph ends (the centre of its cell), by its
        /// position among the glyphs; the ink points are drawn there.
        var dots: [StagePoint] = []
        /// A furin line leaves at the angle it hung at, about its pivot,
        /// its thread going with it.
        var furinDeg: Double = 0
        var furinPivot: StagePoint?
        var furinThread: FurinThread?
        var notanAtExitMs: Double?
    }

    private var current: LineScene?
    private var exiting: ExitingScene?
    private var idleExiting: ExitingScene?
    private var lastDropAtMs: Double?
    private var dropConsumed = false
    private var clockKey: String?
    private var clockGlyphs: [ClockGlyph] = []
    private var clockCaption: IdleCaption?
    /// When the idle clock last came on stage: its rise runs from here.
    private var idleRiseFromMs: Double?
    /// Whether the clock was drawn on the previous frame / on this one,
    /// to see it come on stage.
    private var idleWasDrawn = false
    private var idleDrawnThisFrame = false
    /// The nameplate or the plain lyric sheet on stage.
    private var plate: PlateScene?
    private var clockFocus = SurfaceModel.idleFocus
    /// What the last idle draw built, for the settings sheet's development
    /// block: the clock's glyph count and whether the scene builder fell
    /// back to a system font. A black idle stage can be told apart with
    /// this (no glyphs built / fallback font / glyphs built but unseen).
    private(set) var clockDiagnostic = "時計はまだ描かれていません"

    // The song's visualizer (StageVisualizer.tsx): the patterns' running
    // state, kept for the song across the stage kinds (PatternRunner,
    // patternState.ts), the pattern on show and the one leaving in a
    // crossfade, and the stage it was on.
    private var vizRunner = PatternRunner()
    private var vizSongKey: String?
    private var vizStage: VisualizerStage?
    private var vizLastTs: Double?
    private var vizKey: VisualizerKey = .bars
    private var vizLeaving: (key: VisualizerKey, atMs: Double)?
    /// The last frame's visualizer plan and stage, for the development
    /// overlay (BRIEF15).
    private(set) var lastPlan: StageVisualizerPlan?
    private(set) var lastStage: VisualizerStage?

    /// The song's pattern as the stage kinds read it: the development
    /// override when one is set (so the interlude's clock and the lamp
    /// follow the pattern actually drawn), else the song's.
    private func stagePattern(_ model: StageModel) -> VisualizerKey? {
        model.patternOverride ?? model.songPattern
    }

    /// One glyph of the idle clock (idleComposition.ts): the weekday is
    /// drawn in the accent; the seconds and the date carry an alpha.
    private struct ClockGlyph {
        var glyph: DrawGlyph
        var accent: Bool
        var alpha: Double
    }

    /// The nameplate (nameplate.ts) or the plain lyric sheet
    /// (plainSheet.ts), built once per track and stage size.
    private struct PlateScene {
        var key: String
        var startedAtMs: Double
        /// The beat head the title's entrance lands on after a drop.
        var anchorMs: Double?
        var isDropLine: Bool
        var titleGlyphs: [DrawGlyph]
        var titleDirection: LineDirection
        /// Where the lamp lies: the title's box, or the sheet's body.
        var focusBounds: SpikeRect
        var artistGlyphs: [DrawGlyph]
        /// The 12x2 accent rule; nil on a nameplate without an artist.
        var rule: SpikeRect?
        /// The nameplate's rule sits with the artist at caption strength;
        /// the sheet's rule is printed at full strength.
        var ruleWithArtist: Bool
        var note: StageNote
        var noteText: String
        /// The sheet's whole body as one outline (nil on the nameplate).
        var body: Path?
    }

    // MARK: - Frame

    func draw(
        model: StageModel,
        settings: MusicageSettings,
        in context: inout GraphicsContext,
        size: CGSize,
        insets: EdgeInsets,
        date: Date
    ) {
        // The iPhone stage animates on every frame, as in the Expo app.
        let reduceMotion = false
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
                drop: textureDropAmount(
                    dip: model.dropAtMs.map { dropDipAmount(sinceMs: now - $0) } ?? 0,
                    reducedMotion: reduceMotion
                ),
                background: hexToRgb01(palette.background) ?? Rgb01(r: 0.04, g: 0.04, b: 0.05),
                light: hexToRgb01(lightHexFor(palette)) ?? Rgb01(r: 0.85, g: 0.8, b: 0.68),
                focus: focus,
                silence: beat.silence ? 1 : 0,
                // Wrapped hourly (float precision on long sessions) and
                // held at 0 under reduced motion.
                timeSeconds: textureTimeSeconds(nowMs: now, reducedMotion: reduceMotion)
            )
            let shader = textureDriver.shader(
                kind: textureKind, size: size, date: date, uniforms: uniforms,
                reducedMotion: reduceMotion
            )
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .shader(shader))
        }

        // Burn-in drift: ±8 px on two slow cycles (73 s / 113 s), at rest
        // under reduced motion. The ground itself does not drift; the
        // chrome takes the same offset in StageView.
        let drift = burnInDrift(
            timeSeconds: date.timeIntervalSinceReferenceDate, reducedMotion: reduceMotion
        )
        context.translateBy(x: drift.x, y: drift.y)

        switch kind {
        case .synced:
            // The visualizer sits behind the line (StageVisualizer).
            plate = nil
            drawVisualizer(model: model, kind: kind, in: &context, area: area, size: size, focus: focus, palette: palette, now: now, reduceMotion: reduceMotion)
            drawSynced(model: model, settings: settings, in: &context, area: area, viewport: viewport, palette: palette, now: now, reduceMotion: reduceMotion)
        case .interlude:
            // Between the synced song's lines (decision 5): the song's
            // pattern stays; the leaving line finishes its exit; the clock
            // fills the print area only under a foot pattern.
            plate = nil
            drawVisualizer(model: model, kind: kind, in: &context, area: area, size: size, focus: focus, palette: palette, now: now, reduceMotion: reduceMotion)
            drawSynced(model: model, settings: settings, in: &context, area: area, viewport: viewport, palette: palette, now: now, reduceMotion: reduceMotion)
            if interludeShowsClock(songPattern: stagePattern(model), drawable: PatternRegistry.isDrawable) {
                drawIdle(model: model, in: &context, viewport: viewport, palette: palette, now: now, date: date, reduceMotion: reduceMotion)
            } else if let track = model.recognition.result?.track {
                let caption = IdleCaption(
                    text: captionText(IdleTrack(title: track.title, artist: track.artist)),
                    x: area.left, y: area.captionBaseline, sizePx: viewport.width * DirectionSize.xs.ratio
                )
                drawCaption(caption, inks: StageInks(palette: palette, surge: model.surgeValue), in: &context)
            }
        case .idle:
            plate = nil
            drawVisualizer(model: model, kind: kind, in: &context, area: area, size: size, focus: focus, palette: palette, now: now, reduceMotion: reduceMotion)
            drawIdle(model: model, in: &context, viewport: viewport, palette: palette, now: now, date: date, reduceMotion: reduceMotion)
        case .plain, .unsynced:
            // The meter is drawn first, under every glyph (LyricStage.tsx).
            drawVisualizer(model: model, kind: kind, in: &context, area: area, size: size, focus: focus, palette: palette, now: now, reduceMotion: reduceMotion)
            if idleExiting != nil {
                drawIdleExit(model: model, in: &context, palette: palette, now: now, reduceMotion: reduceMotion)
            }
            drawPlate(
                model: model, kind: kind, in: &context, area: area, viewport: viewport,
                palette: palette, now: now, date: date, reduceMotion: reduceMotion
            )
        }
        idleWasDrawn = idleDrawnThisFrame
        idleDrawnThisFrame = false
    }

    // MARK: - Drop bookkeeping

    private func handleDrop(model: StageModel) {
        guard let dropAt = model.dropAtMs, dropAt != lastDropAtMs else { return }
        lastDropAtMs = dropAt
        dropConsumed = false
        // The idle clock scatters out on the drop's beat head, whichever
        // composition the drop lands on — when it is the clock that is on
        // stage and it has finished rising (LyricStage.tsx: a clock still
        // on its way in is simply replaced).
        let risen = idleRiseFromMs.map { dropAt - $0 >= Motion.entranceDurationMsBase(.rise) } ?? true
        if idleWasDrawn, risen, !clockGlyphs.isEmpty, let dropBeat = model.dropBeat {
            let head = Motion.dropHeadMs(
                fireAtMs: dropAt, nextBeatAtMs: dropBeat.nextBeatAtMs,
                periodMs: dropBeat.periodMs, confidence: dropBeat.confidence
            )
            // The clock's glyphs keep their marks while they scatter
            // (LyricStage.tsx idleExitByFace: the idle glyphs as set).
            idleExiting = ExitingScene(
                glyphs: clockGlyphs.map(\.glyph), entrance: .scatter, exitStartMs: head, seed: 1,
                glyphAccents: clockGlyphs.map(\.accent), alphas: clockGlyphs.map(\.alpha)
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
        // Between the lines the lamp rests: on the clock when it is shown
        // (under a foot pattern), else at its idle place (LyricStage.tsx
        // focusTarget with no scene).
        if kind == .interlude {
            return interludeShowsClock(songPattern: stagePattern(model), drawable: PatternRegistry.isDrawable)
                ? clockFocus : SurfaceModel.idleFocus
        }
        // The nameplate's title is the line on stage; on the lyric sheet
        // the lamp lies on the body (the whole text), not on the heading.
        if let plate, plate.focusBounds.width > 0 {
            return UvPoint(
                x: plate.focusBounds.midX / Double(size.width),
                y: plate.focusBounds.midY / Double(size.height)
            )
        }
        return SurfaceModel.idleFocus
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
        let line = lines[schedule.index]
        let identity = "\(line.text)|\(schedule.index)|\(schedule.startedAtMs)|\(settings.sizeScale)"

        if current?.identity != identity {
            let periodMs = model.latestBeat.periodMs ?? 0
            let displayMs: Double? = schedule.index + 1 < lines.count
                ? max(0, lines[schedule.index + 1].startMs - line.startMs) : nil
            let glyphCount = line.text.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }.count
            var selected = direction.lines[schedule.index]
            if lastPlan?.clearsLine == true && (selected.ornament == .grid || selected.ornament == .seigaiha) {
                selected.ornament = .none
            }
            if let ruby = selected.ruby, !ruby.isEmpty,
               [.colophon, .seigaiha, .bouten].contains(selected.ornament) {
                selected.ornament = .none
            }
            let lineDirection = Motion.fittedDirection(
                selected, glyphCount: glyphCount, periodMs: periodMs, displayMs: displayMs,
                charCount: line.text.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count
            )
            if let old = current {
                // The exit's length, read once as it begins; a named exit
                // (proof-delete, condense) runs its own length.
                let exitMs = Motion.exitDurationMs(
                    old.entrance, glyphCount: old.glyphs.count, periodMs: periodMs,
                    exit: old.direction.exit
                )
                // The leaving line's hole closes with its exit (decision 6,
                // M3); made once, as LyricStage.tsx's leavingHole.
                let leavingHole: CutoutHole? = old.glyphs.isEmpty ? nil : CutoutHole(
                    key: old.identity, bounds: vizBox(old.bounds), motion: .close,
                    startMs: schedule.startedAtMs,
                    durationMs: exitMs
                )
                let vertical = old.direction.orientation == .vertical
                let furin = old.direction.hold == .furin && !old.glyphs.isEmpty
                exiting = ExitingScene(
                    glyphs: old.glyphs, entrance: old.entrance,
                    exitStartMs: schedule.startedAtMs, seed: old.seed,
                    lineAccent: old.direction.accent,
                    emphasisOrders: old.emphasisOrders, emphasisCount: old.emphasisCount,
                    heavy: old.direction.hold != .notan && isHeavyFace(font: old.direction.font, weight: old.direction.weight),
                    hole: leavingHole,
                    exit: old.direction.exit,
                    durationMs: exitMs,
                    bounds: old.bounds,
                    slashes: old.direction.exit == .proofDelete && !old.fontFile.isEmpty
                        ? LineParts.proofSlashes(old.placed, vertical: vertical, measure: builder.glyphMeasure(file: old.fontFile))
                        : [],
                    dots: old.direction.exit == .toDot && !old.fontFile.isEmpty
                        ? LineParts.toDotCenters(old.placed, vertical: vertical, measure: builder.glyphMeasure(file: old.fontFile))
                        : [],
                    furinDeg: furin && !reduceMotion
                        ? LineParts.furinAngleDeg(elapsedMs: schedule.startedAtMs - furinStartMs(old)) : 0,
                    furinPivot: furin ? LineParts.furinPivot(bounds: old.bounds) : nil,
                    furinThread: furin ? old.furinThread : nil,
                    notanAtExitMs: old.direction.hold == .notan
                        ? schedule.startedAtMs - (old.anchorMs ?? old.startedAtMs) : nil
                )
            }
            // The settings' size scale enters as a wider layout viewport:
            // SIZE_RATIO is a share of the width, so the glyph size grows
            // with it while the print area stays put.
            // The line and its context lines keep clear of the room its
            // ornament takes (Ornaments.tsx lineArea).
            let numeral = numeralMetrics(viewport: viewport)
            let maxGlyphPx = viewport.width * settings.sizeScale * DirectionSize.xl.ratio
            let ornamentArea = lineArea(
                area, ornament: lineDirection.ornament, orientation: lineDirection.orientation,
                numeralAscent: numeral.ascent, numeralDescent: numeral.descent,
                maxGlyphPx: maxGlyphPx
            )
            // A furin line also leaves room above it for its thread.
            let inner = lineDirection.hold == .furin ? LineParts.furinArea(ornamentArea) : ornamentArea
            let scene = builder.lineScene(
                text: line.text,
                direction: lineDirection,
                viewportWidth: viewport.width * settings.sizeScale,
                area: inner
            )
            // Context lines: never beside an xl line.
            var prevScene: ContextScene?
            var nextScene: ContextScene?
            if lineDirection.size != .xl {
                let vertical = lineDirection.orientation == .vertical
                if schedule.index - 1 >= 0 {
                    prevScene = contextScene(
                        text: lines[schedule.index - 1].text, side: .prev, mainBounds: scene.bounds,
                        vertical: vertical, viewport: viewport, area: inner
                    )
                }
                if schedule.index + 1 < lines.count {
                    nextScene = contextScene(
                        text: lines[schedule.index + 1].text, side: .next, mainBounds: scene.bounds,
                        vertical: vertical, viewport: viewport, area: inner
                    )
                }
            }
            var anchor = schedule.landsAtMs
            var entrance = lineDirection.entrance
            if entrance == .unroll && (lineDirection.orientation == .vertical || scene.layout.columns != 1) {
                entrance = .fade
            }
            if let dropAt = model.dropAtMs, !dropConsumed, dropAt <= schedule.startedAtMs + 1 {
                // The first line of a newly recognized song drops in on the
                // drop's beat head if it is still ahead, as in LyricStage.
                let head: Double
                if let dropBeat = model.dropBeat {
                    head = Motion.dropHeadMs(
                        fireAtMs: dropAt, nextBeatAtMs: dropBeat.nextBeatAtMs,
                        periodMs: dropBeat.periodMs, confidence: dropBeat.confidence
                    )
                } else {
                    head = dropAt
                }
                if head > schedule.startedAtMs { anchor = head }
                entrance = .drop
                dropConsumed = true
            }
            // Lines play in real time, so the next line's song-time
            // distance from this one is also its stage-time distance.
            let endsAt = displayMs.map { schedule.startedAtMs + $0 }
            let ranks = emphasisOrders(scene.glyphs.map(\.emphasized))
            // The arriving line's hole opens with its entrance (decision 6,
            // M3; LyricStage.tsx arrivingHole); at once under reduced motion.
            let arrivingHole: CutoutHole? = scene.glyphs.isEmpty ? nil : CutoutHole(
                key: identity, bounds: vizBox(scene.bounds), motion: .open,
                startMs: reduceMotion ? -.infinity : schedule.startedAtMs,
                durationMs: reduceMotion
                    ? 0
                    : Motion.entranceDurationMs(entrance, glyphCount: scene.glyphs.count, periodMs: periodMs)
            )
            // The build 15c corner ornaments, set once per line: in the
            // corner of the whole print area away from the line, standing
            // clear of the foot meter at the bottom (CORNER_FOOT_ROOM).
            let hasGlyphs = !scene.glyphs.isEmpty
            let cornerFootRoom = MeterConstants.maxHeight + 8
            var colophon: Colophon?
            if hasGlyphs, lineDirection.ornament == .colophon {
                let serial = lines.prefix(schedule.index + 1)
                    .filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
                colophon = LineParts.colophonLayout(
                    rows: LineParts.colophonRows(ColophonFacts(
                        serial: serial, glyphCount: scene.glyphs.count,
                        orientation: lineDirection.orientation, font: lineDirection.font
                    )),
                    bounds: scene.bounds, area: area, placement: lineDirection.placement,
                    sizePx: viewport.width * DirectionSize.xs.ratio,
                    measure: builder.glyphMeasure(file: builder.fontFile(.gothic, .regular)),
                    footRoom: cornerFootRoom
                )
            }
            let seigaiha: Seigaiha? = hasGlyphs && lineDirection.ornament == .seigaiha
                ? LineParts.seigaihaLayout(
                    bounds: scene.bounds, area: area, placement: lineDirection.placement,
                    footRoom: cornerFootRoom
                )
                : nil
            let file = builder.fontFile(lineDirection.font, lineDirection.weight)
            current = LineScene(
                identity: identity, glyphs: scene.glyphs, direction: lineDirection,
                bounds: scene.bounds, hole: arrivingHole, sizePx: scene.sizePx,
                startedAtMs: schedule.startedAtMs, anchorMs: anchor,
                entrance: entrance, seed: Double(schedule.index + 1),
                endsAtMs: endsAt, emphasisOrders: ranks.orders, emphasisCount: ranks.count,
                prev: prevScene, next: nextScene,
                placed: scene.layout.glyphs,
                fontFile: file,
                entranceMs: Motion.entranceDurationMs(
                    entrance,
                    glyphCount: scene.glyphs.count, periodMs: periodMs
                ),
                furinThread: hasGlyphs && lineDirection.hold == .furin
                    ? LineParts.furinThread(bounds: scene.bounds, area: area) : nil,
                colophon: colophon,
                seigaiha: seigaiha,
                bouten: lineDirection.ornament == .bouten
                    ? LineParts.boutenDots(scene.layout.glyphs, emphasis: scene.layout.emphasized,
                                          vertical: lineDirection.orientation == .vertical,
                                          measure: builder.glyphMeasure(file: file)) : [],
                kanjiFirstLeaders: entrance == .kanjiFirst
                    ? scene.layout.glyphs.map { Motion.leadsKanjiFirst($0.scalar) } : []
            )
        }
        guard let scene = current else { return }
        let beat = model.latestBeat
        // The surge's ink and accent and the ink's body, once per frame
        // (LyricStage.tsx inkNow / accentNow / body).
        let inks = StageInks(palette: palette, surge: model.surgeValue)

        // The idle clock scattering out under the drop's first line.
        if idleExiting != nil {
            drawIdleExit(model: model, in: &context, palette: palette, now: now, reduceMotion: reduceMotion)
        }

        // beat-breath (design spec §9.2 item 10, LineParts.tsx
        // BeatBreathCamera): the lines and their marks grow by at most
        // 0.8% (1.2% in a surge) on each beat head, about the lamp's
        // centre (the line's own centre), settling with the pulse. Only
        // while the line on stage asks for it; at rest in silence, on an
        // untrusted grid and under reduced motion. The visualizer behind
        // and the clock are not under it.
        var stage = context
        if !schedule.isEmpty, scene.direction.camera == .beatBreath, !reduceMotion {
            let s = LineParts.beatBreathScale(
                pulse: Motion.derivePulse(timeMs: now, lastOnsetAtMs: model.lastOnsetAtMs),
                surge: model.surgeValue, confidence: beat.confidence, silent: beat.silence
            )
            if s != 1 {
                stage.translateBy(x: scene.bounds.midX, y: scene.bounds.midY)
                stage.scaleBy(x: s, y: s)
                stage.translateBy(x: -scene.bounds.midX, y: -scene.bounds.midY)
            }
        }
        let ink = color(inks.ink)
        let accent = color(inks.accent)

        // The exiting previous line.
        if let exiting {
            let duration = exiting.durationMs
            let elapsed = now - exiting.exitStartMs
            if duration > 0, elapsed < duration, !reduceMotion {
                // furin: the thread goes with the line, over its exit.
                if let thread = exiting.furinThread {
                    var c = stage
                    c.opacity = LineParts.furinThreadLeavingOpacity(elapsedMs: elapsed, durationMs: duration)
                    c.stroke(threadPath(thread), with: .color(ink), lineWidth: LineParts.furinThreadWidth)
                }
                // A furin line leaves at the angle it hung at.
                var leaving = stage
                if let pivot = exiting.furinPivot, exiting.furinDeg != 0 {
                    rotate(&leaving, degrees: exiting.furinDeg, about: pivot)
                }
                if exiting.exit == .underSink {
                    let ruleContext = leaving
                    applyUnderRule(
                        to: &leaving, in: ruleContext, bounds: exiting.bounds, fromRight: false,
                        elapsedMs: elapsed, leavingMs: duration, ink: ink
                    )
                }
                drawGlyphs(
                    exiting.glyphs, in: &leaving,
                    fill: { _, glyph in
                        glyphFill(
                            inks: inks, withBody: true, glyphAccent: false,
                            lineAccent: exiting.lineAccent,
                            emphasisOrder: rank(exiting.emphasisOrders, glyph.index),
                            emphasisCount: exiting.emphasisCount,
                            timeMs: now, lineStartedAtMs: exiting.exitStartMs, lineEndsAtMs: nil
                        )
                    },
                    stroke: exiting.heavy ? heavyStroke(model: model, now: now) : nil,
                    input: { glyph in
                        // to-dot: the glyph is carried from its origin to
                        // its cell's centre (GlyphLayer.tsx dotDx / dotDy).
                        let dot = exiting.dots.indices.contains(glyph.index) ? exiting.dots[glyph.index] : nil
                        return MotionInput(
                            entrance: exiting.entrance, hold: .still, elapsedMs: elapsed,
                            glyphIndex: glyph.index, glyphCount: exiting.glyphs.count,
                            emphasized: glyph.emphasized, timeMs: now,
                            lastOnsetAtMs: model.lastOnsetAtMs, nextBeatAtMs: beat.nextBeatAtMs ?? 0,
                            periodMs: beat.periodMs ?? 0, low: model.envelopeLow,
                            feel: direction.tempoFeel.factor, confidence: beat.confidence,
                            reducedMotion: reduceMotion, silent: beat.silence,
                            seed: exiting.seed, exiting: true, exit: exiting.exit, leavingMs: duration,
                            centerDx: glyph.part?.centerDx ?? 0, notanAtExitMs: exiting.notanAtExitMs,
                            dotDx: dot.map { $0.x - Double(glyph.x) } ?? 0,
                            dotDy: dot.map { $0.y - Double(glyph.y) } ?? 0
                        )
                    }
                )
                // to-dot: the ink points the glyphs shrink into, inside the
                // leaving line's own turn (LineParts.tsx ExitDots: round
                // points 2 px wide, in the ink).
                if !exiting.dots.isEmpty {
                    let dotOpacity = LineParts.toDotOpacity(elapsedMs: elapsed, durationMs: duration)
                    if dotOpacity > 0 {
                        var c = leaving
                        c.opacity = dotOpacity
                        let w = LineParts.toDotWidth
                        var path = Path()
                        for dot in exiting.dots {
                            path.addEllipse(in: CGRect(x: dot.x - w / 2, y: dot.y - w / 2, width: w, height: w))
                        }
                        c.fill(path, with: .color(ink))
                    }
                }
                // proof-delete: the slashes over the leaving line, above its
                // glyphs; each grows from its upper right end on its turn.
                if !exiting.slashes.isEmpty {
                    var marks = stage
                    marks.opacity = LineParts.proofMarksOpacity(elapsedMs: elapsed, durationMs: duration)
                    for slash in exiting.slashes {
                        let p = LineParts.proofStrokeProgress(
                            elapsedMs: elapsed, order: slash.order,
                            glyphCount: exiting.slashes.count, durationMs: duration
                        )
                        if p <= 0 { continue }
                        var path = Path()
                        path.move(to: CGPoint(x: slash.from.x, y: slash.from.y))
                        path.addLine(to: CGPoint(
                            x: slash.from.x + (slash.to.x - slash.from.x) * p,
                            y: slash.from.y + (slash.to.y - slash.from.y) * p
                        ))
                        marks.stroke(path, with: .color(accent), lineWidth: LineParts.proofSlashWidth)
                    }
                }
                // condense: the rule the leaving line folds into.
                if exiting.exit == .condense {
                    let rule = LineParts.condenseRule(bounds: exiting.bounds, elapsedMs: elapsed, durationMs: duration)
                    if rule.opacity > 0, rule.height > 0 {
                        var c = stage
                        c.opacity = rule.opacity
                        c.fill(
                            Path(CGRect(x: rule.x, y: rule.y, width: rule.width, height: rule.height)),
                            with: .color(ink)
                        )
                    }
                }
            } else if elapsed >= duration {
                self.exiting = nil
            }
        }

        // An empty line (the song's interlude): nothing of its own to draw,
        // no context lines, no ornament (LyricStage.tsx: no scene).
        if schedule.isEmpty { return }

        drawOrnament(
            scene.direction, bounds: scene.bounds, in: &stage, area: area,
            viewport: viewport, palette: palette, surge: model.surgeValue, bar: beat.bar
        )

        // The build 15c marks around the line (LineParts.tsx), timed from
        // its landing; under reduced motion they stand from the start.
        let anchorMs = scene.anchorMs ?? scene.startedAtMs
        let sinceAnchor = reduceMotion ? Double.infinity : now - anchorMs
        drawCornerMarks(scene, in: &stage, sinceAnchorMs: sinceAnchor, ink: ink, accent: accent)
        if let thread = scene.furinThread {
            var c = stage
            c.opacity = LineParts.furinThreadOpacity(elapsedMs: sinceAnchor)
            c.stroke(threadPath(thread), with: .color(ink), lineWidth: LineParts.furinThreadWidth)
        }

        let elapsed = scene.anchorMs.map { now - $0 } ?? (now - scene.startedAtMs)
        let anticipation = scene.anchorMs.map { max(0, $0 - scene.startedAtMs) } ?? 0
        let lineEntrance = scene.entrance
        // The line's motion, shared by its glyphs and their glow so the
        // glow never detaches during an entrance (GlowLayer.tsx: the same
        // glyphTransform, emphasized, never reduced, never leaving). The
        // build 15c geometry rides on each glyph: where the tracking
        // entrances start and the breathe hold's letter-spacing.
        let lineInput: (DrawGlyph, Bool) -> MotionInput = { glyph, glow in
            MotionInput(
                entrance: lineEntrance,
                hold: scene.direction.hold,
                elapsedMs: elapsed,
                glyphIndex: glyph.index, glyphCount: scene.glyphs.count,
                emphasized: glow || glyph.emphasized, timeMs: now,
                lastOnsetAtMs: model.lastOnsetAtMs, nextBeatAtMs: beat.nextBeatAtMs ?? 0,
                periodMs: beat.periodMs ?? 0, low: model.envelopeLow,
                feel: direction.tempoFeel.factor, bar: beat.bar,
                confidence: beat.confidence, reducedMotion: glow ? false : reduceMotion,
                silent: beat.silence, seed: scene.seed,
                anticipationMs: anticipation,
                trackX: glyph.part?.trackX ?? 0, trackY: glyph.part?.trackY ?? 0,
                emX: glyph.part?.emX ?? 0, emY: glyph.part?.emY ?? 0,
                centerDx: glyph.part?.centerDx ?? 0,
                leadingGlyph: scene.kanjiFirstLeaders.indices.contains(glyph.index) && scene.kanjiFirstLeaders[glyph.index]
            )
        }

        // The line's own layers (its glow and its shadowed glyphs):
        // kakejiku shows them only above the scroll's rod (a clip; the
        // glyphs do not move), and a furin line swings them as one block
        // about the middle of its top edge, inside the clip.
        var lineContext = stage
        let unroll = lineEntrance == .unroll
        let scroll = (lineEntrance == .kakejiku || unroll) && !reduceMotion
        if scroll {
            let since = now - anchorMs
            if since < scene.entranceMs {
                let progress = LineParts.kakejikuProgress(elapsedMs: since, durationMs: scene.entranceMs)
                let edge = unroll ? scene.bounds.x + scene.bounds.width * progress
                    : scene.bounds.y + scene.bounds.height * progress
                if since < 0 { lineContext.clip(to: Path()) }
                else { clipLine(&lineContext, edge: edge, fromRight: unroll) }
            }
        }
        if lineEntrance == .underLift && !reduceMotion {
            applyUnderRule(
                to: &lineContext, in: stage, bounds: scene.bounds,
                fromRight: scene.direction.orientation == .vertical, elapsedMs: elapsed, ink: ink
            )
        }
        if scene.direction.hold == .furin, !reduceMotion {
            let deg = LineParts.furinAngleDeg(elapsedMs: now - furinStartMs(scene))
            if deg != 0 {
                rotate(&lineContext, degrees: deg, about: LineParts.furinPivot(bounds: scene.bounds))
            }
        }

        if !scene.bouten.isEmpty {
            var marks = lineContext
            marks.opacity = 0.8
            for dot in scene.bouten { marks.fill(Path(ellipseIn: cgRect(dot)), with: .color(ink)) }
        }

        // The surge glow on the emphasized glyphs (at most three), under
        // the line.
        drawGlow(
            scene.glyphs, in: &lineContext, model: model, inks: inks, now: now,
            reduceMotion: reduceMotion, input: { lineInput($0, true) }
        )
        // The line on stage stands on a grounding shadow: the ground's
        // own colour, a little below, blurred (LINE_SHADOW_* in the Expo
        // stage). Only this line has it — not the context lines, the
        // caption, or the line on its way out.
        let shadow = color(palette.background).opacity(lineShadowAlpha)
        lineContext.drawLayer { layer in
            layer.addFilter(.shadow(color: shadow, radius: lineShadowBlur, x: 0, y: lineShadowDy))
            // An accent line's emphasized glyphs take the accent one after
            // another across the line (GlyphLayer.tsx emphasis migration).
            drawGlyphs(
                scene.glyphs, in: &layer,
                fill: { _, glyph in
                    glyphFill(
                        inks: inks, withBody: true, glyphAccent: false,
                        lineAccent: scene.direction.accent,
                        emphasisOrder: rank(scene.emphasisOrders, glyph.index),
                        emphasisCount: scene.emphasisCount,
                        timeMs: now, lineStartedAtMs: scene.startedAtMs, lineEndsAtMs: scene.endsAtMs
                    )
                },
                // A heavy face swells on beat heads: a stroke twin under
                // each fill (GlyphLayer.tsx `heavy`).
                stroke: scene.direction.hold != .notan && isHeavyFace(font: scene.direction.font, weight: scene.direction.weight)
                    ? heavyStroke(model: model, now: now) : nil,
                input: { lineInput($0, false) }
            )
        }

        // kakejiku's rod: an accent bar with a knob on each end, rolling
        // down the block as the line is let down, fading at the foot.
        if scroll {
            let since = now - anchorMs
            let rodOpacity = LineParts.kakejikuRodOpacity(elapsedMs: since, durationMs: scene.entranceMs)
            if rodOpacity > 0 {
                let thickness = LineParts.kakejikuRodHeight
                let rod: Path
                if unroll {
                    let p = LineParts.kakejikuProgress(elapsedMs: since, durationMs: scene.entranceMs)
                    rod = Path(CGRect(
                        x: scene.bounds.x + scene.bounds.width * p - thickness / 2, y: scene.bounds.y,
                        width: thickness, height: scene.bounds.height
                    ))
                } else {
                    let y = LineParts.kakejikuRodY(bounds: scene.bounds, elapsedMs: since, durationMs: scene.entranceMs)
                    let left = scene.bounds.x - LineParts.kakejikuRodOverhang
                    let right = scene.bounds.x + scene.bounds.width + LineParts.kakejikuRodOverhang
                    var path = Path(CGRect(x: left, y: y - thickness / 2, width: right - left, height: thickness))
                    for x in [left - LineParts.kakejikuKnobWidth, right] {
                        path.addRect(CGRect(
                            x: x, y: y - LineParts.kakejikuKnobHeight / 2,
                            width: LineParts.kakejikuKnobWidth, height: LineParts.kakejikuKnobHeight
                        ))
                    }
                    rod = path
                }
                var c = stage
                c.opacity = rodOpacity
                c.fill(rod, with: .color(accent))
            }
        }

        // Context lines (LyricStage.tsx contextLine): the neighbours in
        // gothic xs at half strength, each with its 10x2 accent rule,
        // fading in with the line. Drawn after the line, as in Expo.
        if settings.showContextLines {
            for neighbour in [scene.prev, scene.next] {
                guard let neighbour else { continue }
                drawContext(
                    neighbour, in: &stage, palette: palette, surge: model.surgeValue,
                    elapsedMs: now - scene.startedAtMs, now: now,
                    periodMs: beat.periodMs ?? 0, seed: scene.seed, reduceMotion: reduceMotion
                )
            }
        }
    }

    /// When a furin line's hold begins: the end of its entrance
    /// (LyricStage.tsx furinStartMs).
    private func furinStartMs(_ scene: LineScene) -> Double {
        (scene.anchorMs ?? scene.startedAtMs) + scene.entranceMs
    }

    /// Turns everything drawn after this in `context` by `degrees` about
    /// `pivot` (Skia's Group `origin`).
    private func rotate(_ context: inout GraphicsContext, degrees: Double, about pivot: StagePoint) {
        context.translateBy(x: pivot.x, y: pivot.y)
        context.rotate(by: .degrees(degrees))
        context.translateBy(x: -pivot.x, y: -pivot.y)
    }

    private func threadPath(_ thread: FurinThread) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: thread.x, y: thread.top))
        path.addLine(to: CGPoint(x: thread.x, y: thread.bottom))
        return path
    }

    /// colophon and seigaiha (LineParts.tsx ColophonMark, SeigaihaMark):
    /// the colophon typed on one glyph every 40 ms, flat ink at 0.5; the
    /// seigaiha's scales coming up rank by rank from the corner over
    /// 600 ms, 1px lines in the ink at 0.25 (the accent at 0.3 on an
    /// accent line). Both then stand still.
    private func drawCornerMarks(
        _ scene: LineScene, in context: inout GraphicsContext, sinceAnchorMs: Double,
        ink: Color, accent: Color
    ) {
        if let colophon = scene.colophon {
            let file = builder.fontFile(.gothic, .regular)
            var c = context
            c.opacity = LineParts.colophonOpacity
            for glyph in colophon.glyphs
            where LineParts.colophonGlyphOpacity(elapsedMs: sinceAnchorMs, order: glyph.order) > 0 {
                drawRow(
                    String(Character(glyph.scalar)), file: file, sizePx: colophon.sizePx,
                    x: glyph.x, baseline: glyph.y, in: &c, color: ink
                )
            }
        }
        if let pattern = scene.seigaiha {
            let accentLine = scene.direction.accent
            let base = accentLine ? LineParts.seigaihaAccentOpacity : LineParts.seigaihaInkOpacity
            for rank in 0..<pattern.rows {
                let opacity = LineParts.seigaihaRankOpacity(elapsedMs: sinceAnchorMs, rank: rank, ranks: pattern.rows)
                if opacity <= 0 { continue }
                let points = LineParts.seigaihaSegments(pattern.scales, rank: rank)
                var path = Path()
                var i = 0
                while i + 1 < points.count {
                    path.move(to: CGPoint(x: points[i].x, y: points[i].y))
                    path.addLine(to: CGPoint(x: points[i + 1].x, y: points[i + 1].y))
                    i += 2
                }
                var c = context
                c.opacity = base * opacity
                c.stroke(path, with: .color(accentLine ? accent : ink), lineWidth: LineParts.seigaihaStroke)
            }
        }
    }

    /// The beat-head glow of a surge (GlowLayer.tsx, spec §5): a blurred
    /// twin under each of the first three emphasized glyphs, in the
    /// surge's accent, lit by the beat pulse while the surge lasts. Each
    /// twin follows its glyph's motion (`input`): its place, turn and
    /// swell, and its opacity times the glow's. Never under reduced
    /// motion. Only the emphasized glyphs glow, so a line without
    /// emphasis (the nameplate's title) draws nothing.
    private func drawGlow(
        _ glyphs: [DrawGlyph], in context: inout GraphicsContext, model: StageModel,
        inks: StageInks, now: Double, reduceMotion: Bool, input: (DrawGlyph) -> MotionInput
    ) {
        guard glowEnabled(reducedMotion: reduceMotion) else { return }
        let glowing = glyphs.filter(\.emphasized).prefix(glowMaxGlyphs)
        if glowing.isEmpty { return }
        let pulse = Motion.derivePulse(timeMs: now, lastOnsetAtMs: model.lastOnsetAtMs)
        let amount = glowAmount(pulse: pulse, surge: model.surgeValue, confidence: model.latestBeat.confidence)
        if amount <= 0 { return }
        let accent = color(inks.accent)
        let radius = glowRadiusPx(amount)
        for glyph in glowing {
            let transform = Motion.glyphTransform(input(glyph))
            let opacity = transform.opacity * glowOpacity(amount)
            if opacity <= 0 { continue }
            // One layer per twin (at most three): GlowLayer blurs each Text.
            context.drawLayer { layer in
                layer.addFilter(.blur(radius: radius))
                layer.opacity = opacity
                drawOne(glyph, in: &layer, color: accent, transform: transform)
            }
        }
    }

    /// gothic s metrics, for the numeral ornament and its reach.
    private func numeralMetrics(viewport: StageViewport) -> GlyphMetrics {
        builder.metrics(
            file: builder.fontFile(.gothic, .regular),
            scalar: "0".unicodeScalars.first!, sizePx: viewport.width * DirectionSize.s.ratio
        )
    }

    private func contextScene(
        text: String, side: ContextSide, mainBounds: SpikeRect, vertical: Bool,
        viewport: StageViewport, area: PrintArea
    ) -> ContextScene? {
        let file = builder.fontFile(.gothic, .regular)
        guard let layout = contextLine(
            text: text, side: side, mainBounds: mainBounds, vertical: vertical,
            viewportWidth: viewport.width, area: area, measure: builder.glyphMeasure(file: file)
        ) else { return nil }
        return ContextScene(glyphs: placedGlyphs(layout.glyphs, file: file), rule: layout.rule)
    }

    /// DrawGlyphs for glyphs MusicageCore has already placed.
    private func placedGlyphs(_ glyphs: [PlacedGlyph], file: String) -> [DrawGlyph] {
        glyphs.enumerated().map { order, g in
            DrawGlyph(
                path: builder.path(file: file, scalar: g.scalar, sizePx: g.sizePx),
                x: g.x, y: g.y, rotateDeg: g.rotateDeg,
                pivot: CGPoint(x: g.metrics.advance / 2, y: (g.metrics.ascent + g.metrics.descent) / 2),
                index: order, count: glyphs.count, emphasized: false,
                sizePx: g.sizePx
            )
        }
    }

    /// A context line: flat, in the ink leaned toward the lamp, at half
    /// strength, its rule in the accent. It enters with the Expo context
    /// direction's `fade` and then stands still.
    private func drawContext(
        _ scene: ContextScene, in context: inout GraphicsContext, palette: Palette,
        surge: Double, elapsedMs: Double, now: Double, periodMs: Double, seed: Double,
        reduceMotion: Bool
    ) {
        var ruleContext = context
        ruleContext.opacity = ContextLineConstants.opacity
        ruleContext.fill(Path(cgRect(scene.rule)), with: .color(color(surgeAccent(palette, surge: surge))))
        let ink = color(contextInk(ink: surgeInk(palette, surge: surge), light: lightHexFor(palette)))
        for glyph in scene.glyphs {
            let transform = Motion.glyphTransform(MotionInput(
                entrance: .fade, hold: .still, elapsedMs: elapsedMs,
                glyphIndex: glyph.index, glyphCount: scene.glyphs.count,
                timeMs: now, periodMs: periodMs, reducedMotion: reduceMotion, seed: seed
            ))
            if transform.opacity <= 0 { continue }
            var c = context
            c.opacity = ContextLineConstants.opacity * transform.opacity
            drawOne(glyph, in: &c, color: ink, transform: transform)
        }
    }

    private func clipLine(_ context: inout GraphicsContext, edge: Double, fromRight: Bool) {
        let far = LineParts.kakejikuFar
        let rect = fromRight
            ? CGRect(x: -far, y: -far, width: far + edge, height: 2 * far)
            : CGRect(x: -far, y: -far, width: 2 * far, height: far + edge)
        context.clip(to: Path(rect))
    }

    private func applyUnderRule(
        to layer: inout GraphicsContext, in stage: GraphicsContext, bounds: SpikeRect,
        fromRight: Bool, elapsedMs: Double, leavingMs: Double? = nil, ink: Color
    ) {
        let span = fromRight ? bounds.width : bounds.height
        let edge = fromRight ? bounds.x + bounds.width : bounds.y + bounds.height
        let frame = LineParts.underRuleFrame(span: span, elapsedMs: elapsedMs, leavingMs: leavingMs)
        if !frame.visible { layer.clip(to: Path()) }
        if leavingMs != nil || frame.offset > 0 {
            clipLine(&layer, edge: edge, fromRight: fromRight)
            layer.translateBy(x: fromRight ? frame.offset : 0, y: fromRight ? 0 : frame.offset)
        }
        if frame.ruleScale > 0 && frame.opacity > 0 {
            let width = bounds.width * frame.ruleScale
            let height = bounds.height * frame.ruleScale
            let rect = fromRight
                ? CGRect(x: edge, y: bounds.y + (bounds.height - height) / 2, width: 1, height: height)
                : CGRect(x: bounds.x + (bounds.width - width) / 2, y: edge, width: width, height: 1)
            var marks = stage
            marks.opacity = frame.opacity
            marks.fill(Path(rect), with: .color(ink))
        }
    }

    private func cgRect(_ r: SpikeRect) -> CGRect {
        CGRect(x: r.x, y: r.y, width: r.width, height: r.height)
    }

    private func segmentPath(_ s: OrnamentSegment) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: s.x1, y: s.y1))
        path.addLine(to: CGPoint(x: s.x2, y: s.y2))
        return path
    }

    /// One row of text set glyph by glyph from `x` on `baseline` (the
    /// caption, a note, the numeral). Returns the x after the last glyph.
    @discardableResult
    private func drawRow(
        _ text: String, file: String, sizePx: Double, x: Double, baseline: Double,
        in context: inout GraphicsContext, color: Color
    ) -> Double {
        var cursor = x
        for scalar in text.unicodeScalars {
            let m = builder.metrics(file: file, scalar: scalar, sizePx: sizePx)
            let glyph = DrawGlyph(
                path: builder.path(file: file, scalar: scalar, sizePx: sizePx),
                x: cursor, y: baseline, rotateDeg: 0,
                pivot: CGPoint(x: m.advance / 2, y: (m.ascent + m.descent) / 2),
                index: 0, count: 0, emphasized: false
            )
            drawOne(glyph, in: &context, color: color, transform: .identity)
            cursor += m.advance
        }
        return cursor
    }

    /// The line's ornament (Ornaments.tsx): printed marks in the palette's
    /// ink and accent, behind the line, all inside the print area. `area`
    /// is the whole print area (the grid fills it, the numeral heads it).
    private func drawOrnament(
        _ direction: LineDirection, bounds: SpikeRect, in context: inout GraphicsContext,
        area: PrintArea, viewport: StageViewport, palette: Palette, surge: Double, bar: Int
    ) {
        let ink = color(surgeInk(palette, surge: surge))
        let accent = color(surgeAccent(palette, surge: surge))
        switch direction.ornament {
        case .rule:
            // In the accent on an accent line, else in the ink at 0.7.
            var c = context
            c.opacity = direction.accent ? 1 : OrnamentConstants.ruleInkOpacity
            c.stroke(
                segmentPath(ornamentRule(bounds: bounds, orientation: direction.orientation)),
                with: .color(direction.accent ? accent : ink), lineWidth: OrnamentConstants.ruleWidth
            )
        case .frame:
            let frame = ornamentFrame(bounds: bounds)
            var c = context
            c.opacity = OrnamentConstants.frameOpacity
            c.stroke(Path(cgRect(frame.inner)), with: .color(ink), lineWidth: OrnamentConstants.frameWidth)
            c.stroke(Path(cgRect(frame.outer)), with: .color(ink), lineWidth: OrnamentConstants.frameOuterWidth)
        case .circle:
            let circle = ornamentCircle(bounds: bounds, area: area)
            var c = context
            c.opacity = OrnamentConstants.circleOpacity
            c.stroke(
                Path(ellipseIn: CGRect(
                    x: circle.cx - circle.radius, y: circle.cy - circle.radius,
                    width: circle.radius * 2, height: circle.radius * 2
                )),
                with: .color(accent), lineWidth: OrnamentConstants.circleWidth
            )
        case .grid:
            var c = context
            c.opacity = OrnamentConstants.gridOpacity
            for segment in ornamentGrid(area: area) {
                c.stroke(segmentPath(segment), with: .color(ink), lineWidth: OrnamentConstants.gridWidth)
            }
        case .numeral:
            // The bar number in gothic s, top right, the ink rule under it.
            let file = builder.fontFile(.gothic, .regular)
            let sizePx = viewport.width * DirectionSize.s.ratio
            let text = ornamentNumeralText(bar: bar)
            let width = text.unicodeScalars.reduce(0.0) {
                $0 + builder.metrics(file: file, scalar: $1, sizePx: sizePx).advance
            }
            let metrics = numeralMetrics(viewport: viewport)
            let numeral = ornamentNumeral(
                area: area, textWidth: width, ascent: metrics.ascent, descent: metrics.descent
            )
            drawRow(text, file: file, sizePx: sizePx, x: numeral.textX, baseline: numeral.baseline, in: &context, color: accent)
            context.fill(Path(cgRect(numeral.rule)), with: .color(ink))
        case .colophon, .seigaiha, .bouten:
            // Set in a corner away from the line (drawCornerMarks).
            break
        case .none:
            break
        }
    }

    // MARK: - Idle clock

    private func drawIdle(
        model: StageModel, in context: inout GraphicsContext,
        viewport: StageViewport, palette: Palette,
        now: Double, date: Date, reduceMotion: Bool
    ) {
        let track = model.recognition.result?.track.map { IdleTrack(title: $0.title, artist: $0.artist) }
        buildClockIfNeeded(viewport: viewport, date: date, track: track)
        clockDiagnostic = "時計グリフ \(clockGlyphs.count) 字"
            + (builder.usedFallbackFont ? "（フォント代替あり）" : "（同梱フォント）")
        let inks = StageInks(palette: palette, surge: model.surgeValue)

        // The clock rises when idle comes on (and again once the drop's
        // scatter has run its course); a ticking second never restarts it.
        if !idleWasDrawn || idleRiseFromMs == nil { idleRiseFromMs = now }
        idleDrawnThisFrame = true
        if idleExiting != nil {
            drawIdleExit(model: model, in: &context, palette: palette, now: now, reduceMotion: reduceMotion)
            if idleExiting == nil { idleRiseFromMs = now }
        } else {
            let elapsed = now - (idleRiseFromMs ?? now)
            // One grounding shadow for the whole clock, not the caption.
            let shadow = color(palette.background).opacity(lineShadowAlpha)
            // The clock's glyphs take the ink's body; the weekday the
            // accent body (GlyphLayer.tsx, idle glyph marks).
            context.drawLayer { layer in
                layer.addFilter(.shadow(color: shadow, radius: lineShadowBlur, x: 0, y: lineShadowDy))
                for clockGlyph in clockGlyphs {
                    let transform = Motion.glyphTransform(MotionInput(
                        entrance: .rise, hold: .still, elapsedMs: elapsed,
                        glyphIndex: clockGlyph.glyph.index, glyphCount: clockGlyphs.count,
                        timeMs: now, reducedMotion: reduceMotion, seed: 0
                    ))
                    let opacity = transform.opacity * clockGlyph.alpha
                    if opacity <= 0 { continue }
                    var c = layer
                    c.opacity = opacity
                    let fill = clockGlyph.accent
                        ? GlyphFill(color: inks.accent, body: inks.accentBody)
                        : GlyphFill(color: inks.ink, body: inks.inkBody)
                    drawOne(clockGlyph.glyph, in: &c, shading: shading(fill, for: clockGlyph.glyph), transform: transform)
                }
            }
        }

        if let caption = clockCaption {
            drawCaption(caption, inks: inks, in: &context)
        }
    }

    /// The recognized track's caption: a 12x2 accent rule above gothic xs.
    private func drawCaption(_ caption: IdleCaption, inks: StageInks, in context: inout GraphicsContext) {
        let file = builder.fontFile(ClockConstants.textFace, .regular)
        let ascent = builder.metrics(
            file: file, scalar: "0".unicodeScalars.first!, sizePx: caption.sizePx
        ).ascent
        context.fill(
            Path(CGRect(
                x: caption.x, y: caption.y + ascent - captionRuleGap - captionRuleHeight,
                width: captionRuleWidth, height: captionRuleHeight
            )),
            with: .color(color(inks.accent))
        )
        var c = context
        c.opacity = captionOpacity
        drawRow(
            caption.text, file: file, sizePx: caption.sizePx, x: caption.x, baseline: caption.y,
            in: &c, color: color(inks.ink)
        )
    }

    /// The wall clock (idleComposition.ts): HH:MM in mincho-old fitted to
    /// 94% of the print width, :SS in gothic at 0.32 of its size on the
    /// same baseline, the date below with only the weekday in the accent.
    /// Digits sit in fixed cells so a changing digit never shifts the row.
    /// The placement itself is MusicageCore's composeClock (the port of
    /// idleComposition.ts, with the date baseline's clamp above the meter
    /// and the time's clamp under the print area's top); this only turns
    /// its glyphs into outlines, once a second.
    private func buildClockIfNeeded(viewport: StageViewport, date: Date, track: IdleTrack?) {
        let time = ClockTime(date: date)
        let key = "\(time.hour):\(time.minute):\(time.second)|\(time.month)/\(time.day)"
            + "|\(viewport.width)x\(viewport.height)|\(viewport.insetTop)|\(viewport.insetBottom)"
            + "|\(track.map { captionText($0) } ?? "")"
        if clockKey == key, !clockGlyphs.isEmpty { return }
        clockKey = key

        let timeFile = builder.fontFile(ClockConstants.timeFace, .regular)
        let textFile = builder.fontFile(ClockConstants.textFace, .regular)
        let composition = composeClock(
            now: time, viewport: viewport, track: track,
            measure: builder.glyphMeasure(file: textFile),
            timeMeasure: builder.glyphMeasure(file: timeFile)
        )
        clockGlyphs = composition.glyphs.map { g in
            let file = g.face == .primary ? timeFile : textFile
            let m = builder.metrics(file: file, scalar: g.scalar, sizePx: g.sizePx)
            return ClockGlyph(
                glyph: DrawGlyph(
                    path: builder.path(file: file, scalar: g.scalar, sizePx: g.sizePx),
                    x: g.x, y: g.y, rotateDeg: 0,
                    pivot: CGPoint(x: m.advance / 2, y: (m.ascent + m.descent) / 2),
                    index: g.index, count: composition.glyphs.count, emphasized: false,
                    sizePx: g.sizePx
                ),
                accent: g.accent,
                alpha: g.alpha
            )
        }
        clockCaption = composition.caption
        clockFocus = UvPoint(
            x: composition.focus.x / viewport.width,
            y: composition.focus.y / viewport.height
        )
    }

    /// The idle clock's scatter exit, shared by every composition the
    /// drop can land on. Clears itself when the exit has run its course.
    private func drawIdleExit(
        model: StageModel, in context: inout GraphicsContext, palette: Palette, now: Double, reduceMotion: Bool
    ) {
        guard let idleExiting else { return }
        let beat = model.latestBeat
        let duration = Motion.exitDurationMs(.scatter, glyphCount: idleExiting.glyphs.count, periodMs: beat.periodMs ?? 0)
        let elapsed = now - idleExiting.exitStartMs
        if elapsed < duration {
            // Like every glyph layer, in the surge's ink with the ink's
            // body; the weekday keeps the accent and the seconds and the
            // date their alpha.
            let inks = StageInks(palette: palette, surge: model.surgeValue)
            drawGlyphs(
                idleExiting.glyphs, in: &context,
                // The marks are by position: a clock glyph's `index` is not
                // (the date counts from 0 again).
                fill: { position, _ in
                    let marked = idleExiting.glyphAccents.indices.contains(position)
                        && idleExiting.glyphAccents[position]
                    return glyphFill(
                        inks: inks, withBody: true, glyphAccent: marked, lineAccent: false,
                        emphasisOrder: -1, emphasisCount: 0,
                        timeMs: now, lineStartedAtMs: idleExiting.exitStartMs, lineEndsAtMs: nil
                    )
                },
                alpha: { position, _ in
                    idleExiting.alphas.indices.contains(position) ? idleExiting.alphas[position] : 1
                },
                input: { glyph in
                    MotionInput(
                        entrance: .scatter, elapsedMs: elapsed,
                        glyphIndex: glyph.index, glyphCount: idleExiting.glyphs.count,
                        timeMs: now, periodMs: beat.periodMs ?? 0,
                        // Under reduced motion the clock is simply gone
                        // (LyricStage.tsx skips the drop's scatter).
                        reducedMotion: reduceMotion,
                        seed: idleExiting.seed, exiting: true
                    )
                }
            )
        } else {
            self.idleExiting = nil
        }
    }

    // MARK: - Meter and caption

    /// The song's visualizer (StageVisualizer.tsx, build 15b): the plan for
    /// this stage (Patterns.swift) — the clock draws `bars`; the plain
    /// sheet `bars-bold`; the nameplate, the synced stage and its
    /// interludes the song's pattern (`bars` until it is chosen), the
    /// nameplate at the `plate` presence. Every pattern has a renderer
    /// (PatternRegistry.swift; `stipple` since BRIEF25).
    ///
    /// The patterns' state belongs to the song, not to the stage kind: one
    /// PatternRunner per song (keyed by the track), so the clock of a quiet
    /// spell swaps the pattern at most and its rings and land go on. When
    /// the song's pattern arrives while a stage is up, the pattern on show
    /// hands over to it once by a 1200 ms crossfade (at once under reduced
    /// motion); a change of the stage kind swaps at once. The leaving
    /// pattern is drawn at its own opacity times the fade, without the
    /// cut-out; the arriving one at the fade times the stage's scale, inside
    /// the line's cut-out when it is a back pattern behind the synced line.
    private func drawVisualizer(
        model: StageModel, kind: StageSourceKind,
        in context: inout GraphicsContext, area: PrintArea, size: CGSize, focus: UvPoint,
        palette: Palette, now: Double, reduceMotion: Bool
    ) {
        let stage: VisualizerStage
        switch kind {
        case .idle: stage = .clock
        case .plain: stage = .sheet
        case .unsynced: stage = .nameplate
        case .synced: stage = .synced
        case .interlude: stage = .interlude
        }
        // The development override (BRIEF15) cuts in here and nowhere else:
        // with none set this is the automatic plan, unchanged.
        let plan = planStageVisualizer(
            stage: stage, songPattern: model.songPattern, drawable: PatternRegistry.isDrawable,
            override: model.patternOverride
        )
        lastPlan = plan
        lastStage = stage

        // One visualizer per song: a new track starts from nothing.
        let songKey = model.recognition.result?.track.map { "viz-song:\($0.artist)/\($0.title)" } ?? "viz-none"
        if songKey != vizSongKey {
            vizSongKey = songKey
            // The song's seed places its rain and phases its lantern
            // (LyricStage.tsx `songSeed={fnv1a(vizKey)}`).
            vizRunner = PatternRunner(songSeed: fnv1a(songKey))
            vizKey = plan.key
            vizLeaving = nil
        } else if plan.key != vizKey {
            // Only the song's pattern arriving on the same stage is a
            // crossfade.
            let fade = !reduceMotion && vizStage == stage
            vizLeaving = fade ? (key: vizKey, atMs: now) : nil
            vizKey = plan.key
        }
        vizStage = stage
        if let leaving = vizLeaving, now - leaving.atMs >= VisualizerPatterns.crossfadeMs {
            vizLeaving = nil
        }
        let share = vizLeaving.map { crossfadeIn(now - $0.atMs) } ?? 1

        let dt = vizLastTs.map { now - $0 } ?? 16
        vizLastTs = now
        let beat = model.latestBeat
        let geometry = VizGeometry(
            row: VizRow(x: area.left, width: area.right - area.left, baseline: area.bottom),
            area: VizArea(area), focus: focus,
            viewportWidth: Double(size.width), viewportHeight: Double(size.height)
        )
        let input = VizFrameInput(
            low: model.envelopeLow, mid: model.envelopeMid, high: model.envelopeHigh,
            energy: beat.energy, onsetAtMs: model.lastOnsetAtMs, confidence: beat.confidence,
            silence: beat.silence ? 1 : 0,
            pulse: Motion.derivePulse(timeMs: now, lastOnsetAtMs: model.lastOnsetAtMs),
            periodMs: beat.periodMs ?? 0
        )
        var keys = [vizKey]
        if let leaving = vizLeaving { keys.append(leaving.key) }
        vizRunner.step(keys, input: input, geometry: geometry, dtMs: dt, reducedMotion: reduceMotion)

        // The patterns are printed in the stage's ink as it is now (the
        // surge tint included); a beat's local flash in its accent.
        let ink = color(surgeInk(palette, surge: model.surgeValue))
        let accent = color(surgeAccent(palette, surge: model.surgeValue))
        if let leaving = vizLeaving {
            drawPattern(
                vizRunner.drawing(leaving.key, geometry: geometry, presence: plan.presence, reducedMotion: reduceMotion),
                in: &context, opacity: 1 - share, ink: ink, accent: accent, holes: nil, edge: CutoutConstants.edge, now: now
            )
        }
        // The line's holes (decision 6): the leaving line's closing with its
        // exit, the line on stage's opening with its entrance; between the
        // lines only the leaving one's.
        var holes: [CutoutHole]?
        if plan.clearsLine {
            var list: [CutoutHole] = []
            if let hole = exiting?.hole { list.append(hole) }
            if kind == .synced, let hole = current?.hole { list.append(hole) }
            holes = list
        }
        drawPattern(
            vizRunner.drawing(vizKey, geometry: geometry, presence: plan.presence, reducedMotion: reduceMotion),
            in: &context, opacity: share * plan.opacityScale, ink: ink, accent: accent,
            holes: holes, edge: CutoutConstants.edge, now: now
        )
    }

    /// One pattern's marks (PatternScene.swift) as Canvas strokes and
    /// fills, into one layer drawn at `opacity` (the Group's opacity in
    /// StageVisualizer.tsx: the crossfade's share times the stage's 0.6
    /// behind the synced line). Each mark keeps its own opacity inside the
    /// layer. With `holes` the layer is the line's cut-out (decision 6):
    /// soft, each hole a blurred rounded rect erasing the pattern
    /// (`destinationOut`); hard, an inverted rounded clip around the line on
    /// stage (LineCutout.tsx).
    private func drawPattern(
        _ drawing: VizDrawing, in context: inout GraphicsContext, opacity: Double,
        ink: Color, accent: Color, holes: [CutoutHole]?, edge: CutoutEdge, now: Double
    ) {
        if opacity <= 0 || drawing.marks.isEmpty { return }
        var outer = context
        outer.opacity = opacity
        outer.drawLayer { layer in
            layer.opacity = 1
            layer.blendMode = .normal
            if let holes, edge == .hard, let open = holesFor(.hard, holes).first {
                let clip = hardClip(open.bounds)
                layer.clip(
                    to: Path(roundedRect: CGRect(x: clip.rect.x, y: clip.rect.y, width: clip.rect.width, height: clip.rect.height),
                             cornerRadius: clip.r),
                    options: .inverse
                )
            }
            var marks = layer
            if let box = drawing.clip {
                marks.clip(to: Path(CGRect(x: box.x, y: box.y, width: box.width, height: box.height)))
            }
            for mark in drawing.marks where mark.opacity > 0 {
                var c = marks
                c.opacity = mark.opacity
                let shading = GraphicsContext.Shading.color(mark.color == .accent ? accent : ink)
                let style = StrokeStyle(
                    lineWidth: mark.strokeWidth,
                    lineCap: mark.round ? .round : .butt,
                    lineJoin: mark.round ? .round : .miter
                )
                switch mark.shape {
                case .polyline(let points):
                    guard points.count >= 2 else { continue }
                    var path = Path()
                    path.addLines(points.map { CGPoint(x: $0.x, y: $0.y) })
                    c.stroke(path, with: shading, style: style)
                case .segments(let points):
                    guard points.count >= 2 else { continue }
                    var path = Path()
                    var i = 0
                    while i + 1 < points.count {
                        path.move(to: CGPoint(x: points[i].x, y: points[i].y))
                        path.addLine(to: CGPoint(x: points[i + 1].x, y: points[i + 1].y))
                        i += 2
                    }
                    c.stroke(path, with: shading, style: style)
                case .circle(let cx, let cy, let r):
                    guard r > 0 else { continue }
                    c.stroke(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)), with: shading, style: style)
                case .rect(let box):
                    guard box.width > 0, box.height > 0 else { continue }
                    c.fill(Path(CGRect(x: box.x, y: box.y, width: box.width, height: box.height)), with: shading)
                case .disc(let cx, let cy, let r):
                    guard r > 0 else { continue }
                    c.fill(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)), with: shading)
                case .dots(let points, let r):
                    // A row of `stipple`'s dots: one path, one fill.
                    guard r > 0, !points.isEmpty else { continue }
                    var path = Path()
                    for p in points {
                        path.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
                    }
                    c.fill(path, with: shading)
                case .glow(let cx, let cy, let r, let stops):
                    // The lantern keeps its own amber whatever the palette
                    // (LanternPattern.tsx RadialGradient).
                    guard r > 0 else { continue }
                    let gradient = Gradient(stops: stops.map { stop in
                        Gradient.Stop(
                            color: Color(
                                red: stop.red / 255, green: stop.green / 255, blue: stop.blue / 255,
                                opacity: stop.alpha
                            ),
                            location: CGFloat(stop.position)
                        )
                    })
                    c.fill(
                        Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)),
                        with: .radialGradient(
                            gradient, center: CGPoint(x: cx, y: cy), startRadius: 0, endRadius: CGFloat(r)
                        )
                    )
                }
            }
            // E3 + M3: each hole opens or closes about its own centre with
            // its line's entrance or exit, erased with a soft edge.
            guard let holes, edge == .soft else { return }
            for hole in holesFor(.soft, holes) {
                let openness = holeOpenness(hole.motion, startMs: hole.startMs, durationMs: hole.durationMs, nowMs: now)
                let shape = holeShape(hole.bounds, openness: openness, edge: .soft)
                if shape.width <= 0 || shape.height <= 0 { continue }
                var erase = layer
                erase.blendMode = .destinationOut
                erase.drawLayer { h in
                    h.opacity = 1
                    h.blendMode = .normal
                    // Skia's BlurMask takes the Gaussian's sigma; SwiftUI's
                    // blur radius is read as the same sigma here.
                    h.addFilter(.blur(radius: cutoutBlurSigma()))
                    h.fill(
                        Path(roundedRect: CGRect(x: shape.x, y: shape.y, width: shape.width, height: shape.height),
                             cornerRadius: shape.r),
                        with: .color(.black)
                    )
                }
            }
        }
    }

    private func vizBox(_ r: SpikeRect) -> VizBox {
        VizBox(x: r.x, y: r.y, width: r.width, height: r.height)
    }

    // MARK: - Nameplate and plain lyric sheet

    /// The nameplate (a recognized song the stage cannot follow) or the
    /// plain lyric sheet (unsynced lyrics printed whole), set by
    /// MusicageCore's composeNameplate / composePlainSheet and drawn as the
    /// Expo stage draws them (LyricStage.tsx, PlainBody.tsx): the title is
    /// the line on stage (its direction's entrance, the grounding shadow),
    /// the artist row fades in flat at caption strength, the accent rule,
    /// the note on the caption row, and on the sheet the whole body fading
    /// in after its delay. A blank title has neither: the clock stays.
    private func drawPlate(
        model: StageModel, kind: StageSourceKind, in context: inout GraphicsContext,
        area: PrintArea, viewport: StageViewport, palette: Palette, now: Double, date: Date,
        reduceMotion: Bool
    ) {
        guard let result = model.recognition.result, let track = result.track else { return }
        var plainText: String?
        if kind == .plain, case .plain(_, let text) = result { plainText = text }
        let key = "\(plainText == nil ? "title" : "plain"):\(track.artist)/\(track.title)"
            + "|\(viewport.width)x\(viewport.height)|\(viewport.insetTop)|\(viewport.insetBottom)"
            + "|\(model.direction?.lines.first?.font.rawValue ?? "")|\(plainText?.utf16.count ?? 0)"
        if plate?.key != key {
            plate = buildPlate(
                key: key, track: track, plainText: plainText, kind: kind, model: model,
                area: area, viewport: viewport, now: now
            )
        }
        guard let plate else {
            // Nothing to print (a blank title): the stage shows the clock.
            drawIdle(
                model: model, in: &context, viewport: viewport, palette: palette,
                now: now, date: date, reduceMotion: reduceMotion
            )
            return
        }
        let beat = model.latestBeat
        let inks = StageInks(palette: palette, surge: model.surgeValue)
        let ink = color(inks.ink)
        let accent = color(inks.accent)
        let feel = model.direction?.tempoFeel.factor ?? 1
        let elapsed = now - plate.startedAtMs

        // The body: flat palette ink, no shadow, no motion; only its
        // opacity moves (PlainBody.tsx).
        if let body = plate.body {
            let opacity = reduceMotion
                ? 1
                : plainBodyOpacity(elapsedMs: elapsed - PlainSheetConstants.bodyDelayMs)
            if opacity > 0 {
                var c = context
                c.opacity = opacity
                c.fill(body, with: .color(color(palette.ink)))
            }
        }

        // The title, as the line on stage.
        let titleElapsed = plate.anchorMs.map { now - $0 } ?? elapsed
        let anticipation = plate.anchorMs.map { max(0, $0 - plate.startedAtMs) } ?? 0
        // A local copy: the closure below is stored, so it may not read
        // the renderer's own property without `self`.
        let seed = plateSeed
        let titleInput: (DrawGlyph, Bool) -> MotionInput = { glyph, glow in
            MotionInput(
                entrance: plate.isDropLine ? .drop : plate.titleDirection.entrance,
                hold: plate.titleDirection.hold,
                elapsedMs: titleElapsed,
                glyphIndex: glyph.index, glyphCount: plate.titleGlyphs.count,
                emphasized: glow || glyph.emphasized,
                timeMs: now, lastOnsetAtMs: model.lastOnsetAtMs,
                nextBeatAtMs: beat.nextBeatAtMs ?? 0, periodMs: beat.periodMs ?? 0,
                low: model.envelopeLow, feel: feel, bar: beat.bar,
                confidence: beat.confidence, reducedMotion: glow ? false : reduceMotion,
                silent: beat.silence, seed: seed, anticipationMs: anticipation
            )
        }
        // The title's glow: LyricStage.tsx mounts the GlowLayer for the
        // line on stage, the title included. The title has no emphasis
        // (nameplate.ts / plainSheet.ts `emphasis: []`), so in Expo, as
        // here, nothing glows; the call keeps the two stages alike.
        drawGlow(
            plate.titleGlyphs, in: &context, model: model, inks: inks, now: now,
            reduceMotion: reduceMotion, input: { titleInput($0, true) }
        )
        let shadow = color(palette.background).opacity(lineShadowAlpha)
        context.drawLayer { layer in
            layer.addFilter(.shadow(color: shadow, radius: lineShadowBlur, x: 0, y: lineShadowDy))
            drawGlyphs(
                plate.titleGlyphs, in: &layer,
                fill: { _, _ in GlyphFill(color: inks.ink, body: inks.inkBody) },
                // The title is the line on stage: heavy in a heavy face.
                stroke: isHeavyFace(font: plate.titleDirection.font, weight: plate.titleDirection.weight)
                    ? heavyStroke(model: model, now: now) : nil,
                input: { titleInput($0, false) }
            )
        }

        // The artist row: flat, at caption strength, fading in.
        if let rule = plate.rule {
            var c = context
            c.opacity = plate.ruleWithArtist ? captionOpacity : 1
            c.fill(Path(cgRect(rule)), with: .color(accent))
        }
        for glyph in plate.artistGlyphs {
            let transform = Motion.glyphTransform(MotionInput(
                entrance: .fade, hold: .still, elapsedMs: titleElapsed,
                glyphIndex: glyph.index, glyphCount: plate.artistGlyphs.count,
                timeMs: now, periodMs: beat.periodMs ?? 0, reducedMotion: reduceMotion,
                seed: plateSeed, anticipationMs: anticipation
            ))
            if transform.opacity <= 0 { continue }
            var c = context
            c.opacity = captionOpacity * transform.opacity
            drawOne(glyph, in: &c, color: ink, transform: transform)
        }

        // The note: static, gothic xs on the caption row.
        var noteContext = context
        noteContext.opacity = captionOpacity
        drawRow(
            plate.noteText, file: builder.fontFile(.gothic, .regular), sizePx: plate.note.sizePx,
            x: plate.note.x, baseline: plate.note.y, in: &noteContext, color: ink
        )
    }

    /// TITLE_INDEX (-3) + 1 in LyricStage.tsx: the plates' motion seed.
    private let plateSeed: Double = -2

    private func buildPlate(
        key: String, track: Track, plainText: String?, kind: StageSourceKind, model: StageModel,
        area: PrintArea, viewport: StageViewport, now: Double
    ) -> PlateScene? {
        let faces = idleFaces(model.direction)
        let idleTrack = IdleTrack(title: track.title, artist: track.artist)
        let measureFor: (FontKey, FontWeight) -> GlyphMeasure = { [builder] font, weight in
            builder.glyphMeasure(file: builder.fontFile(font, weight))
        }
        let secondaryFile = builder.fontFile(faces.secondary, .regular)

        // The first plate after a recognition drop lands on the drop's
        // beat head, as a synced song's first line does.
        var anchor: Double?
        var isDropLine = false
        if let dropAt = model.dropAtMs, !dropConsumed, dropAt <= now + 1 {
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

        if let plainText {
            guard let sheet = composePlainSheet(
                track: idleTrack, text: plainText, faces: faces,
                viewportWidth: viewport.width, area: area, measureFor: measureFor
            ) else { return nil }
            // The body as one outline: every run's glyphs, placed once.
            let bodyFile = builder.fontFile(sheet.bodyFont, .regular)
            var body = Path()
            for run in sheet.body.runs {
                var x = run.x
                for scalar in run.text.unicodeScalars {
                    var transform = CGAffineTransform(translationX: x, y: run.y)
                    if run.rotateDeg != 0 {
                        transform = transform.rotated(by: run.rotateDeg * Double.pi / 180)
                    }
                    body.addPath(
                        builder.path(file: bodyFile, scalar: scalar, sizePx: sheet.body.sizePx),
                        transform: transform
                    )
                    x += builder.metrics(file: bodyFile, scalar: scalar, sizePx: sheet.body.sizePx).advance
                }
            }
            return PlateScene(
                key: key, startedAtMs: now, anchorMs: anchor, isDropLine: isDropLine,
                titleGlyphs: placedGlyphs(
                    sheet.title.layout.glyphs,
                    file: builder.fontFile(sheet.title.direction.font, sheet.title.direction.weight)
                ),
                titleDirection: sheet.title.direction,
                focusBounds: sheet.body.bounds,
                artistGlyphs: placedGlyphs(sheet.artist.glyphs, file: secondaryFile),
                rule: sheet.rule, ruleWithArtist: false,
                note: sheet.note, noteText: RecognitionCopy.lyricsPlainSheet,
                body: body
            )
        }

        guard case .unsynced(let reason) = kind,
              let nameplate = composeNameplate(
                  track: idleTrack, faces: faces, viewportWidth: viewport.width,
                  area: area, measureFor: measureFor
              )
        else { return nil }
        return PlateScene(
            key: key, startedAtMs: now, anchorMs: anchor, isDropLine: isDropLine,
            titleGlyphs: placedGlyphs(
                nameplate.title.layout.glyphs,
                file: builder.fontFile(nameplate.title.direction.font, nameplate.title.direction.weight)
            ),
            titleDirection: nameplate.title.direction,
            focusBounds: nameplate.title.layout.bounds,
            artistGlyphs: placedGlyphs(nameplate.artist.glyphs, file: secondaryFile),
            rule: nameplate.artist.glyphs.isEmpty ? nil : nameplate.artist.rule,
            ruleWithArtist: true,
            note: nameplate.note, noteText: unsyncedNote(reason),
            body: nil
        )
    }

    // MARK: - Glyph drawing

    /// Draws a layer of glyphs, each with its motion and its fill
    /// (GlyphLayer.tsx). `fill` and `alpha` get the glyph's position in
    /// `glyphs` and the glyph; `alpha` multiplies the motion's opacity
    /// (the idle clock's seconds and date).
    private func drawGlyphs(
        _ glyphs: [DrawGlyph],
        in context: inout GraphicsContext,
        fill: (Int, DrawGlyph) -> GlyphFill,
        alpha: (Int, DrawGlyph) -> Double = { _, _ in 1 },
        stroke: ((DrawGlyph) -> Double)? = nil,
        input: (DrawGlyph) -> MotionInput
    ) {
        for (position, glyph) in glyphs.enumerated() {
            let transform = Motion.glyphTransform(input(glyph))
            let opacity = transform.opacity * alpha(position, glyph)
            if opacity <= 0 { continue }
            var c = context
            c.opacity = opacity
            drawOne(
                glyph, in: &c, shading: shading(fill(position, glyph), for: glyph),
                transform: transform, strokeWidth: stroke?(glyph)
            )
        }
    }

    /// The stroke twin's width for a glyph of a heavy line at this frame
    /// (GlyphLayer.tsx strokeWidth): it rides the beat's low band.
    private func heavyStroke(model: StageModel, now: Double) -> (DrawGlyph) -> Double {
        let pulse = Motion.derivePulse(timeMs: now, lastOnsetAtMs: model.lastOnsetAtMs)
        let low = model.envelopeLow
        let confidence = model.latestBeat.confidence
        return { glyph in
            heavyStrokeWidth(sizePx: glyph.sizePx, pulse: pulse, low: low, confidence: confidence)
        }
    }

    /// A glyph's rank among its line's emphasized glyphs; -1 when it is
    /// not emphasized (or the ranks are missing).
    private func rank(_ orders: [Int], _ index: Int) -> Int {
        orders.indices.contains(index) ? orders[index] : -1
    }

    /// A glyph's fill as a shading: the body gradient when it has one,
    /// from the glyph's top (bodyTop sizes above the baseline) to its foot
    /// (bodyFoot below), in the glyph's own coordinates so it turns and
    /// scales with the glyph (GlyphLayer.tsx LinearGradient start / end).
    /// Outside that span the end colours extend, like Skia's clamp.
    private func shading(_ fill: GlyphFill, for glyph: DrawGlyph) -> GraphicsContext.Shading {
        guard let body = fill.body, body.count == 2, glyph.sizePx > 0 else {
            return .color(color(fill.color))
        }
        return .linearGradient(
            Gradient(colors: [color(body[0]), color(body[1])]),
            startPoint: CGPoint(x: 0, y: glyph.sizePx * bodyTop),
            endPoint: CGPoint(x: 0, y: glyph.sizePx * bodyFoot)
        )
    }

    private func drawOne(_ glyph: DrawGlyph, in context: inout GraphicsContext, color: Color, transform: GlyphTransform) {
        drawOne(glyph, in: &context, shading: .color(color), transform: transform)
    }

    /// One glyph at its place and motion. With `strokeWidth` (a heavy
    /// line) a stroke twin in the same shading is drawn under the fill;
    /// a width of 0 is a hairline, as Skia draws it.
    private func drawOne(
        _ glyph: DrawGlyph, in context: inout GraphicsContext, shading: GraphicsContext.Shading,
        transform: GlyphTransform, strokeWidth: Double? = nil
    ) {
        // GlyphLayer.tsx's Group: translate (dx, dy), rotate (the glyph's
        // own turn plus the motion's), scale, all about the origin
        // (glyph.x, glyph.y) — the glyph's baseline origin, not its centre.
        // Every motion turns and swells about it: the beat's swell (pulse,
        // breathe), the landing crouch, print's press, scatter's turn, and
        // the exits derived from them. `glyph.pivot` is no longer read here.
        var c = context
        c.translateBy(x: glyph.x + transform.dx, y: glyph.y + transform.dy)
        // condense's squeeze across the screen's x, about the origin,
        // before the turn (GlyphLayer.tsx inserts scaleX there).
        if transform.scaleX != 1 {
            c.scaleBy(x: transform.scaleX, y: 1)
        }
        let turnDeg = glyph.rotateDeg + transform.rotateDeg
        if turnDeg != 0 {
            c.rotate(by: .degrees(turnDeg))
        }
        if transform.scale != 1 {
            c.scaleBy(x: transform.scale, y: transform.scale)
        }
        if let strokeWidth {
            // One device pixel in the glyph's (scaled) coordinates.
            let hairline = 1 / (max(1, Double(c.environment.displayScale)) * max(transform.scale, 0.001))
            c.stroke(glyph.path, with: shading, lineWidth: strokeWidth > 0 ? strokeWidth : hairline)
        }
        c.fill(glyph.path, with: shading)
    }

    private func color(_ hex: String) -> Color {
        guard let rgb = hexToRgb01(hex) else { return .white }
        return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
    }
}
