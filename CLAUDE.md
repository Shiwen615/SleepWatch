# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

個人自用的 iOS 睡眠監測 App，目標裝置是 iPhone 13，最低支援 iOS 16。UI 文字使用繁體中文。

## 目的與不宣稱的事
- 最優先回答「有沒有打鼾、趨勢如何」，下一階段是「哪些做法能減少打鼾」；睡眠圖與鬧鐘為輔。取捨時以打鼾數據跨晚可比為先。
- UI、文件與 log 的用語限於證據支持的範圍：體動只說「清醒／安靜／有動作」，總睡眠標「粗估」。深眠與淺眠、呼吸中止、是誰在打鼾，這支手機都判斷不了。App 與匯出檔裡不要出現「深眠」「淺眠」（有單元測試把關狀態名稱）。
- 改動偵測、分期、鬧鐘或背景錄音之前，先讀 `docs/research.md` 的對應章節：第 3 節是能與不能量測的項目，第 4 節是平台限制，第 6 節是選項與實驗晚數。

## 開發環境的限制（重要）
- 開發機是 **Windows**，沒有 Xcode，本機**不能**編譯 iOS，也沒有 lint。單元測試（`SleepWatchTests/`，純邏輯：分期、鬧鐘）在 CI 的獨立 `test` job 用模擬器跑，失敗不擋 IPA；新增純函式邏輯時順手補測試。
- 編譯在 **GitHub Actions macOS runner**（`.github/workflows/build-ios.yml`，`macos-15-intel`；arm64 runner 常排不到）上跑，用 `DEVELOPER_DIR` 指定 Xcode 26.3（映像檔預設 16.4 沒有 AlarmKit；換 Xcode 版本要把 `Detector.version` 加 1），產出未簽名的 IPA。repo 是 public（`Shiwen615/SleepWatch`）。CI 會把 commit SHA 與 run 編號寫進 `App/BuildInfo.swift`，顯示在設定頁與啟動 log。只改 `.md` 不會觸發 CI。
- gh 不在 Git Bash 的 PATH，用 `"/c/Program Files/GitHub CLI/gh.exe"`。
- 安裝：在 Windows 上用 Sideloadly + Apple ID 簽名裝進 iPhone（免費帳號每 7 天要重簽一次）。完整環境設定見 `README.md`。
- repo 是 public：逐晚的時刻、睡眠時數、醒來次數只寫進 `docs/nights.local.md`（已 gitignore，分析某一晚時先讀它），commit 訊息、註解與其他文件只寫技術結論（音量、信心、錯誤碼）。
- 沒有 Xcode console，除錯靠 App 內的 Log 分頁。新功能要把重要狀態寫進 log：MainActor 上用 `AppLog.shared.append(_:)`，其他執行緒用 `AppLog.post(_:)`。記憶體保留 300 行，同時寫入 `Documents/logs/yyyy-MM-dd.log`（中午 12 點換檔，保留最近 3 晚）。Log 分頁可「只看重點」（`AppLog.isRoutine` 藏起每 10 分鐘的例行心跳），也能分享整個檔案；新增的例行行要加進 `isRoutine`，重要狀態不要用那些開頭。
- Xcode 專案由 **XcodeGen** 從 `project.yml` 產生。不要提交 `.xcodeproj`（已在 `.gitignore`）；`sources: [SleepWatch]` 會遞迴納入該資料夾下所有 `.swift`，新增檔案不需改設定。Info.plist 的設定（權限文字、`UIBackgroundModes` 等）改在 `project.yml`。

## 修改流程
1. 改 Swift 程式碼。本機無法編譯，請特別小心 iOS 16 的 API 可用性和 Swift concurrency 警告。
2. `git push` 到 main 觸發 CI，用 `gh run watch` 等結果；失敗時 `gh run view --log-failed` 讀編譯錯誤，或下載 `xcodebuild-log` artifact。
3. 在 `PROGRESS.md` 更新任務狀態。決策、任務順序、CI 上限與基線期間的限制都以它為準；決策改變時改「目前決策」，舊決策留在「歷史」並註明被哪個任務取代。
4. `gh run download -n SleepWatch-ipa -D out`，再用 Sideloadly 安裝 `out\SleepWatch.ipa`。

## 任務來源
自主開發循環只從兩處取任務，先後如下：
1. `PROGRESS.md` 未勾選的任務（「想法（未排程）」不算）。
2. `docs/product/proposals/` 中 `status: approved` 且 `mode: auto` 的提案，依 priority。照 `.claude/skills/build-proposal/SKILL.md` 做，但計畫寫進提案檔即可，不必等同意。實作中發現要碰到 plan 的範圍，就停下並把 mode 改成 plan。

- 兩處都沒有可做的就停下，回報在等什麼。
- 循環自己想到的點子寫成 proposed 提案，不直接做，也不直接加進 `PROGRESS.md`。
- 市調與批判（`/market-scan`、`/product-critique`）只在使用者要求時執行。
- 提案的狀態、上限與凍結期規則見 `docs/product/README.md`。
- `docs/product/` 可能有等 `/triage` 的未提交檔案，commit 時只加自己改的檔案。

## 架構
資料流：`SleepMonitor`（錄音 + 分類 + 體動）→ 事件與體動寫進 `SleepSession` → 每 60 秒快照、停止時 `SessionStore.save` 存成 JSON → `Views` 讀取顯示。

- `App/SleepWatchApp.swift`：`@main`，建立 `SessionStore` 與 `SleepMonitor`，連同 `AppLog.shared` 以 `environmentObject` 注入 `RootView`。`App/BuildInfo.swift` 由 CI 覆寫。
- `Audio/SleepMonitor.swift`（`@MainActor`）：`AVAudioEngine` 麥克風 tap → `SNAudioStreamAnalyzer`（`.version1`，視窗 1.5s / overlap 0.5）。看每個 `TrackedSound` 類別自己的信心（不限 top-3），≥ 該類門檻（`AppSettings`，設定頁可調）才算事件；同 label 持續偵測就延長，超過 `eventGap`（打鼾 30s、其他 4s）關閉，`hits` 記聲數。事件開始時存 10 秒 AAC `.m4a`（含觸發前 3 秒 pre-roll；一次一段，每晚 80 段、同類 30 分鐘 5 段、同類間隔 ≥ 3 分鐘）。
  - 復原：監聽 interruption / routeChange / `AVAudioEngineConfigurationChange` / mediaServicesWereReset，重建 pipeline；60 秒看門狗檢查 buffer 是否還在流動並快照 session；每 10 分鐘寫心跳 log。
  - 背景運作靠 `.playAndRecord` + `UIBackgroundModes: [audio, processing]`，監測期間不停用自動鎖定（基線每晚鎖屏；螢幕亮著 > 20% 的夜晚無效，見 `SnoreMetrics`）。`processing` 是鎖屏後分類恢復正常時一起加的，因果未證實，保留它。
- `Audio/TapProcessor.swift`：tap 端狀態（analyzer、frame 位置、片段檔），全部限定在自己的序列 queue，`@unchecked Sendable`。tap block 在 nonisolated static func 建立，避免被推斷成 MainActor。
- `Audio/ClipPlayer.swift`：播放片段前先做峰值正規化（片段通常非常小聲）。
- `Motion/MotionRecorder.swift`：`CMMotionManager` 加速度 10 Hz，每 30 秒輸出 `MotionEpoch`（activity / peak / moves，單位 milli-g）。
- `Models/Models.swift`：`SoundEvent`、`SleepSession`（新欄位一律 optional 以相容舊 JSON）、`MotionEpoch`、`TrackedSound`（類別、中文名、預設門檻）、`AppSettings`（UserDefaults key）。
- `Models/SessionStore.swift`：`Documents/sessions.json`（iso8601）+ `Documents/clips/`。啟動時復原未結束的 session（標記 `interrupted`）、清理過期與孤兒片段；JSON 解析失敗會先備份原檔。
- `Models/Export.swift`：JSON / CSV 匯出。
- `Logging/AppLog.swift`：見上方 Log 說明。
- `Alarm/SmartAlarm.swift`：`AlarmPlan`、`SmartAlarm.decide`（窗口內體動觸發、最晚時間保底，純函式）、`AlarmNotifier`（備援通知：最晚時間起每分鐘一則、共 10 則，29 秒鈴聲）。`Alarm/AlarmPlayer.swift`：程式合成鈴聲、漸強循環播放；被系統鬧鐘或來電中斷後由 `SleepMonitor` 重新響。`Alarm/SystemAlarm.swift`：AlarmKit 包裝（iOS 26，實驗開關），開啟時最晚時間由系統鬧鐘響、錄音照常，`SleepMonitor` 定期看它的狀態；iOS 26 以下全部編譯成「不支援」。
- `Analysis/SleepStager.swift`：體動三態（清醒／有動作／安靜，純函式），入睡要之後 10 分鐘不是清醒且動作 ≤ 10。不提供睡眠效率與中途醒來。
- `Analysis/SnoreMetrics.swift`：打鼾主要指標「每小時超標視窗數」、有效夜判定、同晚合併（中午 12 點為界），純函式。資料來自 `SleepSession.snoreBlocks`（每 10 分鐘的視窗數 + 打鼾信心直方圖 + 音量），門檻改了可重算。
- 每晚的條件：`SleepSession.conditions`（自動：`Detector.version`、門檻、iOS、麥克風、build）與 `notes`（使用者：位置、有無他人、很累／晚睡、備註、起床評分）。改到偵測結果的程式要把 `Detector.version` 加 1。
- 實驗功能（設定頁，`AppSettings.experiment*`）：不穩定或耗電的功能預設關，測試時再開。
- `Views/Views.swift`：`RootView`（監測 / 紀錄 / Log / 設定）、`MonitorView`、`HistoryView`、`SessionDetailView`、`LogView`；圖表用 Swift Charts。`Views/TrendsView.swift`：最近 14 晚趨勢。`Views/SettingsView.swift`：門檻、片段保存天數、實驗功能、版本。

## 原則
- 所有分析都在裝置上完成，不上傳任何資料。
- 不保留整晚錄音，只保留事件片段。
