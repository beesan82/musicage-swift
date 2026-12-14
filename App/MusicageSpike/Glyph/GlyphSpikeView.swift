import MusicageCore
import SwiftUI

/// How the glyph tab presents its lines: the stage rotates the script's
/// lines one at a time (enter, hold, exit, next), the grid lays the test
/// lines out in rows / columns (the fps measurement scenes of SPIKE.md).
enum StagePresentation: String, CaseIterable, Identifiable {
    case stage = "舞台"
    case grid = "並べる"
    var id: String { rawValue }
}

/// Per-glyph animation drawn with SwiftUI Canvas + TimelineView
/// (swift-migration-study §2.2, option A), with the frame rate on screen.
///
/// Every frame, for every glyph, Motion.glyphTransform (ported from motion.ts)
/// is evaluated and the cached Core Text outline is filled with that
/// transform. No per-glyph state, no subscriptions.
///
/// The beat is simulated (120 BPM, a slow sine as the low band), so the
/// screen runs without a microphone and every run is the same scene.
/// The glyph lab: a development surface for rehearsing entrances and
/// holds against the stage script, kept reachable from the measure tab.
struct GlyphLabView: View {
    @State private var presentation: StagePresentation = .stage
    @State private var entrance: Entrance = .print
    @State private var textureOn = true
    @State private var textureDriver = PaperTextureDriver()
    @State private var mode: StageMode = .both
    @State private var fontIndex = 0
    @State private var sizePx: Double = 40
    @State private var lineCount = 1
    @State private var showControls = true

    @State private var startDate = Date()
    @State private var renderProbe = RenderProbe()
    @State private var linkProbe = DisplayLinkProbe()
    @State private var builder = GlyphSceneBuilder()

    @Environment(\.scenePhase) private var scenePhase

    /// 120 BPM.
    private static let periodMs: Double = 500
    /// Each line is printed again every 4 s, so the entrance is measured over and over.
    private static let cycleMs: Double = 4000
    /// The stage clock starts here: motion.ts treats onsets <= 0 as "none yet".
    private static let clockOffsetMs: Double = 1000

    private static let ink = Color(red: 0.93, green: 0.90, blue: 0.84)
    private static let ground = Color(red: 0.05, green: 0.045, blue: 0.04)

    private var configID: String {
        "\(presentation.rawValue)-\(entrance.rawValue)-\(textureOn)-\(mode.rawValue)-\(fontIndex)-\(sizePx)-\(lineCount)"
    }

    var body: some View {
        ZStack {
            Self.ground.ignoresSafeArea()

            TimelineView(.animation) { timeline in
                Canvas { context, size in
                    renderProbe.mark()
                    draw(in: &context, size: size, date: timeline.date)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { showControls.toggle() }

            VStack(spacing: 0) {
                FpsOverlay(renderProbe: renderProbe, linkProbe: linkProbe, builder: builder)
                Spacer()
                if showControls {
                    controls
                }
            }
        }
        .onAppear {
            startDate = Date()
            resetProbes()
            linkProbe.start()
        }
        .onDisappear { linkProbe.stop() }
        .onChange(of: scenePhase) {
            // Coming back from the background: the gap is not a slow frame.
            if scenePhase == .active { resetProbes() }
        }
        .onChange(of: configID) { resetProbes() }
    }

    private func resetProbes() {
        renderProbe.reset()
        linkProbe.stop()
        linkProbe.start()
    }

    private static func entranceLabel(_ entrance: Entrance) -> String {
        switch entrance {
        case .print: return "print（押す）"
        case .fade: return "fade（溶ける）"
        case .slide: return "slide（左から）"
        case .rise: return "rise（下から）"
        case .drop: return "drop（上から）"
        case .cut: return "cut（即時）"
        case .scatter: return "scatter（散る）"
        case .trace: return "trace（なぞる）"
        case .gather: return "gather（集まる）"
        // Build 15c. The lab has no clip and no per-glyph geometry: kakejiku
        // shows as cut and the tracking entrances only ink in here; the
        // stage draws them in full.
        case .kakejiku: return "kakejiku（掛け軸）"
        case .unroll: return "unroll（横巻き）"
        case .underLift: return "under-lift（罫線から出る）"
        case .kanjiFirst: return "kanji-first（漢字が先）"
        case .trackIn: return "track-in（字間が詰まる）"
        case .trackOut: return "track-out（字間が開く）"
        }
    }

    private func draw(in context: inout GraphicsContext, size: CGSize, date: Date) {
        let sinceStartMs = max(0, date.timeIntervalSince(startDate) * 1000)
        let phaseInCycle = sinceStartMs.truncatingRemainder(dividingBy: Self.cycleMs)

        // Stage: one script line per cycle, leaving through the exit derived
        // from its entrance in the cycle's last stretch. Grid: the lines
        // re-enter every cycle, as before, with the chosen entrance.
        let stageIndex = presentation == .stage
            ? Int(sinceStartMs / Self.cycleMs) % StageScript.lines.count
            : nil
        let key = SceneKey(
            size: size, mode: mode, fontIndex: fontIndex, sizePx: sizePx,
            lineCount: lineCount, stageLineIndex: stageIndex
        )
        let scene = builder.scene(for: key)

        let clockMs = sinceStartMs + Self.clockOffsetMs
        let period = Self.periodMs
        let lastOnset = Self.clockOffsetMs + floor(sinceStartMs / period) * period
        let nextBeat = lastOnset + period
        let low = 0.5 + 0.5 * sin(sinceStartMs / 700)

        if textureOn {
            // The paper texture (Metal port of the Expo shader) as the
            // stage's ground, under the glyphs — where TextureBackground
            // sits in the Expo stage.
            let pulse = Motion.derivePulse(timeMs: clockMs, lastOnsetAtMs: lastOnset)
            let shader = textureDriver.shader(size: size, date: date, pulse: pulse, energy: low, low: low)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .shader(shader))
        }

        let shading = GraphicsContext.Shading.color(Self.ink)
        for g in scene.glyphs {
            var elapsed = phaseInCycle
            var exiting = false
            if presentation == .stage {
                let exitMs = Motion.exitDurationMs(entrance, glyphCount: g.count, periodMs: period)
                if exitMs > 0, phaseInCycle >= Self.cycleMs - exitMs {
                    exiting = true
                    elapsed = phaseInCycle - (Self.cycleMs - exitMs)
                }
            }
            let input = MotionInput(
                entrance: entrance,
                hold: .pulse,
                elapsedMs: elapsed,
                glyphIndex: g.index,
                glyphCount: g.count,
                emphasized: g.emphasized,
                timeMs: clockMs,
                lastOnsetAtMs: lastOnset,
                nextBeatAtMs: nextBeat,
                periodMs: period,
                low: low,
                feel: 1.0,
                confidence: 1,
                silent: false,
                exiting: exiting
            )
            let t = Motion.glyphTransform(input)
            if t.opacity <= 0 { continue }

            var c = context
            c.opacity = t.opacity
            c.translateBy(x: g.x + t.dx, y: g.y + t.dy)
            if g.rotateDeg != 0 {
                // Clockwise about the baseline origin, as layout.ts expects (y grows downward).
                c.rotate(by: .degrees(g.rotateDeg))
            }
            if t.scale != 1 {
                c.translateBy(x: g.pivot.x, y: g.pivot.y)
                c.scaleBy(x: t.scale, y: t.scale)
                c.translateBy(x: -g.pivot.x, y: -g.pivot.y)
            }
            c.fill(g.path, with: shading)
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("見せ方", selection: $presentation) {
                ForEach(StagePresentation.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)

            Picker("組み", selection: $mode) {
                ForEach(StageMode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)

            Picker("質感", selection: $textureOn) {
                Text("paper").tag(true)
                Text("なし").tag(false)
            }
            .pickerStyle(.segmented)

            Picker("大きさ", selection: $sizePx) {
                Text("28").tag(28.0)
                Text("40").tag(40.0)
                Text("63（xl 相当）").tag(63.0)
            }
            .pickerStyle(.segmented)

            HStack {
                Picker("書体", selection: $fontIndex) {
                    ForEach(Array(SpikeFont.all.enumerated()), id: \.offset) { index, font in
                        Text(font.label).tag(index)
                    }
                }
                .pickerStyle(.menu)
                Spacer()
                Picker("入り", selection: $entrance) {
                    ForEach(Entrance.allCases, id: \.self) { e in
                        Text(Self.entranceLabel(e)).tag(e)
                    }
                }
                .pickerStyle(.menu)
            }

            HStack {
                if presentation == .grid {
                    Stepper("行 \(lineCount)", value: $lineCount, in: 1...8)
                        .fixedSize()
                } else {
                    Text("舞台：台本の行が 4 秒ごとに入れ替わる")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            HStack {
                Button("計測をリセット") { resetProbes() }
                Spacer()
                Text("画面をタップで操作を隠す")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }
}

/// The numbers, polled twice a second from the probes.
private struct FpsOverlay: View {
    let renderProbe: RenderProbe
    let linkProbe: DisplayLinkProbe
    let builder: GlyphSceneBuilder

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let r = renderProbe.snapshot
            let d = linkProbe.snapshot
            VStack(alignment: .leading, spacing: 2) {
                Text("描画 10秒平均 \(fmt(r.averageFps)) fps（\(fmt(r.averageFrameMs, digits: 2)) ms）")
                Text("描画 1秒平均 最新 \(fmt(r.lastSecondFps)) / 最小 \(fmt(r.worstSecondFps))")
                Text("最長フレーム \(fmt(r.longestFrameMs, digits: 1)) ms・長いフレーム \(r.longFrames)")
                Text("vsync 10秒平均 \(fmt(d.averageFps)) fps")
                Text("字数 \(builder.glyphCount)・窓 \(fmt(r.spanSeconds, digits: 1)) 秒")
                Text(verdict(r))
                    .bold()
                if ProcessInfo.processInfo.isLowPowerModeEnabled {
                    Text("低電力モードが有効：30fps に制限されるので切ってから測る")
                        .foregroundStyle(.orange)
                }
                if builder.usedFallbackFont {
                    Text("同梱フォントが見つからず、システム書体で代替表示中")
                        .foregroundStyle(.orange)
                }
            }
            .font(.system(size: 12, design: .monospaced))
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.black.opacity(0.6))
        }
    }

    private func verdict(_ s: FrameRateWindow.Snapshot) -> String {
        guard s.spanSeconds >= 9.5, let average = s.averageFps, let worst = s.worstSecondFps else {
            return "判定：計測中（10 秒たまるまで待つ）"
        }
        return average >= 55 && worst >= 55 ? "判定：合格（55fps 以上）" : "判定：不合格（55fps 未満）"
    }

    private func fmt(_ v: Double?, digits: Int = 1) -> String {
        guard let v else { return "—" }
        return String(format: "%.\(digits)f", v)
    }
}
