import Foundation
#if canImport(Darwin)
import Darwin
#endif

// The one clock every song-position stamp in the app is taken from:
// anchors (LyricAnchor), the scheduler's "now", the ear's matched-at and
// frame stamps, and the watch's standalone follower.
//
// It is mach_continuous_time, not ProcessInfo.systemUptime. systemUptime
// is mach_absolute_time, which does not advance while the device is
// asleep — and on the watch the device sleeps every time the wrist
// drops. A position computed as anchor + (uptimeNow - uptimeAnchor)
// therefore falls behind the real song by the total slept time, and
// with no re-anchor the lag never recovers: the displayed line creeps
// slower and slower until it looks stopped (device report, build 5:
// "途中から歌詞送りが止まる"). mach_continuous_time keeps counting
// through sleep, is monotonic (never goes backwards, unaffected by
// wall-clock changes), and shares mach_absolute_time's boot epoch, so
// stamps stay comparable in magnitude with the ear frames' hostTime —
// the ear converts those onto this basis at delivery (EarListener).
//
// Everything that is compared with an anchor must come from here. Do
// not stamp one side from systemUptime and the other from this clock:
// the two differ by exactly the slept time, which is the bug above.
public enum MonotonicClock {
    private static let timebase: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return info
    }()

    /// Milliseconds on the continuous monotonic clock (arbitrary epoch:
    /// system boot). Only differences are meaningful.
    public static func nowMs() -> Double {
        ms(fromTicks: mach_continuous_time())
    }

    /// Mach ticks (either mach clock: both use the same timebase) as
    /// milliseconds.
    public static func ms(fromTicks ticks: UInt64) -> Double {
        Double(ticks) * Double(timebase.numer) / Double(timebase.denom) / 1_000_000
    }

    /// Moves a mach_absolute_time stamp (an AVAudioTime's hostTime) onto
    /// this clock's basis, still in ticks. The two clocks differ by the
    /// time the device has slept since boot, so the stamp is shifted by
    /// that amount as read right now. Reads two clocks and allocates
    /// nothing: safe on the audio tap thread.
    public static func continuousTicks(fromAbsoluteTicks absoluteTicks: UInt64) -> UInt64 {
        rebase(
            absoluteTicks: absoluteTicks,
            absoluteNow: mach_absolute_time(),
            continuousNow: mach_continuous_time()
        )
    }

    /// The arithmetic of `continuousTicks(fromAbsoluteTicks:)`, with both
    /// clock readings passed in so it can be tested: the stamp plus the
    /// slept time (continuous minus absolute, never negative).
    public static func rebase(absoluteTicks: UInt64, absoluteNow: UInt64, continuousNow: UInt64) -> UInt64 {
        let slept = continuousNow > absoluteNow ? continuousNow - absoluteNow : 0
        return absoluteTicks &+ slept
    }
}
