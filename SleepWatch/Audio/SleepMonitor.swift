import AVFoundation
import SoundAnalysis
import Foundation

/// 整晚錄音 + SoundAnalysis 即時分類。
/// 只在偵測到事件時存 10 秒音檔，不保留整晚錄音。
@MainActor
final class SleepMonitor: NSObject, ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var current: SleepSession?
    @Published private(set) var lastLabel: String = "—"
    @Published private(set) var lastConfidence: Double = 0
    @Published var log: [String] = []

    /// 判定為事件的信心門檻
    var threshold: Double = 0.6
    /// 事件結束後多久沒再偵測到就關閉事件（秒）
    let eventGap: TimeInterval = 4
    let clipLength: TimeInterval = 10

    private let engine = AVAudioEngine()
    private var analyzer: SNAudioStreamAnalyzer?
    private let analysisQueue = DispatchQueue(label: "sleepwatch.analysis")
    private var observer: ResultsObserver?

    // 事件狀態
    private var openEvents: [String: SoundEvent] = [:]
    // 音檔錄製狀態（只在 analysisQueue / audio tap 存取）
    private nonisolated(unsafe) var clipFile: AVAudioFile?
    private nonisolated(unsafe) var clipEndsAt: Date?

    func start() {
        guard !isRunning else { return }
        AVAudioSession.sharedInstance().requestRecordPermission { [weak self] granted in
            Task { @MainActor in
                guard let self else { return }
                if granted { self.startEngine() } else { self.append("沒有麥克風權限") }
            }
        }
    }

    private func startEngine() {
        do {
            let session = AVAudioSession.sharedInstance()
            // .playAndRecord + mixWithOthers 讓 App 在背景/鎖屏時持續運作
            try session.setCategory(.playAndRecord, mode: .measurement,
                                    options: [.mixWithOthers, .defaultToSpeaker])
            try session.setActive(true)

            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            let analyzer = SNAudioStreamAnalyzer(format: format)
            let request = try SNClassifySoundRequest(classifierIdentifier: .version1)
            request.windowDuration = CMTime(seconds: 1.5, preferredTimescale: 48_000)
            request.overlapFactor = 0.5

            let obs = ResultsObserver { [weak self] label, conf in
                Task { @MainActor in self?.handle(label: label, confidence: conf) }
            }
            try analyzer.add(request, withObserver: obs)
            self.analyzer = analyzer
            self.observer = obs

            input.installTap(onBus: 0, bufferSize: 8192, format: format) { [weak self] buffer, time in
                guard let self else { return }
                self.analysisQueue.async {
                    analyzer.analyze(buffer, atAudioFramePosition: time.sampleTime)
                    self.writeClipIfNeeded(buffer)
                }
            }
            try engine.start()

            current = SleepSession(start: Date())
            isRunning = true
            UIApplicationIdle.disable()
            append("開始監測，格式 \(Int(format.sampleRate)) Hz")
        } catch {
            append("啟動失敗：\(error.localizedDescription)")
        }
    }

    func stop(saveTo store: SessionStore) {
        guard isRunning else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        analyzer?.completeAnalysis()
        analyzer = nil
        try? AVAudioSession.sharedInstance().setActive(false)
        // 關閉所有未結束的事件
        for (_, e) in openEvents { current?.events.append(e) }
        openEvents.removeAll()
        analysisQueue.sync { clipFile = nil; clipEndsAt = nil }
        current?.end = Date()
        if let s = current { store.save(s) }
        current = nil
        isRunning = false
        UIApplicationIdle.enable()
        append("停止監測")
    }

    // MARK: - 事件處理

    private func handle(label: String, confidence: Double) {
        lastLabel = label
        lastConfidence = confidence
        let now = Date()

        // 關閉逾時的事件
        for (key, e) in openEvents where now.timeIntervalSince(e.end) > eventGap {
            current?.events.append(e)
            openEvents[key] = nil
        }

        guard TrackedSound(rawValue: label) != nil, confidence >= threshold else { return }

        if var e = openEvents[label] {
            e.end = now
            e.peakConfidence = max(e.peakConfidence, confidence)
            openEvents[label] = e
        } else {
            let clip = startClip(label: label, at: now)
            openEvents[label] = SoundEvent(label: label, start: now, end: now,
                                           peakConfidence: confidence, clipFile: clip)
            append("偵測到 \(label) (\(String(format: "%.2f", confidence)))")
        }
    }

    private func startClip(label: String, at date: Date) -> String? {
        let name = "\(label)_\(Int(date.timeIntervalSince1970)).caf"
        let url = SessionStore.clipsDir.appendingPathComponent(name)
        let format = engine.inputNode.outputFormat(forBus: 0)
        let ends = date.addingTimeInterval(clipLength)
        var ok = false
        analysisQueue.sync {
            guard clipFile == nil else { return }   // 一次只錄一段
            if let f = try? AVAudioFile(forWriting: url, settings: format.settings) {
                clipFile = f; clipEndsAt = ends; ok = true
            }
        }
        return ok ? name : nil
    }

    private nonisolated func writeClipIfNeeded(_ buffer: AVAudioPCMBuffer) {
        guard let f = clipFile, let ends = clipEndsAt else { return }
        try? f.write(from: buffer)
        if Date() >= ends { clipFile = nil; clipEndsAt = nil }
    }

    private func append(_ s: String) {
        let t = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        log.append("[\(t)] \(s)")
        if log.count > 300 { log.removeFirst(log.count - 300) }
    }
}

/// SoundAnalysis 結果回呼，只回傳信心最高的分類
final class ResultsObserver: NSObject, SNResultsObserving {
    let onResult: (String, Double) -> Void
    init(onResult: @escaping (String, Double) -> Void) { self.onResult = onResult }

    func request(_ request: SNRequest, didProduce result: SNResult) {
        guard let r = result as? SNClassificationResult,
              let top = r.classifications.first else { return }
        onResult(top.identifier, top.confidence)
    }
    func request(_ request: SNRequest, didFailWithError error: Error) {
        print("SoundAnalysis error: \(error)")
    }
}

import UIKit
/// 監測中避免螢幕自動鎖定造成麥克風中斷（使用者仍可手動鎖屏，背景音訊模式會維持錄音）
enum UIApplicationIdle {
    @MainActor static func disable() { UIApplication.shared.isIdleTimerDisabled = true }
    @MainActor static func enable() { UIApplication.shared.isIdleTimerDisabled = false }
}
