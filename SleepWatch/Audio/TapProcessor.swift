import AVFoundation
import SoundAnalysis

/// 麥克風 tap 端的所有狀態。所有可變狀態只在 `queue` 上存取，
/// 因此可以安全地從音訊執行緒與 MainActor 呼叫。
final class TapProcessor: @unchecked Sendable {
    private let queue = DispatchQueue(label: "sleepwatch.analysis")

    // 以下只在 queue 上存取
    private var analyzer: SNAudioStreamAnalyzer?
    /// 對照實驗：同一段音訊放大後送進第二個 analyzer，只用來比較信心，不產生事件
    private var boostedAnalyzer: SNAudioStreamAnalyzer?
    static let boostGain: Float = 10       // +20 dB
    private var framePosition: AVAudioFramePosition = 0
    private var bufferCount = 0
    private var clipFile: AVAudioFile?
    private var clipURL: URL?
    private var clipEndsAt: Date?
    /// 最近幾秒的 buffer，片段開始時先寫進去，讓片段包含觸發事件的那段聲音
    private var preroll: [AVAudioPCMBuffer] = []
    private var prerollFrames: AVAudioFrameCount = 0
    private let prerollSeconds: Double = 3
    // 音量統計（心跳區間內），線性振幅
    private var levelPeak: Float = 0
    private var levelRMSSum: Double = 0
    private var levelCount = 0
    private var recentPeak: Float = 0      // 最近約 2 秒的峰值，事件偵測時寫進 log
    private var recentPeakAt = Date.distantPast

    /// 片段寫完（檔案已關閉）時在 queue 上呼叫
    var onClipFinished: (@Sendable (URL) -> Void)?

    /// 換上新的 analyzer（重新啟動 pipeline 時使用），frame 位置從 0 重新計算
    func setAnalyzer(_ a: SNAudioStreamAnalyzer?, boosted b: SNAudioStreamAnalyzer? = nil) {
        queue.sync {
            analyzer?.completeAnalysis()
            boostedAnalyzer?.completeAnalysis()
            analyzer = a
            boostedAnalyzer = b
            framePosition = 0
            preroll.removeAll()     // 重建 pipeline 時格式可能改變
            prerollFrames = 0
        }
    }

    /// 由音訊 tap 呼叫
    func process(_ buffer: AVAudioPCMBuffer) {
        queue.async { [self] in
            bufferCount += 1
            measure(buffer)
            let pos = framePosition
            analyzer?.analyze(buffer, atAudioFramePosition: pos)
            if let b = boostedAnalyzer, let louder = Self.gained(buffer, by: Self.boostGain) {
                b.analyze(louder, atAudioFramePosition: pos)
            }
            framePosition += AVAudioFramePosition(buffer.frameLength)
            if clipFile != nil {
                writeClip(buffer)
            } else {
                keepPreroll(buffer)
            }
        }
    }

    /// 回傳心跳區間內的 (峰值 dBFS, 平均 RMS dBFS) 並歸零
    func takeLevelStats() -> (peak: Double, rms: Double) {
        queue.sync {
            let peak = Self.dB(Double(levelPeak))
            let rms = levelCount > 0 ? Self.dB(levelRMSSum / Double(levelCount)) : -120
            levelPeak = 0; levelRMSSum = 0; levelCount = 0
            return (peak, rms)
        }
    }

    /// 最近約 2 秒內的峰值 dBFS
    var recentPeakDB: Double { queue.sync { Self.dB(Double(recentPeak)) } }

    static func dB(_ x: Double) -> Double { x > 0 ? max(20 * log10(x), -120) : -120 }

    private func measure(_ buffer: AVAudioPCMBuffer) {
        guard let ch = buffer.floatChannelData, buffer.frameLength > 0 else { return }
        let n = Int(buffer.frameLength)
        var peak: Float = 0
        var sum: Float = 0
        for i in 0..<n {
            let v = ch[0][i]
            peak = max(peak, abs(v))
            sum += v * v
        }
        levelPeak = max(levelPeak, peak)
        levelRMSSum += Double((sum / Float(n)).squareRoot())
        levelCount += 1
        let now = Date()
        if now.timeIntervalSince(recentPeakAt) > 2 { recentPeak = 0 }
        if peak >= recentPeak { recentPeak = peak; recentPeakAt = now }
    }

    /// 停用對照 analyzer（它失敗時呼叫，不影響主要分析）
    func dropBoosted() {
        queue.sync {
            boostedAnalyzer?.completeAnalysis()
            boostedAnalyzer = nil
        }
    }

    /// 放大後的複本（硬限幅在 ±1）
    static func gained(_ b: AVAudioPCMBuffer, by gain: Float) -> AVAudioPCMBuffer? {
        guard let src = b.floatChannelData, b.frameLength > 0,
              let out = AVAudioPCMBuffer(pcmFormat: b.format, frameCapacity: b.frameLength),
              let dst = out.floatChannelData else { return nil }
        out.frameLength = b.frameLength
        let n = Int(b.frameLength)
        for c in 0..<Int(b.format.channelCount) {
            for i in 0..<n { dst[c][i] = max(-1, min(1, src[c][i] * gain)) }
        }
        return out
    }

    var buffersProcessed: Int { queue.sync { bufferCount } }

    var isRecordingClip: Bool { queue.sync { clipFile != nil } }

    /// 開始錄一段片段；已有片段在錄時回傳 false（一次只錄一段）
    func beginClip(url: URL, settings: [String: Any], format: AVAudioFormat, until end: Date) -> Bool {
        queue.sync {
            guard clipFile == nil else { return false }
            do {
                clipFile = try AVAudioFile(forWriting: url, settings: settings,
                                           commonFormat: format.commonFormat,
                                           interleaved: format.isInterleaved)
                clipURL = url
                clipEndsAt = end
                do {
                    for b in preroll where b.format == format {
                        try clipFile?.write(from: b)
                    }
                } catch {
                    AppLog.post("片段 pre-roll 寫入失敗：\(error.localizedDescription)")
                }
                preroll.removeAll()
                prerollFrames = 0
                return true
            } catch {
                AppLog.post("片段建立失敗：\(error.localizedDescription)")
                return false
            }
        }
    }

    /// 立即結束目前片段
    func finishClip() {
        queue.sync { closeClip() }
    }

    private func keepPreroll(_ buffer: AVAudioPCMBuffer) {
        preroll.append(buffer)
        prerollFrames += buffer.frameLength
        let limit = AVAudioFrameCount(buffer.format.sampleRate * prerollSeconds)
        while prerollFrames > limit, preroll.count > 1 {
            prerollFrames -= preroll.removeFirst().frameLength
        }
    }

    private func writeClip(_ buffer: AVAudioPCMBuffer) {
        guard let f = clipFile, let ends = clipEndsAt else { return }
        do {
            try f.write(from: buffer)
        } catch {
            AppLog.post("片段寫入失敗：\(error.localizedDescription)")
            closeClip()
            return
        }
        if Date() >= ends { closeClip() }
    }

    private func closeClip() {
        guard clipFile != nil else { return }
        clipFile = nil          // 釋放即關閉檔案
        clipEndsAt = nil
        if let url = clipURL { onClipFinished?(url) }
        clipURL = nil
    }
}
