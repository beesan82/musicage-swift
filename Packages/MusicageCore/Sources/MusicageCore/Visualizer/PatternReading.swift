import Foundation

// Port of src/visualizer/patternReading.ts (Expo repo): the development
// readout of the song's pattern choice (settings sheet) — the summary the
// rules saw, the classes it fell into, the key and the rules' version, so
// the thresholds can be checked against real sound on the device. The
// summary lives in memory for the session only; it is never stored (a
// pattern recalled from the store has no summary). The Japanese wording is
// the original's, unchanged.

public struct PatternReading: Equatable, Sendable {
    public var key: VisualizerKey
    public var version: Int
    /// What the key was chosen from; nil when it was recalled from memory.
    public var summary: AcousticSummary?
    /// The observer could not hear enough within the limit, so the key is
    /// fallbackPattern's (SelectPattern.swift) and is not remembered
    /// (BRIEF25, Expo c6539cd).
    public var fallback: Bool

    public init(key: VisualizerKey, version: Int, summary: AcousticSummary?, fallback: Bool = false) {
        self.key = key
        self.version = version
        self.summary = summary
        self.fallback = fallback
    }
}

private func tempoLabel(_ tempo: TempoClass) -> String {
    switch tempo {
    case .slow: return "遅い"
    case .mid: return "中"
    case .fast: return "速い"
    case .unknown: return "不明"
    }
}

private func energyLabel(_ energy: EnergyClass) -> String {
    switch energy {
    case .low: return "低"
    case .mid: return "中"
    case .high: return "高"
    }
}

private func balanceLabel(_ balance: BalanceClass) -> String {
    switch balance {
    case .low: return "低域優勢"
    case .even: return "均等"
    case .high: return "高域優勢"
    }
}

private func stabilityLabel(_ stability: StabilityClass) -> String {
    switch stability {
    case .steady: return "安定"
    case .fair: return "中"
    case .loose: return "不安定"
    }
}

/// JavaScript's Math.round: halves round toward +∞.
private func jsRound(_ v: Double) -> Int {
    Int(floor(v + 0.5))
}

private func dbText(_ level: Double) -> String { "\(jsRound(levelDb(level)))" }

private func signedText(_ v: Double) -> String {
    "\(v >= 0 ? "+" : "−")\(abs(jsRound(v)))"
}

private func fixedText(_ v: Double?, digits: Int) -> String {
    guard let v, v.isFinite else { return "—" }
    return String(format: "%.\(digits)f", locale: Locale(identifier: "en_US_POSIX"), arguments: [v])
}

/// The readout's lines, top to bottom.
public func patternReadingLines(_ reading: PatternReading?) -> [String] {
    guard let reading else { return ["曲の確定後、音を 8 秒聴くと表示します"] }
    let stale = reading.version == PatternRules.version ? "" : "（現在 v\(PatternRules.version)）"
    if reading.fallback {
        return [
            "\(reading.key.rawValue) · 規則 v\(reading.version)\(stale) · 観測できず",
            "\(jsRound(PatternRules.observeLimitMs / 1000)) 秒で音が足りず、最終行の候補から選びました。このキーは覚えません",
        ]
    }
    let head = "\(reading.key.rawValue) · 規則 v\(reading.version)\(stale) · \(reading.summary == nil ? "記憶から" : "観測")"
    guard let s = reading.summary else {
        return [head, "記憶から出したキーなので、観測値はありません"]
    }
    let c = quantize(s)
    let low = levelDb(s.low)
    let mid = levelDb(s.mid)
    let high = levelDb(s.high)
    return [
        head,
        "テンポ \(fixedText(s.bpm, digits: 0)) BPM（ばらつき \(fixedText(s.bpmSpread, digits: 3))、拍あり \(jsRound(s.tempoCoverage * 100))%）→ \(tempoLabel(c.tempo))",
        "エネルギー \(fixedText(s.energy, digits: 2))（\(dbText(s.energy)) dBFS）→ \(energyLabel(c.energy))",
        "帯域 低 \(dbText(s.low)) / 中 \(dbText(s.mid)) / 高 \(dbText(s.high)) dBFS（低−中 \(signedText(low - mid))、高−中 \(signedText(high - mid)) dB）→ \(balanceLabel(c.balance))",
        "拍の安定度 \(fixedText(s.confidence, digits: 2)) → \(stabilityLabel(c.stability))",
    ]
}
