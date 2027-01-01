---
name: market-scan
description: 派市調員研究一個方向（A–G）並寫成提案。使用者要求市調、競品分析或找新方向時使用。
argument-hint: "[方向 A-G]"
---

方向：$ARGUMENTS

1. 讀 `docs/product/README.md`、`docs/product/coverage.md` 和 `proposals/` 的狀態。proposed 已滿 10 案就停下，請使用者先 `/triage`。
2. 決定一個方向。有指定就用它；不在 A–G 就列出 `.claude/agents/market-researcher.md` 的方向表請使用者選；沒指定就照 `coverage.md` 的規則挑。
3. 派 1 個 `market-researcher`，提示裡寫明：
   - 方向代號，以及 `coverage.md` 中這個方向已有的結論與待查項目
   - 先讀 `docs/research.md`，從那裡接續
   - 產品現況以 `docs/product/brief.md` 為準
4. 照 README 的「整併」五步做完。
