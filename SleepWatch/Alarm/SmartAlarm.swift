import Foundation
import UserNotifications

/// 一晚的鬧鐘計畫：在 [windowStart, target] 之間偵測到體動就叫醒，到 target 一定響。
struct AlarmPlan: Equatable {
    var target: Date
    var windowStart: Date
    var monitorStart: Date

    /// 下一個 hour:minute（開始監測之後最近的那一次）
    static func make(now: Date, minutesOfDay: Int, windowMinutes: Int,
                     calendar: Calendar = .current) -> AlarmPlan? {
        let comps = DateComponents(hour: minutesOfDay / 60, minute: minutesOfDay % 60, second: 0)
        guard let target = calendar.nextDate(after: now, matching: comps, matchingPolicy: .nextTime) else { return nil }
        return AlarmPlan(target: target,
                         windowStart: target.addingTimeInterval(-Double(windowMinutes) * 60),
                         monitorStart: now)
    }
}

/// 觸發規則（純函式，方便日後調整）。
/// 目前只看體動，不看睡眠分期：分期需要前後 ±10 個 epoch，即時判斷不可靠。
/// 手機放床墊上時，熟睡時幾乎 0 個動作，淺眠翻身時一個 epoch 會有好幾個。
enum SmartAlarm {
    /// 最近 1 分鐘（2 個 epoch）動作數達到這個值就叫醒
    static let movesToWake = 5
    /// 剛開始監測的這段時間不以體動觸發（避免一開始還醒著就響）
    static let settleTime: TimeInterval = 15 * 60

    /// 回傳觸發原因；nil 表示還不響
    static func decide(plan: AlarmPlan, now: Date, recent: [MotionEpoch]) -> String? {
        if now >= plan.target { return "到達設定時間" }
        guard now >= plan.windowStart,
              now.timeIntervalSince(plan.monitorStart) >= settleTime else { return nil }
        let last = recent.suffix(2).filter { now.timeIntervalSince($0.start) < 120 }
        let moves = last.map(\.moves).reduce(0, +)
        if moves >= movesToWake { return "窗口內偵測到體動（近 1 分鐘 \(moves) 個動作）" }
        return nil
    }
}

/// 本地通知備援：App 被系統關掉時，到設定時間至少還有通知聲
enum AlarmNotifier {
    static let id = "smart-alarm-backup"

    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// 回傳要寫進 log 的結果
    static func schedule(at date: Date) async -> String {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized else {
            return "備援通知未授權（狀態 \(settings.authorizationStatus.rawValue)），只靠 App 內鈴聲"
        }
        let content = UNMutableNotificationContent()
        content.title = "起床時間"
        content.body = "SleepWatch 智慧鬧鐘（備援通知）"
        content.sound = .default
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        do {
            try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
            return "已排備援通知 \(date.formatted(date: .omitted, time: .shortened))"
        } catch {
            return "備援通知排程失敗：\(error.localizedDescription)"
        }
    }

    static func cancel() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
    }
}
