import SwiftUI

@main
struct SleepWatchApp: App {
    @StateObject private var store = SessionStore()
    @StateObject private var monitor = SleepMonitor()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(monitor)
        }
    }
}
