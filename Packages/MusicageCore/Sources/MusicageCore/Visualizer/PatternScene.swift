import Foundation

// The frame half of the Expo renderers (src/visualizer/patterns/*Pattern.tsx,
// BandMeter.tsx and patternState.ts, build 15b), kept out of the app so the
// tests can run it: the patterns' running state for one song
// (PatternRunner), one frame of the pattern on show (step), and what it
// draws (drawing), as a list of marks in stage coordinates. The app's
// StageRenderer only turns the marks into Canvas strokes and fills; it
// decides nothing.
//
// Expo mounts one StageVisualizer per song, which owns the patterns' state
// (patternState.ts): the clock coming on for a quiet spell or the synced
// stage resting through an interlude swaps the renderer at most, and a
// renderer that comes back takes up the same rings, the same stretch of
// land. The app keeps one PatternRunner per song for the same reason.
//
// Every mark keeps the pattern's own opacity: what the stage puts on top
// (0.6 behind the synced line, the crossfade) is the caller's, never
// applied again here (registry.tsx `opacityScale` "told, not applied").

/// Which of the stage's two colours a mark takes: the surge's ink, or its
/// accent (only for a beat's local flash).
public enum VizColor: String, Sendable {
    case ink
    case accent
}

public enum VizShape: Equatable, Sendable {
    /// A connected open line through the points (Skia Points `polygon`).
    case polyline([VizPoint])
    /// Separate segments, the points taken in pairs (Skia Points `lines`).
    case segments([VizPoint])
    /// A stroked circle.
    case circle(cx: Double, cy: Double, r: Double)
    /// A filled rectangle.
    case rect(VizBox)
    /// A filled circle (the rain's falling dot).
    case disc(cx: Double, cy: Double, r: Double)
    /// A circle filled with a radial gradient from its centre to `r`, in
    /// the stops' own colours rather than the stage's ink (the lantern).
    case glow(cx: Double, cy: Double, r: Double, stops: [LanternStop])
    /// Filled circles of one radius at each point (a row of `stipple`'s
    /// dots; Skia Points `points` with a round cap).
    case dots([VizPoint], r: Double)
}

/// One element of a pattern: its shape, stroke, opacity and colour.
public struct VizMark: Equatable, Sendable {
    /// The Expo element's testID without the stage's prefix (e.g.
    /// `ring-rules`, `landscape-ridge-2`).
    public var id: String
    public var shape: VizShape
    /// The stroke's width, px (unused by a filled rect).
    public var strokeWidth: Double
    public var opacity: Double
    public var color: VizColor
    /// Round caps and joins (the wave, the rocks); butt ends otherwise.
    public var round: Bool

    public init(id: String, shape: VizShape, strokeWidth: Double, opacity: Double, color: VizColor = .ink, round: Bool = false) {
        self.id = id
        self.shape = shape
        self.strokeWidth = strokeWidth
        self.opacity = opacity
        self.color = color
        self.round = round
    }
}

/// What a pattern draws this frame: its marks, drawn in order, and the box
/// they are clipped to (the wave's band, the land's print area), if any.
public struct VizDrawing: Equatable, Sendable {
    public var clip: VizBox?
    public var marks: [VizMark]

    public init(clip: VizBox? = nil, marks: [VizMark] = []) {
        self.clip = clip
        self.marks = marks
    }

    public func mark(_ id: String) -> VizMark? {
        marks.first { $0.id == id }
    }
}

/// Where a pattern stands on the stage.
public struct VizGeometry: Equatable, Sendable {
    /// The band at the foot of the print area (a foot pattern).
    public var row: VizRow
    /// The print area (a back pattern); nil draws no back pattern.
    public var area: VizArea?
    /// The lamp's centre, uv over the viewport (where a ring is born).
    public var focus: UvPoint
    public var viewportWidth: Double
    public var viewportHeight: Double

    public init(row: VizRow, area: VizArea?, focus: UvPoint, viewportWidth: Double, viewportHeight: Double) {
        self.row = row
        self.area = area
        self.focus = focus
        self.viewportWidth = viewportWidth
        self.viewportHeight = viewportHeight
    }
}

/// What a frame reads from the ear and the beat engine
/// (BeatSharedValues).
public struct VizFrameInput: Sendable {
    /// The smoothed band envelopes (attack 20 ms, release 150 ms).
    public var low: Double
    public var mid: Double
    public var high: Double
    public var energy: Double
    /// The beat engine's last onset (0 = none yet).
    public var onsetAtMs: Double
    public var confidence: Double
    /// The stage's 0 / 1 silence flag.
    public var silence: Double
    /// The beat pulse (its own ~250 ms decay), for `bars-bold`'s flash.
    public var pulse: Double
    public var gain: Double
    /// The beat's period, ms (0 = none): how fast `stipple`'s swell runs.
    public var periodMs: Double

    public init(
        low: Double = 0, mid: Double = 0, high: Double = 0, energy: Double = 0,
        onsetAtMs: Double = 0, confidence: Double = 0, silence: Double = 1,
        pulse: Double = 0, gain: Double = VizDiscipline.gain, periodMs: Double = 0
    ) {
        self.periodMs = periodMs
        self.low = low
        self.mid = mid
        self.high = high
        self.energy = energy
        self.onsetAtMs = onsetAtMs
        self.confidence = confidence
        self.silence = silence
        self.pulse = pulse
        self.gain = gain
    }
}

/// `wave`'s running values (patternState.ts WaveState).
public struct WaveState: Equatable, Sendable {
    public var level: Double = 0
    public var presence: Double = 0
    public var head: Double = 0
    public var history: [Double] = waveEmptyHistory()
    public var settled = false

    public init() {}
}

/// `ripple`'s running values (patternState.ts RippleState).
public struct RippleState: Equatable, Sendable {
    /// The ripple's own clock, ms: moves only while a ring is alive.
    public var clock: Double = 0
    /// RIPPLE_MAX_RINGS slots of [bornAtMs, cx, cy, speed], flat.
    public var rings: [Double] = emptyRings()
    public var onsetSeenAtMs: Double = 0
    public var lastKickAtMs: Double = 0

    public init() {}
}

/// `rain`'s running values (patternState.ts `rain`): the ripple's, and the
/// song's next drop index.
public struct RainState: Equatable, Sendable {
    public var ripple = RippleState()
    public var nextIndex = 0

    public init() {}
}

/// `lantern`'s running values (patternState.ts `lantern`).
public struct LanternState: Equatable, Sendable {
    /// The breath's clock, ms: moves only while the envelope is above 0.
    public var clock: Double = 0
    public var envelope: Double = 0

    public init() {}
}

/// The band meter's running values (BandMeter.tsx): the three followers,
/// `bars-bold`'s peak table and the kick's flash.
public struct MeterState: Equatable, Sendable {
    public var low: Double = 0
    public var mid: Double = 0
    public var high: Double = 0
    /// `count` peaks, then `count` held times (meterPeaksFrame).
    public var peaks: [Double] = []
    public var peaksSettled = false
    public var flash: Double = 0

    public init() {}
}

/// The patterns' running state for one song (patternState.ts), and the
/// frame and the drawing of each.
public struct PatternRunner: Equatable, Sendable {
    public var meter = MeterState()
    public var wave = WaveState()
    public var ripple = RippleState()
    public var rain = RainState()
    public var lantern = LanternState()
    public var ring = RingState()
    public var stipple = StippleState()
    public var tatewaku = TatewakuState()
    public var landscape = LandscapeState()
    /// The song's seed (LyricStage.tsx `fnv1a(vizKey)`, the key being
    /// `viz-song:artist/title` or `viz-none`): where its rain falls and the
    /// phase its lantern breathes in.
    public var songSeed: UInt32

    public init(songSeed: UInt32 = 0) {
        self.songSeed = songSeed
    }

    // MARK: - Frame

    /// One frame of each pattern in `keys` (the one on show, and during a
    /// crossfade the one leaving), each run once: the meter's followers
    /// once for `bars` and `bars-bold` together. Under reduced motion no
    /// frame runs and each pattern stands at its still picture.
    public mutating func step(
        _ keys: [VisualizerKey], input: VizFrameInput, geometry: VizGeometry, dtMs: Double, reducedMotion: Bool
    ) {
        var seen = Set<VisualizerKey>()
        let distinct = keys.filter { seen.insert($0).inserted }
        if reducedMotion {
            for key in distinct { rest(key) }
            return
        }
        if distinct.contains(.bars) || distinct.contains(.barsBold) {
            stepMeter(bold: distinct.contains(.barsBold), input: input, dtMs: dtMs)
        }
        for key in distinct {
            switch key {
            case .wave: stepWave(input: input, dtMs: dtMs)
            case .ripple: stepRipple(input: input, geometry: geometry, dtMs: dtMs)
            case .rain: stepRain(input: input, geometry: geometry, dtMs: dtMs)
            case .lantern: stepLantern(input: input, geometry: geometry, dtMs: dtMs)
            case .ring: stepRing(input: input, dtMs: dtMs)
            case .stipple: stepStipple(input: input, dtMs: dtMs)
            case .tatewaku: stepTatewaku(input: input, dtMs: dtMs)
            case .landscape: stepLandscape(input: input, dtMs: dtMs)
            case .bars, .barsBold: break
            }
        }
    }

    /// The still picture's state under reduced motion (each renderer's
    /// reduced-motion effect).
    private mutating func rest(_ key: VisualizerKey) {
        switch key {
        case .bars, .barsBold:
            meter.low = 0
            meter.mid = 0
            meter.high = 0
            meter.peaks = []
            meter.peaksSettled = false
            meter.flash = 0
        case .wave:
            wave = WaveState()
        case .ring:
            ring.low = 0
            ring.mid = 0
            ring.high = 0
            ring.breath = 0
        case .tatewaku:
            tatewaku.sway = 0
            tatewaku.swell = 0
            tatewaku.speed = 0
        case .landscape:
            landscape.speed = 0
            landscape.boost = 0
        case .stipple:
            // StipplePattern.tsx's reduced-motion effect: the smallest dots,
            // no swell, no light.
            stipple.low = 0
            stipple.mid = 0
            stipple.high = 0
            stipple.progress = 1
            stipple.strength = 0
            stipple.flash = 0
        case .ripple, .rain, .lantern:
            break
        }
    }

    private mutating func stepMeter(bold: Bool, input: VizFrameInput, dtMs: Double) {
        let quiet = input.silence
        let low = meterFollow(current: meter.low, target: meterTarget(band: input.low, silence: quiet, gain: input.gain), dtMs: dtMs)
        let mid = meterFollow(current: meter.mid, target: meterTarget(band: input.mid, silence: quiet, gain: input.gain), dtMs: dtMs)
        let high = meterFollow(current: meter.high, target: meterTarget(band: input.high, silence: quiet, gain: input.gain), dtMs: dtMs)
        let moved = low != meter.low || mid != meter.mid || high != meter.high
        meter.low = low
        meter.mid = mid
        meter.high = high
        if !bold { return }
        meter.flash = meterKickFlash(pulse: input.pulse, low: low, silence: quiet)
        let count = MeterConstants.boldRuleCount
        if !moved && meter.peaksSettled && meter.peaks.count == count * 2 { return }
        let shapes = (0..<count).map { meterShape(index: $0, count: count) }
        let next = meterPeaksFrame(meter.peaks, count: count, low: low, mid: mid, high: high, shapes: shapes, dtMs: dtMs)
        if let next { meter.peaks = next }
        meter.peaksSettled = !moved && next == nil && dtMs > 0
    }

    private mutating func stepWave(input: VizFrameInput, dtMs: Double) {
        let quiet = input.silence
        if wave.settled && quiet >= 0.5 { return }
        let flat = quiet >= 0.5 ? waveFlat(wave.history) : false
        let f = waveFrame(
            level: wave.level, presence: wave.presence, head: wave.head, flat: flat,
            input: WaveInput(low: input.low, mid: input.mid, high: input.high, silence: quiet, gain: input.gain),
            dtMs: dtMs
        )
        wave.level = f.level
        wave.presence = f.presence
        wave.head = f.head
        if f.clear {
            wave.history = waveEmptyHistory()
        } else if f.pushes > 0 {
            for _ in 0..<f.pushes { wave.history = wavePush(wave.history, level: f.level) }
        }
        wave.settled = f.settled
    }

    private mutating func stepRipple(input: VizFrameInput, geometry: VizGeometry, dtMs: Double) {
        let f = rippleFrame(
            clock: ripple.clock, rings: ripple.rings, onsetSeenAtMs: ripple.onsetSeenAtMs,
            lastKickAtMs: ripple.lastKickAtMs, onsetAtMs: input.onsetAtMs, low: input.low,
            silence: input.silence, gain: input.gain, dtMs: dtMs
        )
        ripple.onsetSeenAtMs = f.onsetSeenAtMs
        ripple.lastKickAtMs = f.lastKickAtMs
        if f.settled { return }
        ripple.clock = f.clock
        if f.kick {
            let c = rippleCentre(
                focus: geometry.focus, viewportWidth: geometry.viewportWidth,
                viewportHeight: geometry.viewportHeight, area: rippleBox(geometry)
            )
            ripple.rings = rippleBirth(
                ripple.rings, now: f.clock, cx: c.x, cy: c.y,
                speed: rippleSpeed(energy: input.energy, silence: input.silence, gain: input.gain)
            )
        }
    }

    /// RainPattern.tsx's frame: the ripple's frame decides the kick and
    /// moves the clock; a kick bears one to three drops on the song's next
    /// sites. Nothing runs without a print area.
    private mutating func stepRain(input: VizFrameInput, geometry: VizGeometry, dtMs: Double) {
        guard let area = geometry.area else { return }
        let f = rippleFrame(
            clock: rain.ripple.clock, rings: rain.ripple.rings, onsetSeenAtMs: rain.ripple.onsetSeenAtMs,
            lastKickAtMs: rain.ripple.lastKickAtMs, onsetAtMs: input.onsetAtMs, low: input.low,
            silence: input.silence, gain: input.gain, dtMs: dtMs
        )
        rain.ripple.onsetSeenAtMs = f.onsetSeenAtMs
        if f.settled { return }
        rain.ripple.clock = f.clock
        if f.kick {
            rain.ripple.lastKickAtMs = f.lastKickAtMs
            let birth = rainBirth(
                rain.ripple.rings, now: f.clock, seed: songSeed, index: rain.nextIndex,
                reading: bandTarget(input.energy, silence: input.silence, gain: input.gain), area: area
            )
            rain.ripple.rings = birth.rings
            rain.nextIndex = birth.nextIndex
        }
    }

    /// LanternPattern.tsx's frame: the envelope follows the room; the
    /// breath's clock moves only while there is light to breathe. Nothing
    /// runs without a print area.
    private mutating func stepLantern(input: VizFrameInput, geometry: VizGeometry, dtMs: Double) {
        if geometry.area == nil { return }
        let dt = frameDt(dtMs)
        if dt == 0 { return }
        let next = lanternEnvelope(
            lantern.envelope, energy: input.energy, pulse: input.pulse, confidence: input.confidence,
            silence: input.silence, gain: input.gain, dtMs: dt
        )
        lantern.envelope = next
        if next > 0 { lantern.clock += dt }
    }

    private mutating func stepRing(input: VizFrameInput, dtMs: Double) {
        let f = ringFrame(ring, RingInput(
            low: input.low, mid: input.mid, high: input.high, onsetAtMs: input.onsetAtMs,
            confidence: input.confidence, silence: input.silence, gain: input.gain
        ), dtMs: dtMs)
        ring.onsetSeenAtMs = f.state.onsetSeenAtMs
        if f.settled { return }
        ring = f.state
    }

    /// StipplePattern.tsx's frame: the onset is marked seen at once; the
    /// rest is written only when something moved.
    private mutating func stepStipple(input: VizFrameInput, dtMs: Double) {
        let f = stippleFrame(stipple, StippleInput(
            low: input.low, mid: input.mid, high: input.high, onsetAtMs: input.onsetAtMs,
            confidence: input.confidence, periodMs: input.periodMs, silence: input.silence, gain: input.gain
        ), dtMs: dtMs)
        stipple.onsetSeenAtMs = f.state.onsetSeenAtMs
        if f.settled { return }
        stipple = f.state
    }

    private mutating func stepTatewaku(input: VizFrameInput, dtMs: Double) {
        let f = tatewakuFrame(tatewaku, TatewakuInput(
            energy: input.energy, onsetAtMs: input.onsetAtMs, confidence: input.confidence,
            silence: input.silence, gain: input.gain
        ), dtMs: dtMs)
        tatewaku.onsetSeenAtMs = f.state.onsetSeenAtMs
        if f.settled { return }
        tatewaku = f.state
    }

    private mutating func stepLandscape(input: VizFrameInput, dtMs: Double) {
        let f = landscapeFrame(landscape, LandscapeInput(
            energy: input.energy, low: input.low, onsetAtMs: input.onsetAtMs,
            silence: input.silence, gain: input.gain
        ), dtMs: dtMs)
        landscape.onsetSeenAtMs = f.state.onsetSeenAtMs
        if f.settled { return }
        landscape = f.state
    }

    // MARK: - Drawing

    /// What `key` draws this frame at `presence` (its look), from its state.
    /// A pattern without a renderer draws `bars`'s (registry rendererFor).
    public func drawing(
        _ key: VisualizerKey, geometry: VizGeometry, presence: VisualizerPresence, reducedMotion: Bool
    ) -> VizDrawing {
        switch PatternRegistry.rendererKey(key) {
        case .bars: return meterDrawing(.bars, row: geometry.row, presence: presence)
        case .barsBold: return meterDrawing(.barsBold, row: geometry.row, presence: presence)
        case .wave: return waveDrawing(row: geometry.row, presence: presence, reducedMotion: reducedMotion)
        case .ripple: return rippleDrawing(geometry: geometry, presence: presence, reducedMotion: reducedMotion)
        case .rain: return rainDrawing(area: geometry.area, presence: presence, reducedMotion: reducedMotion)
        case .lantern: return lanternDrawing(area: geometry.area, presence: presence, reducedMotion: reducedMotion)
        case .ring: return ringDrawing(area: geometry.area, presence: presence)
        case .tatewaku: return tatewakuDrawing(area: geometry.area, presence: presence)
        case .landscape: return landscapeDrawing(area: geometry.area, presence: presence)
        case .stipple: return stippleDrawing(area: geometry.area, presence: presence, reducedMotion: reducedMotion)
        }
    }

    /// StipplePattern.tsx: STIPPLE_ROWS rows of dots, foot to top, each row
    /// one mark whose dots share a radius (its band and the swell), and over
    /// each row its twin in the accent, lit only while the beat's swell
    /// passes it. Under reduced motion the still print of the smallest dots,
    /// no twins. The dots' places are inset by the look's largest radius.
    /// Nothing without a print area.
    private func stippleDrawing(area: VizArea?, presence: VisualizerPresence, reducedMotion: Bool) -> VizDrawing {
        guard let area else { return VizDrawing() }
        let look = stippleLook(presence)
        var marks: [VizMark] = []
        marks.reserveCapacity(StippleConstants.rows * (reducedMotion ? 1 : 2))
        for row in 0..<StippleConstants.rows {
            let points = stippleRowPoints(row, area: area, inset: look.rMax)
            if reducedMotion {
                marks.append(VizMark(
                    id: "stipple-row-\(row)", shape: .dots(points, r: look.rMin),
                    strokeWidth: 0, opacity: look.opacity
                ))
                continue
            }
            let r = stippleRadius(
                band: stippleBandAt(row, low: stipple.low, mid: stipple.mid, high: stipple.high),
                swell: stippleSwellAt(row, progress: stipple.progress),
                strength: stipple.strength, rMin: look.rMin, rMax: look.rMax
            )
            marks.append(VizMark(
                id: "stipple-row-\(row)", shape: .dots(points, r: r), strokeWidth: 0, opacity: look.opacity
            ))
            marks.append(VizMark(
                id: "stipple-flash-\(row)", shape: .dots(points, r: r), strokeWidth: 0,
                opacity: look.opacity * stippleLit(row, progress: stipple.progress, flash: stipple.flash),
                color: .accent
            ))
        }
        return VizDrawing(marks: marks)
    }

    /// BandMeter.tsx: the rules, and for `bars-bold` the peak caps and the
    /// kick's accent twins on the low side.
    private func meterDrawing(_ variant: MeterVariant, row: VizRow, presence: VisualizerPresence) -> VizDrawing {
        let look = meterLook(variant, presence)
        let count = meterRuleCount(variant)
        var marks: [VizMark] = []
        for i in 0..<count {
            let p = count <= 1 ? 0 : Double(i) / Double(count - 1)
            let shape = meterShape(index: i, count: count)
            let height = meterRuleHeight(
                value: meterBandAt(p, low: meter.low, mid: meter.mid, high: meter.high),
                shape: shape, maxHeight: look.maxHeight
            )
            let x = meterRuleX(index: i, count: count, x: row.x, width: row.width, ruleWidth: look.ruleWidth)
            marks.append(VizMark(
                id: "\(i)", shape: .rect(VizBox(x: x, y: row.baseline - height, width: look.ruleWidth, height: height)),
                strokeWidth: 0, opacity: look.opacity
            ))
        }
        if variant == .barsBold {
            let tickWidth = meterPeakWidth(look.ruleWidth)
            for i in 0..<count {
                let ruleX = meterRuleX(index: i, count: count, x: row.x, width: row.width, ruleWidth: look.ruleWidth)
                let peak = i < meter.peaks.count ? meter.peaks[i] : 0
                let box = VizBox(
                    x: meterPeakX(ruleX: ruleX, x: row.x, width: row.width, ruleWidth: look.ruleWidth),
                    y: meterPeakTop(peak: peak, baseline: row.baseline, maxHeight: look.maxHeight, peakHeight: look.peakHeight),
                    width: tickWidth, height: look.peakHeight
                )
                marks.append(VizMark(id: "peak-\(i)", shape: .rect(box), strokeWidth: 0, opacity: look.opacity))
                if meterKickSide(index: i, count: count) {
                    marks.append(VizMark(
                        id: "kick-\(i)", shape: .rect(box), strokeWidth: 0,
                        opacity: look.opacity * meter.flash, color: .accent
                    ))
                }
            }
        }
        return VizDrawing(marks: marks)
    }

    /// WavePattern.tsx: the after-lines first, the line on top, slid by the
    /// head and scaled about the base by the presence, clipped to the band.
    /// Under reduced motion the base line alone.
    private func waveDrawing(row: VizRow, presence: VisualizerPresence, reducedMotion: Bool) -> VizDrawing {
        let look = waveLook(presence)
        let band = VizBox(x: row.x, y: row.baseline - look.bandHeight, width: max(0, row.width), height: look.bandHeight)
        let lines = reducedMotion ? Array(look.lines.prefix(1)) : look.lines
        let slide = waveSlideX(head: wave.head, width: row.width)
        let base = waveBaseY(row.baseline)
        let scale = wave.presence
        var marks: [VizMark] = []
        for line in lines.reversed() {
            let points = wavePoints(wave.history, row: row, lag: line.lag, scale: line.scale, span: look.span).map {
                VizPoint(x: $0.x + slide, y: base + ($0.y - base) * scale)
            }
            marks.append(VizMark(
                id: line.lag == 0 ? "wave-line" : "wave-after-\(line.lag)",
                shape: .polyline(points), strokeWidth: line.width, opacity: line.opacity, round: true
            ))
        }
        return VizDrawing(clip: band, marks: marks)
    }

    /// The box a ring's centre is kept in: the print area, or the viewport.
    private func rippleBox(_ geometry: VizGeometry) -> VizArea {
        geometry.area ?? VizArea(left: 0, right: geometry.viewportWidth, top: 0, bottom: geometry.viewportHeight)
    }

    /// RipplePattern.tsx: four rings and the youngest one's accent twin;
    /// under reduced motion two still rings at the lamp.
    private func rippleDrawing(geometry: VizGeometry, presence: VisualizerPresence, reducedMotion: Bool) -> VizDrawing {
        let look = rippleLook(presence)
        if reducedMotion {
            let c = rippleCentre(
                focus: geometry.focus, viewportWidth: geometry.viewportWidth,
                viewportHeight: geometry.viewportHeight, area: rippleBox(geometry)
            )
            return VizDrawing(marks: RippleConstants.stillRadii.enumerated().map { i, r in
                VizMark(
                    id: "ripple-still-\(i)", shape: .circle(cx: c.x, cy: c.y, r: r),
                    strokeWidth: look.stroke, opacity: look.stillOpacity
                )
            })
        }
        let rings = ripple.rings
        let clock = ripple.clock
        let f = RippleConstants.fields
        var marks: [VizMark] = []
        for slot in 0..<RippleConstants.maxRings {
            let at = slot * f
            let born = at < rings.count ? rings[at] : 0
            let alive = rippleAlive(rings, slot: slot, now: clock)
            marks.append(VizMark(
                id: "ripple-\(slot)",
                shape: .circle(
                    cx: at + 1 < rings.count ? rings[at + 1] : 0,
                    cy: at + 2 < rings.count ? rings[at + 2] : 0,
                    r: rippleRadius(ageMs: clock - born, speed: at + 3 < rings.count ? rings[at + 3] : 0)
                ),
                strokeWidth: look.stroke,
                opacity: alive ? rippleOpacity(ageMs: clock - born, max: look.opacity) : 0
            ))
        }
        let youngest = rippleYoungest(rings, now: clock)
        if youngest < 0 {
            marks.append(VizMark(id: "ripple-flash", shape: .circle(cx: 0, cy: 0, r: 0), strokeWidth: look.stroke, opacity: 0, color: .accent))
        } else {
            let at = youngest * f
            marks.append(VizMark(
                id: "ripple-flash",
                shape: .circle(cx: rings[at + 1], cy: rings[at + 2], r: rippleRadius(ageMs: clock - rings[at], speed: rings[at + 3])),
                strokeWidth: look.stroke,
                opacity: rippleFlashOpacity(ageMs: clock - rings[at], max: look.opacity),
                color: .accent
            ))
        }
        return VizDrawing(marks: marks)
    }

    private func areaBox(_ area: VizArea) -> VizBox {
        VizBox(x: area.left, y: area.top, width: max(0, area.right - area.left), height: max(0, area.bottom - area.top))
    }

    /// RainPattern.tsx: per slot the falling dot in the accent and the
    /// landed ring in the ink, clipped to the print area; under reduced
    /// motion two still rings at the song's first two sites. Nothing
    /// without a print area.
    private func rainDrawing(area: VizArea?, presence: VisualizerPresence, reducedMotion: Bool) -> VizDrawing {
        guard let area else { return VizDrawing() }
        let look = rainLook(presence)
        if reducedMotion {
            return VizDrawing(clip: areaBox(area), marks: RainConstants.stillRadii.enumerated().map { i, r in
                let point = rainPoint(seed: songSeed, index: i, area: area)
                return VizMark(
                    id: "rain-still-\(i)", shape: .circle(cx: point.x, cy: point.y, r: r),
                    strokeWidth: look.stroke, opacity: look.opacity
                )
            })
        }
        let rings = rain.ripple.rings
        let f = RippleConstants.fields
        var marks: [VizMark] = []
        for slot in 0..<RippleConstants.maxRings {
            let at = slot * f
            let born = at < rings.count ? rings[at] : -1
            let x = at + 1 < rings.count ? rings[at + 1] : 0
            let y = at + 2 < rings.count ? rings[at + 2] : 0
            let shape = rainShape(age: born < 0 ? -1 : rain.ripple.clock - born)
            marks.append(VizMark(
                id: "rain-drop-\(slot)", shape: .disc(cx: x, cy: y - shape.lift, r: look.dropRadius),
                strokeWidth: 0, opacity: look.opacity * shape.drop, color: .accent
            ))
            marks.append(VizMark(
                id: "rain-ring-\(slot)", shape: .circle(cx: x, cy: y, r: shape.radius),
                strokeWidth: look.stroke, opacity: look.opacity * shape.ring
            ))
        }
        return VizDrawing(clip: areaBox(area), marks: marks)
    }

    /// LanternPattern.tsx: one light at 50% / 61% of the print area, its
    /// radius and opacity from the same strength, clipped to the area;
    /// under reduced motion the steady rest light. Nothing without a print
    /// area.
    private func lanternDrawing(area: VizArea?, presence: VisualizerPresence, reducedMotion: Bool) -> VizDrawing {
        guard let area else { return VizDrawing() }
        let light = reducedMotion
            ? LanternConstants.restLight
            : lanternLight(seed: songSeed, timeMs: lantern.clock, envelope: lantern.envelope)
        let look = lanternLook(light: light, presence: presence)
        return VizDrawing(clip: areaBox(area), marks: [
            VizMark(
                id: "lantern",
                shape: .glow(
                    cx: area.left + LanternConstants.centreX * (area.right - area.left),
                    cy: area.top + LanternConstants.centreY * (area.bottom - area.top),
                    r: look.radius, stops: LanternConstants.stops
                ),
                strokeWidth: 0, opacity: look.opacity
            ),
        ])
    }

    /// RingPattern.tsx: one set of segments; nothing without a print area.
    private func ringDrawing(area: VizArea?, presence: VisualizerPresence) -> VizDrawing {
        guard let area else { return VizDrawing() }
        let look = ringLook(presence)
        let points = ringPoints(low: ring.low, mid: ring.mid, high: ring.high, breath: ring.breath, area: area)
        return VizDrawing(marks: [
            VizMark(id: "ring-rules", shape: .segments(points), strokeWidth: look.stroke, opacity: look.opacity),
        ])
    }

    /// TatewakuPattern.tsx: six lines with butt ends (round ends would bead
    /// the translucent line at every joint); nothing without a print area.
    private func tatewakuDrawing(area: VizArea?, presence: VisualizerPresence) -> VizDrawing {
        guard let area else { return VizDrawing() }
        let look = tatewakuLook(presence)
        return VizDrawing(marks: (0..<TatewakuConstants.lines).map { line in
            VizMark(
                id: "tatewaku-line-\(line)",
                shape: .polyline(tatewakuLinePoints(
                    line: line, sway: tatewaku.sway, swell: tatewaku.swell, phase: tatewaku.phase, area: area
                )),
                strokeWidth: look.stroke, opacity: look.opacity
            )
        })
    }

    /// LandscapePattern.tsx: the ridges far to near, the horizon, the rays,
    /// the contours, the rocks; clipped to the print area; nothing without
    /// one.
    private func landscapeDrawing(area: VizArea?, presence: VisualizerPresence) -> VizDrawing {
        guard let area else { return VizDrawing() }
        let look = landscapeLook(presence)
        let travel = landscape.travel
        let clip = VizBox(x: area.left, y: area.top, width: max(0, area.right - area.left), height: max(0, area.bottom - area.top))
        var marks: [VizMark] = []
        for layer in 0..<LandscapeConstants.ridgeLayers {
            marks.append(VizMark(
                id: "landscape-ridge-\(layer)",
                shape: .segments(landscapeRidgePoints(layer: layer, travel: travel, area: area)),
                strokeWidth: look.stroke,
                opacity: layer < look.ridgeOpacities.count ? look.ridgeOpacities[layer] : 0
            ))
        }
        marks.append(VizMark(
            id: "landscape-horizon",
            shape: .rect(VizBox(x: area.left, y: landscapeHorizonY(area), width: area.right - area.left, height: look.stroke)),
            strokeWidth: 0, opacity: look.horizonOpacity
        ))
        marks.append(VizMark(
            id: "landscape-rays", shape: .segments(landscapeRays(area)),
            strokeWidth: look.stroke, opacity: look.rayOpacity
        ))
        for n in 0..<LandscapeConstants.contours {
            let c = landscapeContour(
                depth: landscapeContourDepth(travel: travel, n: n), area: area, stroke: look.stroke,
                opacityMin: look.contourOpacityMin, opacityMax: look.contourOpacityMax
            )
            marks.append(VizMark(
                id: "landscape-contour-\(n)",
                shape: .rect(VizBox(x: c.x, y: c.y, width: c.width, height: look.stroke)),
                strokeWidth: 0, opacity: c.opacity
            ))
        }
        for slot in 0..<LandscapeConstants.rockSlots {
            marks.append(VizMark(
                id: "landscape-rock-\(slot)",
                shape: .polyline(landscapeRockPoints(slot: slot, travel: travel, area: area)),
                strokeWidth: look.stroke,
                opacity: landscapeRockOpacity(
                    slot: slot, travel: travel, area: area,
                    opacityMin: look.contourOpacityMin, opacityMax: look.contourOpacityMax
                ),
                round: true
            ))
        }
        return VizDrawing(clip: clip, marks: marks)
    }
}
