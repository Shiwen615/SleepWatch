import SwiftUI
import Charts
import AVFoundation

struct RootView: View {
    var body: some View {
        TabView {
            MonitorView().tabItem { Label("監測", systemImage: "moon.zzz") }
            HistoryView().tabItem { Label("紀錄", systemImage: "list.bullet") }
            LogView().tabItem { Label("Log", systemImage: "terminal") }
            SettingsView().tabItem { Label("設定", systemImage: "gearshape") }
        }
    }
}

// MARK: - 監測頁
struct MonitorView: View {
    @EnvironmentObject var monitor: SleepMonitor
    @EnvironmentObject var store: SessionStore

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: monitor.isRunning ? "waveform" : "moon.stars")
                .font(.system(size: 72))
                .foregroundStyle(monitor.isRunning ? .green : .indigo)
            if let s = monitor.current {
                Text(timerString(s.duration)).font(.largeTitle.monospacedDigit())
                Text("已記錄 \(s.events.count) 個事件").foregroundStyle(.secondary)
                Text("目前聲音：\(monitor.lastLabel) \(String(format: "%.2f", monitor.lastConfidence))")
                    .font(.caption).foregroundStyle(.secondary)
                Text("體動：\(monitor.lastActivity.map { String(format: "%.1f mg", $0) } ?? "收集中…")")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("把手機放在床墊上、枕頭旁，接上充電器").foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                monitor.isRunning ? monitor.stop() : monitor.start(store: store)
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
    }

    func timerString(_ t: TimeInterval) -> String {
        let s = Int(t); return String(format: "%02d:%02d:%02d", s/3600, s%3600/60, s%60)
    }
}

// MARK: - 紀錄
struct HistoryView: View {
    @EnvironmentObject var store: SessionStore
    var body: some View {
        NavigationStack {
            List {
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
                            Text("\(Int(s.duration/3600)) 小時 \(Int(s.duration)%3600/60) 分 · 打鼾 \(Int(s.totalSeconds(of: "snoring")/60)) 分鐘")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { idx in idx.map { store.sessions[$0] }.forEach(store.delete) }
            }
            .navigationTitle("睡眠紀錄")
            .navigationDestination(for: SleepSession.self) { SessionDetailView(session: $0) }
        }
    }
}

struct SessionDetailView: View {
    let session: SleepSession
    @EnvironmentObject var monitor: SleepMonitor
    @State private var player: AVAudioPlayer?

    var body: some View {
        List {
            Section("時間軸") {
                Chart(session.events) { e in
                    BarMark(xStart: .value("開始", e.start),
                            xEnd: .value("結束", max(e.end, e.start.addingTimeInterval(20))),
                            y: .value("類別", TrackedSound.displayName(for: e.label)))
                    .foregroundStyle(by: .value("類別", e.label))
                }
                .chartXScale(domain: session.start...(session.end ?? Date()))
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
                    .chartXScale(domain: session.start...(session.end ?? Date()))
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
            Section("事件（點一下播放）") {
                ForEach(session.events) { e in
                    Button { play(e) } label: {
                        HStack {
                            Text(TrackedSound.displayName(for: e.label))
                            Spacer()
                            Text(e.start.formatted(date: .omitted, time: .standard)).monospacedDigit()
                            if e.clipFile != nil { Image(systemName: "play.circle") }
                        }
                    }
                }
            }
        }
        .navigationTitle(session.start.formatted(date: .abbreviated, time: .omitted))
    }

    func play(_ e: SoundEvent) {
        guard let f = e.clipFile else { return }
        // 監測中不能切 category，否則會中斷錄音；.playAndRecord 本身就能播放
        if !monitor.isRunning {
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            try? AVAudioSession.sharedInstance().setActive(true)
        }
        let url = SessionStore.clipsDir.appendingPathComponent(f)
        do {
            player = try AVAudioPlayer(contentsOf: url)
            player?.play()
        } catch {
            AppLog.shared.append("播放失敗 \(f)：\(error.localizedDescription)")
        }
    }
}

// MARK: - App 內 Log（Windows 上沒有 Xcode console，用這頁除錯）
struct LogView: View {
    @EnvironmentObject var log: AppLog
    /// nil = 即時（記憶體內最近 300 行）；否則為 log 檔檔名
    @State private var selectedFile: String?
    @State private var files: [URL] = []

    private var text: String {
        if let name = selectedFile, let url = files.first(where: { $0.lastPathComponent == name }) {
            return log.contents(of: url)
        }
        return log.lines.joined(separator: "\n")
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
                ShareLink(item: text)
            }
            .onAppear { files = log.files() }
        }
    }
}
