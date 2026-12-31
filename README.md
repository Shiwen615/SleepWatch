# SleepWatch

個人自用的 iOS 睡眠監測 App：整晚偵測打鼾與體動、畫出趨勢，並附智慧鬧鐘。所有分析都在手機上完成，不上傳資料，也不保留整晚錄音，只留事件片段。

這不是醫療工具，不能判斷睡眠階段或呼吸中止。

目標裝置是 iPhone 13（iOS 16 以上），在 Windows 上開發，由 GitHub Actions 編譯。以下是重裝環境時的步驟。

## 一次性設定（約 30 分鐘）

### Windows
1. 安裝 **Git**、**GitHub CLI**（`winget install GitHub.cli`），再執行 `gh auth login`。
2. 安裝 **Claude Code**。
3. 安裝 **iTunes**（從 Apple 官網下載的版本，**不要裝 Microsoft Store 版**），Sideloadly 需要它的驅動程式。
4. 安裝 **Sideloadly**（sideloadly.io）。
5. 下載專案：
   ```powershell
   git clone https://github.com/Shiwen615/SleepWatch.git
   cd SleepWatch
   ```

### iPhone
1. 設定 → 隱私權與安全性 → **開發者模式** → 開啟（需重新開機）。
2. 用 USB 接上 Windows，在手機上選「信任這部電腦」。

## 日常開發循環
```powershell
claude                       # 在專案資料夾開 Claude Code，請它改功能
git push                     # 觸發 CI（只改 .md 不會觸發）
gh run watch                 # 等編譯與測試完成（約 8–20 分鐘）
gh run download -n SleepWatch-ipa -D out
```
`out` 裡已有舊的 IPA 時，先刪掉再下載。

接著打開 Sideloadly：拖入 `out\SleepWatch.ipa` → 輸入 Apple ID → Start。
第一次安裝後，要到 iPhone 的 設定 → 一般 → VPN 與裝置管理 → 信任你的 Apple ID。

> 免費 Apple ID 簽名的 App 7 天後會失效，重新用 Sideloadly 裝一次即可（資料會保留）。付費開發者帳號（US$99/年）則有效 1 年。

## 怎麼用
1. 把手機放在**床墊上、枕頭旁**，接上充電器，不要用枕頭或棉被蓋住。每晚放同一個位置，各晚的數據才能比較。
2. 要用鬧鐘的話，在監測頁打開智慧鬧鐘，設定最晚起床時間與喚醒窗口。窗口內偵測到體動就會響，到最晚時間一定響。鈴聲跟著**媒體音量**，睡前按「試聽鈴聲」時用側邊按鈕調大。媒體音量低於 50% 時監測畫面會顯示紅字。鎖屏時響了會跳一則通知，點它打開 App 按「關閉鬧鐘」。被來電或內建鬧鐘打斷後，鈴聲會自己再響。另外從最晚時間起每分鐘有一則備援通知（共 10 則，各響 29 秒），跟著**鈴聲與提示音**音量，靜音模式下不響。目前 App 的鬧鐘還不夠可靠，請一定另外設 iPhone 內建鬧鐘，時間設在最晚時間之後幾分鐘，不要同一分鐘。
3. 在「今晚」卡片確認手機位置；有其他人在場、很累或晚睡就勾起來（這些只套用一晚）。
4. 按「開始睡覺」，然後**鎖屏**（螢幕也會自動鎖定），但**不要把 App 往上滑掉**。螢幕亮著超過兩成時間的夜晚不計入趨勢與基線。
5. 起床後按「起床，停止監測」，回答「昨晚睡得如何 0–10」→ 到「紀錄」看打鼾指標、時間軸與趨勢。點事件可以重播，聽完可標記「是打鼾／不是／不確定」。
6. 出問題就看 Log 分頁：上方選那一晚的日期（「即時」只有最近 300 行），打開「只看重點」，再用分享按鈕把內容貼給 Claude Code。貼不下時用「分享檔案」傳整個 log 檔。

基線錄製期間（見 [PROGRESS.md](PROGRESS.md)）不要更改偵測門檻，也不要升級到 iOS 27。
