import SwiftUI
import UIKit

@main
struct SleepWatchApp: App {
    @StateObject private var store = SessionStore()
    @StateObject private var monitor = SleepMonitor()

    init() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        AppLog.shared.append("App 啟動 v\(version) run #\(BuildInfo.run) (\(BuildInfo.commit))，iOS \(UIDevice.current.systemVersion)，\(UIDevice.current.model)")
        if let msg = AppSettings.migrate() { AppLog.shared.append(msg) }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(monitor)
                .environmentObject(AppLog.shared)
        }
    }
}
