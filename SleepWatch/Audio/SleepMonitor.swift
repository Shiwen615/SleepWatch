import AVFoundation
import SoundAnalysis
import Foundation
import UIKit

/// 整晚錄音 + SoundAnalysis 即時分類。
/// 只在偵測到事件時存 10 秒音檔，不保留整晚錄音。
@MainActor
final class SleepMonitor: NSObject, ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var current: SleepSession?
    @Published private(set) var lastLabel: String = "—"
    @Published private(set) var lastConfidence: Double = 0
    /// 最近一個體動 epoch 的活動量（milli-g）
    @Published private(set) var lastActivity: Double?
    /// 智慧鬧鐘
    @Published private(set) var alarmPlan: AlarmPlan?
    @Published private(set) var alarmRinging = false
    private let alarmPlayer = AlarmPlayer()
    /// 鬧鐘響的時候錄音先停（響鈴後的視窗本來就不計入打鼾指標），改用 .playback 播放
    private var alarmParked = false
    private var alarmWindowLogged = false
    /// 最晚時間準時檢查一次（看門狗與體動 epoch 每 30–60 秒才檢查，App 鈴聲會晚最多 30 秒）
    private var alarmTargetTimer: Timer?
    /// 鈴聲被系統鬧鐘、來電中斷的次數（關閉時寫進 log）
    private var alarmInterruptions = 0
    /// 鈴聲被中斷、還沒收到中斷結束的時間。中斷中重試沒有用（系統鬧鐘或通話佔著），等結束通知；
    /// 系統不保證一定送結束通知，所以超過 5 分鐘看門狗就自己試
    private var alarmInterruptedSince: Date?
    private var alarmRetrying = false
    private var alarmRetryTask: UIBackgroundTaskIdentifier = .invalid
    /// 媒體音量（鬧鈴跟著它）。太小聲時監測畫面會提醒
    @Published private(set) var mediaVolume: Float = 1
    static let lowAlarmVolume: Float = 0.5
    private var volumeObservation: NSKeyValueObservation?
    /// AlarmKit 模式（實驗功能）：系統鬧鐘的 id 與最後看到的狀態。nil 表示用 App 鈴聲 + 備援通知
    private var systemAlarmID: UUID?
    private var systemAlarmState: String?
    private var systemAlarmReadError: String?
    @Published private(set) var systemAlarmActive = false

    /// 各類別的信心門檻（開始監測時從設定讀取）
    private var thresholds: [String: Double] = [:]
    /// 事件結束後多久沒再偵測到就關閉事件（秒）
    let clipLength: TimeInterval = 10
    /// 看門狗：每隔多久檢查一次音訊是否還在流動（秒）
    let watchdogInterval: TimeInterval = 60
    /// 每幾次看門狗寫一行心跳 log（10 次 = 10 分鐘）
    let heartbeatEvery = 10

    private var engine = AVAudioEngine()
    private let tap = TapProcessor()
    private var observer: ResultsObserver?
    private var notificationTokens: [NSObjectProtocol] = []
    private var watchdog: Timer?
    private var watchdogTicks = 0
    private var lastBufferCount = 0
    private var restartAttempts = 0
    private var isRecovering = false
    private var recoveryTask: UIBackgroundTaskIdentifier = .invalid
    /// 心跳區間內各追蹤類別的最高信心（調門檻用）
    private var windowMax: [String: Double] = [:]
    /// 對照實驗（+20 dB 增益的第二個 analyzer）：心跳區間內的最高信心與超過門檻的視窗數
    private var boostRequest: SNClassifySoundRequest?
    private var boostObserver: ResultsObserver?
    private var boostDisabled = false
    private var boostMax: [String: Double] = [:]
    private var rawAbove: [String: Int] = [:]
    private var boostAbove: [String: Int] = [:]
    private var lastRestart = Date.distantPast
    private var resultCount = 0
    private var lastResultCountAtTick = 0
    private var classifyRequest: SNClassifySoundRequest?
    private var analyzerFormat: AVAudioFormat?
    private var analysisFailures = 0
    private var analyzerRebuilds = 0
    private var lastAnalyzerRebuild = Date.distantPast
    /// 重建 analyzer 當下的分類數；之後若增加代表分類恢復
    private var resultsAtRebuild: Int?

    // 事件狀態
    private var openEvents: [String: SoundEvent] = [:]

    // 打鼾統計（每 10 分鐘一筆 SnoreBlock，見 SnoreMetrics）
    private var blockStart = Date()
    private var blockWindows = 0
    private var blockHist = SnoreMetrics.emptyHistogram()
    private var blockBoostWindows = 0
    private var blockBoostHist = SnoreMetrics.emptyHistogram()
    private var blockForegroundWindows = 0
    /// 鬧鐘響了之後不再統計（鈴聲會被麥克風收到）
    private var statsStopped = false

    // 片段上限
    let maxClipsPerNight = 80
    let maxClipsPerLabelInWindow = 5
    let clipWindow: TimeInterval = 30 * 60
    /// 同類片段至少間隔 3 分鐘：打鼾期開頭常有一串短事件，
    /// 不設間隔時 5 段額度會在幾分鐘內用完，之後的長段落都沒有片段可聽
    let minClipSpacing: TimeInterval = 3 * 60
    private var clipsTonight = 0
    private var recentClips: [String: [Date]] = [:]

    private var motion: MotionRecorder!

    override init() {
        super.init()
        motion = MotionRecorder { epoch in
            Task { @MainActor [weak self] in self?.addEpoch(epoch) }
        }
        tap.onClipFinished = { url in
            let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
            AppLog.post("片段完成 \(url.lastPathComponent) \(size / 1024) KB")
        }
    }

    private weak var store: SessionStore?

    func start(store: SessionStore) {
        guard !isRunning else { return }
        self.store = store
        AVAudioSession.sharedInstance().requestRecordPermission { granted in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if granted { self.begin() } else { self.append("沒有麥克風權限") }
            }
        }
    }

    private func begin() {
        lastRestart = Date()
        thresholds = Dictionary(uniqueKeysWithValues: TrackedSound.allCases.map {
            ($0.rawValue, AppSettings.threshold(for: $0))
        })
        append("門檻：" + TrackedSound.allCases.map {
            "\($0.rawValue)=\(String(format: "%.2f", thresholds[$0.rawValue] ?? 0))"
        }.joined(separator: " "))
        append("實驗功能：增益對照=\(AppSettings.experimentBoost ? "開" : "關")")
        boostDisabled = !AppSettings.experimentBoost     // installAnalyzer 會看這個
        UIDevice.current.isBatteryMonitoringEnabled = true
        do {
            try configureSession()
            try startPipeline()
        } catch {
            append("啟動失敗：\(Self.describe(error))")
            teardownPipeline()
            return
        }
        current = SleepSession(start: Date())
        current?.conditions = Self.makeConditions(thresholds: thresholds,
                                                  boost: AppSettings.experimentBoost)
        current?.notes = AppSettings.takeTonightNotes()
        if let c = current?.conditions, let n = current?.notes {
            append("當晚條件：偵測規則 v\(c.detectorVersion)、iOS \(c.osVersion)、麥克風 \(c.micInput)、App \(c.appVersion) run #\(c.buildRun)")
            append("當晚紀錄：位置=\(n.phonePosition) 有其他人=\(n.othersPresent ? "是" : "否") 很累/晚睡=\(n.tired ? "是" : "否")\(n.note.isEmpty ? "" : " 備註=\(n.note)")")
        }
        isRunning = true
        restartAttempts = 0
        watchdogTicks = 0
        lastBufferCount = 0
        resultCount = 0
        lastResultCountAtTick = 0
        analysisFailures = 0
        analyzerRebuilds = 0
        lastAnalyzerRebuild = .distantPast
        resultsAtRebuild = nil
        windowMax = [:]
        boostMax = [:]; rawAbove = [:]; boostAbove = [:]
        boostDisabled = !AppSettings.experimentBoost
        isRecovering = false
        clipsTonight = 0
        recentClips = [:]
        lastActivity = nil
        current?.motion = []
        current?.snoreBlocks = []
        statsStopped = false
        resetBlock(start: Date())
        if motion.start() {
            append("體動紀錄啟動（\(Int(MotionRecorder.sampleRate)) Hz，每 \(Int(MotionRecorder.epochLength)) 秒一筆）")
        } else {
            append("這台裝置沒有加速度計，略過體動紀錄")
        }
        observeSystemEvents()
        startWatchdog()
        append("開始監測")
        setupAlarm()
        saveSnapshot()
    }

    // MARK: - 智慧鬧鐘

    private func setupAlarm() {
        alarmRinging = false
        alarmWindowLogged = false
        alarmPlan = nil
        alarmTargetTimer?.invalidate()
        alarmTargetTimer = nil
        guard AppSettings.alarmEnabled,
              let plan = AlarmPlan.make(now: Date(), minutesOfDay: AppSettings.alarmMinutes,
                                        windowMinutes: AppSettings.alarmWindow) else { return }
        alarmPlan = plan
        let timer = Timer(fire: plan.target.addingTimeInterval(0.5), interval: 0, repeats: false) { _ in
            Task { @MainActor [weak self] in self?.checkAlarm() }
        }
        RunLoop.main.add(timer, forMode: .common)
        alarmTargetTimer = timer
        current?.alarmTarget = plan.target
        current?.alarmWindowStart = plan.windowStart
        let f = { (d: Date) in d.formatted(date: .omitted, time: .shortened) }
        append("智慧鬧鐘：\(f(plan.windowStart))–\(f(plan.target))，窗口內近 1 分鐘 ≥ \(SmartAlarm.movesToWake) 個動作就響，最晚 \(f(plan.target))")
        let useSystem = AppSettings.experimentAlarmKit && SystemAlarm.isSupported
        if AppSettings.experimentAlarmKit && !useSystem {
            append("系統鬧鐘：這個 iOS 不支援（要 iOS 26），改用 App 鈴聲")
        }
        observeVolume()
        let vol = AVAudioSession.sharedInstance().outputVolume
        mediaVolume = vol
        if useSystem {
            append("鬧鈴：iOS 系統鬧鐘（AlarmKit），跟著鈴聲音量；排不成功才用 App 鈴聲（\(Self.volumeDescription())）")
        } else if vol < Self.lowAlarmVolume {
            append("警告：媒體音量只有 \(Int((vol * 100).rounded()))%，鬧鈴可能叫不醒人（用側邊音量鍵調大）")
        } else {
            append("鬧鈴音量：\(Self.volumeDescription())")
        }
        let target = plan.target
        Task { @MainActor [weak self] in
            if useSystem {
                let removed = SystemAlarm.removeAll()
                if removed > 0 { self?.append("清掉上次留下的系統鬧鐘 \(removed) 個") }
                let result = await SystemAlarm.schedule(at: target)
                guard let self else { return }
                self.append(result.log)
                if let id = result.id {
                    if self.isRunning, self.alarmPlan != nil {
                        self.systemAlarmID = id
                        self.systemAlarmState = (try? SystemAlarm.state(of: id)) ?? "scheduled"
                        self.systemAlarmActive = true
                    } else {
                        SystemAlarm.remove(id)    // 排好之前就停止監測了
                    }
                    return
                }
                self.append("系統鬧鐘排不成功，改用 App 鈴聲與備援通知")
            }
            let msg = await AlarmNotifier.schedule(at: target)
            self?.append(msg)
        }
    }

    /// AlarmKit 模式：看系統鬧鐘的狀態變化（每 30–60 秒、中斷與回到前景時）。
    /// 系統鬧鐘可能比 App 先響（App 被暫停），也可能已在鎖定畫面被停止
    private func refreshSystemAlarm(_ context: String) {
        guard isRunning, let id = systemAlarmID else { return }
        let new: String?
        do {
            new = try SystemAlarm.state(of: id)
            systemAlarmReadError = nil
        } catch {
            // 讀不到就維持原狀，下次再看；同一個錯誤只記一次
            let text = Self.describe(error)
            if text != systemAlarmReadError { append("讀取系統鬧鐘狀態失敗（\(context)）：\(text)") }
            systemAlarmReadError = text
            return
        }
        guard new != systemAlarmState else { return }
        let old = systemAlarmState
        systemAlarmState = new
        append("系統鬧鐘狀態：\(old ?? "—") → \(new ?? "已不在清單")（\(context)）")
        if new == "alerting" {
            if !alarmRinging, current?.alarmFired == nil { fireAlarm(reason: "到達設定時間（系統鬧鐘先響）") }
            return
        }
        guard new == nil else { return }
        if alarmRinging {
            dismissAlarm(bySystem: true)
        } else if let plan = alarmPlan, Date() >= plan.target.addingTimeInterval(-5) {
            // 響過、也已經在系統畫面停止，App 這段時間被暫停沒看到
            if current?.alarmFired == nil {
                _ = closeBlock(at: Date())
                statsStopped = true
                current?.alarmFired = Date()
                current?.alarmReason = "到達設定時間（系統鬧鐘）"
            }
            systemAlarmID = nil
            systemAlarmActive = false
            append("系統鬧鐘已響過並在系統畫面停止（App 當時被暫停，響起時間記成現在）")
            saveSnapshot()
        } else {
            systemAlarmID = nil
            systemAlarmActive = false
            append("系統鬧鐘在響之前就不見了，改用 App 鈴聲與備援通知")
            guard let target = alarmPlan?.target else { return }
            Task { @MainActor [weak self] in
                let msg = await AlarmNotifier.schedule(at: target)
                self?.append(msg)
            }
        }
    }

    private func checkAlarm() {
        refreshSystemAlarm("定期檢查")
        guard isRunning, let plan = alarmPlan, !alarmRinging, current?.alarmFired == nil else { return }
        let now = Date()
        if now >= plan.windowStart, !alarmWindowLogged {
            alarmWindowLogged = true
            append("鬧鐘窗口開始")
        }
        let recent = Array((current?.motion ?? []).suffix(2))
        guard let reason = SmartAlarm.decide(plan: plan, now: now, recent: recent) else { return }
        fireAlarm(reason: reason)
    }

    private func fireAlarm(reason: String) {
        _ = closeBlock(at: Date())
        statsStopped = true
        current?.alarmFired = Date()
        current?.alarmReason = reason
        alarmRinging = true
        alarmInterruptions = 0
        alarmInterruptedSince = nil
        if let id = systemAlarmID {
            fireSystemAlarm(id: id, reason: reason)
        } else {
            ringWithAppTone(reason: reason)
        }
        saveSnapshot()
    }

    /// App 自己的鈴聲
    private func ringWithAppTone(reason: String) {
        // 錄音中（.playAndRecord + .measurement）喇叭可能被壓低音量，而試聽走的是 .playback。
        // 響鈴後的視窗本來就不計入，所以先停錄音，改走試聽時確認聽得到的路徑
        teardownPipeline()
        alarmParked = true
        // 備援通知留到按下「關閉鬧鐘」才取消：鈴聲沒被聽到時，最晚時間還有通知
        if !startAlarmSound(fadeIn: 30, context: "鬧鐘響了：\(reason)") {
            retryAlarmSound(reason: "剛響鈴")
        }
        if UIApplication.shared.applicationState != .active {
            // 鎖屏時要先打開 App 才按得到「關閉鬧鐘」，給一則可以點的通知
            Task { @MainActor [weak self] in
                let msg = await AlarmNotifier.postRinging()
                self?.append(msg)
            }
        }
    }

    /// AlarmKit 模式：由系統鬧鐘響與停止，錄音照常繼續（響鈴後的視窗不計入指標）。
    /// 窗口內提早觸發時，改排一個馬上響的系統鬧鐘並取消最晚時間那個
    private func fireSystemAlarm(id: UUID, reason: String) {
        let early = alarmPlan.map { Date() < $0.target.addingTimeInterval(-5) } ?? false
        guard early else {
            let state: String
            do { state = try SystemAlarm.state(of: id) ?? "已不在清單" } catch { state = "讀不到" }
            append("鬧鐘響了：\(reason)（系統鬧鐘，狀態 \(state)）")
            return
        }
        append("鬧鐘響了：\(reason)，改排一個馬上響的系統鬧鐘")
        Task { @MainActor [weak self] in
            let result = await SystemAlarm.schedule(at: Date().addingTimeInterval(2))
            guard let self else { return }
            self.append(result.log)
            guard self.alarmRinging else {
                if let newID = result.id { SystemAlarm.remove(newID) }    // 這段時間已經按了關閉
                return
            }
            if let newID = result.id {
                if let err = SystemAlarm.remove(id) { self.append("最晚時間的系統鬧鐘\(err)") }
                self.systemAlarmID = newID
                self.systemAlarmState = (try? SystemAlarm.state(of: newID)) ?? "scheduled"
            } else {
                // 最晚時間的系統鬧鐘留著當備援
                self.append("改用 App 鈴聲，最晚時間的系統鬧鐘保留")
                self.ringWithAppTone(reason: reason)
            }
        }
    }

    /// 切到播放模式並開始鈴聲，成功回傳 true。播放模式切不過去時仍用目前的 session 試著播
    @discardableResult
    private func startAlarmSound(fadeIn: TimeInterval, context: String) -> Bool {
        let modeNote = Self.activateAlarmPlayback().map { "，\($0)" } ?? ""
        do {
            try alarmPlayer.start(fadeIn: fadeIn)
            append("\(context)（\(Self.appStateDescription())，輸出 \(Self.routeDescription())，\(Self.volumeDescription())\(modeNote)）")
            return true
        } catch {
            append("\(context)：鈴聲播放失敗：\(Self.describe(error))\(modeNote)")
            return false
        }
    }

    /// 鈴聲被中斷（系統鬧鐘、來電）或停掉之後重新響。
    /// 中斷結束時系統只短暫喚醒 App，背景沒有聲音在播就會被暫停，所以要立刻恢復，不能等看門狗
    private func resumeAlarmSound(reason: String) {
        guard alarmRinging, !alarmRetrying else { return }
        if !startAlarmSound(fadeIn: 5, context: "鬧鐘恢復響鈴（\(reason)）") {
            retryAlarmSound(reason: reason)
        }
    }

    /// 在背景時間保護下每 3 秒重試，最多 10 次
    private func retryAlarmSound(reason: String) {
        guard alarmRinging, !alarmRetrying else { return }
        alarmRetrying = true
        if alarmRetryTask == .invalid {
            alarmRetryTask = UIApplication.shared.beginBackgroundTask(withName: "AlarmRetry") { [weak self] in
                Task { @MainActor in
                    self?.append("鬧鐘重試的背景時間用完")
                    self?.endAlarmRetryTask()
                }
            }
        }
        Task { @MainActor [weak self] in
            await self?.alarmRetryLoop(reason: reason)
        }
    }

    private func alarmRetryLoop(reason: String) async {
        defer {
            alarmRetrying = false
            endAlarmRetryTask()
        }
        let maxAttempts = 10
        for attempt in 1...maxAttempts {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard alarmRinging, alarmInterruptedSince == nil else { return }
            if alarmPlayer.isPlaying { return }
            if startAlarmSound(fadeIn: 5, context: "鬧鐘恢復響鈴（\(reason)，第 \(attempt)/\(maxAttempts) 次）") { return }
        }
        append("鬧鈴 \(maxAttempts * 3) 秒內都無法恢復，只剩備援通知")
    }

    private func endAlarmRetryTask() {
        guard alarmRetryTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(alarmRetryTask)
        alarmRetryTask = .invalid
    }

    private func observeVolume() {
        guard volumeObservation == nil else { return }
        volumeObservation = AVAudioSession.sharedInstance().observe(\.outputVolume, options: [.new]) { _, change in
            guard let v = change.newValue else { return }
            Task { @MainActor [weak self] in self?.mediaVolume = v }
        }
    }

    /// 使用者按下「關閉鬧鐘」，或在系統鬧鐘畫面按了停止（bySystem）。resume：恢復錄音（停止監測時不用）
    func dismissAlarm(resume: Bool = true, bySystem: Bool = false) {
        guard alarmRinging else { return }
        alarmPlayer.stop()
        alarmRinging = false
        AlarmNotifier.cancel()
        if let id = systemAlarmID {
            if let err = SystemAlarm.remove(id) { append("系統鬧鐘\(err)") }
            systemAlarmID = nil
            systemAlarmState = nil
            systemAlarmActive = false
        }
        let rang = current?.alarmFired.map { Int(Date().timeIntervalSince($0)) } ?? 0
        append("\(bySystem ? "鬧鐘已在系統畫面停止" : "鬧鐘已關閉")（距離響起 \(rang) 秒，期間被中斷 \(alarmInterruptions) 次）")
        if resume { resumeAfterAlarm() }
    }

    /// 鬧鐘關閉後恢復錄音。之後的事件照常記錄，但不計入打鼾指標
    private func resumeAfterAlarm() {
        guard alarmParked, isRunning else { return }
        alarmParked = false
        lastRestart = Date()
        do {
            try configureSession()
            try startPipeline()
            lastBufferCount = tap.buffersProcessed
            append("鬧鐘關閉後恢復錄音（之後不計入打鼾指標）")
        } catch {
            append("鬧鐘關閉後恢復錄音失敗：\(Self.describe(error))")
            restartPipeline(reason: "鬧鐘關閉後")
        }
    }

    /// 鬧鐘與試聽共用：切到 .playback（mixWithOthers 讓背景也能啟用）。
    /// 背景中直接把還 active 的錄音 session 切過去會被拒絕（'!int'，旁邊沒有系統鬧鐘在響也一樣），
    /// 這時先停用再啟用（中斷結束後在背景啟用是成功的）；還是不行就回到錄音用的 session，至少保持 active。
    /// 回傳寫進 log 的附註，直接切換成功時是 nil
    @discardableResult
    private static func activateAlarmPlayback() -> String? {
        let session = AVAudioSession.sharedInstance()
        let code = { (e: Error) in "code=\((e as NSError).code)" }
        let direct: Error
        do {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            return nil
        } catch {
            direct = error
        }
        let first = "直接切換播放模式失敗（\(code(direct))）"
        do {
            try session.setActive(false)
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            return "\(first)，停用後重新啟用成功"
        } catch {
            let restored = (try? session.setCategory(.playAndRecord, mode: .measurement,
                                                     options: [.mixWithOthers, .defaultToSpeaker])) != nil
                && (try? session.setActive(true)) != nil
            return "\(first)，停用後重試也失敗（\(describe(error))），\(restored ? "改用錄音模式播" : "錄音模式也啟用不了")"
        }
    }

    /// 媒體音量（App 的聲音跟著它，不是鈴聲音量）
    private static func volumeDescription() -> String {
        "媒體音量 \(Int((AVAudioSession.sharedInstance().outputVolume * 100).rounded()))%"
    }

    /// 試聽鈴聲 5 秒（設定音量用）
    func testAlarmSound() {
        guard !alarmRinging else { return }
        if !isRunning {
            Self.activateAlarmPlayback()
        }
        do {
            try alarmPlayer.start(fadeIn: 0)
            append("試聽鬧鈴（輸出 \(Self.routeDescription())，\(Self.volumeDescription())）")
        } catch {
            append("試聽鬧鈴失敗：\(Self.describe(error))")
            return
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard let self, !self.alarmRinging else { return }
            self.alarmPlayer.stop()
        }
    }

    /// 把進行中的 session（含未關閉事件）存檔，App 被系統關掉時才不會整晚資料全失
    private func saveSnapshot() {
        guard var s = current, let store else { return }
        s.events.append(contentsOf: openEvents.values.filter(Self.meetsMinHits))
        s.events.sort { $0.start < $1.start }
        if !statsStopped, Date().timeIntervalSince(blockStart) >= 1 {
            s.snoreBlocks = (s.snoreBlocks ?? []) + [makeBlock(end: Date(), levels: nil)]
        }
        s.lastSaved = Date()
        store.save(s)
    }

    /// 停止監測，回傳剛結束那一晚的 id（給起床後的評分用）
    @discardableResult
    func stop() -> UUID? {
        guard isRunning else { return nil }
        if alarmRinging { dismissAlarm(resume: false) }
        alarmParked = false
        volumeObservation?.invalidate()
        volumeObservation = nil
        if let id = systemAlarmID {
            if let err = SystemAlarm.remove(id) { append("系統鬧鐘\(err)") } else { append("已取消系統鬧鐘") }
        }
        systemAlarmID = nil
        systemAlarmState = nil
        systemAlarmActive = false
        AlarmNotifier.cancel()
        alarmPlan = nil
        alarmTargetTimer?.invalidate()
        alarmTargetTimer = nil
        stopWatchdog()
        removeSystemObservers()
        motion.stop()
        teardownPipeline()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        // 關閉所有未結束的事件
        for (_, e) in openEvents { close(e) }
        openEvents.removeAll()
        _ = closeBlock(at: Date())
        current?.end = Date()
        current?.events.sort { $0.start < $1.start }
        if let s = current { store?.save(s) }
        append("停止監測，共 \(current?.events.count ?? 0) 個事件")
        if let s = current, let store,
           let night = SnoreMetrics.night(containing: s, in: store.sessions,
                                          threshold: AppSettings.threshold(for: .snoring)) {
            append(SnoreMetrics.logLine(night))
        }
        let id = current?.id
        current = nil
        isRunning = false
        return id
    }

    // MARK: - 音訊 pipeline

    private func configureSession() throws {
        let session = AVAudioSession.sharedInstance()
        // .playAndRecord + mixWithOthers 讓 App 在背景/鎖屏時持續運作
        try session.setCategory(.playAndRecord, mode: .measurement,
                                options: [.mixWithOthers, .defaultToSpeaker])
        try session.setActive(true)
    }

    /// 建立 analyzer、安裝 tap、啟動 engine。重新啟動時也走這裡。
    private func startPipeline() throws {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw MonitorError.noInput
        }
        analyzerFormat = format
        try installAnalyzer(format: format)

        input.installTap(onBus: 0, bufferSize: 8192, format: format,
                         block: Self.makeTapBlock(tap))
        engine.prepare()
        try engine.start()
        append("音訊 pipeline 啟動：\(Int(format.sampleRate)) Hz / \(format.channelCount) ch，路徑 \(Self.routeDescription())")
    }

    /// 建立新的 analyzer 換給 tap。request 只在第一次（前景）建立並重複使用，
    /// 因為有回報在背景建立 SNClassifySoundRequest 會當掉。
    private func installAnalyzer(format: AVAudioFormat) throws {
        let request: SNClassifySoundRequest
        if let r = classifyRequest {
            request = r
        } else {
            request = try SNClassifySoundRequest(classifierIdentifier: .version1)
            request.windowDuration = CMTime(seconds: 1.5, preferredTimescale: 48_000)
            request.overlapFactor = 0.5
            classifyRequest = request
            let known = Set(request.knownClassifications)
            let missing = TrackedSound.allCases.map(\.rawValue).filter { !known.contains($0) }
            append("分類器共 \(known.count) 類" + (missing.isEmpty ? "，追蹤類別都支援" : "，不支援：\(missing.joined(separator: ","))"))
        }
        let obs = observer ?? ResultsObserver(
            onResult: { results, tracked in
                Task { @MainActor [weak self] in self?.handle(results: results, tracked: tracked) }
            },
            onFailure: { detail in
                Task { @MainActor [weak self] in self?.handleAnalysisFailure(detail) }
            })
        observer = obs
        let analyzer = SNAudioStreamAnalyzer(format: format)
        try analyzer.add(request, withObserver: obs)
        tap.setAnalyzer(analyzer, boosted: makeBoostedAnalyzer(format: format))
    }

    /// 建立對照用的 analyzer；任何失敗都只記 log、不影響主要分析
    private func makeBoostedAnalyzer(format: AVAudioFormat) -> SNAudioStreamAnalyzer? {
        guard !boostDisabled else { return nil }
        do {
            let request: SNClassifySoundRequest
            if let r = boostRequest {
                request = r
            } else {
                request = try SNClassifySoundRequest(classifierIdentifier: .version1)
                request.windowDuration = CMTime(seconds: 1.5, preferredTimescale: 48_000)
                request.overlapFactor = 0.5
                boostRequest = request
            }
            let obs = boostObserver ?? ResultsObserver(
                onResult: { _, tracked in
                    Task { @MainActor [weak self] in self?.handleBoosted(tracked: tracked) }
                },
                onFailure: { detail in
                    Task { @MainActor [weak self] in self?.handleBoostFailure(detail) }
                })
            boostObserver = obs
            let a = SNAudioStreamAnalyzer(format: format)
            try a.add(request, withObserver: obs)
            return a
        } catch {
            append("對照 analyzer 建立失敗，今晚停用：\(Self.describe(error))")
            boostDisabled = true
            return nil
        }
    }

    private func handleBoosted(tracked: [String: Double]) {
        if !statsStopped, !boostDisabled {
            blockBoostWindows += 1
            blockBoostHist[SnoreMetrics.bin(for: tracked[TrackedSound.snoring.rawValue] ?? 0)] += 1
        }
        for (label, c) in tracked {
            boostMax[label] = max(boostMax[label] ?? 0, c)
            if let limit = thresholds[label], c >= limit { boostAbove[label, default: 0] += 1 }
        }
        // 試錄（T5.7）：原始音訊沒有正在進行的打鼾事件、只有增益版超過門檻時，
        // 另外記一段「僅增益」事件並存片段，讓使用者聽聽看增益多抓到的是不是真的打鼾
        let snoring = TrackedSound.snoring.rawValue
        if isRunning, !statsStopped, let limit = thresholds[snoring],
           let c = tracked[snoring], c >= limit, openEvents[snoring] == nil {
            record(label: snoring, confidence: c, at: Date(), boostOnly: true)
        }
    }

    private func handleBoostFailure(_ detail: String) {
        guard !boostDisabled else { return }
        boostDisabled = true
        tap.dropBoosted()
        append("對照 analyzer 失敗，今晚停用（主要分析不受影響）：\(detail)")
    }

    /// SoundAnalysis 失敗（常見於鎖屏後背景不允許用 GPU）：記錄完整錯誤並重建 analyzer
    private func handleAnalysisFailure(_ detail: String) {
        analysisFailures += 1
        append("SoundAnalysis 失敗 #\(analysisFailures)（\(Self.appStateDescription())）：\(detail)")
        guard isRunning else { return }
        rebuildAnalyzer(reason: "分析失敗")
    }

    /// 只換 analyzer，不動 engine 與 tap。30 秒內最多一次，避免連續失敗時狂重建。
    private func rebuildAnalyzer(reason: String) {
        guard isRunning, let format = analyzerFormat else { return }
        let now = Date()
        guard now.timeIntervalSince(lastAnalyzerRebuild) >= 30 else {
            append("略過重建 analyzer（30 秒內已重建過）")
            return
        }
        lastAnalyzerRebuild = now
        analyzerRebuilds += 1
        resultsAtRebuild = resultCount
        do {
            try installAnalyzer(format: format)
            append("已重建 analyzer #\(analyzerRebuilds)（\(reason)，\(Self.appStateDescription())）")
        } catch {
            append("重建 analyzer 失敗：\(Self.describe(error))")
        }
    }

    /// 在 nonisolated 環境建立 tap block，確保它不會被推斷成 MainActor
    nonisolated private static func makeTapBlock(_ tap: TapProcessor) -> AVAudioNodeTapBlock {
        { buffer, _ in tap.process(buffer) }
    }

    private func teardownPipeline() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        tap.finishClip()
        tap.setAnalyzer(nil)
    }

    /// 中斷、路徑改變、看門狗發現停擺時重新啟動 pipeline。
    /// 失敗時在 background task 保護下每 3 秒重試，避免 App 在背景沒有音訊時被系統暫停而無法再恢復。
    private func restartPipeline(reason: String, recreateEngine: Bool = false) {
        guard isRunning else { return }
        guard !isRecovering else {
            append("已在恢復中，略過（\(reason)）")
            return
        }
        isRecovering = true
        beginRecoveryTask()
        Task { @MainActor [weak self] in
            await self?.recoveryLoop(reason: reason, recreateEngine: recreateEngine)
        }
    }

    private func recoveryLoop(reason: String, recreateEngine: Bool) async {
        defer {
            isRecovering = false
            endRecoveryTask()
        }
        let maxAttempts = 8
        for attempt in 1...maxAttempts {
            guard isRunning, !alarmParked else { return }
            if restartOnce(reason: "\(reason)，第 \(attempt)/\(maxAttempts) 次",
                           recreateEngine: recreateEngine || attempt >= 3) {
                return
            }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
        }
        append("連續 \(maxAttempts) 次恢復失敗，之後交給看門狗（App 若被暫停，要等使用者打開才能恢復）")
    }

    /// 同步嘗試一次；成功回傳 true
    private func restartOnce(reason: String, recreateEngine: Bool) -> Bool {
        append("重新啟動音訊（\(reason)）")
        lastRestart = Date()
        teardownPipeline()
        if recreateEngine { engine = AVAudioEngine() }
        do {
            try configureSession()
            try startPipeline()
            restartAttempts = 0
            lastBufferCount = tap.buffersProcessed
            append("已恢復監測")
            return true
        } catch {
            restartAttempts += 1
            append("恢復失敗（累計 \(restartAttempts) 次）：\(Self.describe(error))")
            return false
        }
    }

    private func beginRecoveryTask() {
        guard recoveryTask == .invalid else { return }
        recoveryTask = UIApplication.shared.beginBackgroundTask(withName: "AudioRecovery") { [weak self] in
            Task { @MainActor in
                self?.append("恢復用的背景時間用完")
                self?.endRecoveryTask()
            }
        }
    }

    private func endRecoveryTask() {
        guard recoveryTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(recoveryTask)
        recoveryTask = .invalid
    }

    // MARK: - 系統事件

    private func observeSystemEvents() {
        let nc = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()
        observeAppState()

        notificationTokens.append(nc.addObserver(
            forName: AVAudioSession.interruptionNotification, object: session, queue: .main
        ) { note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let shouldResume = (note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt)
                .map { AVAudioSession.InterruptionOptions(rawValue: $0).contains(.shouldResume) } ?? false
            Task { @MainActor [weak self] in
                self?.handleInterruption(typeRaw: raw, shouldResume: shouldResume)
            }
        })

        notificationTokens.append(nc.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: session, queue: .main
        ) { note in
            let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt ?? 0
            Task { @MainActor [weak self] in
                self?.append("音訊路徑改變（reason \(raw)）：\(Self.routeDescription())")
            }
        })

        notificationTokens.append(nc.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main
        ) { _ in
            Task { @MainActor [weak self] in
                guard let self, self.isRunning, !self.alarmParked else { return }
                // 自己重啟時也可能觸發這個通知，避免連鎖重啟
                if Date().timeIntervalSince(self.lastRestart) < 3 {
                    self.append("忽略 engine 設定改變（剛重啟過）")
                    return
                }
                self.restartPipeline(reason: "engine 設定改變")
            }
        })

        notificationTokens.append(nc.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification, object: session, queue: .main
        ) { _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.alarmParked {
                    self.append("媒體服務重置（鬧鐘響鈴中，不重啟錄音）")
                    self.resumeAlarmSound(reason: "媒體服務重置")
                    return
                }
                self.restartPipeline(reason: "媒體服務重置", recreateEngine: true)
            }
        })
    }

    private func observeAppState() {
        let nc = NotificationCenter.default
        let names: [(Notification.Name, String)] = [
            (UIApplication.didEnterBackgroundNotification, "進入背景"),
            (UIApplication.willEnterForegroundNotification, "回到前景"),
            (UIApplication.protectedDataWillBecomeUnavailableNotification, "裝置上鎖（資料保護啟用）"),
            (UIApplication.protectedDataDidBecomeAvailableNotification, "裝置解鎖"),
        ]
        for (name, text) in names {
            let foreground = name == UIApplication.willEnterForegroundNotification
            notificationTokens.append(nc.addObserver(forName: name, object: nil, queue: .main) { _ in
                Task { @MainActor [weak self] in
                    self?.append("App 狀態：\(text)")
                    if foreground { self?.refreshSystemAlarm("回到前景") }
                }
            })
        }
    }

    private func removeSystemObservers() {
        notificationTokens.forEach(NotificationCenter.default.removeObserver)
        notificationTokens.removeAll()
    }

    private func handleInterruption(typeRaw: UInt?, shouldResume: Bool) {
        guard isRunning, let raw = typeRaw,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        switch type {
        case .began:
            refreshSystemAlarm("音訊被中斷")
            if alarmRinging, alarmParked {      // App 鈴聲被打斷（系統鬧鐘模式下錄音照常，走一般的中斷處理）
                alarmInterruptions += 1
                alarmInterruptedSince = Date()
                append("鬧鈴被中斷（多半是系統鬧鐘或來電）")
            } else {
                append("音訊被中斷（例如來電或 Siri）")
            }
        case .ended:
            append("中斷結束（shouldResume=\(shouldResume)）")
            alarmInterruptedSince = nil
            refreshSystemAlarm("中斷結束")
            if alarmParked {
                // 還沒按「關閉鬧鐘」就繼續響（不管 shouldResume）；錄音等關閉後再恢復
                if alarmRinging { resumeAlarmSound(reason: "中斷結束") }
                return
            }
            // 看門狗可能已經先恢復了，不要把正常運作的 pipeline 拆掉
            if engine.isRunning && !isRecovering {
                append("音訊仍在運作，不需重啟")
            } else {
                restartPipeline(reason: "中斷結束")
            }
        @unknown default:
            break
        }
    }

    // MARK: - 看門狗 / 心跳

    private func startWatchdog() {
        watchdog?.invalidate()
        let t = Timer(timeInterval: watchdogInterval, repeats: true) { _ in
            Task { @MainActor [weak self] in self?.watchdogTick() }
        }
        RunLoop.main.add(t, forMode: .common)
        watchdog = t
    }

    private func stopWatchdog() {
        watchdog?.invalidate()
        watchdog = nil
    }

    private func watchdogTick() {
        guard isRunning else { return }
        watchdogTicks += 1
        checkAlarm()
        saveSnapshot()
        let count = tap.buffersProcessed
        let stalled = count == lastBufferCount
        lastBufferCount = count

        if alarmParked {
            // 錄音是刻意停的，不算停擺；鈴聲停了（沒收到中斷結束的通知）就重新響
            let waitingForEnd = alarmInterruptedSince.map { Date().timeIntervalSince($0) < 5 * 60 } ?? false
            if alarmRinging, !alarmPlayer.isPlaying, !alarmRetrying, !waitingForEnd {
                alarmInterruptedSince = nil
                append("看門狗：鬧鈴沒有在播")
                resumeAlarmSound(reason: "看門狗")
            } else if alarmRinging, watchdogTicks % heartbeatEvery == 0 {
                let mins = current?.alarmFired.map { Int(Date().timeIntervalSince($0) / 60) } ?? 0
                append("鬧鐘仍在響：已 \(mins) 分鐘（\(Self.appStateDescription())，輸出 \(Self.routeDescription())，\(Self.volumeDescription())）")
            }
            return
        }

        if stalled || !engine.isRunning {
            if isRecovering { return }
            append("看門狗：音訊停擺（buffers=\(count), engine=\(engine.isRunning)）")
            restartPipeline(reason: "看門狗", recreateEngine: restartAttempts >= 2)
            return
        }
        if resultCount == lastResultCountAtTick {
            append("看門狗：音訊有進來但 60 秒沒有分類結果（\(Self.appStateDescription())）")
            rebuildAnalyzer(reason: "分類停擺")
        }
        lastResultCountAtTick = resultCount

        if watchdogTicks % heartbeatEvery == 0 {
            let events = (current?.events.count ?? 0) + openEvents.count
            let epochs = current?.motion ?? []
            let recent = epochs.suffix(20)
            let avg = recent.isEmpty ? 0 : recent.map(\.activity).reduce(0, +) / Double(recent.count)
            let moves = recent.map(\.moves).reduce(0, +)
            append("心跳（\(Self.appStateDescription())）：buffers=\(count) 分類=\(resultCount) 事件=\(events) 失敗=\(analysisFailures) 重建=\(analyzerRebuilds) 最近=\(lastLabel) \(String(format: "%.2f", lastConfidence))")
            append("體動：epochs=\(epochs.count) 近10分平均=\(String(format: "%.1f", avg))mg 動作=\(moves)")
            append("近10分最高信心：" + TrackedSound.allCases.map {
                "\($0.rawValue)=\(String(format: "%.2f", windowMax[$0.rawValue] ?? 0))"
            }.joined(separator: " "))
            windowMax = [:]
            if !boostDisabled {
                append("增益 +20dB 對照，最高信心（超過門檻視窗數 原始/增益）：" + TrackedSound.allCases.map {
                    let k = $0.rawValue
                    return "\(k)=\(String(format: "%.2f", boostMax[k] ?? 0))(\(rawAbove[k] ?? 0)/\(boostAbove[k] ?? 0))"
                }.joined(separator: " "))
            }
            boostMax = [:]; rawAbove = [:]; boostAbove = [:]
            let lv = closeBlock(at: Date())
            append("音量：近10分 峰值 \(Int(lv.peak)) dBFS、平均 RMS \(Int(lv.rms)) dBFS")
            append("電量：\(Self.batteryDescription())")
        }
    }

    // MARK: - 打鼾統計

    private func resetBlock(start: Date) {
        blockStart = start
        blockWindows = 0
        blockHist = SnoreMetrics.emptyHistogram()
        blockBoostWindows = 0
        blockBoostHist = SnoreMetrics.emptyHistogram()
        blockForegroundWindows = 0
    }

    private func makeBlock(end: Date, levels: (peak: Double, rms: Double)?) -> SnoreBlock {
        SnoreBlock(start: blockStart, end: end, windows: blockWindows, histogram: blockHist,
                   boostWindows: boostDisabled ? nil : blockBoostWindows,
                   boostHistogram: boostDisabled ? nil : blockBoostHist,
                   peakDB: levels?.peak, rmsDB: levels?.rms,
                   foregroundWindows: blockForegroundWindows)
    }

    /// 結束目前這一段統計並存進 session，回傳這段期間的音量（心跳 log 也用它）
    private func closeBlock(at end: Date) -> (peak: Double, rms: Double) {
        let levels = tap.takeLevelStats()
        guard !statsStopped, end.timeIntervalSince(blockStart) >= 1 else { return levels }
        current?.snoreBlocks?.append(makeBlock(end: end, levels: levels))
        resetBlock(start: end)
        return levels
    }

    // MARK: - 體動

    private func addEpoch(_ epoch: MotionEpoch) {
        guard isRunning, current != nil else { return }
        current?.motion?.append(epoch)
        lastActivity = epoch.activity
        checkAlarm()
    }

    // MARK: - 事件處理

    /// results：信心最高的前 3 個分類（由高到低）；tracked：所有追蹤類別各自的信心
    private func handle(results: [(String, Double)], tracked: [String: Double]) {
        guard let top = results.first else { return }
        resultCount += 1
        if let base = resultsAtRebuild, resultCount > base {
            resultsAtRebuild = nil
            append("分類已恢復（\(Self.appStateDescription())）")
        }
        lastLabel = top.0
        lastConfidence = top.1
        let now = Date()
        if !statsStopped {
            blockWindows += 1
            blockHist[SnoreMetrics.bin(for: tracked[TrackedSound.snoring.rawValue] ?? 0)] += 1
            if UIApplication.shared.applicationState == .active { blockForegroundWindows += 1 }
        }

        // 關閉逾時的事件
        for (key, e) in openEvents where now.timeIntervalSince(e.end) > Self.gap(for: e.label) {
            close(e)
            openEvents[key] = nil
        }

        // 直接看每個追蹤類別自己的信心，不限於 top-3
        for (label, confidence) in tracked {
            windowMax[label] = max(windowMax[label] ?? 0, confidence)
            guard let limit = thresholds[label], confidence >= limit else { continue }
            rawAbove[label, default: 0] += 1
            record(label: label, confidence: confidence, at: now)
        }
    }

    private func record(label: String, confidence: Double, at now: Date, boostOnly: Bool = false) {
        let key = boostOnly ? "boost:\(label)" : label
        if var e = openEvents[key] {
            // 連續幾個分類視窗通常是同一聲；距上一次超過 2.5 秒才算新的一聲
            if now.timeIntervalSince(e.end) >= 2.5 { e.hits = (e.hits ?? 1) + 1 }
            e.end = now
            e.peakConfidence = max(e.peakConfidence, confidence)
            openEvents[key] = e
        } else {
            let clip = startClip(label: label, key: key, at: now)
            openEvents[key] = SoundEvent(label: label, start: now, end: now,
                                         peakConfidence: confidence, clipFile: clip, hits: 1,
                                         boostOnly: boostOnly ? true : nil)
            append("偵測到 \(label)\(boostOnly ? "（僅增益）" : "") (\(String(format: "%.2f", confidence)))，音量峰值 \(Int(tap.recentPeakDB)) dBFS")
        }
    }

    nonisolated static func gap(for label: String) -> TimeInterval {
        TrackedSound(rawValue: label)?.eventGap ?? 4
    }

    nonisolated static func meetsMinHits(_ e: SoundEvent) -> Bool {
        (e.hits ?? 1) >= (TrackedSound(rawValue: e.label)?.minHits ?? 1)
    }

    /// 結束一段事件：次數不足就捨棄（連同片段），否則存進 session
    private func close(_ e: SoundEvent) {
        let hits = e.hits ?? 1
        let peak = String(format: "%.2f", e.peakConfidence)
        let dur = Int(e.end.timeIntervalSince(e.start))
        guard Self.meetsMinHits(e) else {
            if let f = e.clipFile {
                try? FileManager.default.removeItem(at: SessionStore.clipsDir.appendingPathComponent(f))
                if clipsTonight <= maxClipsPerNight { clipsTonight = max(0, clipsTonight - 1) }
            }
            append("捨棄 \(e.label)：只偵測到 \(hits) 次（最高 \(peak)），不足 \(TrackedSound(rawValue: e.label)?.minHits ?? 1) 次")
            return
        }
        current?.events.append(e)
        append("\(e.label)\(e.boostOnly == true ? "（僅增益）" : "") 結束：持續 \(dur) 秒、\(hits) 次、最高 \(peak)")
    }

    /// key：同類上限分開計算（「僅增益」片段有自己的 30 分鐘上限）
    private func startClip(label: String, key: String, at date: Date) -> String? {
        guard clipsTonight < maxClipsPerNight else {
            if clipsTonight == maxClipsPerNight {
                append("今晚片段已達上限 \(maxClipsPerNight) 段，之後只記錄事件")
                clipsTonight += 1   // 只提示一次
            }
            return nil
        }
        let recent = recentClips[key, default: []].filter { date.timeIntervalSince($0) < clipWindow }
        guard recent.count < maxClipsPerLabelInWindow,
              recent.last.map({ date.timeIntervalSince($0) >= minClipSpacing }) ?? true else {
            recentClips[key] = recent
            return nil
        }

        let prefix = key == label ? label : "\(label)-boost"
        let name = "\(prefix)_\(Int(date.timeIntervalSince1970)).m4a"
        let url = SessionStore.clipsDir.appendingPathComponent(name)
        let format = engine.inputNode.outputFormat(forBus: 0)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: format.channelCount,
            AVEncoderBitRateKey: 64_000,
        ]
        guard tap.beginClip(url: url, settings: settings, format: format,
                            until: date.addingTimeInterval(clipLength)) else { return nil }
        clipsTonight += 1
        recentClips[key] = recent + [date]
        return name
    }

    private func append(_ s: String) {
        AppLog.shared.append(s)
    }

    private static func batteryDescription() -> String {
        let d = UIDevice.current
        let level = d.batteryLevel < 0 ? "?" : "\(Int(d.batteryLevel * 100))%"
        let state: String
        switch d.batteryState {
        case .charging: state = "充電中"
        case .full: state = "已充飽"
        case .unplugged: state = "未接電源"
        default: state = "未知"
        }
        return "\(level)（\(state)）"
    }

    private static func appStateDescription() -> String {
        switch UIApplication.shared.applicationState {
        case .active: return "前景"
        case .inactive: return "非作用中"
        case .background: return "背景"
        @unknown default: return "未知"
        }
    }

    /// NSError 的完整資訊（domain、code、underlying），localizedDescription 常常只有 "Error"
    nonisolated static func describe(_ error: Error) -> String {
        let ns = error as NSError
        var parts = ["\(ns.domain) code=\(ns.code)", ns.localizedDescription]
        if let reason = ns.localizedFailureReason { parts.append("reason=\(reason)") }
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError {
            parts.append("underlying=\(underlying.domain) code=\(underlying.code) \(underlying.localizedDescription)")
        }
        let extra = ns.userInfo.filter { $0.key != NSUnderlyingErrorKey && $0.key != NSLocalizedDescriptionKey }
        if !extra.isEmpty { parts.append("userInfo=\(extra)") }
        return parts.joined(separator: " | ")
    }

    private static func makeConditions(thresholds: [String: Double], boost: Bool) -> NightConditions {
        let inputs = AVAudioSession.sharedInstance().currentRoute.inputs
        let mic = inputs.map { "\($0.portName)(\($0.portType.rawValue))" }.joined(separator: ",")
        return NightConditions(
            detectorVersion: Detector.version,
            thresholds: thresholds,
            boostCompare: boost,
            osVersion: UIDevice.current.systemVersion,
            micInput: mic.isEmpty ? "?" : mic,
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?",
            buildRun: BuildInfo.run,
            buildCommit: BuildInfo.commit)
    }

    nonisolated private static func routeDescription() -> String {
        let route = AVAudioSession.sharedInstance().currentRoute
        let ins = route.inputs.map(\.portName).joined(separator: ",")
        let outs = route.outputs.map(\.portName).joined(separator: ",")
        return "in[\(ins)] out[\(outs)]"
    }
}

enum MonitorError: LocalizedError {
    case noInput
    var errorDescription: String? {
        switch self {
        case .noInput: return "找不到可用的麥克風輸入"
        }
    }
}

/// SoundAnalysis 結果回呼：信心最高的前 3 個分類，以及每個追蹤類別的信心
final class ResultsObserver: NSObject, SNResultsObserving {
    let onResult: ([(String, Double)], [String: Double]) -> Void
    let onFailure: (String) -> Void
    private let trackedIDs = TrackedSound.allCases.map(\.rawValue)
    init(onResult: @escaping ([(String, Double)], [String: Double]) -> Void,
         onFailure: @escaping (String) -> Void) {
        self.onResult = onResult
        self.onFailure = onFailure
    }

    func request(_ request: SNRequest, didProduce result: SNResult) {
        guard let r = result as? SNClassificationResult else { return }
        let top = r.classifications.prefix(3).map { ($0.identifier, $0.confidence) }
        guard !top.isEmpty else { return }
        var tracked: [String: Double] = [:]
        for id in trackedIDs {
            if let c = r.classification(forIdentifier: id) { tracked[id] = c.confidence }
        }
        onResult(top, tracked)
    }
    func request(_ request: SNRequest, didFailWithError error: Error) {
        onFailure(SleepMonitor.describe(error))
    }
}
