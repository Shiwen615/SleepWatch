# 調研：競品、證據、技術限制與個人實驗

調研日期 2026-12-29，對應 CI run #15 的程式碼。本文只整理依據與選項，不做決定，也不新增待辦。

標籤：**[廠商]** 廠商宣稱或廠商資助、**[獨立]** 獨立研究、**[官方]** 平台或資料集官方文件、**[社群]** 使用者或開發者回報、**[實測]** 本專案紀錄、**[推論]** 我的推論。
「摘要」表示只讀到論文摘要。價格是查閱日的頁面標示，實際以 App 內為準。

## 1. 結論

1. 打鼾偵測是 iPhone 單機最站得住腳的功能，但證據來自別的模型，且多以人工聽錄音為標準；本專案的鼾聲錄得很小聲，能否適用未知。
2. 「久未動作 = 深眠」沒有足夠證據支持：同樣把手機放床墊上的 Pillow，在對照測試中把 59% 的時間判成深眠，PSG 只有 10.8%。
3. 總睡眠只能粗估：「躺著不動的清醒」容易被算成睡著，但各手機研究的偏差方向並不一致。
4. 打鼾逐夜變異很大，單晚數字不可靠，至少看 4 晚；比較做法是否有效，多數情況要 20 晚以上 [推論]。
5. 目前 4 晚的偵測規則每晚都不同，不能互比，也不能當基線。
6. 鎖屏後的背景分類目前能用，但沒有官方保證；升級 iOS 27 前應視為有風險。
7. 「HealthKit 要等付費帳號」與 Apple 官方表不符，真正的障礙較可能是未簽名 IPA 加 Sideloadly 的流程（未驗證）。
8. 沒有找到「手機體動鬧鐘能改善起床感受」的對照試驗；目前的體動觸發只能視為未驗證的功能。

## 2. 競品比較表

κ 是扣除巧合後與 PSG（睡眠多項生理檢查）的一致程度，1 為完全一致，0 等同亂猜。
Lee 2023 的部分作者持有 Asleep 公司股票，該公司產品在此研究中排名第一；下文引用時標 [獨立*]。

| 產品 | 感測／核心功能 | 準確度證據 | 隱私 | 收費 | 常見抱怨 |
|---|---|---|---|---|---|
| **SnoreLab**（手機） | 麥克風；Snore Score、錄音、療法與因子對照 [SnoreLab App Store](https://apps.apple.com/us/app/snorelab-record-your-snoring/id529443604) | [獨立] n=19，對照居家 polygraphy：只有「整晚 >50% 打鼾」門檻達 94.7% 準確（19 人中僅約 2 人符合），>25% 門檻為 63.2% [Klaus 2021](https://pmc.ncbi.nlm.nih.gov/articles/PMC8304057/) | 本機處理，備份或同意研究才上傳音訊 [SnoreLab 隱私](https://www.snorelab.com/snorelab-app-privacy-policy) | 美國年費 $17.99–59.99 [SnoreLab App Store](https://apps.apple.com/us/app/snorelab-record-your-snoring/id529443604) | 錄到旁人鼾聲、整晚沒錄到 [SnoreLab 評論](https://itunes.apple.com/us/rss/customerreviews/id=529443604/sortBy=mostRecent/json) |
| **Sleep Cycle**（手機） | 麥克風或加速度計；智慧鬧鐘、鼾聲、階段 [Sleep Cycle App Store](https://apps.apple.com/us/app/sleep-cycle-sleep-tracker/id320606217) | [獨立] 12 晚對照 PSG：睡醒一致率 65.9%（κ=0.13），總睡眠低估約 104 分（舊版 App）[Ameen 2019](https://pmc.ncbi.nlm.nih.gov/articles/PMC6806072/) | 預設存本機，選用備份會上雲 [Sleep Cycle 隱私](https://sleepcycle.com/privacy-policy) | 美國內購 $2.99–57.99 [Sleep Cycle App Store](https://apps.apple.com/us/app/sleep-cycle-sleep-tracker/id320606217) | 更新後鬧鐘沒響 [Sleep Cycle 評論](https://itunes.apple.com/us/rss/customerreviews/page=2/id=320606217/sortby=mostrecent/json) |
| **Pillow**（手機／Watch） | 手機放床墊用加速度計，或用 Watch；智慧鬧鐘、錄音 [Pillow App Store](https://apps.apple.com/us/app/pillow-sleep-tracker/id878691772) | [獨立*] n=74 對照 PSG：四期 κ=0.07[Lee 2023](https://pmc.ncbi.nlm.nih.gov/articles/PMC10654909/) | 裝置上處理，音訊只到個人 iCloud [Pillow 隱私](https://pillow.app/pillow-privacy-policy-en) | 台灣年費 $1,190 [Pillow 台灣價格](https://apps.apple.com/tw/app/pillow-sleep-tracker/id878691772) | 付費牆、起床後不再記錄 [Pillow 評論](https://itunes.apple.com/us/rss/customerreviews/page=1/id=878691772/sortby=mostrecent/json) |
| **Sleep as Android**（手機） | 床墊加速度計或超音波聲納 [SaA 感測](https://sleep.urbandroid.org/docs/sleep/sensors.html)；鼾聲、說話、咳嗽標記可手動修正 [SaA 錄音](https://sleep.urbandroid.org/docs/sleep_noise/sleep_noise_recording.html) | 查不到 | 雲端備份不含錄音 [SaA 隱私](https://sleep.urbandroid.org/privacy-policy/) | 訂閱或買斷，金額查不到 [SaA 方案](https://sleep.urbandroid.org/docs/getting_started/plan.html) | 查不到 |
| **Apple Watch**（穿戴） | 加速度計判四期；呼吸中止通知 | [廠商] 四期 κ 中位數 0.68 [Apple 分期白皮書](https://www.apple.com/kr/health/pdf/Estimating_Sleep_Stages_from_Apple_Watch_Oct_2025.pdf)；[廠商，Oura 資助] κ=0.60 [Robbins 2024](https://pmc.ncbi.nlm.nih.gov/articles/PMC11511193/)；[獨立*] κ=0.30 [Lee 2023](https://pmc.ncbi.nlm.nih.gov/articles/PMC10654909/)。呼吸中止通知 [廠商] 敏感度 66.3%、特異度 98.5% [Apple 呼吸中止白皮書](https://apple.com/health/pdf/sleep-apnea/Sleep_Apnea_Notifications_on_Apple_Watch_September_2024.pdf) | 裝置加密，iCloud 可選 [Apple 健康隱私](https://www.apple.com/legal/privacy/data/en/health-app/) | SE 3 台灣 NT$7,900 起 [Apple Watch SE](https://www.apple.com/tw/shop/buy-watch/apple-watch-se) | 充電安排、莫名的清醒時段 [Cult of Mac](https://www.cultofmac.com/how-to/apple-watch-sleep-score-stop-tracking) |
| **Oura**（穿戴） | 心率、HRV、體動、體溫 | [廠商] n=35，κ=0.65 [Robbins 2024](https://pmc.ncbi.nlm.nih.gov/articles/PMC11511193/)；[獨立*] n=53，κ=0.35 [Lee 2023](https://pmc.ncbi.nlm.nih.gov/articles/PMC10654909/) | 可能在全球伺服器處理 [Oura 隱私](https://ouraring.com/privacy-policy) | 美國 $399 起 [Oura 售價](https://techcrunch.com/2026/05/28/oura-unveils-its-ring-5-with-a-thinner-lighter-design-starting-at-399/)，會員 $5.99/月 [Oura 會員](https://support.ouraring.com/hc/en-us/articles/4409086524819) | 睡眠資料不準、電池衰退 [Oura 評論](https://www.trustpilot.com/review/ouraring.com?page=5) |
| **Withings Sleep Analyzer**（床墊） | 床墊下氣囊加麥克風；呼吸中止偵測 | [廠商] AHI≥15 敏感度 88.0%、特異度 88.6% [Withings 呼吸中止](https://pmc.ncbi.nlm.nih.gov/articles/PMC8314651/)；[獨立] 清醒特異度 37%，總睡眠高估 48 分（兩位作者曾獲 Withings 補助）[Withings 睡醒](https://pmc.ncbi.nlm.nih.gov/articles/PMC12592840/) | 查不到（政策頁無法讀取） | 待確認（官網擋讀取） | 賴床被算成睡著 [Withings 評測](https://www.t3.com/us/reviews/withings-sleep-analyzer) |
| **Nest Hub 2**（非接觸） | 雷達加麥克風；用呼吸節律分辨是誰的聲音 [Nest Hub 技術說明](https://research.google/blog/enhanced-sleep-sensing-in-nest-hub/) | [廠商] 睡眠抓到 96%、清醒 55% [Nest Hub 論文頁](https://research.google/pubs/pub50198/)；[獨立*] 四期 κ=0.06 [Lee 2023](https://pmc.ncbi.nlm.nih.gov/articles/PMC10654909/) | 音訊只在裝置上處理 [Nest Hub 說明](https://support.google.com/googlenest/answer/10357290) | 睡眠功能目前以預覽免費 [Nest Hub 說明](https://support.google.com/googlenest/answer/10357290) | 查不到 |
| **Eight Sleep**（床墊） | 床罩感測心率、呼吸、震動測鼾 [Eight Sleep](https://www.eightsleep.com/) | [廠商] 自稱分期 78% [Eight Sleep 演算法](https://www.eightsleep.com/ca/blog/eight-sleeps-new-deep-learning-sleep-algorithm/)；獨立驗證查不到 | 主要在美國處理 [Eight Sleep 隱私](https://www.eightsleep.com/privacy-policy/) | 待確認（只有二手來源） | 更新使部分舊機失效 [Eight Sleep 更新事件](https://techcrunch.com/?p=3193637) |
| **snore-log**（開源，iOS，MIT） | 內建 SoundAnalysis；夜間錄音，早上才分析 [snore-log](https://github.com/Youkou970701/snore-log) | 無對照 PSG 的證據 | 分析後刪除錄音 [snore-log](https://github.com/Youkou970701/snore-log) | 免費 | — |
| **SnoreDetector**（開源，iOS，無授權檔） | 自訓 Create ML 模型，強制 CPU [SnoreDetector](https://github.com/birds0416/SnoreDetector/blob/HEAD/SnoreDetector/SnoreDetectionEngine.swift) | 同上 | 查不到 | 免費 | — |
| **DeltaSleep**（開源，Android／iOS，MIT） | 麥克風判三態與鼾聲 [DeltaSleep](https://github.com/ntufar/DeltaSleep) | 同上 | Android 版沒有網路權限 [DeltaSleep](https://github.com/ntufar/DeltaSleep) | 免費 | — |

- App Store 上已有同名產品「SleepWatch」（Bodymatter）。它的打鼾敏感度 86.3% 是播放模擬音檔測得，不是真人整晚 [廠商] [Brown 2025](https://pmc.ncbi.nlm.nih.gov/articles/PMC11970566/)。
- 使用者的抱怨集中在沒錄到、鬧鐘沒響、更新後壞掉、付費牆；這些是個別評論，不代表比例。

## 3. iPhone 單機能與不能可靠量測的項目

| 項目 | 判斷 | 依據 |
|---|---|---|
| 有沒有打鼾、趨勢 | **大致可以**，需固定手機、位置與設定 | [廠商] 55 人在家、iPhone 距離 1 公尺、自訓模型：敏感度 89.8%、特異度 91.3%，標準答案是人工聽同一份錄音 [Hong 2025](https://pmc.ncbi.nlm.nih.gov/articles/PMC11970270/)；[獨立] 一人 30 晚三支手機，總打鼾時間相近，但 Snore Score 不同 [Figueras-Alvarez 2020](https://pmc.ncbi.nlm.nih.gov/articles/PMC8034225/) |
| 小聲的打鼾 | **不確定** | [獨立] 接近背景音的鼾聲可能漏掉 [Chiang 2022](https://pmc.ncbi.nlm.nih.gov/articles/PMC8857100/)；[實測] 片段峰值 -54～-67 dBFS（PROGRESS.md T0.13、T0.15） |
| 打鼾的絕對分鐘數 | **不可靠** | [獨立] SnoreLab 平均高估 11.7 個百分點 [Klaus 2021](https://pmc.ncbi.nlm.nih.gov/articles/PMC8304057/) |
| 誰在打鼾 | **不能**（單一麥克風） | Nest Hub 要靠雷達比對呼吸 [Nest Hub 技術說明](https://research.google/blog/enhanced-sleep-sensing-in-nest-hub/)；[推論] 有床伴時結果不可用 |
| 明顯體動、離床 | **可以** | [實測] 靜止約 1.0 mg，翻身時動作數明顯（PROGRESS.md「實測紀錄」第一晚） |
| 總睡眠時間 | **只能粗估，偏差方向因方法而異** | [獨立] 手機放床上：睡眠敏感度 89.9%、清醒特異度 50%（15 分鐘一段），睡眠效率與 PSG 的相關 r=−0.127 [Bhat 2015](https://pmc.ncbi.nlm.nih.gov/articles/PMC4481053/)；腕動計清醒特異度 33% [Marino 2013](https://pmc.ncbi.nlm.nih.gov/articles/PMC3792393/) |
| 入睡時間、中途醒來 | **不可靠** | [獨立] 手機放床墊枕頭旁的兒童研究，入睡時間與 PSG 無相關（摘要）[Patel 2017](https://europepmc.org/article/MED/27771844) |
| 深眠／淺眠 | **不能** | [獨立*] Pillow κ=0.07 [Lee 2023](https://pmc.ncbi.nlm.nih.gov/articles/PMC10654909/)；[獨立，藥廠資助] 純腕部加速度模型的 N3 F1 只有 20.5% [Sundararajan 2021](https://pmc.ncbi.nlm.nih.gov/articles/PMC7794504/) |
| 呼吸中止、AHI、血氧 | **不能宣稱** | [獨立] Snore Score 與 AHI 無顯著相關 [Snore Score 與 AHI](https://mdpi.com/2076-3417/14/12/5063)。專用模型表現較好，但不能取代 PSG [Kim 2022](https://pmc.ncbi.nlm.nih.gov/articles/PMC9119483/) |

第二晚的深眠占總睡眠的 68%（PROGRESS.md「實測紀錄」第二晚），而一組健康成人的 N3 中位數約 26% [Montini 2024](https://pmc.ncbi.nlm.nih.gov/articles/PMC11381566/)（與上述 Pillow 研究的族群不同）。幾乎可確定是高估 [推論]。

## 4. 技術限制與對現有程式碼的影響

**背景與系統**

| 限制 | 對程式碼的影響 |
|---|---|
| 內建分類器鎖屏後可能失敗。Apple 論壇有多人回報，成因與解法都沒有官方說明；一人說開啟背景處理後解決，之後另一人回報仍失敗 [論壇 765376](https://developer.apple.com/forums/thread/765376)。snore-log 在 iOS 27.0.1 一晚失敗 692 次 [社群] [snore-log 紀錄](https://github.com/Youkou970701/snore-log/blob/HEAD/docs/codex-handoff-03a-deferred-analysis.md) | 本專案在 iOS 26.5.2 為失敗 0 次（PROGRESS.md「實測紀錄」第一晚）。`processing` 的官方用途是排程任務 [背景模式](https://developer.apple.com/documentation/xcode/configuring-background-execution-modes)，與修復的因果未證實：[project.yml:27-29](../project.yml#L27-L29) |
| iOS 27 限制背景使用 Neural Engine，該段說明以支援 Apple Intelligence 的裝置為題 [官方] [iOS 27 發行說明](https://developer.apple.com/documentation/ios-ipados-release-notes/ios-ipados-27-release-notes) | 是否影響 iPhone 13 待確認。內建分類器在 [SleepMonitor.swift:290](../SleepWatch/Audio/SleepMonitor.swift#L290) 建立，沒找到可指定 CPU 的公開 API |
| 自訓 Core ML 模型可用 `.cpuOnly`，官方說明適用於可能在背景執行的 App [MLComputeUnits](https://developer.apple.com/documentation/coreml/mlcomputeunits) | 若改用自訓模型，替換點同上；`TrackedSound`（[Models.swift:56-57](../SleepWatch/Models/Models.swift#L56-L57)）要對應新類別 |
| 背景重新啟用錄音沒有保證：Apple DTS 說 session 只應在前景啟用 [論壇 826462](https://developer.apple.com/forums/thread/826462)；`!pri` 代表音訊正被其他 App 使用 [insufficientPriority](https://developer.apple.com/documentation/coreaudiotypes/avaudiosession/errorcode/insufficientpriority) | 重試機制有必要但不保證成功：[SleepMonitor.swift:410-445](../SleepWatch/Audio/SleepMonitor.swift#L410-L445) |
| 中斷開始後不保證收到結束通知 [官方，舊版指南] [音訊中斷指南](https://developer.apple.com/library/archive/documentation/Audio/Conceptual/AudioSessionProgrammingGuide/HandlingAudioInterruptions/HandlingAudioInterruptions.html) | 看門狗有必要：[SleepMonitor.swift:568-587](../SleepWatch/Audio/SleepMonitor.swift#L568-L587) |
| iPhone 18 Pro、iOS 27.2.1 有一例約 2 小時後 buffer 全為 0 且沒有通知 [社群，單一案例] [論壇 859006](https://developer.apple.com/forums/thread/859006)；iPhone 13 是否會發生未知 | 看門狗檢查 buffer 數、engine 狀態與分類數，不會因此重啟；事後可從心跳的音量看出，峰值在 [TapProcessor.swift:80-96](../SleepWatch/Audio/TapProcessor.swift#L80-L96) 算好 |

**收音**

- `.measurement` 會把系統訊號處理降到最低，官方沒有說會降低輸入增益，但明說播放音量會較低，而鬧鐘鈴聲走同一個 session [measurement 模式](https://developer.apple.com/documentation/avfaudio/avaudiosession/mode-swift.struct/measurement)。設定在 [SleepMonitor.swift:261](../SleepWatch/Audio/SleepMonitor.swift#L261)。
- 硬體輸入增益不是每台裝置都能調 [isInputGainSettable](https://developer.apple.com/documentation/avfaudio/avaudiosession/isinputgainsettable)；iPhone 13 能不能調查不到，目前程式碼也沒有記錄。
- +20 dB 對照（[TapProcessor.swift:13](../SleepWatch/Audio/TapProcessor.swift#L13)）同時放大訊號與噪音，不會改善訊噪比 [推論]。
- 改變視窗長度可能影響信心值，門檻要重新確認 [官方] [WWDC21 10036](https://developer.apple.com/videos/play/wwdc2021/10036/)；視窗設定在 [SleepMonitor.swift:291-292](../SleepWatch/Audio/SleepMonitor.swift#L291-L292)。

**分期、指標與資料欄位**（以下由讀程式碼與 PROGRESS.md 得到）

- 深眠規則是前後各 5 分鐘 0 動作，且活動量接近整晚基準：[SleepStager.swift:123-126](../SleepWatch/Analysis/SleepStager.swift#L123-L126)。第二晚有 68% 的睡眠符合，表示條件太鬆，可能是手機測不到小動作 [推論]。
- 4 晚的偵測規則都不同：門檻依序為 0.5、0.5、0.35、0.40，第二晚起不再限 top-3，第四晚起改為 30 秒合併（PROGRESS.md T0.8、T0.13 與「實測紀錄」）。
- 「打鼾 X 分」不是實際打鼾時間：30 秒內的空檔會算進去（[Models.swift:80](../SleepWatch/Models/Models.swift#L80)），只有單一視窗觸發的事件卻是 0 秒（[SleepMonitor.swift:661](../SleepWatch/Audio/SleepMonitor.swift#L661)），兩者都由 [Models.swift:48-51](../SleepWatch/Models/Models.swift#L48-L51) 加總。
- 趨勢圖用每晚總聲數，沒有除以監測時數：[TrendsView.swift:23-24](../SleepWatch/Views/TrendsView.swift#L23-L24)。
- `SleepSession`（[Models.swift:29-44](../SleepWatch/Models/Models.swift#L29-L44)）沒有存門檻、App 版本、手機位置或當晚條件，事後分不出是人變了還是工具變了。
- CSV 沒有匯出聲數（`hits`）與鬧鐘欄位：[Export.swift:44-46](../SleepWatch/Models/Export.swift#L44-L46)；JSON 有。

**簽名與鬧鐘**

- Apple 官方表中，免費帳號可用 HealthKit 與 Background Modes，不可用 Time Sensitive Notifications [官方] [能力支援表](https://developer.apple.com/help/account/reference/supported-capabilities-ios/)。這與 PROGRESS.md「階段 0 決策」中 HealthKit 要等付費帳號的前提矛盾。
- CI 關閉簽名（[build-ios.yml:48](../.github/workflows/build-ios.yml#L48)），IPA 不含 entitlement [推論]；Sideloadly 的自訂 entitlement 標明只限付費開發者帳號 [廠商] [Sideloadly 更新紀錄](https://sideloadly.io/changelog)。兩者合用能否帶入 HealthKit 查不到。
- 目前的備援是一般本地通知（[SmartAlarm.swift:46-69](../SleepWatch/Alarm/SmartAlarm.swift#L46-L69)），不保證穿透靜音或專注 [推論]。
- AlarmKit（iOS 26 起）會蓋過靜音與專注 [AlarmKit](https://developer.apple.com/documentation/alarmkit/scheduling-an-alarm-with-alarmkit)；App 被強制關閉後仍會響 [Apple 員工回覆] [論壇 797158](https://developer.apple.com/forums/thread/797158)。有一例用免費帳號安裝可用 [社群] [論壇 848412](https://developer.apple.com/forums/thread/848412)。

**自訓模型的資料與工具**

- coremltools 支援 macOS 與 Linux [coremltools 安裝](https://apple.github.io/coremltools/docs-guides/source/installing-coremltools.html)，Windows 要經 WSL2 或 CI 轉換 [推論]。
- YAMNet 內含 Snoring 類別 [YAMNet 類別表](https://github.com/tensorflow/models/blob/master/research/audioset/yamnet/yamnet_class_map.csv)，每次輸入 0.96 秒 [YAMNet](https://github.com/tensorflow/models/blob/master/research/audioset/yamnet/README.md)，repo 為 Apache 授權。

| 資料集 | 內容 | 授權 |
|---|---|---|
| ESC-50 [ESC-50](https://github.com/karolpiczak/ESC-50) | 鼾聲、呼吸、咳嗽各 40 段×5 秒 | CC BY-NC |
| AudioSet [AudioSet Snoring](https://research.google.com/audioset/dataset/snoring.html) | 鼾聲 2,334 段；只給 YouTube ID 與時間 | 標註 CC BY 4.0，音檔權利另計 |
| FSD50K [FSD50K](https://huggingface.co/datasets/Fhrozen/FSD50k) | 沒有鼾聲，可當負類 | 整體 CC BY，各段不同（含 NC） |
| PSG-Audio [PSG-Audio](https://pmc.ncbi.nlm.nih.gov/articles/PMC8333307/) | 212 人 PSG 加環境麥克風 | 論文 CC BY 4.0，資料授權待確認 |
| Kaggle Snoring [Kaggle Snoring](https://www.kaggle.com/datasets/tareqkhanemu/snoring) | 鼾聲與非鼾聲各 500 段×1 秒 | Unknown |
| MPSSC [MPSSC](https://chatterlab.uchicago.edu/lab-publications/Schuller_et_al_2017_The_INTERSPEECH_2017_Computational_paralinguistics_challenge_Interspeech.pdf) | 828 個鼾聲、219 人 | 查不到 |

## 5. 對產品假設的支持與反對證據

專案文件沒有明列產品假設；下列是我從 PROGRESS.md 與功能設計整理出來的 [推論]。

| 假設 | 支持 | 反對 |
|---|---|---|
| 枕邊手機能偵測打鼾 | [Hong 2025](https://pmc.ncbi.nlm.nih.gov/articles/PMC11970270/) [廠商]、[Chiang 2022](https://pmc.ncbi.nlm.nih.gov/articles/PMC8857100/)（與醫師判讀 r=0.907） | Chiang 的 PPV 只有 65%±35%；都不是 Apple 內建分類器；本專案的鼾聲特別小聲 |
| 體動可判斷睡或醒 | 回顧：健康人的睡醒判斷多數不輸腕動計（摘要）[Fino & Mazzetti 2019](https://europepmc.org/article/MED/29687190) | 清醒特異度低 [Bhat 2015](https://pmc.ncbi.nlm.nih.gov/articles/PMC4481053/) [Marino 2013](https://pmc.ncbi.nlm.nih.gov/articles/PMC3792393/)；Sleep Cycle 兩種模式都不夠可靠（摘要）[Fino 2020](https://europepmc.org/article/MED/31674096) |
| 久未動作代表深眠 | 長時間不動與較深睡眠相關（摘要）[Middelkoop 1993](https://europepmc.org/article/MED/10607067) | [Lee 2023](https://pmc.ncbi.nlm.nih.gov/articles/PMC10654909/)、[Sundararajan 2021](https://pmc.ncbi.nlm.nih.gov/articles/PMC7794504/)；本專案的 68% |
| 淺眠時叫醒比較舒服 | 部分研究顯示喚醒階段有影響，但結果不一致 [Hilditch & McHill 2019](https://pmc.ncbi.nlm.nih.gov/articles/PMC6710480/) | 29 人實驗室試驗：由淺眠偵測啟動燈光的漸進鬧鐘，與傳統鬧鐘整體差異不大；但沒有直接比較喚醒時的睡眠階段 [廠商] [Campanella 2024](https://pmc.ncbi.nlm.nih.gov/articles/PMC10969141/) |
| 一晚的打鼾分數有意義 | — | 20 人 4 晚：單晚誤差大於介入的預期效果（摘要）[Cathcart 2010](https://europepmc.org/article/MED/20636738) |
| 記錄生活因子能找出原因 | 酒精：打鼾者在 BAC 0.8‰ 時打鼾量為 4.2 倍，不打鼾者無影響（摘要）[Riemann 2010](https://europepmc.org/article/MED/19949955)；非呼吸中止者側睡時減少（摘要）[Nakano 2003](https://europepmc.org/article/MED/12683476) | 鼻擴張器對打鼾指數無顯著改善（摘要）[鼻擴張器統合分析 2026](https://pmc.ncbi.nlm.nih.gov/articles/PMC12761343/)；觀察性比較易受混淆，宜再用隨機試驗驗證 [觀察性 N-of-1](https://pmc.ncbi.nlm.nih.gov/articles/PMC6087468/) |
| 能提示呼吸中止 | 專用聲音模型敏感度 0.88、特異度 0.81 [Kim 2022](https://pmc.ncbi.nlm.nih.gov/articles/PMC9119483/) | 打鼾量本身不行 [Klaus 2021](https://pmc.ncbi.nlm.nih.gov/articles/PMC8304057/) [Snore Score 與 AHI](https://mdpi.com/2076-3417/14/12/5063) |

這些打鼾研究多以打鼾者或病患為對象，效果量套用到單一使用者時可能偏大 [推論]。

## 6. 可考慮的方向（只列選項與依據）

| 主題 | 選項 | 依據與代價 |
|---|---|---|
| 睡眠圖 | (a) 維持三態「估計」；(b) 改成「清醒／安靜／有動作」；(c) 只顯示體動與打鼾時間軸 | (a) 不用改，但深眠沒有依據；(b)(c) 與證據一致，但看起來較陽春 |
| 打鼾指標 | (a) 每小時聲數；(b) 超過門檻的視窗占比；(c) 維持總聲數與分鐘數 | (a)(b) 不受睡眠長短影響，(b) 也不受合併規則影響；(c) 有第 4 節的問題 |
| 背景分類 | (a) 維持現況並留在 iOS 26；(b) CPU-only 自訓模型；(c) 早上回前景再補分析 | (b) 有 `.cpuOnly` 的官方說明，但要訓練與驗證；(c) 需暫存整晚錄音，與「不保留整晚錄音」有張力 |
| 小聲的打鼾 | (a) 降低門檻；(b) 正式加增益；(c) 改變手機位置；(d) 自訓模型 | 都要靠人工聽片段判斷；競品允許手動修正標記 [SaA 錄音](https://sleep.urbandroid.org/docs/sleep_noise/sleep_noise_recording.html) |
| 鬧鐘備援 | (a) 維持本地通知；(b) iOS 26 以上改用 AlarmKit 保底 | (b) 較能穿透靜音，但會不會中斷錄音查不到 |
| HealthKit | (a) 維持跳過；(b) 用 ad-hoc 簽名嵌入 entitlement 試裝 | (b) 不需付費帳號，能否成功查不到 |
| 個人實驗 | (a) 只看趨勢；(b) 固定設定先錄約 14 晚當基線；(c) 逐晚隨機配對 | (b) 的 14 晚是經驗值；(c) 晚數見下表 |

**N-of-1 晚數估算** [推論]：每晚打鼾量右偏、各晚獨立、逐晚隨機配對、雙尾 0.05、檢定力 80%。數字是**兩種條件合計**的晚數，由兩份獨立撰寫的模擬得出，結果相近。

| 個人逐夜變異係數（CV） | 偵測減少 50% | 偵測減少 30% |
|---|---|---|
| 0.25（一人 30 晚 SnoreLab [Figueras-Alvarez 2020](https://pmc.ncbi.nlm.nih.gov/articles/PMC8034225/)） | 12 | 22 |
| 0.45（20 名打鼾者約 0.42–0.49 [Cathcart 2010](https://europepmc.org/article/MED/20636738)） | 20 | 56 |
| 0.70（假設：測量較不穩或零值多） | 38 | 約 100–160 |

- 設計：平衡或隨機安排順序，並事先說明 washout 與自相關的處理 [CENT 2015](https://www.bmj.com/content/350/bmj.h1793)。鼻貼片、側睡可逐晚切換；需要數天才見效的做法要分段，晚數更多 [推論]。
- 統計：主要分析用配對差加隨機化檢定，可用純 Swift 寫；前提是真的有隨機安排 [單人隨機化檢定](https://pmc.ncbi.nlm.nih.gov/articles/PMC6955662/)。AR(1)、混合或貝氏模型適合匯出後用 Python 或 R [推論]。
- 「先 14 晚 A，再 14 晚 B」忽略自相關時，模擬的偽陽性率約 13–15%（逐夜相關 ρ=0.3，應為 5%）[推論]。
- 前提：結果要可解讀，需事先指定一個主要指標，且期間門檻、手機位置與偵測規則不變 [推論]。
- 主觀紀錄：Consensus Sleep Diary 非營利可用，但不得改動 [睡眠日誌使用條件](https://www.sleep.pitt.edu/research/measures-and-study-instruments)；另一個選項是自寫一題「昨晚睡得如何 0–10」。

## 7. 待確認事項

- `processing` 是否真的修好鎖屏分類；目前沒有移除後的對照資料。
- iOS 27 是否影響 iPhone 13 的內建分類器。
- 內建分類器對打鼾的準確度，以及 iPhone 13 的 `isInputGainSettable`：都查不到。
- Sideloadly 加免費帳號能否帶入 HealthKit。（AlarmKit 已有答案：經 Sideloadly 安裝可以取得權限並準時響；響鈴會中斷錄音，停止後恢復。見 `PROGRESS.md` T5.4，2027-01-01。）
- 使用者自己的打鼾 CV 與逐夜自相關：現有資料無法估計，文獻也查不到自相關。
- 整晚錄音的耗電數據：查不到公開實測，可用現有的電量心跳自行量測。
- PSG-Audio 與 MPSSC 的資料授權；Withings 現價與隱私政策。
- AHRQ N-of-1 指南的統計章節無法讀取，週期數建議未納入。
- 未調查：Whoop、Fitbit、ShutEye、SnoreClock 的產品面。

## 8. 來源清單

查閱日皆為 2026-12-29。「摘要」表示未讀全文。

**競品**

- SnoreLab：[SnoreLab App Store](https://apps.apple.com/us/app/snorelab-record-your-snoring/id529443604)（美國 App Store 頁）；[SnoreLab 隱私](https://www.snorelab.com/snorelab-app-privacy-policy)（隱私政策）；[SnoreLab 評論](https://itunes.apple.com/us/rss/customerreviews/id=529443604/sortBy=mostRecent/json)（App Store 評論 feed）
- Sleep Cycle：[Sleep Cycle App Store](https://apps.apple.com/us/app/sleep-cycle-sleep-tracker/id320606217)（美國 App Store 頁）；[Sleep Cycle 隱私](https://sleepcycle.com/privacy-policy)（隱私政策）；[Sleep Cycle 評論](https://itunes.apple.com/us/rss/customerreviews/page=2/id=320606217/sortby=mostrecent/json)（App Store 評論 feed）
- Pillow：[Pillow App Store](https://apps.apple.com/us/app/pillow-sleep-tracker/id878691772)（美國 App Store 頁）；[Pillow 台灣價格](https://apps.apple.com/tw/app/pillow-sleep-tracker/id878691772)（台灣 App Store 頁）；[Pillow 隱私](https://pillow.app/pillow-privacy-policy-en)（隱私政策）；[Pillow 評論](https://itunes.apple.com/us/rss/customerreviews/page=1/id=878691772/sortby=mostrecent/json)（App Store 評論 feed）
- Sleep as Android：[SaA 感測](https://sleep.urbandroid.org/docs/sleep/sensors.html)（Sleep as Android 感測器文件）；[SaA 錄音](https://sleep.urbandroid.org/docs/sleep_noise/sleep_noise_recording.html)（Sleep as Android 錄音文件）；[SaA 隱私](https://sleep.urbandroid.org/privacy-policy/)（Sleep as Android 隱私政策）；[SaA 方案](https://sleep.urbandroid.org/docs/getting_started/plan.html)（Sleep as Android 方案說明）
- Apple Watch：[Apple 分期白皮書](https://www.apple.com/kr/health/pdf/Estimating_Sleep_Stages_from_Apple_Watch_Oct_2025.pdf)（2025-10）；[Apple 呼吸中止白皮書](https://apple.com/health/pdf/sleep-apnea/Sleep_Apnea_Notifications_on_Apple_Watch_September_2024.pdf)（2024-09）；[Apple 健康隱私](https://www.apple.com/legal/privacy/data/en/health-app/)（健康 App 與隱私）；[Apple Watch SE](https://www.apple.com/tw/shop/buy-watch/apple-watch-se)（台灣購買頁）；[Cult of Mac](https://www.cultofmac.com/how-to/apple-watch-sleep-score-stop-tracking)（使用心得，2026-04）
- Oura：[Oura 隱私](https://ouraring.com/privacy-policy)（隱私政策）；[Oura 售價](https://techcrunch.com/2026/05/28/oura-unveils-its-ring-5-with-a-thinner-lighter-design-starting-at-399/)（TechCrunch，2026-05-28）；[Oura 會員](https://support.ouraring.com/hc/en-us/articles/4409086524819)（會員說明）；[Oura 評論](https://www.trustpilot.com/review/ouraring.com?page=5)（Trustpilot）
- Withings、Nest Hub：[Withings 評測](https://www.t3.com/us/reviews/withings-sleep-analyzer)（T3，2021）；[Nest Hub 技術說明](https://research.google/blog/enhanced-sleep-sensing-in-nest-hub/)（Google Research 部落格）；[Nest Hub 論文頁](https://research.google/pubs/pub50198/)（Google Research）；[Nest Hub 說明](https://support.google.com/googlenest/answer/10357290)（Google 支援頁）
- Eight Sleep：[Eight Sleep](https://www.eightsleep.com/)（官網）；[Eight Sleep 演算法](https://www.eightsleep.com/ca/blog/eight-sleeps-new-deep-learning-sleep-algorithm/)（官方部落格）；[Eight Sleep 隱私](https://www.eightsleep.com/privacy-policy/)（隱私政策）；[Eight Sleep 更新事件](https://techcrunch.com/?p=3193637)（TechCrunch，2026-12-01）
- 開源：[snore-log](https://github.com/Youkou970701/snore-log)（GitHub repo）；[SnoreDetector](https://github.com/birds0416/SnoreDetector/blob/HEAD/SnoreDetector/SnoreDetectionEngine.swift)（引擎原始碼）；[DeltaSleep](https://github.com/ntufar/DeltaSleep)（GitHub repo）

**論文**

- 打鼾偵測：[Klaus 2021](https://pmc.ncbi.nlm.nih.gov/articles/PMC8304057/)（SnoreLab 對照居家 polygraphy）；[Snore Score 與 AHI](https://mdpi.com/2076-3417/14/12/5063)（Appl Sci 2024，n=19，對照 PSG）；[Hong 2025](https://pmc.ncbi.nlm.nih.gov/articles/PMC11970270/)（iPhone 居家打鼾偵測；多名作者屬 Asleep）；[Chiang 2022](https://pmc.ncbi.nlm.nih.gov/articles/PMC8857100/)（Snore Clock，11 人 201 晚）；[Figueras-Alvarez 2020](https://pmc.ncbi.nlm.nih.gov/articles/PMC8034225/)（一人 30 晚、三支手機）；[Brown 2025](https://pmc.ncbi.nlm.nih.gov/articles/PMC11970566/)（Bodymatter SleepWatch 打鼾測試；作者為員工）
- 睡醒與分期：[Ameen 2019](https://pmc.ncbi.nlm.nih.gov/articles/PMC6806072/)（Sleep Cycle 等對照 PSG）；[Lee 2023](https://pmc.ncbi.nlm.nih.gov/articles/PMC10654909/)（11 款消費產品對照 PSG；部分作者持有 Asleep 股票）；[Robbins 2024](https://pmc.ncbi.nlm.nih.gov/articles/PMC11511193/)（Oura、Fitbit、Apple Watch 對照 PSG；Oura 資助）；[Withings 睡醒](https://pmc.ncbi.nlm.nih.gov/articles/PMC12592840/)（183 人；兩位作者曾獲 Withings 補助）；[Bhat 2015](https://pmc.ncbi.nlm.nih.gov/articles/PMC4481053/)（Sleep Time App 對照 PSG，n=20）；[Patel 2017](https://europepmc.org/article/MED/27771844)（Sleep Cycle，兒童 n=25；摘要）；[Fino 2020](https://europepmc.org/article/MED/31674096)（n=21，在家對照攜帶式 PSG；摘要）；[Fino & Mazzetti 2019](https://europepmc.org/article/MED/29687190)（回顧 11 篇；摘要）；[Marino 2013](https://pmc.ncbi.nlm.nih.gov/articles/PMC3792393/)（腕動計對照 PSG，n=77；摘要）；[Sundararajan 2021](https://pmc.ncbi.nlm.nih.gov/articles/PMC7794504/)（腕部加速度分期；Lilly 資助）；[Middelkoop 1993](https://europepmc.org/article/MED/10607067)（不動與睡眠深度，n=14；摘要）；[Montini 2024](https://pmc.ncbi.nlm.nih.gov/articles/PMC11381566/)（健康成人動作頻率與分期，n=50；摘要與全文節錄）
- 呼吸中止：[Withings 呼吸中止](https://pmc.ncbi.nlm.nih.gov/articles/PMC8314651/)（n=118；廠商贊助）；[Kim 2022](https://pmc.ncbi.nlm.nih.gov/articles/PMC9119483/)（打鼾聲偵測呼吸中止，統合分析 11 篇）
- 喚醒時機：[Campanella 2024](https://pmc.ncbi.nlm.nih.gov/articles/PMC10969141/)（漸進式鬧鐘，n=29；廠商資助）；[Hilditch & McHill 2019](https://pmc.ncbi.nlm.nih.gov/articles/PMC6710480/)（睡眠慣性回顧）
- 變異與影響因素：[Cathcart 2010](https://europepmc.org/article/MED/20636738)（20 名打鼾者 4 晚；摘要）；[Riemann 2010](https://europepmc.org/article/MED/19949955)（酒精與打鼾，n=20；摘要）；[Nakano 2003](https://europepmc.org/article/MED/12683476)（睡姿與打鼾，n=72；摘要）；[鼻擴張器統合分析 2026](https://pmc.ncbi.nlm.nih.gov/articles/PMC12761343/)（17 篇、496 人；摘要）
- 個人實驗：[CENT 2015](https://www.bmj.com/content/350/bmj.h1793)（N-of-1 報告指引；部分全文）；[單人隨機化檢定](https://pmc.ncbi.nlm.nih.gov/articles/PMC6955662/)（部分全文）；[觀察性 N-of-1](https://pmc.ncbi.nlm.nih.gov/articles/PMC6087468/)（部分全文）；[睡眠日誌使用條件](https://www.sleep.pitt.edu/research/measures-and-study-instruments)（匹茲堡大學）

**平台、工具、資料集**

- Apple 文件：[能力支援表](https://developer.apple.com/help/account/reference/supported-capabilities-ios/)（Apple Developer Help）；[背景模式](https://developer.apple.com/documentation/xcode/configuring-background-execution-modes)（Apple 文件）；[iOS 27 發行說明](https://developer.apple.com/documentation/ios-ipados-release-notes/ios-ipados-27-release-notes)（Apple 文件）；[MLComputeUnits](https://developer.apple.com/documentation/coreml/mlcomputeunits)（Apple 文件）；[insufficientPriority](https://developer.apple.com/documentation/coreaudiotypes/avaudiosession/errorcode/insufficientpriority)（Apple 文件）；[音訊中斷指南](https://developer.apple.com/library/archive/documentation/Audio/Conceptual/AudioSessionProgrammingGuide/HandlingAudioInterruptions/HandlingAudioInterruptions.html)（Apple 舊版文件）；[measurement 模式](https://developer.apple.com/documentation/avfaudio/avaudiosession/mode-swift.struct/measurement)（Apple 文件）；[isInputGainSettable](https://developer.apple.com/documentation/avfaudio/avaudiosession/isinputgainsettable)（Apple 文件）；[WWDC21 10036](https://developer.apple.com/videos/play/wwdc2021/10036/)（SoundAnalysis 內建分類器）；[AlarmKit](https://developer.apple.com/documentation/alarmkit/scheduling-an-alarm-with-alarmkit)（Apple 文件）
- Apple 論壇：[論壇 765376](https://developer.apple.com/forums/thread/765376)（鎖屏後分類失敗）；[論壇 826462](https://developer.apple.com/forums/thread/826462)（DTS 回覆背景錄音）；[論壇 859006](https://developer.apple.com/forums/thread/859006)（buffer 全為 0）；[論壇 797158](https://developer.apple.com/forums/thread/797158)（DTS 的 AlarmKit FAQ）；[論壇 848412](https://developer.apple.com/forums/thread/848412)（免費帳號使用 AlarmKit）
- 其他工具：[snore-log 紀錄](https://github.com/Youkou970701/snore-log/blob/HEAD/docs/codex-handoff-03a-deferred-analysis.md)（iOS 27.0.1 鎖屏失敗）；[Sideloadly 更新紀錄](https://sideloadly.io/changelog)（entitlement 限制）；[coremltools 安裝](https://apple.github.io/coremltools/docs-guides/source/installing-coremltools.html)（官方文件）；[YAMNet](https://github.com/tensorflow/models/blob/master/research/audioset/yamnet/README.md)（官方 README）；[YAMNet 類別表](https://github.com/tensorflow/models/blob/master/research/audioset/yamnet/yamnet_class_map.csv)（官方 CSV）
- 資料集：[ESC-50](https://github.com/karolpiczak/ESC-50)（GitHub）；[AudioSet Snoring](https://research.google.com/audioset/dataset/snoring.html)（官方類別頁）；[FSD50K](https://huggingface.co/datasets/Fhrozen/FSD50k)（Hugging Face 鏡像）；[PSG-Audio](https://pmc.ncbi.nlm.nih.gov/articles/PMC8333307/)（論文）；[Kaggle Snoring](https://www.kaggle.com/datasets/tareqkhanemu/snoring)（T. Khan）；[MPSSC](https://chatterlab.uchicago.edu/lab-publications/Schuller_et_al_2017_The_INTERSPEECH_2017_Computational_paralinguistics_challenge_Interspeech.pdf)（INTERSPEECH 2017 論文）
