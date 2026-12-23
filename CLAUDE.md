# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

個人自用的 iOS 睡眠監測 App，目標裝置是 iPhone 13，最低支援 iOS 16。UI 文字使用繁體中文。

## 開發環境的限制（重要）
- 開發機是 **Windows**，沒有 Xcode，本機**不能**編譯 iOS，也沒有測試或 lint 指令。
- 編譯在 **GitHub Actions macOS runner**（`.github/workflows/build-ios.yml`，`macos-15`）上跑，產出未簽名的 IPA。
- 安裝：在 Windows 上用 Sideloadly + Apple ID 簽名裝進 iPhone（免費帳號每 7 天要重簽一次）。完整環境設定見 `README.md`。
- 沒有 Xcode console，除錯靠 App 內的 Log 分頁。新功能要把重要狀態寫進 log（`SleepMonitor.append(_:)`，記憶體內最多 300 行，不會寫入檔案）。
- Xcode 專案由 **XcodeGen** 從 `project.yml` 產生。不要提交 `.xcodeproj`（已在 `.gitignore`）；`sources: [SleepWatch]` 會遞迴納入該資料夾下所有 `.swift`，新增檔案不需改設定。Info.plist 的設定（權限文字、`UIBackgroundModes: [audio]` 等）改在 `project.yml`。

## 修改流程
1. 改 Swift 程式碼。本機無法編譯，請特別小心 iOS 16 的 API 可用性和 Swift concurrency 警告。
2. `git push` 到 main 觸發 CI（目前資料夾尚未 `git init`，首次設定見 README）。
3. `gh run watch`；失敗時 `gh run view --log-failed` 讀編譯錯誤，或下載 `xcodebuild-log` artifact。
4. `gh run download -n SleepWatch-ipa -D out`，再用 Sideloadly 安裝 `out\SleepWatch.ipa`。

## 架構
資料流：`SleepMonitor`（錄音 + 分類）→ 事件寫進 `SleepSession` → 停止時 `SessionStore.save` 存成 JSON → `Views` 讀取顯示。

- `App/SleepWatchApp.swift`：`@main`，建立 `SessionStore` 與 `SleepMonitor` 並以 `environmentObject` 注入 `RootView`。
- `Audio/SleepMonitor.swift`（`@MainActor`）：`AVAudioEngine` 麥克風 tap → `SNAudioStreamAnalyzer`（內建 `.version1` classifier，視窗 1.5s / overlap 0.5）。`handle(label:confidence:)` 只取 top-1 分類，且須在 `TrackedSound` 內、信心 ≥ `threshold`（0.6）才算事件；同一 label 持續偵測就延長事件，超過 `eventGap`（4s）沒再出現就關閉。事件開始時存 10 秒 `.caf` 片段（一次只錄一段）。
  - 執行緒：tap 與 `clipFile`/`clipEndsAt` 只在 `analysisQueue` 存取（`nonisolated(unsafe)`），結果以 `Task { @MainActor }` 回主執行緒。
  - 背景運作靠 `.playAndRecord` + `UIBackgroundModes: audio`，並在監測期間關閉 idle timer。
- `Models/Models.swift`：`SoundEvent`、`SleepSession`、`TrackedSound`（要偵測的類別與中文名稱，新增偵測類別從這裡加）。
- `Models/SessionStore.swift`：`Documents/sessions.json`（iso8601 日期）+ `Documents/clips/*.caf`；刪除 session 時一併刪除片段。
- `Views/Views.swift`：`RootView`（監測 / 紀錄 / Log 三個分頁）、`MonitorView`、`HistoryView`、`SessionDetailView`、`LogView`；時間軸用 Swift Charts。

## ⚠️ 目前專案裡有一組殘留的舊檔案（會造成編譯失敗）
`SleepWatch/` 根目錄下還有第一版的扁平結構：`SleepWatchApp.swift`、`ContentView.swift`、`Models.swift`、`SessionDetailView.swift`、`SleepRecorder.swift`。它們與 `App/`、`Models/`、`Views/`、`Audio/` 的新結構**重複宣告**（兩個 `@main`、`SoundEvent`/`SleepSession`/`SessionStore`/`SessionDetailView` 重複定義），XcodeGen 會全部納入而導致 redeclaration 錯誤。以新結構為準，舊檔案應刪除（`SleepRecorder` 已由 `SleepMonitor` 取代）；動手前先跟使用者確認。

另外 `.github/workflows/build.yml` 與 `build-ios.yml` 內容幾乎相同，push 時會各跑一次、都上傳 `SleepWatch-ipa`；`build-ios.yml` 是正式版（有 `tee` log 與失敗時上傳 `xcodebuild-log`），`build.yml` 可刪。

## 路線圖
- [x] 第 1 週：整晚錄音 + SoundAnalysis 鼾聲偵測 + 時間軸
- [ ] 第 2 週：Core Motion 體動紀錄（手機放床墊上），睡眠圖
- [ ] 第 3 週：寫入 HealthKit 的 Sleep Analysis、智慧鬧鐘
- [ ] 之後：自訓 Core ML 分類器、呼吸分析、本地 LLM 摘要

## 原則
- 所有分析都在裝置上完成，不上傳任何資料。
- 不保留整晚錄音，只保留事件片段。
