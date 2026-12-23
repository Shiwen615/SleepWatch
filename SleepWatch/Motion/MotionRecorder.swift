import CoreMotion
import Foundation

/// 手機放在床墊上，用加速度計記錄體動。
/// 10 Hz 取樣，每 30 秒彙整成一個 epoch。
/// 所有累加狀態只在 `queue`（序列 OperationQueue）上存取。
final class MotionRecorder: @unchecked Sendable {
    static let sampleRate: Double = 10
    static let epochLength: TimeInterval = 30
    /// 單一樣本變化超過這個值（g）才算一次「動作」
    static let moveThreshold: Double = 0.02

    private let manager = CMMotionManager()
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 1
        q.name = "sleepwatch.motion"
        return q
    }()

    // 以下只在 queue 上存取
    private var epochStart: Date?
    private var lastMagnitude: Double?
    private var sumDiff: Double = 0
    private var peakDiff: Double = 0
    private var moves = 0
    private var samples = 0

    /// epoch 完成時在 motion queue 上呼叫
    private let onEpoch: @Sendable (MotionEpoch) -> Void

    init(onEpoch: @escaping @Sendable (MotionEpoch) -> Void) {
        self.onEpoch = onEpoch
    }

    var isAvailable: Bool { manager.isAccelerometerAvailable }

    func start() -> Bool {
        guard manager.isAccelerometerAvailable else { return false }
        queue.addOperation { [self] in reset(at: Date()) }
        manager.accelerometerUpdateInterval = 1 / Self.sampleRate
        manager.startAccelerometerUpdates(to: queue) { [weak self] data, error in
            guard let self else { return }
            if let error {
                AppLog.post("加速度計錯誤：\(error.localizedDescription)")
                return
            }
            guard let a = data?.acceleration else { return }
            self.add(x: a.x, y: a.y, z: a.z, at: Date())
        }
        return true
    }

    func stop() {
        manager.stopAccelerometerUpdates()
        queue.addOperation { [self] in flush(at: Date(), force: true) }
        queue.waitUntilAllOperationsAreFinished()
    }

    private func reset(at date: Date) {
        epochStart = date
        sumDiff = 0
        peakDiff = 0
        moves = 0
        samples = 0
    }

    private func add(x: Double, y: Double, z: Double, at date: Date) {
        let m = (x * x + y * y + z * z).squareRoot()
        if let last = lastMagnitude {
            let d = abs(m - last)
            sumDiff += d
            peakDiff = max(peakDiff, d)
            if d >= Self.moveThreshold { moves += 1 }
            samples += 1
        }
        lastMagnitude = m
        flush(at: date, force: false)
    }

    /// epoch 時間到就輸出並重置；force 時（停止監測）輸出不完整的 epoch
    private func flush(at date: Date, force: Bool) {
        guard let start = epochStart else { return }
        let elapsed = date.timeIntervalSince(start)
        guard elapsed >= Self.epochLength || (force && samples > 0) else { return }
        let epoch = MotionEpoch(
            start: start,
            duration: min(elapsed, Self.epochLength),
            activity: samples > 0 ? sumDiff / Double(samples) * 1000 : 0,
            peak: peakDiff * 1000,
            moves: moves,
            samples: samples)
        onEpoch(epoch)
        reset(at: date)
    }
}
