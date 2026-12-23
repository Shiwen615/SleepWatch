# PROGRESS

自主迭代的任務清單。每個任務一個 commit，CI 綠燈後在這裡更新狀態。

## 已確認的決策（2026-12-23，階段 0）
- repo：`Shiwen615/SleepWatch`，**public**（無密鑰、無睡眠資料）。CI 上限：每天 20 次；同一錯誤連修 5 次未過就停。低風險小任務可累積 2–3 個 commit 再 push。
- 刪除根目錄舊檔與 `build.yml`。
- 先做 M0 穩定化，再做第 2 週（M1 體動、M2 睡眠圖）、第 3 週（M3 智慧鬧鐘 + 匯出）。
- HealthKit 跳過，等付費帳號；先做 JSON/CSV 匯出，資料結構預留。
- Log 寫入檔案（`Documents/logs/`，保留最近 3 晚）。
- 追蹤：snoring 0.5、cough 0.6、sneeze 0.6、speech 0.7、gasp 0.6；移除 breathing。看 top-3。片段 10 秒 AAC，每晚上限 80 段，同類 30 分鐘內最多 5 段。eventGap 4 秒。設定頁可調門檻（UserDefaults）。
- 片段 14 天後自動刪除（可在設定調整），事件紀錄永久保留。
- 手機放床墊上枕頭旁。加速度計 10 Hz，30 秒 epoch，三態啟發式（清醒/淺眠/深眠，標示「估計」）。
- 每個里程碑完成停一次請使用者實測，但不等待，直接做下一個里程碑；回報的問題插隊最優先。例外：M0 實測通過前只做 M1 程式碼。
- 自訓 Core ML、呼吸分析、本地 LLM 不在本次範圍。

## M0 穩定化（實機測試里程碑）
- [ ] **T0.1 清理與 CI**：刪除舊檔、`build.yml`；workflow 加 concurrency、在 CI 寫入 `BuildInfo`（commit SHA / run 編號）。
  - 驗收：CI 綠燈、產出 `SleepWatch-ipa`。
- [ ] **T0.2 Log 寫檔**：`AppLog` 單例，記憶體 300 行 + 依「晚」寫入 `Documents/logs/yyyy-MM-dd_HHmm.log`，保留最近 3 檔；Log 分頁可切換檔案、分享；開機記錄 build 資訊。
  - 驗收：CI 綠燈；App 重開後仍可看到上次的 log。
- [ ] **T0.3 音訊中斷/route change 自動復原**：監聽 interruption、routeChange、mediaServicesWereReset，中斷結束後重新啟動 engine 與 analyzer；每 10 分鐘寫一行心跳（緩衝數、最近分類）到 log。
  - 驗收：CI 綠燈；實測時來電/Siri 後 log 出現「已恢復監測」。
- [ ] **T0.4 定期快照與復原**：每 60 秒把進行中的 session 存檔（`end == nil`）；App 啟動時若發現未結束的 session，標記為「中斷」並以最後快照時間作結。
  - 驗收：CI 綠燈；監測中強制關 App 再開，紀錄頁看得到該晚（標示中斷）。
- [ ] **T0.5 分類與設定**：top-3 分類、各類別門檻、新類別清單、設定頁（門檻、片段保存天數、版本資訊）。
  - 驗收：CI 綠燈；設定頁可調並在下次開始監測時生效（log 會印出使用的門檻）。
- [ ] **T0.6 AAC 片段與上限**：片段改 `.m4a` AAC；每晚 80 段、同類 30 分鐘 5 段上限；舊 `.caf` 仍可播放。
  - 驗收：CI 綠燈；log 印出每段片段大小。
- [ ] **T0.7 片段自動清理**：啟動時刪除超過保存天數的片段（事件保留、clipFile 設為 nil）。
  - 驗收：CI 綠燈；log 印出清理數量。

## M1 體動紀錄（第 2 週，實機測試里程碑）
- [ ] **T1.1 MotionRecorder**：CMMotionManager 加速度 10 Hz，30 秒 epoch 計算活動量（向量幅度變化的平均/最大），存進 `SleepSession.motion`（optional，舊 JSON 相容）。
- [ ] **T1.2 顯示**：Session 詳細頁加活動量折線圖；監測頁顯示目前活動量。
  - 驗收：CI 綠燈；整晚測試後詳細頁有活動量圖，log 每 10 分鐘有 epoch 摘要。

## M2 睡眠圖與統計（第 2 週，實機測試里程碑）
- [ ] **T2.1 SleepStager**：以活動量 + 鼾聲做三態啟發式分期（純函式，方便日後調整）。
- [ ] **T2.2 睡眠圖 + 統計**：hypnogram（標示估計）、入睡/起床時間、睡眠效率、各狀態時數；紀錄列表顯示摘要。
- [ ] **T2.3 匯出**：JSON / CSV 透過分享按鈕匯出單晚或全部。

## M3 智慧鬧鐘（第 3 週，實機測試里程碑）
- [ ] **T3.1 鬧鐘設定**：起床時間 + 喚醒窗口（預設 30 分）。
- [ ] **T3.2 觸發邏輯**：窗口內偵測到淺眠/體動即響，到時間保底；監測中的音訊 session 播放鈴聲（漸強），並排本地通知備援。

## 已知問題 / 備註
- gh 不在 Git Bash PATH，目前用完整路徑 `"/c/Program Files/GitHub CLI/gh.exe"` 呼叫。
- `.claude/settings.json` 新增允許規則的修改被權限機制擋下，待使用者自行決定是否加入。

## 實測紀錄
（每個里程碑的 run 編號、測試結果寫在這裡）
