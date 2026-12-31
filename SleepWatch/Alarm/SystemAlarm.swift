import Foundation
import SwiftUI
#if canImport(AlarmKit)
import AlarmKit
import ActivityKit      // AlertConfiguration.AlertSound
#endif

/// iOS 26 AlarmKit 的薄包裝（實驗功能，T5.4）。
/// 系統層級的鬧鐘：App 被暫停或被關掉都會響，能穿透靜音與專注模式，停止按鈕在系統的鬧鐘畫面上。
/// iOS 26 以下（或建置的 SDK 沒有 AlarmKit）時一律回報「不支援」，由 App 鈴聲與備援通知負責。
@MainActor
enum SystemAlarm {
    static var isSupported: Bool {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) { return true }
        #endif
        return false
    }

    static var isAuthorized: Bool {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) { return AlarmManager.shared.authorizationState == .authorized }
        #endif
        return false
    }

    /// 第一次會跳權限對話框，要在前景呼叫。回傳要寫進 log 的結果
    static func requestAuthorization() async -> String {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            do {
                let state = try await AlarmManager.shared.requestAuthorization()
                return "系統鬧鐘權限：\(describe(state))"
            } catch {
                return "系統鬧鐘權限請求失敗：\(error.localizedDescription)"
            }
        }
        #endif
        return "這個 iOS 沒有系統鬧鐘（AlarmKit 需要 iOS 26）"
    }

    /// 排一個固定時間的系統鬧鐘。回傳 id（失敗為 nil）與 log
    static func schedule(at date: Date) async -> (id: UUID?, log: String) {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            let manager = AlarmManager.shared
            if manager.authorizationState != .authorized {
                do {
                    let state = try await manager.requestAuthorization()
                    guard state == .authorized else {
                        return (nil, "系統鬧鐘未授權（\(describe(state))）")
                    }
                } catch {
                    return (nil, "系統鬧鐘權限請求失敗：\(error.localizedDescription)")
                }
            }
            let alert: AlarmPresentation.Alert
            if #available(iOS 26.1, *) {
                alert = AlarmPresentation.Alert(title: "起床時間")    // 26.1 起停止按鈕由系統提供
            } else {
                alert = AlarmPresentation.Alert(
                    title: "起床時間",
                    stopButton: AlarmButton(text: "停止", textColor: .white, systemImageName: "stop.circle"))
            }
            let attributes = AlarmAttributes<SleepAlarmMetadata>(
                presentation: AlarmPresentation(alert: alert, countdown: nil, paused: nil),
                metadata: nil,
                tintColor: .orange)
            let configuration = AlarmManager.AlarmConfiguration<SleepAlarmMetadata>.alarm(
                schedule: .fixed(date),
                attributes: attributes,
                stopIntent: nil,
                secondaryIntent: nil,
                sound: .default)
            let id = UUID()
            do {
                _ = try await manager.schedule(id: id, configuration: configuration)
                return (id, "已排系統鬧鐘 \(date.formatted(date: .omitted, time: .standard))")
            } catch {
                return (nil, "系統鬧鐘排程失敗：\(error.localizedDescription)")
            }
        }
        #endif
        return (nil, "這個 iOS 沒有系統鬧鐘（AlarmKit 需要 iOS 26）")
    }

    /// 取消（還沒響）或停止（正在響）；回傳錯誤文字，成功為 nil
    @discardableResult
    static func remove(_ id: UUID) -> String? {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            let manager = AlarmManager.shared
            // 讀不到清單時兩個都試：寧可多取消一次，也不要留下一個早上會響的鬧鐘
            let current: String?
            var readFailed = false
            do { current = try state(of: id) } catch { current = nil; readFailed = true }
            if current == "alerting" || readFailed {
                do { try manager.stop(id: id) } catch {
                    if !readFailed { return "停止失敗：\(error.localizedDescription)" }
                }
            }
            let after: String?
            do { after = try state(of: id) } catch { after = "unknown" }
            if after != nil {
                do { try manager.cancel(id: id) } catch {
                    if !readFailed { return "取消失敗：\(error.localizedDescription)" }
                }
            }
            return nil
        }
        #endif
        return nil
    }

    /// 取消這個 App 排過的所有系統鬧鐘（開始新的一晚前清掉上次留下的）。回傳取消的數量
    static func removeAll() -> Int {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            let ids = ((try? AlarmManager.shared.alarms) ?? []).map(\.id)
            for id in ids { remove(id) }
            return ids.count
        }
        #endif
        return 0
    }

    /// 目前狀態（scheduled / alerting / 其他狀態的名稱）；已不在清單上（響完被停止或取消）回傳 nil。
    /// 讀清單失敗時 throw：呼叫端不能把它當成「鬧鐘不見了」
    static func state(of id: UUID) throws -> String? {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            guard let alarm = try AlarmManager.shared.alarms.first(where: { $0.id == id }) else { return nil }
            switch alarm.state {
            case .alerting: return "alerting"
            case .scheduled: return "scheduled"
            default: return String(describing: alarm.state)
            }
        }
        #endif
        return nil
    }

    #if canImport(AlarmKit)
    @available(iOS 26.0, *)
    private static func describe(_ state: AlarmManager.AuthorizationState) -> String {
        switch state {
        case .authorized: return "已允許"
        case .denied: return "已拒絕（到 iOS 設定裡打開）"
        default: return String(describing: state)
        }
    }
    #endif
}

#if canImport(AlarmKit)
@available(iOS 26.0, *)
struct SleepAlarmMetadata: AlarmMetadata {}
#endif
