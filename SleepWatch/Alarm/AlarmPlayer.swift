import AVFoundation

/// 鬧鐘鈴聲：程式合成的三音和弦（不需要音檔資源），循環播放並漸強。
/// 響鈴時 SleepMonitor 會先停錄音、把 session 切成 `.playback`（與試聽相同），App 在背景也能響。
/// 被系統鬧鐘或來電中斷後由 SleepMonitor 重新開始（見 resumeAlarmSound）。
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
        try writeTone(repeats: 1, to: url, int16: false)
        return url
    }

    /// 備援通知用的鈴聲：同一段重複 12 次（28.8 秒，通知聲音上限 30 秒）。
    /// 通知只能用 App bundle 或 Library/Sounds 裡的檔案，格式用 16-bit PCM。
    nonisolated static var notificationSoundFile: String { "sleepwatch-alarm-v1.caf" }

    nonisolated static func installNotificationSound() throws {
        let fm = FileManager.default
        let dir = try fm.url(for: .libraryDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("Sounds", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(notificationSoundFile)
        if fm.fileExists(atPath: url.path) { return }
        // 先寫到暫存名再改名，寫到一半失敗時不會留下壞檔
        let tmp = dir.appendingPathComponent("writing-\(notificationSoundFile)")
        try? fm.removeItem(at: tmp)
        try writeTone(repeats: 12, to: tmp, int16: true)
        try fm.moveItem(at: tmp, to: url)
    }

    nonisolated private static func writeTone(repeats: Int, to url: URL, int16: Bool) throws {
        let sr = 44_100.0
        let period = Int(sr * 2.4)
        guard repeats >= 1,
              let fmt = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 1),
              let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(period * repeats)),
              let ch = buf.floatChannelData?[0] else { throw AlarmError.synthFailed }
        buf.frameLength = buf.frameCapacity
        let notes: [Double] = [1046.5, 1318.5, 1568.0]
        for i in 0..<period {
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
        for i in 0..<period { peak = max(peak, abs(ch[i])) }
        if peak > 0 {
            let gain = 0.9 / peak
            for i in 0..<period { ch[i] *= gain }
        }
        for r in 1..<repeats {
            for i in 0..<period { ch[r * period + i] = ch[i] }
        }
        var settings = fmt.settings
        if int16 {
            settings = [AVFormatIDKey: kAudioFormatLinearPCM,
                        AVSampleRateKey: sr,
                        AVNumberOfChannelsKey: 1,
                        AVLinearPCMBitDepthKey: 16,
                        AVLinearPCMIsFloatKey: false,
                        AVLinearPCMIsBigEndianKey: false,
                        AVLinearPCMIsNonInterleaved: false]
        }
        do {
            let file = try AVAudioFile(forWriting: url, settings: settings,
                                       commonFormat: .pcmFormatFloat32, interleaved: false)
            try file.write(from: buf)
        }   // file 在這裡釋放，檔案關閉
    }
}
