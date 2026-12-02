import CoreText
import MusicageCore
import MusicageTypeset
import OSLog
import SwiftUI
import UIKit

/// Development surface: measures every case of Golden/advance-golden.json
/// with Core Text, shows the advances next to the expected (Expo / Skia)
/// values when there are any, and exports the measurement in the same
/// JSON shape. Also the doorway to the glyph lab.
struct MeasureSpikeView: View {
    @State private var rows: [MeasureRow] = []
    @State private var loadError: String?
    @State private var exportJSON = ""

    private static let logger = Logger(subsystem: "com.musicage.app.swift", category: "measure")

    var body: some View {
        // No NavigationStack of its own: this view is reached through the
        // settings sheet's stack (SettingsView's NavigationLink).
        List {
            Section("開発用") {
                NavigationLink("字形ラボ") { GlyphLabView() }
            }
            if let loadError {
                Text(loadError).foregroundStyle(.red)
            }
            ForEach(rows) { row in
                MeasureRowView(row: row)
            }
        }
        .font(.system(size: 12, design: .monospaced))
        .navigationTitle("Core Text 計測")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("ログ") { logAll() }
                if !exportJSON.isEmpty {
                    ShareLink(item: exportJSON) {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
            }
        }
        .task { if rows.isEmpty { load() } }
    }

    private func load() {
        guard let url = Bundle.main.url(forResource: "advance-golden", withExtension: "json") else {
            loadError = "advance-golden.json がアプリに入っていない"
            return
        }
        let golden: AdvanceGoldenFile
        do {
            golden = try AdvanceGolden.decode(Data(contentsOf: url))
        } catch {
            loadError = "advance-golden.json を読めない：\(error)"
            return
        }

        var measuredCases: [AdvanceGoldenFile.Case] = []
        var newRows: [MeasureRow] = []
        for c in golden.cases {
            guard let descriptor = SpikeFontLoader.descriptor(forFile: c.fontFile) else {
                newRows.append(MeasureRow(golden: c, postScriptName: nil, measured: nil, unmapped: [], comparison: nil))
                continue
            }
            var measure = CoreTextMeasure(descriptor: descriptor)
            let line = measure.measureLine(c.text, size: c.sizePx)
            let name = CTFontCopyPostScriptName(measure.font(size: c.sizePx)) as String
            newRows.append(MeasureRow(
                golden: c,
                postScriptName: name,
                measured: line.expected,
                unmapped: line.unmapped,
                comparison: AdvanceGolden.compare(caseId: c.id, measured: line.expected, expected: c.expected)
            ))
            var out = c
            out.expected = line.expected
            measuredCases.append(out)
        }
        rows = newRows

        let device = UIDevice.current
        let export = AdvanceGoldenFile(
            schemaVersion: golden.schemaVersion,
            source: .init(
                kind: "coretext",
                expoCommit: nil,
                measuredAt: ISO8601DateFormatter().string(from: Date()),
                measuredOn: "\(device.model) \(device.systemName) \(device.systemVersion)",
                note: "MUSICAGE Swift, CoreTextMeasure"
            ),
            cases: measuredCases
        )
        if let data = try? AdvanceGolden.encode(export), let text = String(data: data, encoding: .utf8) {
            exportJSON = text
        }
    }

    private func logAll() {
        for row in rows {
            Self.logger.notice("\(row.logLine, privacy: .public)")
        }
        Self.logger.notice("export JSON:\n\(exportJSON, privacy: .public)")
    }
}

struct MeasureRow: Identifiable {
    let golden: AdvanceGoldenFile.Case
    let postScriptName: String?
    let measured: AdvanceGoldenFile.Expected?
    let unmapped: [Unicode.Scalar]
    let comparison: AdvanceComparison?

    var id: String { golden.id }

    var logLine: String {
        guard let measured else { return "\(golden.id): font file missing (\(golden.fontFile))" }
        let advances = measured.advances.map { String(format: "%.3f", $0) }.joined(separator: ",")
        return "\(golden.id) \(postScriptName ?? "?") \(golden.sizePx)pt ascent=\(measured.ascent) descent=\(measured.descent) advances=[\(advances)]"
    }
}

private struct MeasureRowView: View {
    let row: MeasureRow

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(row.golden.id)・\(row.golden.fontKey) \(row.golden.weight)・\(fmt(row.golden.sizePx))pt")
                .bold()
            Text(row.golden.text)
            if let measured = row.measured {
                Text("PS名 \(row.postScriptName ?? "?")")
                Text("ascent \(fmt(measured.ascent))  descent \(fmt(measured.descent))")
                let chars = Array(row.golden.text.unicodeScalars)
                ForEach(Array(measured.advances.enumerated()), id: \.offset) { i, advance in
                    Text(line(char: i < chars.count ? String(chars[i]) : "?", advance: advance, index: i))
                }
                if !row.unmapped.isEmpty {
                    Text("書体に無い字：\(row.unmapped.map { String($0) }.joined())")
                        .foregroundStyle(.orange)
                }
                if let c = row.comparison {
                    if let problem = c.problem {
                        Text(problem).foregroundStyle(.secondary)
                    } else {
                        Text("最大差 \(fmt(c.maxAbsAdvanceDiff ?? 0)) ・ascent差 \(fmt(c.ascentDiff ?? 0)) ・descent差 \(fmt(c.descentDiff ?? 0))")
                    }
                }
            } else {
                Text("フォントファイルが無い：\(row.golden.fontFile)").foregroundStyle(.red)
            }
        }
        .padding(.vertical, 4)
    }

    private func line(char: String, advance: Double, index: Int) -> String {
        var s = "\(char)  \(fmt(advance))"
        if let expected = row.golden.expected, index < expected.advances.count {
            s += "  期待 \(fmt(expected.advances[index]))  差 \(fmt(advance - expected.advances[index]))"
        }
        return s
    }

    private func fmt(_ v: Double) -> String {
        String(format: "%.3f", v)
    }
}
