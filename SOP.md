# SOP：更新 Agent Cookie（Muse / ChatGPT / Claude）

照著做就好，不用懂原理。整份流程約 3 分鐘。

## 什麼時候要跑這份 SOP

- 後端讀不到 cookie、一直報錯，或長時間沒有更新
- 你登出又重新登入過該服務（舊 cookie 失效）
- 第一次設定某個服務的 cookie

## 安全守則（先看這段）

- Cookie 等同登入鑰匙：**不要貼到聊天室、不要截圖給別人、不要 commit 進 git**
- 全程只在本機和 Cloudflare 之間移動，不要經過其他網站
- 做完按 GUI 的「清除內容」，剪貼簿工具會自動清

---

## 步驟 1：從瀏覽器複製 cookie

用你平常登入該服務的瀏覽器（Edge / Chrome 都可），先確認是登入狀態。

1. 打開該服務網站並登入：
   - Muse：<https://muse.ai>
   - ChatGPT：<https://chatgpt.com>
   - Claude：<https://claude.ai>
2. 按 `F12` 開 DevTools，切到 **Network（網路）** 分頁
3. 按 `F5` 重新整理頁面
4. 在左邊請求列表點任一個該網站的請求（例如 Muse 點 `muse.ai` 那筆）
5. 右邊切 **Headers（標頭）**，往下找到 **Request Headers** 裡的 `cookie:` 那一整行
6. 複製 `cookie:` 後面的整串值（連 `cookie:` 一起複製也可以，工具會自己處理）

> 複製到的是整串 header 沒關係，工具會自動只留需要的部分：
> Muse 只留 `__Host-hatch_`／`hatch_`、Claude 只留 `sessionKey`／`lastActiveOrg`、
> ChatGPT 只擷取 session-token 並接回分段。

## 步驟 2：用 GUI 拆分並送出

1. 點兩下 **`run-cookie-splitter-gui.bat`** 開視窗
2. 「服務」選對應的 Muse / ChatGPT / Claude
   （Secret 名稱範本會自動帶入；若你的後端讀的是自訂名稱，改這個欄位）
3. 按「**從剪貼簿貼上**」（貼完剪貼簿會自動清掉），
   內容預設隱藏；要直接在文字框 `Ctrl+V`，先勾選「顯示 Cookie」。
4. 選送到哪裡：
   - **Wrangler 直送（推薦）**：Worker 名稱填你自己的 Worker（例如 `my-worker`）。
     第一次用先填一個測試用 Worker 跑一次，確認沒問題再填正式名稱
   - **剪貼簿（手動貼上）**：不用裝 Wrangler，之後自己到 Cloudflare 後台貼
5. 「自動生成 cookie 檔案」**不用勾**（預設不勾）。
   想留一份本機備份再勾，它只保留最新一份、舊的自動刪，
   你自己命名的檔案（如 `cookie_muse_backup.txt`）不會被動
6. 按「**生成檔案並拆分**」
   - Wrangler 模式：跳確認視窗，確認 Worker 名稱和 Secret 名稱無誤按「是」，
     等紀錄區出現「完成，已更新 …」
   - 剪貼簿模式：依提示逐段貼到 Cloudflare 後台
     （Workers & Pages → `my-worker` → Settings → Variables and Secrets，
     分別編輯 `_1`、`_2` 兩個 Secret），每段貼好存好再按確定
7. 按「**清除內容**」，關閉視窗

## 步驟 3：驗證有沒有生效

1. 開你的後端服務，觸發一次讀取
2. 確認讀取成功、沒有錯誤訊息
3. （選用）終端機跑 `wrangler secret list --name my-worker`，
   確認 `_1`、`_2` 都在（只會列名稱，看不到值，這是正常的）

驗證通過就結束了。舊的多餘段落（例如以前拆 3 段的 `_3`）
Wrangler 模式會自動刪；剪貼簿模式要自己到後台刪。

---

## 命令列版（不想開 GUI 時）

```powershell
# 先把 cookie 存成檔案，再拆分直送 Wrangler
.\split-cookie.ps1 -Path .\cookie_chatgpt.txt -Destination Wrangler -WorkerName my-worker

# 或點兩下 tools\run-split-cookie-cli.bat 用選檔視窗 + 剪貼簿
.\split-cookie.ps1 -ConsoleMenu    # 上下鍵選檔版
```

## 故障排除

| 症狀 | 原因與解法 |
| --- | --- |
| 「找不到 session-token cookie」 | 貼錯內容，或複製到的請求不帶 cookie。回到步驟 1，換一個請求複製，確認整串有複製到 |
| 「長度太短，不像 session token」 | 沒登入就複製，或只複製到一小段。先登入、重新整理再複製 |
| 「單段超過 5000 bytes」 | 把「拆成幾段」調大（錯誤訊息會告訴你要幾段） |
| 「找不到 wrangler」 | 沒裝 Wrangler 或沒登入：裝好後跑一次 `wrangler login`，或改用剪貼簿模式 |
| Wrangler 更新成功但後端還是讀不到 | Cookie 可能已失效（重新登入拿新的），或該服務擋機房 IP（Claude 風險最高）。先確認瀏覽器裡是登入狀態，再重跑一次本 SOP |
| GUI 點兩下沒反應／跳執行原則錯誤 | 不要直接點 `.ps1`，點 `run-cookie-splitter-gui.bat` |
| 貼上後文字被截斷 | 舊版問題，更新到 v1.2.0 以上 |

## 推上 GitHub 前檢查（維護者）

1. `git status` 看一眼：不應該出現任何 `cookie_*.txt` 或 `*_cookies/` 裡的真檔案
   （`.gitignore` 已擋，但自己再確認一次）
2. `samples/` 裡的範例檔保持空的
3. 跑 `./tools/Test-RepositorySecrets.ps1` 與 `Invoke-Pester ./tests` 全過再推
4. 萬一真 cookie 被推上去：立即透過服務的工作階段管理撤銷或更新憑證；
   光刪 commit 或登出本機不一定足夠
