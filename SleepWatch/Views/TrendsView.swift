import SwiftUI
import Charts

/// 多晚趨勢：每晚總睡眠與打鼾聲數（最近 14 晚）
struct TrendsView: View {
    let sessions: [SleepSession]

    private struct Night: Identifiable {
        let id: UUID
        let date: Date
        let sleepHours: Double
        let efficiency: Int
        let snores: Int
    }

    private var nights: [Night] {
        sessions
            .filter { $0.end != nil }
            .sorted { $0.start < $1.start }
            .suffix(14)
            .map { s in
                let sum = SleepStager.summarize(s)
                let snores = s.events.filter { $0.label == TrackedSound.snoring.rawValue }
                    .map { $0.hits ?? 1 }.reduce(0, +)
                return Night(id: s.id, date: s.start,
                             sleepHours: (sum?.totalSleep ?? 0) / 3600,
                             efficiency: Int((sum?.efficiency ?? 0) * 100),
                             snores: snores)
            }
    }

    var body: some View {
        let data = nights
        VStack(alignment: .leading, spacing: 12) {
            Text("總睡眠（小時）").font(.caption).foregroundStyle(.secondary)
            Chart(data) { n in
                BarMark(x: .value("日期", n.date, unit: .day), y: .value("小時", n.sleepHours))
                    .foregroundStyle(.indigo)
            }
            .frame(height: 110)
            Text("打鼾（聲）").font(.caption).foregroundStyle(.secondary)
            Chart(data) { n in
                BarMark(x: .value("日期", n.date, unit: .day), y: .value("聲", n.snores))
                    .foregroundStyle(.orange)
            }
            .frame(height: 90)
            if !data.isEmpty {
                let avgSleep = data.map(\.sleepHours).reduce(0, +) / Double(data.count)
                let avgEff = data.map(\.efficiency).reduce(0, +) / data.count
                Text("最近 \(data.count) 晚平均：睡眠 \(formatDuration(avgSleep * 3600)) · 效率 \(avgEff)%")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
