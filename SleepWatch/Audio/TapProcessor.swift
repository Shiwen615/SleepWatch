import AVFoundation
import SoundAnalysis

/// 麥克風 tap 端的所有狀態。所有可變狀態只在 `queue` 上存取，
/// 因此可以安全地從音訊執行緒與 MainActor 呼叫。
final class TapProcessor: @unchecked Sendable {
    private let queue = DispatchQueue(label: "sleepwatch.analysis")

    // 以下只在 queue 上存取
    private var analyzer: SNAudioStreamAnalyzer?
    private var framePosition: AVAudioFramePosition = 0
    private var bufferCount = 0
    private var clipFile: AVAudioFile?
    private var clipURL: URL?
    private var clipEndsAt: Date?
    /// 最近幾秒的 buffer，片段開始時先寫進去，讓片段包含觸發事件的那段聲音
    private var preroll: [AVAudioPCMBuffer] = []
    private var prerollFrames: AVAudioFrameCount = 0
    private let prerollSeconds: Double = 3

    /// 片段寫完（檔案已關閉）時在 queue 上呼叫
    var onClipFinished: (@Sendable (URL) -> Void)?

    /// 換上新的 analyzer（重新啟動 pipeline 時使用），frame 位置從 0 重新計算
    func setAnalyzer(_ a: SNAudioStreamAnalyzer?) {
        queue.sync {
            analyzer?.completeAnalysis()
            analyzer = a
            framePosition = 0
            preroll.removeAll()     // 重建 pipeline 時格式可能改變
            prerollFrames = 0
        }
    }

    /// 由音訊 tap 呼叫
    func process(_ buffer: AVAudioPCMBuffer) {
        queue.async { [self] in
            bufferCount += 1
            analyzer?.analyze(buffer, atAudioFramePosition: framePosition)
            framePosition += AVAudioFramePosition(buffer.frameLength)
            if clipFile != nil {
                writeClip(buffer)
            } else {
                keepPreroll(buffer)
            }
        }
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
