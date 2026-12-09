import MusicageCore
import SwiftUI

/// The stage: the product's main screen, and now its only screen
/// (src/app/MusicageApp.tsx). A full-bleed Canvas (texture ground, the
/// current lyric line, the idle clock, or the nameplate / plain lyric
/// sheet when the recognized song has no timed lyrics, the band meter,
/// the caption row), the wordmark row at the top, and the controls stack
/// at the bottom. The controls are not part of the object
/// at rest (Expo design spec §10.2, useTransientControls.ts): they start
/// hidden, a tap on the empty stage brings them up, and they leave by
/// themselves five seconds after the last touch (not while the settings
/// sheet is open), so the object sits next to a record with nothing but
/// the picture and the words.
struct StageView: View {
    let model: StageModel
    let settings: SettingsModel

    @State private var renderer = StageRenderer()
    @State private var controls = TransientControls()
    @State private var settingsVisible = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    /// Reduce Motion as the stage applies it: the system's, unless the
    /// development switch says to draw as if it were off (BRIEF15; the
    /// Expo app never reads the system setting at all).
    private var stageReduceMotion: Bool {
        reduceMotion && !model.ignoreSystemReduceMotion
    }

    var body: some View {
        let theme = chromeTheme(palette: model.direction?.palette ?? .defaultPalette)
        GeometryReader { geo in
            ZStack {
                // The toggle lives on the stage layer itself, under the
                // chrome: taps on the controls reach the buttons, taps on
                // the empty stage reach this.
                TimelineView(.animation) { timeline in
                    Canvas { context, size in
                        renderer.draw(
                            model: model,
                            settings: settings.settings,
                            in: &context,
                            size: size,
                            insets: geo.safeAreaInsets,
                            date: timeline.date,
                            reduceMotion: stageReduceMotion
                        )
                    }
                }
                .onTapGesture {
                    controls.toggle(nowMs: MonotonicClock.nowMs())
                }
                // Burn-in drift (useBurnInDrift.ts): the wordmark and the
                // controls wander with the Canvas's
                // drawing, by the same offset computed from the same
                // clock. The drift is slow, so one step a second, eased
                // linearly, is enough here; the ground stays put.
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    let drift = burnInDrift(
                        timeSeconds: timeline.date.timeIntervalSinceReferenceDate,
                        reducedMotion: stageReduceMotion
                    )
                    ZStack {
                        VStack(spacing: 0) {
                            WordmarkRow(model: model, theme: theme)
                                .padding(.top, geo.safeAreaInsets.top)
                            Spacer()
                            // Up in 0.18 s, away in 0.32 s, touchable only
                            // while shown; no fade under reduced motion.
                            ControlsStackView(
                                model: model,
                                theme: theme,
                                onTouch: { controls.keep(nowMs: MonotonicClock.nowMs()) },
                                onOpenSettings: { settingsVisible = true }
                            )
                            .padding(.horizontal, 24)
                            .padding(.bottom, geo.safeAreaInsets.bottom + 18)
                            .opacity(controls.phase == .shown ? 1 : 0)
                            .allowsHitTesting(controls.phase == .shown)
                            .animation(
                                reduceMotion
                                    ? nil
                                    : .linear(duration: (controls.phase == .shown ? controlsEnterMs : controlsLeaveMs) / 1_000),
                                value: controls.phase
                            )
                        }
                    }
                    .offset(x: drift.x, y: drift.y)
                    .animation(.linear(duration: 1), value: drift)
                }
                // The development overlay (BRIEF15), at the top-left edge
                // under the wordmark row; it takes no touches.
                if model.diagnosticsOverlay {
                    VStack {
                        HStack {
                            StageDiagnosticOverlay(
                                model: model, renderer: renderer, reduceMotion: stageReduceMotion
                            )
                            Spacer()
                        }
                        Spacer()
                    }
                    .padding(.top, geo.safeAreaInsets.top + 34)
                    .padding(.leading, 8)
                    .allowsHitTesting(false)
                }
            }
        }
        .ignoresSafeArea()
        // An open app listens: the mic starts with the stage and again
        // whenever the app comes back to the front (a no-op while it is
        // already listening; after a refusal it asks once more, which is
        // how a permission granted in the Settings app is picked up).
        .onAppear { model.start() }
        // In the background the ear stops (useNativeEar.ts; the Expo ear
        // stops as soon as the app is not active, this one when it has
        // really left the screen), and it starts again on the way back.
        .onChange(of: scenePhase) {
            if scenePhase == .active {
                model.start()
            } else if scenePhase == .background {
                model.stop()
            }
        }
        // The controls' own clock: when the hold time (or the fade) is
        // over, the phase moves on. One sleeping task per deadline; a new
        // deadline (a tap, a touch, the sheet closing) replaces it.
        .task(id: controls.deadlineMs) {
            while let deadline = controls.deadlineMs, !Task.isCancelled {
                let waitMs = deadline - MonotonicClock.nowMs()
                if waitMs > 0 {
                    try? await Task.sleep(nanoseconds: UInt64(waitMs * 1_000_000) + 1_000_000)
                } else {
                    controls.advance(nowMs: MonotonicClock.nowMs())
                }
            }
        }
        // While the settings sheet is open the controls do not time out;
        // closing it starts the hold time over.
        .onChange(of: settingsVisible) {
            controls.setPinned(settingsVisible, nowMs: MonotonicClock.nowMs())
        }
        // Under reduced motion there is no `leaving` phase.
        .onChange(of: reduceMotion, initial: true) {
            controls.leaveMs = reduceMotion ? 0 : controlsLeaveMs
        }
        .sheet(isPresented: $settingsVisible) {
            SettingsView(settings: settings, theme: theme, model: model, stageDiagnostic: renderer.clockDiagnostic)
                .presentationBackground(theme.surface)
        }
    }
}
