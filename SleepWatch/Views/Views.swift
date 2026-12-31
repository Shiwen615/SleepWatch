import SwiftUI
import Charts
import AVFoundation

struct RootView: View {
    @EnvironmentObject var monitor: SleepMonitor
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            MonitorView().tabItem { Label("監測", systemImage: "moon.zzz") }.tag(0)
            HistoryView().tabItem { Label("紀錄", systemImage: "list.bullet") }.tag(1)
            LogView().tabItem { Label("Log", systemImage: "terminal") }.tag(2)
            SettingsView().tabItem { Label("設定", systemImage: "gearshape") }.tag(3)
        }
        // 鬧鐘響了就切到監測頁，「關閉鬧鐘」在那裡（從鎖屏點通知打開時也一樣）
        .onChange(of: monitor.alarmRinging) { ringing in
            if ringing { tab = 0 }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active, monitor.alarmRinging { tab = 0 }
        }
    }
}

// MARK: - 監測頁
struct MonitorView: View {
    @EnvironmentObject var monitor: SleepMonitor
    @EnvironmentObject var store: SessionStore

    /// 剛停止的那一晚，用來跳出起床評分
    @State private var ratingSession: RatingTarget?

    var body: some View {
        VStack(spacing: 24) {
            if monitor.current == nil {
                ScrollView {
                    VStack(spacing: 16) {
                        Image(systemName: "moon.stars")
                            .font(.system(size: 56))
                            .foregroundStyle(.indigo)
                            .padding(.top, 24)
                        Text("把手機放在床墊上、枕頭旁，接上充電器").foregroundStyle(.secondary)
                        TonightCard()
                        AlarmSettingsCard()
                    }
                }
                .scrollDismissesKeyboard(.interactively)
            } else {
                Spacer()
                Image(systemName: "waveform")
                    .font(.system(size: 72))
                    .foregroundStyle(.green)
            }
            if let s = monitor.current {
                Text(timerString(s.duration)).font(.largeTitle.monospacedDigit())
                Text("已記錄 \(s.events.count) 個事件").foregroundStyle(.secondary)
                Text("目前聲音：\(monitor.lastLabel) \(String(format: "%.2f", monitor.lastConfidence))")
                    .font(.caption).foregroundStyle(.secondary)
                Text("體動：\(monitor.lastActivity.map { String(format: "%.1f mg", $0) } ?? "收集中…")")
                    .font(.caption).foregroundStyle(.secondary)
                if let plan = monitor.alarmPlan {
                    Label("鬧鐘 \(plan.windowStart.formatted(date: .omitted, time: .shortened))–\(plan.target.formatted(date: .omitted, time: .shortened))",
                          systemImage: "alarm")
                        .font(.caption).foregroundStyle(.orange)
                    if monitor.systemAlarmActive {
                        Text("系統鬧鐘已排好（跟著鈴聲音量）").font(.caption).foregroundStyle(.secondary)
                    } else if monitor.mediaVolume < SleepMonitor.lowAlarmVolume {
                        Text("媒體音量 \(Int((monitor.mediaVolume * 100).rounded()))%：鬧鈴可能太小聲，按側邊音量鍵調大")
                            .font(.caption.bold()).foregroundStyle(.red)
                    }
                }
                Spacer()
            }
            if monitor.alarmRinging {
                Button {
                    monitor.dismissAlarm()
                } label: {
                    Label("關閉鬧鐘", systemImage: "alarm.waves.left.and.right")
                        .font(.title.bold()).frame(maxWidth: .infinity).padding(.vertical, 28)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .padding(.horizontal)
            }
            Button {
                if monitor.isRunning {
                    if let id = monitor.stop() { ratingSession = RatingTarget(id: id) }
                } else {
                    monitor.start(store: store)
                }
            } label: {
                Text(monitor.isRunning ? "起床，停止監測" : "開始睡覺")
                    .font(.title2.bold()).frame(maxWidth: .infinity).padding()
            }
            .buttonStyle(.borderedProminent)
            .tint(monitor.isRunning ? .orange : .indigo)
            .padding(.horizontal)
            .padding(.bottom, 32)
        }
        .preferredColorScheme(.dark)
        .sheet(item: $ratingSession) { target in
            RatingSheet(sessionID: target.id).environmentObject(store)
        }
    }

    func timerString(_ t: TimeInterval) -> String {
        let s = Int(t); return String(format: "%02d:%02d:%02d", s/3600, s%3600/60, s%60)
    }
}

/// 開始監測前設定智慧鬧鐘
struct AlarmSettingsCard: View {
    @EnvironmentObject var monitor: SleepMonitor
    @AppStorage(AppSettings.alarmEnabledKey) private var enabled = false
    @AppStorage(AppSettings.alarmMinutesKey) private var minutes = AppSettings.defaultAlarmMinutes
    @AppStorage(AppSettings.alarmWindowKey) private var window = AppSettings.defaultAlarmWindow
    @AppStorage(AppSettings.experimentAlarmKitKey) private var systemAlarm = false

    private var time: Binding<Date> {
        Binding(get: {
            Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
        }, set: { d in
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            minutes = (c.hour ?? 7) * 60 + (c.minute ?? 30)
        })
    }

    private var hint: String {
        let latest = String(format: "%02d:%02d", minutes / 60, minutes % 60)
        let how: String
        if systemAlarm && SystemAlarm.isSupported {
            how = "由 iOS 系統鬧鐘響（設定頁的實驗功能），跟著鈴聲音量，在鎖定畫面按停止。"
        } else {
            how = "鈴聲用媒體音量，30 秒內漸強；最晚時間起另有 10 則通知（跟著鈴聲音量）。"
        }
        return "\(windowStartText) 之後偵測到翻身就叫醒，最晚 \(latest) 一定響。\(how)iPhone 內建鬧鐘請設在最晚時間之後幾分鐘，不要同一分鐘。"
    }

    private var windowStartText: String {
        let start = (minutes - window + 24 * 60) % (24 * 60)
        return String(format: "%02d:%02d", start / 60, start % 60)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: $enabled) {
                Label("智慧鬧鐘", systemImage: "alarm")
            }
            if enabled {
                DatePicker("最晚起床", selection: time, displayedComponents: .hourAndMinute)
                Picker("喚醒窗口", selection: $window) {
                    ForEach([10, 20, 30, 45, 60], id: \.self) { Text("\($0) 分鐘").tag($0) }
                }
                Text(verbatim: hint)
                    .font(.caption).foregroundStyle(.secondary)
                Button("試聽鈴聲 5 秒") { monitor.testAlarmSound() }
                    .font(.caption)
            }
        }
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal)
        .onChange(of: enabled) { on in
            guard on else { return }
            Task { @MainActor in
                let ok = await AlarmNotifier.requestAuthorization()
                AppLog.shared.append("通知權限：\(ok ? "已允許" : "未允許（只靠 App 內鈴聲）")")
            }
        }
    }
}

/// 開始監測前填的今晚紀錄。位置會保留到下一晚，其餘開始監測後重設。
struct TonightCard: View {
    @AppStorage(AppSettings.tonightStandardPositionKey) private var standardPosition = true
    @AppStorage(AppSettings.tonightPositionKey) private var position = ""
    @AppStorage(AppSettings.tonightOthersKey) private var others = false
    @AppStorage(AppSettings.tonightTiredKey) private var tired = false
    @AppStorage(AppSettings.tonightNoteKey) private var note = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("今晚", systemImage: "square.and.pencil").font(.headline)
            Toggle("手機在固定位置（床墊上、枕頭旁）", isOn: $standardPosition)
            if !standardPosition {
                TextField("手機放在哪裡", text: $position)
                    .textFieldStyle(.roundedBorder)
            }
            Toggle("有其他人在場", isOn: $others)
            Toggle("很累／晚睡", isOn: $tired)
            TextField("備註（選填）", text: $note)
                .textFieldStyle(.roundedBorder)
            if others || !standardPosition {
                Text("有其他人在場或手機不在固定位置的夜晚，不計入趨勢與基線。")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal)
    }
}

struct RatingTarget: Identifiable { let id: UUID }

/// 停止監測後問一題「昨晚睡得如何 0–10」
struct RatingSheet: View {
    let sessionID: UUID
    @EnvironmentObject var store: SessionStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 20) {
            Text("昨晚睡得如何？").font(.title2.bold())
            Text("0 = 非常差，10 = 非常好").foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
                ForEach(0...10, id: \.self) { v in
                    Button { save(v) } label: {
                        Text("\(v)").font(.title3.monospacedDigit())
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                }
            }
            Button("略過（之後可在紀錄頁補填）") { dismiss() }
                .font(.callout)
        }
        .padding()
        .presentationDetents([.medium])
    }

    private func save(_ v: Int) {
        store.update(sessionID) { s in
            var n = s.notes ?? NightNotes()
            n.rating = v
            s.notes = n
        }
        AppLog.shared.append("起床評分：\(v)/10")
        dismiss()
    }
}

// MARK: - 紀錄
struct HistoryView: View {
    @EnvironmentObject var store: SessionStore
    var body: some View {
        let nights = Dictionary(uniqueKeysWithValues: SnoreMetrics.nights(
            store.sessions, threshold: AppSettings.threshold(for: .snoring)).map { ($0.key, $0) })
        NavigationStack {
            List {
                if store.sessions.filter({ $0.end != nil }).count >= 2 {
                    Section("趨勢") { TrendsView(sessions: store.sessions) }
                }
                Section {
                ForEach(store.sessions) { s in
                    NavigationLink(value: s) {
                        VStack(alignment: .leading) {
                            HStack {
                                Text(s.start.formatted(date: .abbreviated, time: .shortened))
                                if s.end == nil {
                                    Text("監測中").font(.caption).foregroundStyle(.green)
                                } else if s.interrupted == true {
                                    Text("中斷").font(.caption).foregroundStyle(.orange)
                                }
                            }
                            Text(rowSummary(s, nights))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { idx in idx.map { store.sessions[$0] }.forEach(store.delete) }
                }
            }
            .navigationTitle("睡眠紀錄")
            .toolbar {
                ExportMenu(sessions: store.sessions.filter { $0.end != nil }, baseName: "SleepWatch-all")
            }
            .navigationDestination(for: SleepSession.self) { SessionDetailView(session: $0) }
        }
    }

    private func rowSummary(_ s: SleepSession, _ nights: [Date: SnoreMetrics.Night]) -> String {
        let snore: String
        if let n = nights[SnoreMetrics.nightKey(for: s.start)], let ph = n.perHour {
            snore = "打鼾 每小時 \(Int(ph.rounded())) 視窗" + (n.isValid ? "" : "（無效夜）")
        } else {
            snore = "打鼾 \(Int(s.totalSeconds(of: "snoring") / 60)) 分"
        }
        if s.end != nil, let sum = SleepStager.summarize(s) {
            return "睡眠約 \(formatDuration(sum.totalSleep))（粗估）· \(snore)"
        }
        return "在床 \(formatDuration(s.duration)) · \(snore)"
    }
}

/// 檔名用日期，例如 2026-12-24_0330
func fileDate(_ d: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd_HHmm"
    return f.string(from: d)
}

/// 「7 小時 25 分」
func formatDuration(_ t: TimeInterval) -> String {
    let m = Int(t / 60)
    return m >= 60 ? "\(m / 60) 小時 \(m % 60) 分" : "\(m) 分"
}

/// 睡眠圖（hypnogram）
struct HypnogramView: View {
    let summary: SleepSummary
    let domain: ClosedRange<Date>

    var body: some View {
        Chart(summary.segments, id: \.start) { seg in
            BarMark(xStart: .value("開始", seg.start),
                    xEnd: .value("結束", seg.end),
                    y: .value("階段", seg.stage.displayName))
            .foregroundStyle(color(seg.stage))
        }
        .chartYScale(domain: SleepStage.allCases.map(\.displayName))
        .chartXScale(domain: domain)
        .frame(height: 150)
    }

    private func color(_ s: SleepStage) -> Color {
        switch s {
        case .awake: return .orange
        case .moving: return .cyan
        case .quiet: return .indigo
        }
    }
}

struct SessionDetailView: View {
    let session: SleepSession
    @EnvironmentObject var monitor: SleepMonitor
    @EnvironmentObject var store: SessionStore
    @StateObject private var player = ClipPlayer()

    private var summary: SleepSummary? { SleepStager.summarize(session) }
    private var domain: ClosedRange<Date> {
        let end = max(session.end ?? Date(), session.start.addingTimeInterval(60))
        return session.start...end
    }

    var body: some View {
        List {
            if let sum = summary {
                Section {
                    HypnogramView(summary: sum, domain: domain)
                    LabeledContent("入睡（粗估）", value: sum.sleepOnset?.formatted(date: .omitted, time: .shortened) ?? "—")
                    LabeledContent("起床（粗估）", value: sum.wakeTime?.formatted(date: .omitted, time: .shortened) ?? "—")
                    LabeledContent("總睡眠（粗估）", value: formatDuration(sum.totalSleep))
                    ForEach(SleepStage.allCases, id: \.self) { st in
                        LabeledContent(st.displayName, value: formatDuration(sum.time[st] ?? 0))
                    }
                    if let target = session.alarmTarget {
                        LabeledContent("鬧鐘", value: alarmText(target))
                    }
                } header: {
                    Text("睡眠與體動（粗估）")
                } footer: {
                    Text("依手機在床墊上感測到的體動推估。安靜：這 30 秒沒有動作；有動作：有動作但不多；清醒：動作很多或在說話，入睡前與起床後也算。總睡眠是安靜加有動作，躺著沒動的清醒也會算進去。這些狀態不代表睡眠深淺。")
                }
            }
            if let n = SnoreMetrics.night(containing: session, in: store.sessions,
                                          threshold: AppSettings.threshold(for: .snoring)) {
                SnoreNightSection(night: n)
            }
            if session.end != nil {
                NightNotesSection(sessionID: session.id)
            }
            Section("時間軸") {
                Chart(session.events) { e in
                    BarMark(xStart: .value("開始", e.start),
                            xEnd: .value("結束", max(e.end, e.start.addingTimeInterval(20))),
                            y: .value("類別", TrackedSound.displayName(for: e.label)))
                    .foregroundStyle(by: .value("類別", e.label))
                }
                .chartXScale(domain: domain)
                .frame(height: 180)
            }
            if let motion = session.motion, !motion.isEmpty {
                Section("體動（milli-g）") {
                    Chart(motion, id: \.start) { m in
                        AreaMark(x: .value("時間", m.start),
                                 y: .value("活動量", m.activity))
                        .foregroundStyle(.teal.opacity(0.6))
                        .interpolationMethod(.stepEnd)
                    }
                    .chartXScale(domain: domain)
                    .frame(height: 140)
                    LabeledContent("紀錄筆數", value: "\(motion.count)（每 30 秒）")
                }
            }
            Section("統計") {
                ForEach(TrackedSound.allCases, id: \.self) { t in
                    LabeledContent(t.displayName,
                                   value: "\(session.events.filter { $0.label == t.rawValue }.count) 次 / \(Int(session.totalSeconds(of: t.rawValue))) 秒")
                }
            }
            Section {
                ForEach(live.events) { e in
                    eventRow(e)
                }
            } header: {
                Text("事件（點一下播放）")
            } footer: {
                if let t = verdictTally {
                    Text(t)
                } else if session.end != nil {
                    Text("聽完片段後可以標記「是打鼾／不是／不確定」，用來估計誤報率。")
                }
            }
            if let c = session.conditions {
                Section("偵測條件（自動記錄）") {
                    LabeledContent("偵測規則", value: "v\(c.detectorVersion)")
                    LabeledContent("打鼾門檻", value: String(format: "%.2f", c.thresholds["snoring"] ?? 0))
                    LabeledContent("增益對照", value: c.boostCompare ? "開" : "關")
                    LabeledContent("iOS", value: c.osVersion)
                    LabeledContent("麥克風", value: c.micInput)
                    LabeledContent("App", value: "\(c.appVersion) · run #\(c.buildRun) · \(c.buildCommit)")
                }
            }
        }
        .navigationTitle(session.start.formatted(date: .abbreviated, time: .omitted))
        .toolbar {
            ExportMenu(sessions: [session], baseName: "SleepWatch-\(fileDate(session.start))")
        }
        .onDisappear { player.stop() }
        .alert("無法播放", isPresented: Binding(get: { player.errorMessage != nil },
                                             set: { if !$0 { player.errorMessage = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(player.errorMessage ?? "")
        }
    }

    /// store 裡最新的這一筆（標記片段後立即反映）
    private var live: SleepSession { store.session(session.id) ?? session }

    @ViewBuilder
    private func eventRow(_ e: SoundEvent) -> some View {
        let isPlaying = e.clipFile != nil && player.playingFile == e.clipFile
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if isPlaying {
                    Image(systemName: "speaker.wave.2.fill").foregroundStyle(.green)
                }
                Text(TrackedSound.displayName(for: e.label))
                if e.boostOnly == true {
                    Text("僅增益").font(.caption2).padding(.horizontal, 4)
                        .background(Color.purple.opacity(0.3), in: Capsule())
                }
                Text(eventDetail(e))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text(e.start.formatted(date: .omitted, time: .standard)).monospacedDigit()
                if e.clipFile != nil {
                    Image(systemName: isPlaying ? "stop.circle.fill" : "play.circle")
                        .foregroundStyle(isPlaying ? Color.green : Color.accentColor)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { play(e) }
            if isPlaying {
                ProgressView(value: min(player.elapsed, player.duration),
                             total: max(player.duration, 0.1))
                    .tint(.green)
                Text("播放中 \(Int(player.elapsed)) / \(Int(player.duration.rounded())) 秒")
                    .font(.caption).monospacedDigit().foregroundStyle(.green)
            }
            if e.clipFile != nil, e.label == TrackedSound.snoring.rawValue, session.end != nil {
                HStack(spacing: 8) {
                    ForEach(SoundEvent.Verdict.allCases, id: \.self) { v in
                        Button(v.displayName) { setVerdict(e, v) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .tint(e.verdict == v ? verdictColor(v) : .gray)
                    }
                }
            }
        }
        .listRowBackground(isPlaying ? Color.green.opacity(0.12) : nil)
        .contextMenu {
            if let f = e.clipFile {
                ShareLink(item: SessionStore.clipsDir.appendingPathComponent(f)) {
                    Label("分享片段", systemImage: "square.and.arrow.up")
                }
            }
        }
    }

    private func verdictColor(_ v: SoundEvent.Verdict) -> Color {
        switch v {
        case .real: return .green
        case .notReal: return .red
        case .unsure: return .yellow
        }
    }

    private func setVerdict(_ e: SoundEvent, _ v: SoundEvent.Verdict) {
        let newValue: SoundEvent.Verdict? = e.verdict == v ? nil : v   // 再點一次取消
        store.update(session.id) { s in
            if let i = s.events.firstIndex(where: { $0.id == e.id }) { s.events[i].verdict = newValue }
        }
        AppLog.shared.append("標記 \(e.start.formatted(date: .omitted, time: .standard)) \(e.boostOnly == true ? "僅增益" : "")打鼾片段：\(newValue?.displayName ?? "取消")")
    }

    /// 「已標記 12 段：是 9、不是 2、不確定 1（僅增益：是 1、不是 3）」
    private var verdictTally: String? {
        let marked = live.events.filter { $0.verdict != nil }
        guard !marked.isEmpty else { return nil }
        func tally(_ es: [SoundEvent]) -> String {
            SoundEvent.Verdict.allCases.map { v in "\(v.displayName) \(es.filter { $0.verdict == v }.count)" }
                .joined(separator: "、")
        }
        let normal = marked.filter { $0.boostOnly != true }
        let boost = marked.filter { $0.boostOnly == true }
        var text = "已標記 \(marked.count) 段：\(tally(normal))"
        if !boost.isEmpty { text += "（僅增益：\(tally(boost))）" }
        return text
    }

    func alarmText(_ target: Date) -> String {
        let t = { (d: Date) in d.formatted(date: .omitted, time: .shortened) }
        guard let fired = session.alarmFired else { return "設定 \(t(target))，沒有響" }
        return "\(t(fired)) 響（\(session.alarmReason ?? "")）"
    }

    /// 例如「0.73 · 24 聲 · 6 分 10 秒」
    func eventDetail(_ e: SoundEvent) -> String {
        var parts = [String(format: "%.2f", e.peakConfidence)]
        if let h = e.hits, h > 1 { parts.append("\(h) 聲") }
        let d = e.end.timeIntervalSince(e.start)
        if d >= 60 {
            parts.append("\(Int(d) / 60) 分 \(Int(d) % 60) 秒")
        } else if d >= 1 {
            parts.append("\(Int(d)) 秒")
        }
        return parts.joined(separator: " · ")
    }

    func play(_ e: SoundEvent) {
        guard let f = e.clipFile else {
            AppLog.shared.append("這個事件沒有片段（超過每晚或同類上限，或已過期）")
            return
        }
        player.toggle(f, monitoring: monitor.isRunning)
    }
}

/// 詳細頁的「打鼾指標」（同一晚的紀錄合併計算）
struct SnoreNightSection: View {
    let night: SnoreMetrics.Night

    private func fmt(_ x: Double?) -> String { x.map { String(format: "%.1f", $0) } ?? "—" }

    var body: some View {
        Section {
            LabeledContent("每小時超標視窗", value: fmt(night.perHour))
            LabeledContent("每小時聲數", value: fmt(night.hitsPerHour))
            LabeledContent("分析覆蓋", value: "\(Int(night.coverage * 100))%（\(formatDuration(night.monitored))）")
            if let b = night.boostPerHour {
                LabeledContent("增益版每小時超標視窗", value: fmt(b))
            }
            if let fg = night.foregroundFraction {
                LabeledContent("螢幕亮著（App 在前景）", value: "\(Int((fg * 100).rounded()))%")
            }
            if night.sessions.count > 1 {
                LabeledContent("合併紀錄", value: "\(night.sessions.count) 筆")
            }
            if night.isValid {
                Label("有效夜", systemImage: "checkmark.seal").foregroundStyle(.green)
            } else {
                ForEach(night.invalidReasons, id: \.self) { r in
                    Label(r, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
            }
        } header: {
            Text("打鼾指標")
        } footer: {
            Text("信心 ≥ \(String(format: "%.2f", night.threshold)) 的分類視窗換算成每小時幾個（每 0.75 秒一個視窗），不受睡眠長短影響。中斷後重開的紀錄以中午 12 點為界合併成一晚。無效夜不計入趨勢平均。")
        }
    }
}

/// 詳細頁的「當晚紀錄」：事後補填評分、有沒有人在場等。直接改 store 裡的那一筆。
struct NightNotesSection: View {
    let sessionID: UUID
    @EnvironmentObject var store: SessionStore
    @State private var noteDraft = ""
    @State private var positionDraft = ""

    private var notes: NightNotes { store.session(sessionID)?.notes ?? NightNotes() }

    private func binding<T>(_ kp: WritableKeyPath<NightNotes, T>) -> Binding<T> {
        Binding(get: { notes[keyPath: kp] },
                set: { v in
                    store.update(sessionID) { s in
                        var n = s.notes ?? NightNotes()
                        n[keyPath: kp] = v
                        s.notes = n
                    }
                })
    }

    private func saveText() {
        let note = noteDraft.trimmingCharacters(in: .whitespaces)
        let pos = positionDraft.trimmingCharacters(in: .whitespaces)
        guard note != notes.note || (!pos.isEmpty && pos != notes.phonePosition) else { return }
        store.update(sessionID) { s in
            var n = s.notes ?? NightNotes()
            n.note = note
            if !pos.isEmpty { n.phonePosition = pos }
            s.notes = n
        }
    }

    var body: some View {
        Section {
            Picker("睡得如何（0–10）", selection: binding(\.rating)) {
                Text("未填").tag(Int?.none)
                ForEach(0...10, id: \.self) { Text("\($0)").tag(Int?.some($0)) }
            }
            Toggle("有其他人在場", isOn: binding(\.othersPresent))
            Toggle("很累／晚睡", isOn: binding(\.tired))
            TextField("手機位置", text: $positionDraft)
                .onSubmit(saveText)
            TextField("備註", text: $noteDraft)
                .onSubmit(saveText)
        } header: {
            Text("當晚紀錄")
        } footer: {
            Text("有其他人在場時，打鼾可能不是你的，這晚不計入趨勢與基線。")
        }
        .onAppear {
            noteDraft = notes.note
            positionDraft = notes.phonePosition
        }
        .onDisappear(perform: saveText)
    }
}

// MARK: - App 內 Log（Windows 上沒有 Xcode console，用這頁除錯）
struct LogView: View {
    @EnvironmentObject var log: AppLog
    /// nil = 即時（記憶體內最近 300 行）；否則為 log 檔檔名
    @State private var selectedFile: String?
    @State private var files: [URL] = []
    /// 只看重點：藏起每 10 分鐘的例行心跳，整晚的 log 才貼得完
    @AppStorage("log.highlightsOnly") private var highlightsOnly = false

    private var selectedURL: URL? {
        selectedFile.flatMap { name in files.first { $0.lastPathComponent == name } }
    }

    private var allLines: [String] {
        if let url = selectedURL {
            return log.contents(of: url).components(separatedBy: "\n").filter { !$0.isEmpty }
        }
        return log.lines
    }

    private var shownLines: [String] {
        highlightsOnly ? allLines.filter { !AppLog.isRoutine($0) } : allLines
    }

    private var text: String { shownLines.joined(separator: "\n") }

    private var sourceHint: String {
        if selectedFile == nil {
            return "即時：記憶體內最近 \(AppLog.maxLines) 行，看不到整晚；整晚請選上面的日期。顯示 \(shownLines.count) 行"
        }
        return "整晚的 log 檔。顯示 \(shownLines.count) / \(allLines.count) 行"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("來源", selection: $selectedFile) {
                    Text("即時").tag(String?.none)
                    ForEach(files, id: \.lastPathComponent) { url in
                        Text(url.deletingPathExtension().lastPathComponent)
                            .tag(Optional(url.lastPathComponent))
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                Toggle("只看重點（藏起例行心跳）", isOn: $highlightsOnly)
                    .font(.footnote)
                    .padding(.horizontal)
                    .padding(.top, 6)
                Text(verbatim: sourceHint)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                ScrollView {
                    Text(text)
                        .font(.caption.monospaced())
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding()
                }
            }
            .navigationTitle("Log")
            .toolbar {
                if let url = selectedURL {
                    // 整個檔案（不受「只看重點」影響），貼不下時用這個
                    ShareLink(item: url) { Label("分享檔案", systemImage: "doc") }
                }
                ShareLink(item: text)
            }
            .onAppear { files = log.files() }
        }
    }
}
