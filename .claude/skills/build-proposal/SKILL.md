---
name: build-proposal
description: 實作一個已核准的提案，或登記它的實測結果。
argument-hint: "<編號，例如 UF-001>"
disable-model-invocation: true
---

提案：$ARGUMENTS

先讀 `docs/product/README.md` 和這個提案檔。沒給編號就列出 approved 與 built 的提案請使用者選。

狀態是 built：問使用者實測結果。通過就改成 done，同步更新 `PROGRESS.md` 與 `brief.md` 的完成度。沒通過就改回 approved，把失敗情形寫進「決策」。到此結束。

## 1. 檢查能不能做
- 狀態必須是 approved，其他狀態就說明原因並停下。
- built 已滿 3 案就停下，列出等實測的提案。
- 判斷是否在凍結期、是否影響偵測或錄音。凍結期又影響偵測的，做完第 2 步就停。

## 2. 計畫
重新對照目前的程式碼，確認問題還在。照 `CLAUDE.md` 先讀 `docs/research.md` 的對應章節。把計畫寫進提案的「實作計畫」：
- 要改的檔案與做法
- 是否影響偵測結果、`Detector.version` 要不要加 1、舊 JSON 能不能讀
- 要補的單元測試與 log
- CI 能驗證什麼、實機要驗證什麼

給使用者看，等明確同意再動程式碼。

## 3. 實作
1. 在 `PROGRESS.md` 的「M6 提案」新增任務（沒有這個里程碑就建立），連回提案檔。
2. 照 `CLAUDE.md` 的「修改流程」實作、commit、push。
3. 等 CI。build 和 test 兩個 job 都綠燈才算通過，因為 test 失敗仍會產出 IPA。次數上限照 `PROGRESS.md`。

## 4. 收尾
1. 提案改成 built（README 允許的例外才是 done），更新 `PROGRESS.md` 的任務與 CI 紀錄、`brief.md` 的完成度，commit 並 push。
2. 回報改了什麼、CI 結果，以及實機驗證清單：每項寫出操作步驟、預期看到的畫面或 log、需要幾晚。
3. 凍結期內就說明這版先不要安裝，重簽仍用 `baseline\` 的 IPA。
