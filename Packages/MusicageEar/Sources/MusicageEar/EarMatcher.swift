#if os(iOS) || os(watchOS)
import Foundation
import ShazamKit

/// A finished match as plain values (the Expo module's onRecognition event,
/// minus the Expo plumbing). No ShazamKit objects and no audio cross this
/// boundary, so the app and the watch bridge only ever see strings/numbers.
public struct EarMatch: Equatable, Sendable {
  /// SHMediaItem.shazamID.
  public var trackId: String
  public var title: String
  public var artist: String
  public var artworkURL: URL?
  /// MonotonicClock ms (the continuous monotonic clock — it keeps
  /// counting while the device sleeps), taken on the callback thread
  /// when the match arrived (the Expo module's matchedAtNativeMs, on
  /// this app's one clock basis: see MonotonicClock in MusicageCore).
  public var matchedAtNativeMs: Double
  /// Where in the track the match points (predicted current offset).
  public var currentOffsetMs: Double

  public init(
    trackId: String,
    title: String,
    artist: String,
    artworkURL: URL?,
    matchedAtNativeMs: Double,
    currentOffsetMs: Double
  ) {
    self.trackId = trackId
    self.title = title
    self.artist = artist
    self.artworkURL = artworkURL
    self.matchedAtNativeMs = matchedAtNativeMs
    self.currentOffsetMs = currentOffsetMs
  }
}

/// The SHSession the tap should stream into, or nil when not matching.
/// Read on the audio thread, written on the control queue.
/// (Same shape as the Expo module's MatchSink.)
final class MatchSink {
  private let lock = NSLock()
  private var session: SHSession?

  func set(_ newSession: SHSession?) {
    lock.lock()
    session = newSession
    lock.unlock()
  }

  func current() -> SHSession? {
    lock.lock()
    defer { lock.unlock() }
    return session
  }
}

/// SHSessionDelegate has to be an NSObject; EarListener is not.
final class EarSessionDelegate: NSObject, SHSessionDelegate {
  private weak var listener: EarListener?

  init(listener: EarListener) {
    self.listener = listener
  }

  func session(_ session: SHSession, didFind match: SHMatch) {
    listener?.sessionDidFind(match, in: session)
  }

  func session(_ session: SHSession, didNotFindMatchFor signature: SHSignature, error: Error?) {
    listener?.sessionDidNotFind(in: session, error: error)
  }
}
#endif
