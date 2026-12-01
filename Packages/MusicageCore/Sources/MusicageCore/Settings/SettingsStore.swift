import Foundation

// The settings store. The Expo app's src/settings/settingsStore.ts
// persists exactly one setting (autoRecognize) as JSON in the documents
// directory, validates it on the way in, and treats every failure as
// "use the defaults" / "keep going". This port keeps that contract for
// autoRecognize and adds the display preferences the product settings tab
// owns (texture override, glyph size scale, context lines) in the same
// file, each validated field by field so one bad field cannot lose the
// rest.

/// The stage's texture choice: the song's direction decides, off, or one
/// texture pinned for every song.
public enum TexturePreference: String, CaseIterable, Sendable {
    case auto
    case none
    case paper
    case grain
    case void
    case scan

    /// The pinned texture, or nil for auto / none.
    public var texture: TextureKind? {
        switch self {
        case .paper: return .paper
        case .grain: return .grain
        case .void: return .void
        case .scan: return .scan
        case .auto, .none: return nil
        }
    }
}

public struct MusicageSettings: Equatable, Sendable {
    /// 曲の自動読み取り (the Expo app's one persisted setting).
    public var autoRecognize: Bool
    public var texturePreference: TexturePreference
    /// Multiplier on the direction's glyph sizes, 0.8...1.25.
    public var sizeScale: Double
    /// 前後の行を小さく出す.
    public var showContextLines: Bool

    public init(
        autoRecognize: Bool = true,
        texturePreference: TexturePreference = .auto,
        sizeScale: Double = 1.0,
        showContextLines: Bool = true
    ) {
        self.autoRecognize = autoRecognize
        self.texturePreference = texturePreference
        self.sizeScale = sizeScale
        self.showContextLines = showContextLines
    }

    public static let defaults = MusicageSettings()

    public static let sizeScaleRange: ClosedRange<Double> = 0.8...1.25

    /// Reads settings from parsed JSON, field by field: a field of the
    /// wrong type falls back to its default, never to a crash. A payload
    /// that is not an object at all is the defaults, as in the original.
    public init(jsonObject: Any?) {
        guard let dict = jsonObject as? [String: Any] else {
            self = .defaults
            return
        }
        var settings = MusicageSettings.defaults
        if let value = dict["autoRecognize"] as? Bool { settings.autoRecognize = value }
        if let raw = dict["texturePreference"] as? String, let value = TexturePreference(rawValue: raw) {
            settings.texturePreference = value
        }
        if let value = dict["sizeScale"] as? NSNumber {
            settings.sizeScale = min(Self.sizeScaleRange.upperBound, max(Self.sizeScaleRange.lowerBound, value.doubleValue))
        }
        if let value = dict["showContextLines"] as? Bool { settings.showContextLines = value }
        self = settings
    }

    public var jsonObject: [String: Any] {
        [
            "autoRecognize": autoRecognize,
            "texturePreference": texturePreference.rawValue,
            "sizeScale": sizeScale,
            "showContextLines": showContextLines,
        ]
    }
}

public enum SettingsStore {
    public static let fileName = "musicage-settings.json"

    /// Loads the settings from `directory` (the documents directory by
    /// default). Any failure — no file, unreadable, malformed — is the
    /// defaults, as in the original.
    public static func load(directory: URL? = nil) -> MusicageSettings {
        guard let url = fileUrl(directory: directory),
              let data = try? Data(contentsOf: url),
              let parsed = try? JSONSerialization.jsonObject(with: data)
        else { return .defaults }
        return MusicageSettings(jsonObject: parsed)
    }

    /// Saves, overwriting the file. Returns false on failure; saving is
    /// never fatal (the original logs nothing and keeps the in-memory value).
    @discardableResult
    public static func save(_ settings: MusicageSettings, directory: URL? = nil) -> Bool {
        guard let url = fileUrl(directory: directory),
              let data = try? JSONSerialization.data(withJSONObject: settings.jsonObject)
        else { return false }
        do {
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    private static func fileUrl(directory: URL?) -> URL? {
        let base = directory ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        return base?.appendingPathComponent(fileName)
    }
}
