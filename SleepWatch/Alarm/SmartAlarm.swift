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
/// 手機放床墊上時，睡著不動幾乎是 0 個動作，翻身時一個 epoch 會有好幾個。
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

/// 本地通知備援：App 被系統暫停或鈴聲被中斷時，到設定時間還有通知聲。
/// 從最晚時間起每分鐘一則、共 10 則，每則響 29 秒的鬧鈴（按「關閉鬧鐘」或停止監測才取消）。
/// 通知聲跟著「鈴聲與提示音」音量，靜音模式下不會響。
enum AlarmNotifier {
    static let id = "smart-alarm-backup"
    static let backupCount = 10
    static let backupSpacing: TimeInterval = 60

    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// 第 k 則備援通知的時間（純函式，測試用）
    static func backupTimes(target: Date) -> [Date] {
        (0..<backupCount).map { target.addingTimeInterval(Double($0) * backupSpacing) }
    }

    static func backupID(_ k: Int) -> String { k == 0 ? id : "\(id)-\(k)" }

    /// 取消時要清掉的所有通知
    static var allIDs: [String] { (0..<backupCount).map(backupID) + [ringingID] }

    /// 回傳要寫進 log 的結果
    static func schedule(at date: Date) async -> String {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized else {
            return "備援通知未授權（狀態 \(settings.authorizationStatus.rawValue)），只靠 App 內鈴聲"
        }
        let sound: UNNotificationSound
        var soundNote = "29 秒鬧鈴"
        do {
            try AlarmPlayer.installNotificationSound()
            sound = UNNotificationSound(named: UNNotificationSoundName(rawValue: AlarmPlayer.notificationSoundFile))
        } catch {
            sound = .default
            soundNote = "系統預設聲（鬧鈴檔寫入失敗：\(error.localizedDescription)）"
        }
        center.removePendingNotificationRequests(withIdentifiers: allIDs)
        var failures = 0
        for (k, time) in backupTimes(target: date).enumerated() {
            let content = UNMutableNotificationContent()
            content.title = "起床時間"
            content.body = "SleepWatch 鬧鐘（\(k + 1)/\(backupCount)）：打開 App 按「關閉鬧鐘」才會停"
            content.sound = sound
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: time)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            do {
                try await center.add(UNNotificationRequest(identifier: backupID(k), content: content, trigger: trigger))
            } catch {
                failures += 1
            }
        }
        let f = date.formatted(date: .omitted, time: .shortened)
        if failures == backupCount { return "備援通知排程失敗（\(backupCount) 則都失敗）" }
        return "已排備援通知：\(f) 起每分鐘 1 則、共 \(backupCount - failures) 則，\(soundNote)（跟著鈴聲音量，靜音模式不響）"
    }

    static let ringingID = "smart-alarm-ringing"

    /// 鬧鐘在鎖屏或背景響起時立刻發一則通知，點它就打開 App（鈴聲由 App 自己播，這則不出聲）
    static func postRinging() async -> String {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized else {
            return "響鈴通知未授權，要自己打開 App 關閉鬧鐘"
        }
        let content = UNMutableNotificationContent()
        content.title = "鬧鐘響了"
        content.body = "點這裡打開 SleepWatch，按「關閉鬧鐘」"
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        do {
            try await center.add(UNNotificationRequest(identifier: ringingID, content: content, trigger: trigger))
            return "已發響鈴通知（點它打開 App）"
        } catch {
            return "響鈴通知失敗：\(error.localizedDescription)"
        }
    }

    static func cancel() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: allIDs)
        center.removeDeliveredNotifications(withIdentifiers: allIDs)
    }
}
