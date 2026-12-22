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
///   the track title / artist, over the band meter (left out while the
///   wrist's own listening meter is up, BRIEF16).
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isLuminanceReduced) private var luminanceReduced

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text("M U S I C A G E")
                    .font(.system(size: 9, weight: .semibold, design: .serif))
                    .foregroundStyle(.secondary)

                standaloneContent

                if ear.track == nil, session.hasReceived {
                    phoneContent
                    // One meter at a time: while the wrist's own row is
                    // up, the phone's levels are not repeated under it.
                    if !ear.showsListeningMeter {
                        meterBlock
                    }
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
        }
        .background {
            lanternBackground
                .allowsHitTesting(false)
                .accessibilityHidden(true)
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

    @ViewBuilder
    private var lanternBackground: some View {
        if let track = ear.track {
            WatchLanternBackground(
                ear: ear,
                seed: lanternSeed(artist: track.artist, title: track.title),
                presence: ear.currentFace() == .none ? .plate : .standard
            )
        } else if session.hasReceived {
            let song = session.nowPlaying
            let hasLyric = song.lyricLine?.isEmpty == false
            if hasLyric || song.title?.isEmpty == false {
                WatchLanternBackground(
                    ear: ear,
                    seed: lanternSeed(artist: song.artist ?? "", title: song.title ?? ""),
                    presence: hasLyric ? .standard : .plate
                )
            }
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
            // The room, as the wrist hears it (BRIEF16).
            if ear.showsListeningMeter {
                ListeningMeterView(ear: ear)
                    .padding(.top, 4)
            }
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
            let still = reduceMotion || luminanceReduced || scenePhase != .active
            TimelineView(WatchLyricSchedule(
                anchor: still ? nil : ear.lyricEntranceAnchor,
                frames: still ? [] : ear.lyricEntranceFrames
            )) { context in
                followedLines(ear.currentFace(), still: still || context.cadence != .live)
            }
        }
    }

    @ViewBuilder
    private func followedLines(_ face: LyricFace, still: Bool) -> some View {
        if case .followed(let window, let positionMs) = face {
            VStack(alignment: .leading, spacing: 6) {
                if let line = window.current, !line.isEmpty {
                    if let typography = ear.lyricTypography(at: positionMs) {
                        WatchCurrentLyric(
                            line: line, type: typography.type, elapsedMs: typography.elapsedMs, still: still
                        )
                    } else {
                        Text(line)
                            .font(.system(size: 15, weight: .medium, design: .serif))
                            .lineLimit(3)
                    }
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
                HStack(alignment: .bottom, spacing: 8) {
                    Text(songPositionLabel(positionMs: positionMs))
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                    ListeningMeterView(ear: ear, compact: true)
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

/// Merge the existing four updates per second with short bursts on the lyric clock.
private struct WatchLyricSchedule: TimelineSchedule {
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

private struct WatchCurrentLyric: View {
    let line: String
    let type: WatchLyricType
    let elapsedMs: Double
    let still: Bool

    var body: some View {
        if still || elapsedMs >= type.entrance.durationMs {
            text(contrast: 0)
        } else if type.entrance.style == .fade {
            animated(type.entrance)
        } else {
            ViewThatFits(in: .horizontal) {
                WatchEntranceWidth(entrance: type.entrance) {
                    animated(type.entrance)
                }
                animated(type.fallback)
            }
        }
    }

    private func text(contrast: Double) -> some View {
        var content = AttributedString()
        let count = type.pointSizes.count
        for (index, pair) in zip(line, type.pointSizes).enumerated() {
            let (character, points) = pair
            var run = AttributedString(String(character))
            run.font = .system(size: CGFloat(points), weight: type.strong ? .bold : .medium, design: .serif)
            if contrast > 0 {
                let group = index * 3 / max(1, count)
                run.foregroundColor = Color.primary.opacity(1 - contrast * Double(group) / 2)
            }
            content.append(run)
        }
        return Text(content)
            .lineLimit(3)
            .accessibilityLabel(Text(line))
    }

    private func animated(_ entrance: WatchEntrance) -> some View {
        let remaining = 1 - entrance.progress(elapsedMs: elapsedMs)
        let initial = entrance.initial
        return text(contrast: entrance.groupContrast * remaining)
            .scaleEffect(
                x: CGFloat(1 + (initial.scaleX * initial.scale - 1) * remaining),
                y: CGFloat(1 + (initial.scale - 1) * remaining),
                anchor: .leading
            )
            .offset(x: CGFloat(initial.dx * remaining), y: CGFloat(initial.dy * remaining))
            .opacity(1 + (initial.opacity - 1) * remaining)
    }
}

/// Report the unwrapped width with motion headroom to ViewThatFits.
/// The fallback keeps the normal wrapping and three-line limit.
private struct WatchEntranceWidth: Layout {
    let entrance: WatchEntrance

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let line = subviews.first else { return .zero }
        let size = line.sizeThatFits(.unspecified)
        return CGSize(width: CGFloat(entrance.requiredWidth(textWidth: Double(size.width))), height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: .unspecified)
    }
}

private struct WatchLanternBackground: View {
    let ear: WatchStandaloneEar
    let seed: UInt32
    let presence: VisualizerPresence

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isLuminanceReduced) private var luminanceReduced
    @Environment(\.scenePhase) private var scenePhase

    private static let stops: [Gradient.Stop] = [
        .init(color: Color(red: 1, green: 224.0 / 255, blue: 166.0 / 255), location: 0),
        .init(color: Color(red: 1, green: 181.0 / 255, blue: 81.0 / 255, opacity: 0.42), location: 0.12),
        .init(color: Color(red: 241.0 / 255, green: 130.0 / 255, blue: 40.0 / 255, opacity: 0.1), location: 0.4),
        .init(color: Color(red: 218.0 / 255, green: 93.0 / 255, blue: 25.0 / 255, opacity: 0), location: 1),
    ]

    var body: some View {
        let still = reduceMotion || luminanceReduced || scenePhase != .active
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: still)) { _ in
            let light = still
                ? LanternConstants.restLight
                : ear.lanternReading(seed: seed, nowMs: MonotonicClock.nowMs())
            let look = lanternLook(light: light, presence: presence)
            RadialGradient(
                stops: Self.stops,
                center: UnitPoint(x: 0.5, y: 0.61),
                startRadius: 0,
                endRadius: CGFloat(look.radius)
            )
            .opacity(look.opacity)
        }
        .onChange(of: still) { ear.pauseLantern() }
    }
}

/// The wrist meter appears under "聴き取り中" and beside the timed lyric position.
///
/// The look joins the two meters it descends from. The row is the phone's
/// foot meter (BandMeter.swift): the low band at the left, the mid in the
/// centre, the high at the right, each rule with its fixed uneven shape,
/// a peak tick over each rule that holds and then falls (`bars-bold`), one
/// ink at the nameplate's opacity. The bars themselves are the
/// complication's MeterBars: upright, rounded, on one baseline, a gap a
/// little narrower than a bar. Under the row a thin line follows the
/// overall level. In silence the row lies at its base and the line is
/// empty, so a still row reads as "nothing heard", not as a frozen meter.
///
/// The numbers come from WatchListenMeter (MusicageCore) through the ear;
/// this view only draws them. It is redrawn by an animation TimelineView
/// at up to 30 frames a second, which only exists while the row is on
/// screen. With the screen dimmed (always-on) or
/// reduced motion on, the row is drawn at rest.
struct ListeningMeterView: View {
    let ear: WatchStandaloneEar
    var compact = false

    @Environment(\.isLuminanceReduced) private var luminanceReduced
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The row's height, pt: the travel of the tallest rule.
    private var rowHeight: CGFloat { compact ? 12 : 26 }
    /// A gap between two bars, as a fraction of a bar's width (the
    /// complication's MeterBars uses 0.6; a little more air here, as the
    /// row has four times the bars).
    static let gapRatio: CGFloat = 0.8
    /// The level line under the row, pt.
    static let levelHeight: CGFloat = 2
    static let levelGap: CGFloat = 4
    /// The ink's opacity (the nameplate's foot cap, PLATE_FOOT_OPACITY_MAX).
    static let ink = VizDiscipline.plateFootOpacityMax

    var body: some View {
        let still = luminanceReduced || reduceMotion
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: still)) { _ in
            let reading = still ? WatchMeterReading.rest() : ear.meterReading(nowMs: MonotonicClock.nowMs())
            Canvas { context, size in
                draw(reading, in: size, context: context)
            }
        }
        .frame(height: rowHeight + (compact ? 0 : Self.levelGap + Self.levelHeight))
        .accessibilityElement()
        .accessibilityLabel("音のメーター")
    }

    private func draw(_ reading: WatchMeterReading, in size: CGSize, context: GraphicsContext) {
        let count = reading.rules.count
        guard count > 0, size.width > 0 else { return }
        let ink = Color.white.opacity(Self.ink)
        let faint = Color.white.opacity(0.15)

        let n = CGFloat(count)
        let barWidth = size.width / (n + (n - 1) * Self.gapRatio)
        let step = barWidth * (1 + Self.gapRatio)
        let corner = barWidth * 0.3
        let baseline = rowHeight
        let maxHeight = Double(rowHeight)
        // Base and tick on the phone's scale (3 px base, 2 px tick, 1 px gap).
        let peakHeight = MeterConstants.peakHeight

        var bars = Path()
        var ticks = Path()
        for i in 0..<count {
            let x = CGFloat(i) * step
            let height = CGFloat(meterRuleHeight(value: reading.rules[i], shape: 1, maxHeight: maxHeight))
            bars.addRoundedRect(
                in: CGRect(x: x, y: baseline - height, width: barWidth, height: height),
                cornerSize: CGSize(width: corner, height: corner)
            )
            // A tick only where it stands clear of its bar; at rest the
            // row is the bars alone.
            guard !compact, reading.peaks[i] - reading.rules[i] > 0.02 else { continue }
            let top = CGFloat(meterPeakTop(
                peak: reading.peaks[i], baseline: Double(baseline), maxHeight: maxHeight, peakHeight: peakHeight
            ))
            ticks.addRect(CGRect(x: x, y: top, width: barWidth, height: CGFloat(peakHeight)))
        }
        context.fill(bars, with: .color(ink))
        guard !compact else { return }
        context.fill(ticks, with: .color(ink))

        // The level line: a faint track and the followed level over it.
        let lineY = baseline + Self.levelGap
        let track = CGRect(x: 0, y: lineY, width: size.width, height: Self.levelHeight)
        context.fill(Path(roundedRect: track, cornerRadius: Self.levelHeight / 2), with: .color(faint))
        let level = CGFloat(min(max(reading.level, 0), 1))
        if level > 0.005 {
            let filled = CGRect(x: 0, y: lineY, width: size.width * level, height: Self.levelHeight)
            context.fill(Path(roundedRect: filled, cornerRadius: Self.levelHeight / 2), with: .color(ink))
        }
    }
}
