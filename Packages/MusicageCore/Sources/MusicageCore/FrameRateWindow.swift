import Foundation

/// Frame-rate statistics from frame timestamps (seconds, monotonic).
///
/// Two readings, so the spike can be judged against the Expo app:
/// - over a sliding window (default 10 s, swift-migration-study §4.1): average
///   frame time and fps, the longest single frame, and how many frames ran long;
/// - one-second averages computed the same way as Expo's useFrameRate
///   (frames * 1000 / elapsed once elapsed >= 1000 ms), keeping the last
///   `bucketCount`, so "the worst second" is directly comparable.
///
/// Not thread-safe; feed it from one thread.
public struct FrameRateWindow: Sendable {
    public struct Snapshot: Equatable, Sendable {
        /// Frames (intervals) inside the window.
        public var frameCount: Int
        /// Seconds the window actually spans (up to `windowSeconds`).
        public var spanSeconds: Double
        public var averageFrameMs: Double?
        /// 1000 / averageFrameMs.
        public var averageFps: Double?
        public var longestFrameMs: Double?
        /// 1000 / longestFrameMs: the worst instantaneous rate.
        public var worstInstantFps: Double?
        /// Intervals longer than `longFrameFactor` x the target interval.
        public var longFrames: Int
        /// The latest completed one-second average (Expo useFrameRate's number).
        public var lastSecondFps: Double?
        /// The lowest completed one-second average inside the kept buckets.
        public var worstSecondFps: Double?
    }

    public let windowSeconds: Double
    public let targetInterval: Double
    public let longFrameFactor: Double
    public let bucketCount: Int

    private var intervals: [(end: Double, delta: Double)] = []
    private var head = 0
    private var lastTimestamp: Double?

    private var bucketFrames = 0
    private var bucketElapsed: Double = 0
    private var buckets: [Double] = []

    public init(windowSeconds: Double = 10, targetFps: Double = 60, longFrameFactor: Double = 1.5, bucketCount: Int = 10) {
        self.windowSeconds = windowSeconds
        self.targetInterval = 1 / targetFps
        self.longFrameFactor = longFrameFactor
        self.bucketCount = bucketCount
    }

    /// Forget everything (after the view was hidden or the app came back from
    /// the background: the gap is not a slow frame).
    public mutating func reset() {
        intervals.removeAll(keepingCapacity: true)
        head = 0
        lastTimestamp = nil
        bucketFrames = 0
        bucketElapsed = 0
        buckets.removeAll(keepingCapacity: true)
    }

    /// Records one frame presented at `timestamp`.
    public mutating func record(_ timestamp: Double) {
        defer { lastTimestamp = timestamp }
        guard let last = lastTimestamp else { return }
        let delta = timestamp - last
        guard delta > 0 else { return }

        intervals.append((end: timestamp, delta: delta))
        let cutoff = timestamp - windowSeconds
        while head < intervals.count, intervals[head].end - intervals[head].delta < cutoff {
            head += 1
        }
        // Compact now and then so the array does not grow without bound.
        if head > 1024, head * 2 > intervals.count {
            intervals.removeFirst(head)
            head = 0
        }

        bucketFrames += 1
        bucketElapsed += delta
        if bucketElapsed >= 1 {
            buckets.append(Double(bucketFrames) / bucketElapsed)
            if buckets.count > bucketCount { buckets.removeFirst(buckets.count - bucketCount) }
            bucketFrames = 0
            bucketElapsed = 0
        }
    }

    public var snapshot: Snapshot {
        let live = intervals[head...]
        let count = live.count
        let total = live.reduce(0) { $0 + $1.delta }
        let longest = live.map { $0.delta }.max()
        let longThreshold = targetInterval * longFrameFactor
        let longCount = live.reduce(0) { $0 + ($1.delta > longThreshold ? 1 : 0) }
        let averageMs: Double? = count > 0 ? total / Double(count) * 1000 : nil
        return Snapshot(
            frameCount: count,
            spanSeconds: total,
            averageFrameMs: averageMs,
            averageFps: averageMs.map { 1000 / $0 },
            longestFrameMs: longest.map { $0 * 1000 },
            worstInstantFps: longest.map { 1 / $0 },
            longFrames: longCount,
            lastSecondFps: buckets.last,
            worstSecondFps: buckets.min()
        )
    }
}
