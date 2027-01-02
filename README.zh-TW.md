# agent-cookie-splitter

![PowerShell](https://img.shields.io/badge/PowerShell-5.1%20%7C%207-5391FE?logo=powershell&logoColor=white)
![Platform](https://img.shields.io/badge/Platform-Windows-0078D6?logo=windows&logoColor=white)
![Version](https://img.shields.io/badge/Version-1.2.9-pink)
![License](https://img.shields.io/badge/License-MIT-blue)

[English](README.md) | 繁體中文

把過長的 cookie / session token 拆成多段，依序複製到剪貼簿，讓你一段一段貼進有長度上限的 Secret 儲存空間（例如 Cloudflare Worker Secret 單一值上限約 5.1 KiB），後端再把各段串接還原。


## 為什麼需要拆

有些服務的 cookie 特別長，例如 Muse 的 cookie 經常超過 5.1 KiB，整串塞不進單一 Cloudflare Secret。拆成 `MUSE_WEB_COOKIE_1` + `MUSE_WEB_COOKIE_2` 兩段分別存，程式讀取時串接即可。ChatGPT 的 session-token 則可能被 NextAuth 切成 `.0`、`.1`、`.2`… 多個 cookie，本工具會先依序號正確接回，再依需要拆分（不夠長時一段就夠）。

## 用途範例

把 Muse / ChatGPT 的 cookie 拆段存進 Cloudflare Worker Secret，後端串接還原後即可使用。

照著操作就好、不用懂原理的逐步流程見 [SOP.md](SOP.md)。

## 快速開始

需求：Windows + Windows PowerShell 5.1（系統內建）或 PowerShell 7。

下載 Release 的 **`agent-cookie-splitter.exe`** 點兩下就能開（免安裝，產生的 cookie 檔放在 exe 同一資料夾）；或用 zip 版解壓後點兩下 `run-cookie-splitter-gui.bat`。exe 是未簽章的啟動器，Windows SmartScreen 可能跳警告，選「其他資訊 → 仍要執行」；它內嵌的就是本倉庫的 GUI 腳本，原始碼在 `tools/launcher/`，可自行核對與重建。

<p align="center"><img src="docs/images/gui.png" width="720" alt="agent-cookie-splitter GUI"><br><sub>GUI 主畫面（範例資料，Cookie 內容預設隱藏）</sub></p>

1. 選服務：**Muse / ChatGPT / Claude / 自訂**，Secret 名稱範本會自動帶入（可改）。
2. 按「從剪貼簿貼上」／「從檔案載入」輸入 Cookie；內容預設隱藏。若要直接編輯或貼到文字框，先勾選「顯示 Cookie」（上圖為範例資料）。
3. 選送到哪裡，按「生成檔案並拆分」：
   - **Wrangler 直送（推薦）**：需先安裝 [Wrangler](https://developers.cloudflare.com/workers/wrangler/) 並 `wrangler login`，填 Worker 名稱後段落直接經 stdin 餵給 `wrangler secret bulk`，一次更新全部 Secret、只部署一個版本，不經剪貼簿、不落地暫存檔，還會自動清掉舊的多餘段落（例如上次拆 3 段、這次拆 2 段，`_3` 同次刪除，需 Wrangler 4.97+，舊版會警告改手動刪）。
   - **剪貼簿（手動貼上）**：零依賴，依提示逐段貼到 Cloudflare 後台；缺點是值會經過剪貼簿（其他程式可讀、Win+V 歷史可能留存），舊的多餘段落也要自己刪。
4. 工具會自動過濾（Muse 只留 `__Host-hatch_`/`hatch_`、Claude 只留 `sessionKey`/`lastActiveOrg`、ChatGPT 擷取並接回分段 session-token）。若勾選「自動生成 cookie 檔案」（預設不勾，只保留最新一份，舊的工具生成檔自動刪；你自己命名的檔案如 `cookie_muse_backup.txt` 不會被動），會在對應資料夾生成帶時間戳的 cookie 檔案（例如 `muse_cookies\cookie_muse_20261228-193500.txt`；ChatGPT 只存擷取後的 token，不存整段原始 header）。
5. 用完按「清除內容」關閉視窗；若剪貼簿裡仍是剛貼上的 cookie 或工具複製的段落，會自動清掉（Win+V 歷史與雲端剪貼簿同步可能仍有留存）。

網頁無法讀取其他網站的 HttpOnly cookie，所以 cookie 仍需從瀏覽器手動複製一次；貼上之後的過濾、存檔、拆分、更新全部自動。逐步操作見 [SOP.md](SOP.md)。

`.bat` 裡的 `-ExecutionPolicy Bypass` 只對這一次執行有效，不會更動系統設定；直接跑 `.ps1` 若被執行原則擋下，就是少了這一層。命令列版的雙擊啟動器在 `tools\run-split-cookie-cli.bat`（選檔視窗＋剪貼簿流程），一般使用者用不到。

## 進階用法

```powershell
# 直接指定檔案，跳過選檔視窗
.\split-cookie.ps1 -Path .\cookie_chatgpt.txt

# 用上下鍵在主控台選檔（不用滑鼠）
.\split-cookie.ps1 -ConsoleMenu

# 從別的資料夾選檔
.\split-cookie.ps1 -Folder .\local_cookies

# 拆其他 cookie / token（原樣拆分，不做 ChatGPT 專屬擷取）
.\split-cookie.ps1 -Mode Raw -SecretNameTemplate 'MUSE_WEB_COOKIE_{0}'

# 拆成三段
.\split-cookie.ps1 -Parts 3
```

| 參數 | 說明 | 預設 |
| --- | --- | --- |
| `-Path` | cookie 檔案路徑，省略則開選檔視窗 | — |
| `-Folder` | 選檔起始資料夾 | 腳本所在資料夾 |
| `-Mode` | `ChatGPT` 擷取 session token；`Raw` 原樣拆分 | `ChatGPT` |
| `-SecretNameTemplate` | 提示顯示的 Secret 名稱，`{0}` 代入段號 | `CHATGPT_WEB_COOKIE_{0}` |
| `-Parts` | 拆成幾段 | `2` |
| `-MinimumLength` | 短於此長度視為選錯檔、拒絕拆分 | `100` |
| `-Destination` | `Clipboard` 手動貼上；`Wrangler` 直接更新 Secret | `Clipboard` |
| `-WorkerName` | Wrangler 模式要更新的 Worker 名稱 | — |
| `-ConsoleMenu` | 用上下鍵選檔，取代檔案視窗 | 關閉 |
| `-Force` | Wrangler 模式跳過更新前確認 | 關閉 |
| `-MaxSegmentBytes` | 單段 UTF-8 bytes 上限，超過會提示所需段數（0 為不限） | `5000` |

完整說明：`Get-Help .\split-cookie.ps1 -Full`。

## 運作方式

- `src/CookieSplitter.psm1` 是純函式模組（擷取、拆分、命名），不碰剪貼簿與檔案系統，可獨立測試。
- `split-cookie.ps1` 是命令列介面，`cookie-splitter-gui.ps1` 是視窗介面，兩者共用同一模組。
- GUI 預設只顯示長度，可手動顯示內容；執行時重新隱藏。Wrangler 原始輸出不會顯示在 GUI 或 CLI；剪貼簿在正常完成、取消或可處理的錯誤時會清除。

## 安全須知

**cookie 等同登入憑證，跟密碼同等級。**

- 真實 cookie 檔案**絕對不要 commit 進 git**。`.gitignore` 排除常見憑證檔名與匯出格式；已被追蹤的檔案仍需自行檢查。推送前檢查 `git status` 並執行 `./tools/Test-RepositorySecrets.ps1`。
- 一旦真 cookie 被提交或外洩，即使之後刪除，Git 歷史與他人 clone 都可能留有副本——立即透過服務的工作階段管理撤銷或更新憑證，僅登出本機不一定足夠。
- 剪貼簿模式不連網；Wrangler 模式會把段落上傳到 Cloudflare（經你本機的 Wrangler 登入），除此之外不連任何服務。

另外提醒：用 cookie 讓程式自動操作 ChatGPT／Claude 網頁版，可能違反該服務條款、帳號有被限制的風險；有官方 API 可用時優先用官方 API。

詳見 [SECURITY.md](SECURITY.md)。

## 開發

```powershell
# 推送前檢查已追蹤的檔名及常見憑證格式
./tools/Test-RepositorySecrets.ps1

# 單元測試（Pester 5）
Invoke-Pester ./tests

# 靜態檢查（PSScriptAnalyzer）
Invoke-ScriptAnalyzer -Path . -Recurse -Settings ./PSScriptAnalyzerSettings.psd1
```

CI 會在 `windows-latest` 上跑同樣的測試與檢查（`.github/workflows/ci.yml`）。

## 授權

[MIT](LICENSE)
