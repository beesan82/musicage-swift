import Foundation

// Port of src/app/useTransientControls.ts (Expo repo, branch
// feat/auto-follow-sync, working tree of 2026-12-02; design spec §10.2):
// the controls are not part of the object at rest. They start hidden, a tap
// on the stage brings them up, and they go away by themselves `holdMs`
// after the last touch.
//
// The Expo hook keeps its timers in React effects. Here the same rules are
// a value with one deadline: the view asks it what time the current phase
// ends and calls `advance` then (or at any later time), so the behaviour is
// testable without a run loop.

/// How long the controls stay after the last touch.
public let controlsHoldMs: Double = 5_000
/// The fade the controls leave with (none under reduced motion).
public let controlsLeaveMs: Double = 320
/// The controls' fade-in (none under reduced motion); MusicageApp.tsx
/// CONTROLS_ENTER_MS.
public let controlsEnterMs: Double = 180

/// `hidden`: nothing is drawn, the stage is alone. `shown`: the controls
/// are up and take touches. `leaving`: still drawn while they fade, no
/// longer touchable.
public enum ControlsPhase: String, Equatable, Sendable {
    case hidden
    case shown
    case leaving
}

public enum ControlsEvent: Equatable, Sendable {
    case tap
    case timeout
}

/// The phase a tap on the stage, or the end of the hold time, leads to.
public func nextControlsPhase(_ phase: ControlsPhase, event: ControlsEvent, leaveMs: Double) -> ControlsPhase {
    let away: ControlsPhase = leaveMs > 0 ? .leaving : .hidden
    switch event {
    case .tap:
        return phase == .shown ? away : .shown
    case .timeout:
        return phase == .shown ? away : phase
    }
}

public struct TransientControls: Equatable, Sendable {
    public private(set) var phase: ControlsPhase = .hidden
    /// When the current phase ends by itself, on the clock the caller
    /// passes as `nowMs`; nil when it does not (hidden, or shown while
    /// pinned).
    public private(set) var deadlineMs: Double?
    /// While true the controls do not time out (the settings sheet is
    /// open).
    public private(set) var pinned = false
    public var holdMs: Double
    /// 0 skips the `leaving` phase.
    public var leaveMs: Double

    public init(holdMs: Double = controlsHoldMs, leaveMs: Double = controlsLeaveMs) {
        self.holdMs = holdMs
        self.leaveMs = leaveMs
    }

    private mutating func enter(_ next: ControlsPhase, atMs: Double) {
        phase = next
        switch next {
        case .hidden:
            deadlineMs = nil
        case .leaving:
            deadlineMs = atMs + leaveMs
        case .shown:
            deadlineMs = pinned ? nil : atMs + holdMs
        }
    }

    /// Runs every deadline that has passed by `nowMs`.
    public mutating func advance(nowMs: Double) {
        while let deadline = deadlineMs, nowMs >= deadline {
            switch phase {
            case .shown:
                enter(nextControlsPhase(.shown, event: .timeout, leaveMs: leaveMs), atMs: deadline)
            case .leaving:
                enter(.hidden, atMs: deadline)
            case .hidden:
                deadlineMs = nil
            }
        }
    }

    /// A tap on the stage: brings the controls up, or sends them away.
    public mutating func toggle(nowMs: Double) {
        advance(nowMs: nowMs)
        enter(nextControlsPhase(phase, event: .tap, leaveMs: leaveMs), atMs: nowMs)
    }

    /// A touch on a control: the hold time starts over.
    public mutating func keep(nowMs: Double) {
        advance(nowMs: nowMs)
        if phase == .shown { enter(.shown, atMs: nowMs) }
    }

    /// Pinning stops the hold timer; unpinning starts it over.
    public mutating func setPinned(_ on: Bool, nowMs: Double) {
        advance(nowMs: nowMs)
        guard on != pinned else { return }
        pinned = on
        if phase == .shown { enter(.shown, atMs: nowMs) }
    }
}
