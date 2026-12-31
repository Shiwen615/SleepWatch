import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var monitor: SleepMonitor
    @AppStorage(AppSettings.clipRetentionKey) private var retentionDays = AppSettings.defaultClipRetentionDays
    @AppStorage(AppSettings.experimentBoostKey) private var boostCompare = false
    @AppStorage(AppSettings.experimentAlarmKitKey) private var systemAlarm = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(TrackedSound.allCases, id: \.self) { t in
                        ThresholdRow(sound: t)
                    }
                    Button("恢復預設門檻") {
                        for t in TrackedSound.allCases {
                            UserDefaults.standard.removeObject(forKey: AppSettings.thresholdKey(t))
                        }
                    }
                } header: {
                    Text("偵測門檻")
                } footer: {
                    Text(monitor.isRunning ? "監測中：變更會在下次開始監測時生效。" : "信心值高於門檻才算事件。數字越低越敏感、誤判越多。")
                }

                Section {
                    Stepper("保存 \(retentionDays) 天", value: $retentionDays, in: 1...60)
                } header: {
                    Text("音檔片段")
                } footer: {
                    Text("超過天數的片段會在 App 啟動時刪除，事件紀錄會保留。")
                }

                Section {
                    Toggle("增益 +20 dB 對照分析", isOn: $boostCompare)
                } header: {
                    Text("實驗功能")
                } footer: {
                    Text("試錄用，基線期間要關閉。開啟後會多跑一個分類器（較耗電），每 10 分鐘在 Log 比較原始與放大後的信心；只有放大後才超過門檻的聲音會另存「僅增益」片段，不算進打鼾指標。下次開始監測時生效。")
                }

                Section {
                    Toggle("智慧鬧鐘改用 iOS 系統鬧鐘", isOn: $systemAlarm)
                        .disabled(!SystemAlarm.isSupported)
                } footer: {
                    Text(SystemAlarm.isSupported
                         ? "AlarmKit：App 被暫停也會響，靜音與專注模式下也會響，音量跟著鈴聲音量，在鎖定畫面按停止。第一次開啟會詢問權限。下次開始監測時生效。"
                         : "需要 iOS 26 以上。")
                }
                .onChange(of: systemAlarm) { on in
                    guard on else { return }
                    Task { @MainActor in
                        AppLog.shared.append(await SystemAlarm.requestAuthorization())
                    }
                }

                Section("版本") {
                    LabeledContent("版本", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?")
                    LabeledContent("CI run", value: "#\(BuildInfo.run)")
                    LabeledContent("Commit", value: BuildInfo.commit)
                }
            }
            .navigationTitle("設定")
        }
    }
}

private struct ThresholdRow: View {
    let sound: TrackedSound
    @AppStorage private var value: Double

    init(sound: TrackedSound) {
        self.sound = sound
        _value = AppStorage(wrappedValue: sound.defaultThreshold, AppSettings.thresholdKey(sound))
    }

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Text(sound.displayName)
                Spacer()
                Text(String(format: "%.2f", value)).monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: $value, in: 0.3...0.95, step: 0.05)
        }
    }
}
