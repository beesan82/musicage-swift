import MusicageCore
import QuartzCore

/// Counts the frames the glyph Canvas actually drew.
///
/// `mark()` is called from inside the Canvas renderer, once per drawn frame,
/// with the CACurrentMediaTime of that draw. A frame SwiftUI skips (main
/// thread busy past the vsync) shows up as a long interval here. This is the
/// primary number for the 55 fps pass mark (SPIKE.md).
///
/// Deliberately not observable: writing observed state from inside a render
/// pass would schedule another render. The overlay polls `snapshot`.
final class RenderProbe {
    private var window = FrameRateWindow(windowSeconds: 10, targetFps: 60)

    func mark() {
        window.record(CACurrentMediaTime())
    }

    func reset() {
        window.reset()
    }

    var snapshot: FrameRateWindow.Snapshot { window.snapshot }
}

/// Reference reading: the display's own vsync callbacks (CADisplayLink).
///
/// It says how often the main run loop got to run at each vsync. If this one
/// holds 60 while RenderProbe drops, the Canvas drawing is what is slow; if
/// both drop, the main thread as a whole is late.
final class DisplayLinkProbe: NSObject {
    private var window = FrameRateWindow(windowSeconds: 10, targetFps: 60)
    private var link: CADisplayLink?

    func start() {
        guard link == nil else { return }
        window.reset()
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        window.record(link.timestamp)
    }

    var snapshot: FrameRateWindow.Snapshot { window.snapshot }
}
