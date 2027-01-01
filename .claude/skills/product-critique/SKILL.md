---
name: product-critique
description: 平行派使用反饋員從不同角度（1–10）批判產品並寫成提案。使用者要求批判產品、檢討 UI/UX 或找弱點時使用。
argument-hint: "[角度 1-10，最多 3 個]"
---

角度：$ARGUMENTS

1. 讀 `docs/product/README.md`、`docs/product/coverage.md` 和 `proposals/` 的狀態。proposed 已滿 10 案就停下，請使用者先 `/triage`。
2. 決定角度。有指定就只派指定的，最多 3 個；沒指定就照 `coverage.md` 的規則挑 3 個。
3. 用 Glob 列出 `docs/product/field-notes/` 的檔案，並取得目前的 commit SHA。
4. 在同一則訊息平行派出 `product-critic`，一個角度一個，提示裡寫明：
   - 角度編號
   - 引用行號時以這個 commit 為準
   - field-notes 的完整檔案清單，加上 `docs/nights.local.md`，兩者都算「實測」證據。這些檔案在 `.gitignore` 裡，Grep 搜不到，要用 Read 直接開
   - 產品現況以 `docs/product/brief.md` 為準
5. 等全部回報後，照 README 的「整併」五步一次做完。
