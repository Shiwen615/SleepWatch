# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

個人自用的 iOS 睡眠監測 App，目標裝置是 iPhone 13，最低支援 iOS 16。UI 文字使用繁體中文。

## 開發環境的限制（重要）
- 開發機是 **Windows**，沒有 Xcode，本機**不能**編譯 iOS，也沒有 lint。單元測試（`SleepWatchTests/`，純邏輯：分期、鬧鐘）在 CI 的獨立 `test` job 用模擬器跑，失敗不擋 IPA；新增純函式邏輯時順手補測試。
- 編譯在 **GitHub Actions macOS runner**（`.github/workflows/build-ios.yml`，`macos-15-intel`；arm64 runner 常排不到）上跑，產出未簽名的 IPA。repo 是 public（`Shiwen615/SleepWatch`）。CI 會把 commit SHA 與 run 編號寫進 `App/BuildInfo.swift`，顯示在設定頁與啟動 log。只改 `.md` 不會觸發 CI。
- gh 不在 Git Bash 的 PATH，用 `"/c/Program Files/GitHub CLI/gh.exe"`。
- 安裝：在 Windows 上用 Sideloadly + Apple ID 簽名裝進 iPhone（免費帳號每 7 天要重簽一次）。完整環境設定見 `README.md`。
- 沒有 Xcode console，除錯靠 App 內的 Log 分頁。新功能要把重要狀態寫進 log：MainActor 上用 `AppLog.shared.append(_:)`，其他執行緒用 `AppLog.post(_:)`。記憶體保留 300 行，同時寫入 `Documents/logs/yyyy-MM-dd.log`（中午 12 點換檔，保留最近 3 晚）。
- Xcode 專案由 **XcodeGen** 從 `project.yml` 產生。不要提交 `.xcodeproj`（已在 `.gitignore`）；`sources: [SleepWatch]` 會遞迴納入該資料夾下所有 `.swift`，新增檔案不需改設定。Info.plist 的設定（權限文字、`UIBackgroundModes: [audio]` 等）改在 `project.yml`。

## 修改流程
1. 改 Swift 程式碼。本機無法編譯，請特別小心 iOS 16 的 API 可用性和 Swift concurrency 警告。
2. `git push` 到 main 觸發 CI（目前資料夾尚未 `git init`，首次設定見 README）。
3. 任務清單與進度在 `PROGRESS.md`。`gh run watch`；失敗時 `gh run view --log-failed` 讀編譯錯誤，或下載 `xcodebuild-log` artifact。
4. `gh run download -n SleepWatch-ipa -D out`，再用 Sideloadly 安裝 `out\SleepWatch.ipa`。

## 架構
資料流：`SleepMonitor`（錄音 + 分類 + 體動）→ 事件與體動寫進 `SleepSession` → 每 60 秒快照、停止時 `SessionStore.save` 存成 JSON → `Views` 讀取顯示。

- `App/SleepWatchApp.swift`：`@main`，建立 `SessionStore` 與 `SleepMonitor`，連同 `AppLog.shared` 以 `environmentObject` 注入 `RootView`。`App/BuildInfo.swift` 由 CI 覆寫。
- `Audio/SleepMonitor.swift`（`@MainActor`）：`AVAudioEngine` 麥克風 tap → `SNAudioStreamAnalyzer`（`.version1`，視窗 1.5s / overlap 0.5）。看 top-3 分類，`TrackedSound` 內且信心 ≥ 該類門檻（`AppSettings`，設定頁可調）才算事件；同 label 持續偵測就延長，超過 `eventGap`（4s）關閉。事件開始時存 10 秒 AAC `.m4a`（一次一段，每晚 80 段、同類 30 分鐘 5 段上限）。
  - 復原：監聽 interruption / routeChange / `AVAudioEngineConfigurationChange` / mediaServicesWereReset，重建 pipeline；60 秒看門狗檢查 buffer 是否還在流動並快照 session；每 10 分鐘寫心跳 log。
  - 背景運作靠 `.playAndRecord` + `UIBackgroundModes: audio`，監測期間關閉 idle timer。
- `Audio/TapProcessor.swift`：tap 端狀態（analyzer、frame 位置、片段檔），全部限定在自己的序列 queue，`@unchecked Sendable`。tap block 在 nonisolated static func 建立，避免被推斷成 MainActor。
- `Motion/MotionRecorder.swift`：`CMMotionManager` 加速度 10 Hz，每 30 秒輸出 `MotionEpoch`（activity / peak / moves，單位 milli-g）。
- `Models/Models.swift`：`SoundEvent`、`SleepSession`（新欄位一律 optional 以相容舊 JSON）、`MotionEpoch`、`TrackedSound`（類別、中文名、預設門檻）、`AppSettings`（UserDefaults key）。
- `Models/SessionStore.swift`：`Documents/sessions.json`（iso8601）+ `Documents/clips/`。啟動時復原未結束的 session（標記 `interrupted`）、清理過期與孤兒片段；JSON 解析失敗會先備份原檔。
- `Logging/AppLog.swift`：見上方 Log 說明。
- `Alarm/SmartAlarm.swift`：`AlarmPlan`、`SmartAlarm.decide`（窗口內體動觸發、最晚時間保底，純函式）、`AlarmNotifier`（本地通知備援）。`Alarm/AlarmPlayer.swift`：程式合成鈴聲、漸強循環播放。
- `Analysis/SleepStager.swift`：體動三態分期（純函式）。
- 實驗功能（設定頁，`AppSettings.experiment*`）：不穩定或耗電的功能預設關，測試時再開。
- `Views/Views.swift`：`RootView`（監測 / 紀錄 / Log / 設定）、`MonitorView`、`HistoryView`、`SessionDetailView`、`LogView`；圖表用 Swift Charts。`Views/SettingsView.swift`：門檻、片段保存天數、版本。

## 路線圖
- [x] 第 1 週：整晚錄音 + SoundAnalysis 鼾聲偵測 + 時間軸
- [ ] 第 2 週：Core Motion 體動紀錄（手機放床墊上），睡眠圖
- [ ] 第 3 週：寫入 HealthKit 的 Sleep Analysis、智慧鬧鐘
- [ ] 之後：自訓 Core ML 分類器、呼吸分析、本地 LLM 摘要

## 原則
- 所有分析都在裝置上完成，不上傳任何資料。
- 不保留整晚錄音，只保留事件片段。
