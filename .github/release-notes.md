把過長的 cookie / session token 拆成多段，存進有長度上限的 Secret 儲存空間（例如 Cloudflare Worker Secret），支援 Muse / ChatGPT / Claude / 自訂，GUI＋命令列，剪貼簿或 Wrangler 直送。

## 下載哪個

- **`agent-cookie-splitter.exe`**（推薦）：點兩下就開，免安裝；產生的 cookie 檔放在 exe 同一資料夾。未簽章，SmartScreen 跳警告時選「其他資訊 → 仍要執行」。
- **`agent-cookie-splitter-1.2.9.zip`**：完整原始碼包，解壓點兩下 `run-cookie-splitter-gui.bat`。
- `SHA256SUMS.txt`：兩個檔案的校驗碼。

需求：Windows（內建 PowerShell 5.1 即可）；Wrangler 直送模式另需安裝 Wrangler 並登入。

## v1.2.9 更新

- README 範例修正：Muse cookie 才是需要拆段的長 cookie。
- Release workflow 修正，exe 版本資訊同步 1.2.9。
- 程式功能與 v1.2.8 相同。

⚠️ cookie 等同登入憑證：不要 commit 真實 cookie、不要貼進 issue。詳見 SECURITY.md。
