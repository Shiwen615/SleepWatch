# SleepWatch：Windows + iPhone 13 開發流程

## 一次性設定（約 30 分鐘）

### Windows 端
1. 安裝 **Git**、**GitHub CLI**（`winget install GitHub.cli`），再執行 `gh auth login`。
2. 安裝 **Claude Code**。
3. 安裝 **iTunes**（從 Apple 官網下載的版本，**不要裝 Microsoft Store 版**），Sideloadly 需要它的驅動程式。
4. 安裝 **Sideloadly**（sideloadly.io）。

### GitHub
```powershell
cd SleepWatch
git init -b main
git add . ; git commit -m "Week 1 skeleton"
gh repo create SleepWatch --private --source . --push
```
推上去後會自動觸發 Actions 編譯。macOS runner 用的是 private repo 的免費額度：macOS 的分鐘數以 10 倍計算，所以每月 2000 分鐘大約可以編譯 30 次以上。

### iPhone 13
1. 設定 → 隱私權與安全性 → **開發者模式** → 開啟（需重新開機）。
2. 用 USB 接上 Windows，在手機上選「信任這部電腦」。

## 日常開發循環
```powershell
claude                       # 在專案資料夾開 Claude Code，請它改功能
git push                     # 觸發 CI
gh run watch                 # 等編譯完成（約 3–5 分鐘）
gh run download -n SleepWatch-ipa -D out
```
接著打開 Sideloadly：拖入 `out\SleepWatch.ipa` → 輸入 Apple ID → Start。
第一次安裝後，要到 iPhone 的 設定 → 一般 → VPN 與裝置管理 → 信任你的 Apple ID。

> 免費 Apple ID 簽名的 App 7 天後會失效，重新用 Sideloadly 裝一次即可（資料會保留）。付費開發者帳號（US$99/年）則有效 1 年。

## 怎麼用
1. 睡前打開 App、接上充電器，把手機放在床頭（麥克風朝向自己）→ 按「開始睡覺」。
2. 可以鎖屏，背景音訊模式會繼續錄音。**不要把 App 往上滑掉**。
3. 起床後按「停止」→ 到「紀錄」看時間軸，點事件可以重播。
4. 出問題就看 Log 分頁，用分享按鈕把內容貼給 Claude Code。
