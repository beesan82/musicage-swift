import Foundation

// The watch's "is the app on screen" rule for its microphone (Swift-only;
// the Expo app has no watch). The wrist's ear may listen only while the
// app is really in front of the user. The owner's report (build 6,
// 2026-12-03): after the Digital Crown took the watch back to its face,
// the orange microphone indicator stayed on. The view used to close the
// session on `.background` alone and kept it through `.inactive` with no
// limit, so anything that left the app in `.inactive` (or delivered
// `.background` late, or never) left the microphone open.
//
// This only decides; the caller opens and closes the session and runs the
// one timer the grace needs.

/// Where the app is, as the scene reports it (SwiftUI's ScenePhase, named
/// here so the rule stays Foundation-only and testable).
public enum AppPresence: Equatable, Sendable {
    /// In front and receiving input.
    case active
    /// Still up but not in front: the wrist is down, the system has
    /// something over the app, or the app is on its way out.
    case inactive
    /// Off screen.
    case background
}

/// How long the microphone may stay open after the app stops being
/// active without having reached the background. Short enough that the
/// indicator is gone a few seconds after the watch face is back; long
/// enough that a glance away and back (the wrist dipping, a banner
/// passing over the app) does not close a session that would take about
/// as long again to open, prepare and match.
public let inactiveListenGraceMs: Double = 5_000

/// Whether the microphone may be open, from the scene's reports.
///
/// - `.active`: yes.
/// - `.background`: no, at once.
/// - `.inactive` straight after `.active`: yes for `graceMs`, then no —
///   and it stays no until the app is active again.
/// - `.inactive` from anywhere else (launch, or on the way back from the
///   background): no. Only `.active` opens the microphone.
///
/// The grace is measured on the caller's clock from the first `.inactive`
/// report; repeating the report does not restart it. The caller's timer
/// only says when to ask again: the answer always comes from the clock,
/// so a timer that fires late (the app was suspended meanwhile) still
/// reads "no".
public struct ListenPresenceGate: Equatable, Sendable {
    public let graceMs: Double
    public private(set) var presence: AppPresence = .background
    /// When the grace ends; set only while `.inactive` follows `.active`.
    private var graceEndsAtMs: Double?

    public init(graceMs: Double = inactiveListenGraceMs) {
        self.graceMs = max(0, graceMs.isFinite ? graceMs : 0)
    }

    /// The scene's new state at `nowMs`.
    public mutating func note(_ next: AppPresence, nowMs: Double) {
        switch next {
        case .active, .background:
            graceEndsAtMs = nil
        case .inactive:
            switch presence {
            case .active:
                graceEndsAtMs = nowMs + graceMs
            case .inactive:
                // The running grace (or none) is kept.
                break
            case .background:
                // There is nothing to keep open.
                graceEndsAtMs = nil
            }
        }
        presence = next
    }

    /// Whether the microphone may be open at `nowMs`.
    public func mayListen(nowMs: Double) -> Bool {
        switch presence {
        case .active:
            return true
        case .background:
            return false
        case .inactive:
            guard let endsAtMs = graceEndsAtMs else { return false }
            return nowMs < endsAtMs
        }
    }

    /// How long from `nowMs` until the answer turns to "no" by itself, or
    /// nil when no timer is needed (the answer is already "no", or it is
    /// "yes" with no end in sight).
    public func waitUntilStopMs(nowMs: Double) -> Double? {
        guard presence == .inactive, let endsAtMs = graceEndsAtMs, nowMs < endsAtMs else {
            return nil
        }
        return endsAtMs - nowMs
    }
}
