import XCTest
@testable import SleepWatch

final class AppLogTests: XCTestCase {
    func testRoutineHeartbeatLinesAreHidden() {
        let routine = [
            "[03:26:25] 心跳（前景）：buffers=45703 分類=10398 事件=1 失敗=0 重建=0 最近=insect 0.14",
            "[03:26:25] 體動：epochs=259 近10分平均=1.1mg 動作=0",
            "[03:26:25] 近10分最高信心：snoring=0.34 cough=0.01",
            "[03:26:25] 增益 +20dB 對照，最高信心（超過門檻視窗數 原始/增益）：snoring=0.18(0/0)",
            "[03:26:25] 音量：近10分 峰值 -52 dBFS、平均 RMS -77 dBFS",
            "[03:26:25] 電量：80%（充電中）",
            "[04:49:09] 片段完成 snoring-boost_1798577339.m4a 142 KB",
        ]
        for line in routine { XCTAssertTrue(AppLog.isRoutine(line), line) }

        let kept = [
            "[04:48:59] 偵測到 snoring（僅增益） (0.64)，音量峰值 -62 dBFS",
            "[05:44:02] snoring 結束：持續 766 秒、143 次、最高 0.90",
            "[07:00:00] 整晚合計（門檻 0.40，1 筆紀錄）：監測 480 分",
            "[07:00:00] 看門狗：音訊停擺（buffers=1, engine=false）",
            "[07:00:00] 鬧鐘響了：窗口內體動",
            "[07:00:00] 當晚條件：偵測規則 v1",
            "沒有時間戳的行",
        ]
        for line in kept { XCTAssertFalse(AppLog.isRoutine(line), line) }
    }
}
