import AVFoundation

/// 播放事件片段。
/// 片段是在 `.measurement` 模式（無自動增益）錄的，夜裡的聲音通常很小聲，
/// 所以播放前先把峰值正規化到 -1 dBFS（最多放大 +40 dB），寫成暫存 .caf 再播。
@MainActor
final class ClipPlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var playingFile: String?
    @Published var errorMessage: String?

    private var player: AVAudioPlayer?

    enum ClipError: LocalizedError {
        case empty, silent
        var errorDescription: String? {
            switch self {
            case .empty: return "片段是空的（0 個 frame）"
            case .silent: return "片段完全無聲"
            }
        }
    }

    func toggle(_ file: String, monitoring: Bool) {
        if playingFile == file { stop(); return }
        stop()
        let url = SessionStore.clipsDir.appendingPathComponent(file)
        guard FileManager.default.fileExists(atPath: url.path) else {
            fail("找不到片段檔 \(file)（可能已過期被清除）")
            return
        }
        let session = AVAudioSession.sharedInstance()
        do {
            // 監測中不能切 category，否則會中斷錄音；.playAndRecord + defaultToSpeaker 本身就能播放
            if !monitoring {
                try session.setCategory(.playback, mode: .default, options: [])
                try session.setActive(true)
            }
            let (playURL, info) = try Self.normalized(url)
            let p = try AVAudioPlayer(contentsOf: playURL)
            p.delegate = self
            p.volume = 1
            p.prepareToPlay()
            guard p.play() else {
                fail("播放失敗 \(file)：play() 回傳 false（category=\(session.category.rawValue)）")
                return
            }
            player = p
            playingFile = file
            let out = session.currentRoute.outputs.map(\.portName).joined(separator: ",")
            AppLog.shared.append("播放 \(file)：\(info)，輸出 \(out)")
        } catch {
            fail("播放失敗 \(file)：\(SleepMonitor.describe(error))")
        }
    }

    func stop() {
        player?.stop()
        player = nil
        playingFile = nil
    }

    private func fail(_ msg: String) {
        AppLog.shared.append(msg)
        errorMessage = msg
        playingFile = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.playingFile = nil
            self.player = nil
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        let msg = "播放解碼錯誤：\(error.map { SleepMonitor.describe($0) } ?? "未知")"
        Task { @MainActor in self.fail(msg) }
    }

    /// 讀進片段、算峰值、放大後寫成暫存檔。回傳要播的 URL 與描述。
    nonisolated static func normalized(_ url: URL) throws -> (URL, String) {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let frames = AVAudioFrameCount(file.length)
        guard frames > 0,
              let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { throw ClipError.empty }
        try file.read(into: buf)
        let n = Int(buf.frameLength)
        guard n > 0 else { throw ClipError.empty }
        let duration = Double(n) / format.sampleRate
        guard let ch = buf.floatChannelData else {
            return (url, String(format: "%.1f 秒（非 float 格式，未放大）", duration))
        }
        let channels = Int(format.channelCount)
        var peak: Float = 0
        for c in 0..<channels {
            for i in 0..<n { peak = max(peak, abs(ch[c][i])) }
        }
        guard peak > 0 else { throw ClipError.silent }
        let peakDB = 20 * log10(peak)
        let gain = min(0.89 / peak, 100)        // -1 dBFS，最多 +40 dB
        if gain < 1.2 {
            return (url, String(format: "%.1f 秒，峰值 %.0f dBFS，不需放大", duration, peakDB))
        }
        for c in 0..<channels {
            for i in 0..<n { ch[c][i] *= gain }
        }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("clip-playback.caf")
        try? FileManager.default.removeItem(at: out)
        do {
            let w = try AVAudioFile(forWriting: out, settings: format.settings,
                                    commonFormat: format.commonFormat, interleaved: format.isInterleaved)
            try w.write(from: buf)
        }   // w 在這裡釋放，檔案關閉
        return (out, String(format: "%.1f 秒，峰值 %.0f dBFS，放大 +%.0f dB", duration, peakDB, 20 * log10(gain)))
    }
}
