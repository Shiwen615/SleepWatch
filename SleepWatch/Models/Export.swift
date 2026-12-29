import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// 匯出檔（透過 ShareLink 分享）。資料只經由使用者自己選的分享目的地離開手機。
struct ExportFile: Transferable {
    enum Kind { case json, csv }

    let sessions: [SleepSession]
    let kind: Kind
    let baseName: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .data) { file in
            SentTransferredFile(try file.write())
        }
    }

    private func write() throws -> URL {
        let ext = kind == .json ? "json" : "csv"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(baseName).\(ext)")
        let data: Data
        switch kind {
        case .json:
            let enc = JSONEncoder()
            enc.dateEncodingStrategy = .iso8601
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            data = try enc.encode(sessions)
        case .csv:
            data = Data(Self.csv(sessions).utf8)
        }
        try data.write(to: url, options: .atomic)
        AppLog.post("匯出 \(url.lastPathComponent)（\(data.count / 1024) KB，\(sessions.count) 晚）")
        return url
    }

    /// 一個 CSV 放多種資料，以 type 欄區分：night / event / motion / stage。
    /// night：value = 每小時超標視窗、extra = 每小時聲數、hits = 分析視窗數、flags = 有效與否（原因）
    /// event：hits = 聲數、flags = 僅增益 / 標記
    static func csv(_ sessions: [SleepSession]) -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        var rows = ["session_start,type,start,end,label,value,extra,hits,flags"]
        let threshold = AppSettings.threshold(for: .snoring)
        for n in SnoreMetrics.nights(sessions, threshold: threshold) {
            let end = n.sessions.compactMap(\.end).max() ?? n.start
            let flags = n.isValid ? "valid" : "invalid: " + n.invalidReasons.joined(separator: "; ")
            rows.append("\(iso.string(from: n.start)),night,\(iso.string(from: n.start)),\(iso.string(from: end)),snoring>=\(String(format: "%.2f", threshold)),\(n.perHour.map { String(format: "%.2f", $0) } ?? ""),\(n.hitsPerHour.map { String(format: "%.2f", $0) } ?? ""),\(n.windows),\"\(flags)\"")
        }
        for s in sessions {
            let ss = iso.string(from: s.start)
            for e in s.events {
                let flags = [e.boostOnly == true ? "boostOnly" : nil, e.verdict?.rawValue].compactMap { $0 }.joined(separator: " ")
                rows.append("\(ss),event,\(iso.string(from: e.start)),\(iso.string(from: e.end)),\(e.label),\(String(format: "%.3f", e.peakConfidence)),\(e.clipFile ?? ""),\(e.hits.map(String.init) ?? ""),\(flags)")
            }
            for m in s.motion ?? [] {
                rows.append("\(ss),motion,\(iso.string(from: m.start)),\(iso.string(from: m.start.addingTimeInterval(m.duration))),,\(String(format: "%.2f", m.activity)),\(m.moves),,")
            }
            for seg in SleepStager.summarize(s)?.segments ?? [] {
                rows.append("\(ss),stage,\(iso.string(from: seg.start)),\(iso.string(from: seg.end)),\(seg.stage.displayName),\(Int(seg.duration)),,,")
            }
        }
        return rows.joined(separator: "\n") + "\n"
    }
}

/// 匯出選單（JSON / CSV）
struct ExportMenu: View {
    let sessions: [SleepSession]
    let baseName: String

    var body: some View {
        Menu {
            ShareLink(item: ExportFile(sessions: sessions, kind: .csv, baseName: baseName),
                      preview: SharePreview("\(baseName).csv")) {
                Label("CSV（試算表）", systemImage: "tablecells")
            }
            ShareLink(item: ExportFile(sessions: sessions, kind: .json, baseName: baseName),
                      preview: SharePreview("\(baseName).json")) {
                Label("JSON（完整資料）", systemImage: "curlybraces")
            }
        } label: {
            Image(systemName: "square.and.arrow.up")
        }
        .disabled(sessions.isEmpty)
    }
}
