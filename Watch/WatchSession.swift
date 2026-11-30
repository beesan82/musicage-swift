import Foundation
import Observation
import WatchConnectivity

/// Watch side of the companion link. Receives now-playing state
/// (application context + messages) and thinned feature frames (messages),
/// and exposes smoothed meter values for the view.
///
/// Smoothing: incoming frames arrive at ~8/s; the view renders them with a
/// simple one-pole follow so the bars move like a meter instead of steps.
@Observable
final class WatchSession: NSObject, WCSessionDelegate {
    static let shared = WatchSession()

    private(set) var nowPlaying = WatchNowPlaying(state: "idle")
    private(set) var features = WatchFeatures(rms: 0, low: 0, mid: 0, high: 0)
    private(set) var isPhoneReachable = false
    /// Set when the first payload of any kind arrives; the view uses it to
    /// distinguish "no data yet" from a silent room.
    private(set) var hasReceived = false

    private override init() { super.init() }

    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
        // Catch up with the latest context the phone published while the
        // watch app was not running.
        let context = session.receivedApplicationContext
        if !context.isEmpty, let nowPlaying = WatchNowPlaying(dictionary: context) {
            self.nowPlaying = nowPlaying
            hasReceived = true
        }
    }

    private func receive(_ dictionary: [String: Any]) {
        DispatchQueue.main.async {
            if let features = WatchFeatures(dictionary: dictionary) {
                self.features = self.smoothed(towards: features)
                self.hasReceived = true
            } else if let nowPlaying = WatchNowPlaying(dictionary: dictionary) {
                self.nowPlaying = nowPlaying
                self.hasReceived = true
            }
        }
    }

    private func smoothed(towards target: WatchFeatures) -> WatchFeatures {
        let alpha = 0.45
        func follow(_ current: Double, _ next: Double) -> Double {
            current + (next - current) * alpha
        }
        return WatchFeatures(
            rms: follow(features.rms, target.rms),
            low: follow(features.low, target.low),
            mid: follow(features.mid, target.mid),
            high: follow(features.high, target.high)
        )
    }

    // MARK: - WCSessionDelegate

    func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        DispatchQueue.main.async { self.isPhoneReachable = session.isReachable }
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        DispatchQueue.main.async { self.isPhoneReachable = session.isReachable }
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        receive(message)
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        receive(applicationContext)
    }
}
