# 產品提案流程

這裡是提案規則的唯一出處，四個指令都照這份做：`/market-scan`、`/product-critique`、`/triage`、`/build-proposal`。

- `brief.md`：定位、目標用戶、非目標、完成度
- `proposals/`：一案一檔，記錄要不要做、為什麼
- `coverage.md`：研究與批判過的方向
- `field-notes/`：使用者的截圖、Log、感想（只在本機）

正在做什麼、做到哪，以 `PROGRESS.md` 為準。使用者直接回報的 bug 照舊在 `PROGRESS.md` 插隊，不必走提案。

## 狀態

| 狀態 | 意思 | 誰能改成這個狀態 |
|---|---|---|
| proposed | 待審 | 整併時的主對話 |
| approved | 核准，還沒做完 | 使用者，在 `/triage` |
| rejected | 否決，檔案保留 | 使用者，在 `/triage` |
| built | 做完且 CI 通過，等實機驗證 | 實作的對話 |
| done | 完成 | 使用者回報實測通過；完全不影響 App 行為的提案（文件、測試），CI 通過即可 |

每次改狀態都在提案的「決策」加一行日期與理由。

**上限**：proposed 滿 10 案就先 `/triage`，不產生新提案。built 滿 3 案就不再實作新的。

## 執行方式（核准時決定）

- **plan**：要先給使用者看計畫，只能由使用者用 `/build-proposal` 啟動。凡是碰到 `Audio/`、`Motion/`、`Alarm/`、`Analysis/`、`Models.swift`、`SessionStore.swift`、`project.yml` 或 CI 的一律是 plan。
- **auto**：自主開發循環可以直接做。

## 凍結期

T5.5 未完成，或 T5.6 已開始而未完成，就是凍結期。手機上只用 `baseline\` 裡的 IPA，重簽也用它。

- 會影響偵測或錄音的提案：只把計畫寫進提案檔，狀態維持 approved，不改程式。
- 其他提案：可以實作到 built，等凍結期結束再一起安裝。
- 會遺失資料的嚴重問題要不要破例安裝，由使用者決定，並在 `PROGRESS.md` 寫明基線怎麼處理。

T5.5 與 T5.6 之間是主要的安裝時機，排序時優先考慮要趕上它的提案。

## 提案檔

檔名 `<編號>-<英文短名>.md`，例如 `UF-003-silent-buffer-restart.md`。市調用 `MR-`，使用反饋與循環自己的點子用 `UF-`。編號取同類最大號加 1，不重用。

```markdown
---
id: UF-001
title:
status: proposed
source: product-critique 角度 2
created: 2027-01-01
commit: 07239ea        # 引用的程式碼行號以這個 commit 為準
value: 自用            # 自用 / 上架
severity:              # S1–S4，只有 UF 填
impact:                # 1–5
effort:                # 1–5
confidence:            # 1–5
mode:                  # plan / auto，核准時填
priority:              # 核准時填，1 最優先
---

## 問題
誰、什麼情境、結果如何

## 證據
- [實測 / 程式碼 / 事實 / 廠商宣稱 / 推論 / 推測] 內容（檔案:行號，或來源連結與日期）

## 最小做法

## 驗證方式
CI 能驗證什麼；實機要幾晚；看到什麼結果就放棄

## 最強的反對理由

## 查證
（/triage 填：查了哪一條，屬實 / 部分屬實 / 不屬實）

## 實作計畫
（/build-proposal 或循環填）

## 決策
- 2027-01-01 proposed
```

## 整併（研究或批判完成後，由主對話做）

1. **去重**：比對全部提案（含 rejected）、`PROGRESS.md` 的「目前決策」與「已知問題」，以及這次的其他回報。同一根因合成一案，列出所有來源角度。與 rejected 相同又沒有新證據的不建檔。
2. **去識別**：repo 是 public。逐晚的時刻、睡眠時數、醒來次數、截圖內容都改寫成技術結論（音量、信心、錯誤碼）。
3. **建檔**：編號、寫入 `proposals/`，狀態 proposed。
4. **更新 `coverage.md`**：每個方向或角度一列，沒有提案也要寫。
5. **回報使用者**：新提案各一句、併掉或略過的各一句理由、agent 想問使用者的問題。有 S1 就放在最前面。

這時先不 commit，等 `/triage` 完再一起提交。
