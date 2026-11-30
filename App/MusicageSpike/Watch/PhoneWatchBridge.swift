import Foundation
import Observation
import WatchConnectivity

/// iPhone side of the watch companion link (spike).
///
/// - Now-playing state goes out with updateApplicationContext (latest-wins)
///   plus sendMessage when the watch is reachable.
/// - Feature frames go out with sendMessage only, throttled to ~8/s by the
///   caller-visible `sendFeatures` gate below. 50 Hz would drain both
///   batteries and WatchConnectivity is not built for streaming.
/// - If no watch is paired/installed every method is a silent no-op, so the
///   spike behaves exactly as before on a phone without a watch.
@Observable
final class PhoneWatchBridge: NSObject, WCSessionDelegate {
    static let shared = PhoneWatchBridge()

    private(set) var isWatchReachable = false
    private(set) var isWatchInstalled = false

    @ObservationIgnored private var lastFeaturesSentAt: TimeInterval = 0
    /// Minimum interval between forwarded feature frames (~8/s).
    @ObservationIgnored private let featuresInterval: TimeInterval = 0.125

    private override init() { super.init() }

    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    // MARK: - Sending

    func sendNowPlaying(_ nowPlaying: WatchNowPlaying) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        try? session.updateApplicationContext(nowPlaying.dictionary)
        if session.isReachable {
            session.sendMessage(nowPlaying.dictionary, replyHandler: nil, errorHandler: nil)
        }
    }

    /// Forwards one feature frame if the throttle allows it and the watch is
    /// reachable. Returns true when the frame was sent.
    @discardableResult
    func sendFeatures(_ features: WatchFeatures) -> Bool {
        guard WCSession.isSupported() else { return false }
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else { return false }
        let now = Date().timeIntervalSinceReferenceDate
        guard now - lastFeaturesSentAt >= featuresInterval else { return false }
        lastFeaturesSentAt = now
        session.sendMessage(features.dictionary, replyHandler: nil, errorHandler: nil)
        return true
    }

    // MARK: - WCSessionDelegate

    func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        DispatchQueue.main.async {
            self.isWatchReachable = session.isReachable
            self.isWatchInstalled = session.isWatchAppInstalled
        }
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        DispatchQueue.main.async {
            self.isWatchReachable = session.isReachable
            self.isWatchInstalled = session.isWatchAppInstalled
        }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        // Required on iOS: reactivate so a newly paired watch can connect.
        WCSession.default.activate()
    }
}
