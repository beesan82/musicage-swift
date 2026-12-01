import CoreText
import Foundation
import MusicageTypeset

/// The seven bundled files, keyed as the Expo app's fonts.ts (FontKey + weight).
struct SpikeFont: Identifiable, Hashable {
    let key: String
    let weight: String
    let file: String

    var id: String { "\(key)/\(weight)" }
    var label: String { weight == "regular" ? key : "\(key) \(weight)" }

    static let all: [SpikeFont] = [
        SpikeFont(key: "mincho", weight: "regular", file: "ShipporiMincho-Regular.ttf"),
        SpikeFont(key: "mincho-old", weight: "regular", file: "ZenOldMincho-Regular.ttf"),
        SpikeFont(key: "gothic", weight: "regular", file: "ZenKakuGothicNew-Regular.ttf"),
        SpikeFont(key: "gothic", weight: "bold", file: "ZenKakuGothicNew-Bold.ttf"),
        SpikeFont(key: "gothic-heavy", weight: "regular", file: "DelaGothicOne-Regular.ttf"),
        SpikeFont(key: "gothic-round", weight: "regular", file: "ZenMaruGothic-Regular.ttf"),
        SpikeFont(key: "brush", weight: "regular", file: "YujiSyuku-Regular.ttf"),
    ]
}

extension SpikeFont {
    /// The bundled file for a direction font key and weight (fonts.ts:
    /// only gothic has a separate bold file; every other face falls back
    /// to its regular file).
    static func file(fontKey: String, weight: String) -> String {
        if let exact = all.first(where: { $0.key == fontKey && $0.weight == weight }) {
            return exact.file
        }
        return all.first(where: { $0.key == fontKey })?.file ?? all[2].file
    }
}

enum SpikeFontLoader {
    /// The bundled file's descriptor, or nil if the file is not in the app bundle.
    static func descriptor(forFile file: String) -> CTFontDescriptor? {
        let name = (file as NSString).deletingPathExtension
        let ext = (file as NSString).pathExtension
        guard let url = Bundle.main.url(forResource: name, withExtension: ext) else { return nil }
        return FontFile.descriptor(at: url)
    }

    /// The file's PostScript name, for SwiftUI's Font.custom (the plain
    /// lyric sheet and the nameplate are SwiftUI text, not Canvas glyphs).
    static func postScriptName(forFile file: String) -> String? {
        guard let descriptor = descriptor(forFile: file) else { return nil }
        return CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute) as? String
    }

    /// Registers every bundled file with the process font manager so
    /// Font.custom can use them. Core Text measurement does not need this
    /// (it builds descriptors from the files directly).
    static func registerAll() {
        for font in SpikeFont.all {
            let name = (font.file as NSString).deletingPathExtension
            let ext = (font.file as NSString).pathExtension
            guard let url = Bundle.main.url(forResource: name, withExtension: ext) else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    /// Used only so the glyph screen still draws when a bundled file is missing;
    /// the screen says so on top. Never used for measurement.
    static func fallbackDescriptor() -> CTFontDescriptor {
        CTFontCopyFontDescriptor(CTFontCreateWithName("HiraMinProN-W3" as CFString, 40, nil))
    }
}
