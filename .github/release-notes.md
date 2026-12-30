把過長的 cookie / session token 拆成多段，存進有長度上限的 Secret 儲存空間（例如 Cloudflare Worker Secret），支援 Muse / ChatGPT / Claude / 自訂，GUI＋命令列，剪貼簿或 Wrangler 直送。

## 下載哪個

- **`agent-cookie-splitter.exe`**（推薦）：點兩下就開，免安裝；產生的 cookie 檔放在 exe 同一資料夾。未簽章，SmartScreen 跳警告時選「其他資訊 → 仍要執行」。
- **`agent-cookie-splitter-1.2.8.zip`**：完整原始碼包，解壓點兩下 `run-cookie-splitter-gui.bat`。
- `SHA256SUMS.txt`：兩個檔案的校驗碼。

需求：Windows（內建 PowerShell 5.1 即可）；Wrangler 直送模式另需安裝 Wrangler 並登入。

## v1.2.8 修正

- ChatGPT 分段 cookie 缺段/重複/空段/混雜直接拒絕，不再串壞 token 覆蓋 Secret。
- 刪除舊段落前逐名列出確認，只刪確認名單。
- GUI 手動貼上後關窗會清掉剪貼簿原始 cookie。
- 新增 exe 版與自動 Release。

⚠️ cookie 等同登入憑證：不要 commit 真實 cookie、不要貼進 issue。詳見 SECURITY.md。
