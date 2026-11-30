import Foundation

// Schema of Golden/advance-golden.json: the per-character advances that
// Expo's advanceMeasure (Skia SkFont: getGlyphIDs -> getGlyphWidths, summed per
// code point) gives for a fixture string, for comparison with Core Text.
// See SPIKE.md "計測の照合" for the field meanings and sign conventions.

public struct AdvanceGoldenFile: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var source: Source
    public var cases: [Case]

    public init(schemaVersion: Int, source: Source, cases: [Case]) {
        self.schemaVersion = schemaVersion
        self.source = source
        self.cases = cases
    }

    public struct Source: Codable, Equatable, Sendable {
        /// "pending" (no measured values yet), "expo-skia" or "coretext".
        public var kind: String
        /// Expo repo commit the values were measured at; nil while pending.
        public var expoCommit: String?
        /// ISO 8601; nil while pending.
        public var measuredAt: String?
        /// Free text: device / OS / tool that produced the values.
        public var measuredOn: String?
        public var note: String?

        public init(kind: String, expoCommit: String?, measuredAt: String?, measuredOn: String?, note: String?) {
            self.kind = kind
            self.expoCommit = expoCommit
            self.measuredAt = measuredAt
            self.measuredOn = measuredOn
            self.note = note
        }
    }

    public struct Case: Codable, Equatable, Sendable {
        public var id: String
        /// FontKey of the Expo app (fonts.ts).
        public var fontKey: String
        public var weight: String
        /// File name in Fonts/.
        public var fontFile: String
        /// Points on iOS (React Native px = pt = Skia canvas unit).
        public var sizePx: Double
        public var text: String
        /// nil until measured.
        public var expected: Expected?

        public init(id: String, fontKey: String, weight: String, fontFile: String, sizePx: Double, text: String, expected: Expected?) {
            self.id = id
            self.fontKey = fontKey
            self.weight = weight
            self.fontFile = fontFile
            self.sizePx = sizePx
            self.text = text
            self.expected = expected
        }
    }

    public struct Expected: Codable, Equatable, Sendable {
        /// One entry per Unicode scalar of `text` (JS `[...text]`).
        public var advances: [Double]
        /// Skia sign: negative.
        public var ascent: Double
        /// Positive.
        public var descent: Double

        public init(advances: [Double], ascent: Double, descent: Double) {
            self.advances = advances
            self.ascent = ascent
            self.descent = descent
        }
    }
}

public struct AdvanceComparison: Equatable, Sendable {
    public var caseId: String
    /// measured - expected, per scalar; empty when there is no expected value or the counts differ.
    public var advanceDiffs: [Double]
    public var maxAbsAdvanceDiff: Double?
    public var ascentDiff: Double?
    public var descentDiff: Double?
    /// Set when the case cannot be compared; the reason in plain words.
    public var problem: String?
}

public enum AdvanceGolden {
    public static func decode(_ data: Data) throws -> AdvanceGoldenFile {
        try JSONDecoder().decode(AdvanceGoldenFile.self, from: data)
    }

    public static func encode(_ file: AdvanceGoldenFile) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(file)
    }

    public static func compare(caseId: String, measured: AdvanceGoldenFile.Expected, expected: AdvanceGoldenFile.Expected?) -> AdvanceComparison {
        guard let expected else {
            return AdvanceComparison(caseId: caseId, advanceDiffs: [], maxAbsAdvanceDiff: nil, ascentDiff: nil, descentDiff: nil, problem: "期待値なし（未投入）")
        }
        guard expected.advances.count == measured.advances.count else {
            return AdvanceComparison(
                caseId: caseId, advanceDiffs: [], maxAbsAdvanceDiff: nil,
                ascentDiff: measured.ascent - expected.ascent,
                descentDiff: measured.descent - expected.descent,
                problem: "字数が違う（期待 \(expected.advances.count)、実測 \(measured.advances.count)）"
            )
        }
        let diffs = zip(measured.advances, expected.advances).map { $0 - $1 }
        return AdvanceComparison(
            caseId: caseId,
            advanceDiffs: diffs,
            maxAbsAdvanceDiff: diffs.map { abs($0) }.max(),
            ascentDiff: measured.ascent - expected.ascent,
            descentDiff: measured.descent - expected.descent,
            problem: nil
        )
    }
}
