import SwiftUI

@main
struct SleepWatchApp: App {
    @StateObject private var store = SessionStore()
    @StateObject private var monitor = SleepMonitor()

    init() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        AppLog.shared.append("App 啟動 v\(version) run #\(BuildInfo.run) (\(BuildInfo.commit))")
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
