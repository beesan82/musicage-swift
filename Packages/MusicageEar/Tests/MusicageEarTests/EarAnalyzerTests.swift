import Foundation
import XCTest
@testable import MusicageEar

final class EarAnalyzerTests: XCTestCase {
    private func frames(for samples: [Float]) -> [EarFrame] {
        guard let analyzer = EarAnalyzer(sampleRate: 48_000) else {
            XCTFail("FFT setup failed")
            return []
        }
        var out: [EarFrame] = []
        samples.withUnsafeBufferPointer { buffer in
            analyzer.push(buffer.baseAddress!, count: buffer.count, bufferStartHostTime: 0) { out.append($0) }
        }
        return out
    }

    private func sine(hz: Double, amplitude: Float, count: Int) -> [Float] {
        (0..<count).map { amplitude * Float(sin(2 * Double.pi * hz * Double($0) / 48_000)) }
    }

    func testOneFramePer960Samples() {
        XCTAssertEqual(frames(for: [Float](repeating: 0, count: 960 * 5 + 100)).count, 5)
    }

    func testSilenceIsZero() {
        for f in frames(for: [Float](repeating: 0, count: 960 * 3)) {
            XCTAssertEqual(f, EarFrame(hostTimeSeconds: f.hostTimeSeconds, rms: 0, low: 0, mid: 0, high: 0))
        }
    }

    func testEnergyMapping() {
        // -72 dBFS and below -> 0, -12 dBFS and above -> 1, square root in between.
        XCTAssertEqual(EarAnalyzer.energy(fromRms: 0), 0)
        XCTAssertEqual(EarAnalyzer.energy(fromRms: powf(10, -80 / 20)), 0)
        XCTAssertEqual(EarAnalyzer.energy(fromRms: powf(10, -6 / 20)), 1)
        XCTAssertEqual(EarAnalyzer.energy(fromRms: powf(10, -42 / 20)), sqrtf(0.5), accuracy: 1e-4)
    }

    func testBandsFollowFrequency() {
        // After the first window fills, a pure tone lands in its own band.
        let low = frames(for: sine(hz: 100, amplitude: 0.1, count: 960 * 6)).last!
        let mid = frames(for: sine(hz: 1_000, amplitude: 0.1, count: 960 * 6)).last!
        let high = frames(for: sine(hz: 6_000, amplitude: 0.1, count: 960 * 6)).last!
        XCTAssertGreaterThan(low.low, low.mid)
        XCTAssertGreaterThan(low.low, low.high)
        XCTAssertGreaterThan(mid.mid, mid.low)
        XCTAssertGreaterThan(mid.mid, mid.high)
        XCTAssertGreaterThan(high.high, high.low)
        XCTAssertGreaterThan(high.high, high.mid)
    }

    func testRmsOfTone() {
        // amplitude 0.1 -> RMS 0.0707 -> -23 dBFS -> sqrt((-23 + 72) / 60) ~= 0.9037
        let f = frames(for: sine(hz: 1_000, amplitude: 0.1, count: 960 * 4)).last!
        XCTAssertEqual(f.rms, sqrtf((20 * log10f(0.1 / sqrtf(2)) + 72) / 60), accuracy: 0.01)
    }
}
