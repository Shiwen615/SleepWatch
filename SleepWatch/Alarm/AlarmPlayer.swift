import AVFoundation

/// 鬧鐘鈴聲：程式合成的三音和弦（不需要音檔資源），循環播放並漸強。
/// 響鈴時 SleepMonitor 會先停錄音、把 session 切成 `.playback`（與試聽相同），App 在背景也能響。
@MainActor
final class AlarmPlayer {
    private var player: AVAudioPlayer?

    enum AlarmError: LocalizedError {
        case synthFailed, playFailed
        var errorDescription: String? {
            switch self {
            case .synthFailed: return "鈴聲合成失敗"
            case .playFailed: return "play() 回傳 false"
            }
        }
    }

    var isPlaying: Bool { player?.isPlaying ?? false }

    /// fadeIn 秒內從小聲漸強到最大
    func start(fadeIn: TimeInterval) throws {
        stop()
        let p = try AVAudioPlayer(contentsOf: try Self.toneURL())
        p.numberOfLoops = -1
        p.volume = fadeIn > 0 ? 0.05 : 1
        p.prepareToPlay()
        guard p.play() else { throw AlarmError.playFailed }
        if fadeIn > 0 { p.setVolume(1, fadeDuration: fadeIn) }
        player = p
    }

    func stop() {
        player?.stop()
        player = nil
    }

    /// 合成 2.4 秒的鈴聲（C6-E6-G6 琶音 + 停頓），寫成暫存 .caf，之後重複使用。
    /// v2：正規化到峰值 0.9（v1 峰值約 0.37，小了約 8 dB）
    nonisolated static func toneURL() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("alarm-tone-v2.caf")
        if FileManager.default.fileExists(atPath: url.path) { return url }
        let sr = 44_100.0
        let seconds = 2.4
        guard let fmt = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 1),
              let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(sr * seconds)),
              let ch = buf.floatChannelData?[0] else { throw AlarmError.synthFailed }
        buf.frameLength = buf.frameCapacity
        let notes: [Double] = [1046.5, 1318.5, 1568.0]
        for i in 0..<Int(buf.frameLength) {
            let t = Double(i) / sr
            var v = 0.0
            for (k, f) in notes.enumerated() {
                let dt = t - Double(k) * 0.35
                guard dt >= 0, dt < 1.2 else { continue }
                let env = exp(-dt * 4) * min(1, dt / 0.005)
                v += env * (sin(2 * .pi * f * dt) + 0.3 * sin(4 * .pi * f * dt))
            }
            ch[i] = Float(v)
        }
        var peak: Float = 0
        for i in 0..<Int(buf.frameLength) { peak = max(peak, abs(ch[i])) }
        if peak > 0 {
            let gain = 0.9 / peak
            for i in 0..<Int(buf.frameLength) { ch[i] *= gain }
        }
        do {
            let file = try AVAudioFile(forWriting: url, settings: fmt.settings)
            try file.write(from: buf)
        }   // file 在這裡釋放，檔案關閉
        return url
    }
}
