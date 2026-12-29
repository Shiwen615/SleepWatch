import SwiftUI
import Charts

/// 多晚趨勢（最近 14 晚）：每小時超標視窗數（主要指標）與粗估總睡眠。
/// 無效夜以灰色顯示，不計入平均。
struct TrendsView: View {
    let sessions: [SleepSession]

    private struct SleepNight: Identifiable {
        let id: UUID
        let date: Date
        let sleepHours: Double
    }

    private var snoreNights: [SnoreMetrics.Night] {
        Array(SnoreMetrics.nights(sessions, threshold: AppSettings.threshold(for: .snoring)).suffix(14))
    }

    private var sleepNights: [SleepNight] {
        sessions
            .filter { $0.end != nil }
            .sorted { $0.start < $1.start }
            .suffix(14)
            .map { s in
                SleepNight(id: s.id, date: s.start,
                           sleepHours: (SleepStager.summarize(s)?.totalSleep ?? 0) / 3600)
            }
    }

    var body: some View {
        let snore = snoreNights
        let sleep = sleepNights
        VStack(alignment: .leading, spacing: 12) {
            if snore.isEmpty {
                Text("打鼾指標從新版開始記錄，錄滿一晚後顯示。")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("打鼾：每小時超標視窗（灰色＝無效夜）").font(.caption).foregroundStyle(.secondary)
                Chart(snore) { n in
                    BarMark(x: .value("日期", n.key, unit: .day), y: .value("每小時", n.perHour ?? 0))
                        .foregroundStyle(n.isValid ? Color.orange : Color.gray.opacity(0.5))
                }
                .frame(height: 110)
                Text(Self.averageText(snore))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text("總睡眠（小時，粗估）").font(.caption).foregroundStyle(.secondary)
            Chart(sleep) { n in
                BarMark(x: .value("日期", n.date, unit: .day), y: .value("小時", n.sleepHours))
                    .foregroundStyle(.indigo)
            }
            .frame(height: 90)
        }
        .padding(.vertical, 4)
    }

    private static func averageText(_ nights: [SnoreMetrics.Night]) -> String {
        let valid = nights.filter(\.isValid).compactMap(\.perHour)
        guard !valid.isEmpty else { return "還沒有有效夜" }
        let avg = valid.reduce(0, +) / Double(valid.count)
        return "\(valid.count) 個有效夜平均：每小時 \(String(format: "%.1f", avg)) 個超標視窗"
    }
}
