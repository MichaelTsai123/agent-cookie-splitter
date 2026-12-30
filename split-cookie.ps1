<#
.SYNOPSIS
    Splits a long cookie / session token into segments and delivers
    them to a size-limited secret store.

.DESCRIPTION
    Some secret stores cap the size of a single value (for example a
    Cloudflare Worker secret is limited to about 5.1 KiB), while a
    ChatGPT session token can be longer than that. This script extracts
    the token from a cookie file, splits it into near-equal segments,
    and delivers each segment as its own secret
    (CHATGPT_WEB_COOKIE_1, CHATGPT_WEB_COOKIE_2, ...). The receiving
    side simply concatenates the segments to restore the original.

    Two delivery modes:
    - Clipboard (default): copies one segment at a time for manual
      pasting. Zero dependencies, works anywhere.
    - Wrangler: pipes all segments as JSON to `wrangler secret bulk`
      over stdin, updating every secret in a single deployment. The
      value never touches the clipboard or a temp file. Requires
      Wrangler installed and logged in (`wrangler login`).

    The token is never printed to the console, the clipboard is cleared
    when the script ends (including on error or Ctrl+C), and the source
    cookie file is left untouched.

.PARAMETER Path
    Cookie file to read. When omitted, a file picker opens
    (double-click a file to select it).

.PARAMETER Folder
    Folder the file picker / console menu starts in.
    Defaults to the folder containing this script.

.PARAMETER Mode
    ChatGPT (default): extract the __Secure-next-auth.session-token
    value, reassembling NextAuth's chunked .0/.1/... cookies.
    Raw: split the file content as-is, for any other cookie or token.

.PARAMETER Destination
    Clipboard (default) or Wrangler. See DESCRIPTION.

.PARAMETER WorkerName
    Cloudflare Worker whose secrets are updated. Required with
    -Destination Wrangler.

.PARAMETER SecretNameTemplate
    Destination secret name. {0} is replaced by the 1-based segment
    index.

.PARAMETER Parts
    Number of segments to split into. Default: 2.

.PARAMETER MaxSegmentBytes
    Refuse to deliver a segment larger than this many UTF-8 bytes
    (Cloudflare Worker secrets cap at about 5.1 KiB). The error says
    how many parts are needed. 0 disables the check. Default: 5000.

.PARAMETER MinimumLength
    Refuse to split values shorter than this, as a sanity check that
    the selected file really contains a token. Default: 100.

.PARAMETER ConsoleMenu
    Select the file with the arrow keys in the console instead of the
    Windows file picker.

.PARAMETER Force
    Skip the confirmation prompt before updating secrets via Wrangler.

.EXAMPLE
    .\split-cookie.ps1
    Opens the file picker in the script folder, then copies the two
    ChatGPT token segments to the clipboard one at a time.

.EXAMPLE
    .\split-cookie.ps1 -Destination Wrangler -WorkerName my-worker
    Splits the token and updates CHATGPT_WEB_COOKIE_1 / _2 on the
    "my-worker" Worker directly, without using the clipboard.

.EXAMPLE
    .\split-cookie.ps1 -Path .\cookie_chatgpt.txt
    Skips the picker and reads the given file directly.

.EXAMPLE
    .\split-cookie.ps1 -Mode Raw -SecretNameTemplate 'MUSE_WEB_COOKIE_{0}'
    Splits an arbitrary cookie value for MUSE_WEB_COOKIE_1 / _2.

.NOTES
    Requires Windows PowerShell 5.1 or PowerShell 7 on Windows for the
    file picker and clipboard. See README.md for the security model:
    a cookie is a credential, never commit a real one to git.
#>
[CmdletBinding()]
param(
    [string]$Path,

    [string]$Folder,

    [ValidateSet('ChatGPT', 'Raw')]
    [string]$Mode = 'ChatGPT',

    [ValidateSet('Clipboard', 'Wrangler')]
    [string]$Destination = 'Clipboard',

    [string]$WorkerName,

    [ValidateNotNullOrEmpty()]
    [string]$SecretNameTemplate = 'CHATGPT_WEB_COOKIE_{0}',

    [ValidateRange(1, 10)]
    [int]$Parts = 2,

    [ValidateRange(0, 1048576)]
    [int]$MaxSegmentBytes = 5000,

    [ValidateRange(1, 100000)]
    [int]$MinimumLength = 100,

    [switch]$ConsoleMenu,

    [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Import-Module (Join-Path $PSScriptRoot 'src/CookieSplitter.psm1') -Force

function Select-CookieFileDialog {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$InitialFolder
    )

    Add-Type -AssemblyName System.Windows.Forms
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    try {
        $dialog.InitialDirectory = $InitialFolder
        $dialog.Title = '選擇 cookie 檔案（點兩下確認）'
        $dialog.Filter = '文字檔 (*.txt)|*.txt|所有檔案 (*.*)|*.*'
        $dialog.Multiselect = $false

        if ($dialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) {
            return $null
        }
        return $dialog.FileName
    }
    finally {
        $dialog.Dispose()
    }
}

function Select-CookieFileConsole {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$InitialFolder
    )

    $files = @(Get-ChildItem -LiteralPath $InitialFolder -File |
        Sort-Object LastWriteTime -Descending)
    if ($files.Count -eq 0) {
        throw "資料夾裡沒有檔案：$InitialFolder"
    }

    $index = 0
    while ($true) {
        Clear-Host
        Write-Host "選擇 cookie 檔案：↑ / ↓ 移動，Enter 確認，Esc 取消`n" -ForegroundColor Cyan

        $viewSize = [Math]::Min($files.Count, 15)
        $start = [Math]::Max(0, [Math]::Min(
            $index - [Math]::Floor($viewSize / 2),
            $files.Count - $viewSize
        ))

        for ($i = $start; $i -lt $start + $viewSize; $i++) {
            $file = $files[$i]
            $line = '{0}  ({1:N0} bytes, {2:yyyy-MM-dd HH:mm})' -f `
                $file.Name, $file.Length, $file.LastWriteTime

            if ($i -eq $index) {
                Write-Host "> $line" -ForegroundColor Black -BackgroundColor Cyan
            }
            else {
                Write-Host "  $line"
            }
        }

        if ($files.Count -gt $viewSize) {
            Write-Host "`n第 $($index + 1) / $($files.Count) 個"
        }

        switch ([Console]::ReadKey($true).Key) {
            'UpArrow'   { $index = ($index - 1 + $files.Count) % $files.Count }
            'DownArrow' { $index = ($index + 1) % $files.Count }
            'Enter'     { return $files[$index].FullName }
            'Escape'    { return $null }
        }
    }
}


try {
    if ($Destination -eq 'Wrangler' -and -not $WorkerName) {
        throw '使用 -Destination Wrangler 時必須指定 -WorkerName。'
    }

    if (-not $Folder) {
        if ($PSScriptRoot) { $Folder = $PSScriptRoot }
        else { $Folder = (Get-Location).Path }
    }

    if (-not $Path) {
        if (-not (Test-Path -LiteralPath $Folder -PathType Container)) {
            throw "找不到資料夾：$Folder"
        }

        if ($ConsoleMenu) {
            $Path = Select-CookieFileConsole -InitialFolder $Folder
        }
        else {
            try {
                $Path = Select-CookieFileDialog -InitialFolder $Folder
            }
            catch {
                Write-Warning '無法開啟選檔視窗，改用主控台選單。'
                $Path = Select-CookieFileConsole -InitialFolder $Folder
            }
        }

        if (-not $Path) {
            Write-Host '已取消。'
            return
        }
    }

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "找不到檔案：$Path"
    }
    Write-Host "已選擇：$Path"

    $content = Get-Content -LiteralPath $Path -Raw
    if ($null -eq $content) { $content = '' }

    $value = Get-CookieValue -Content $content -Mode $Mode
    if ($value.Length -lt $MinimumLength) {
        throw "長度 $($value.Length)，看起來不像 session token，先確認檔案內容。"
    }

    $segments = @(Split-String -Value $value -Parts $Parts)
    if (-not (Test-SegmentSize -Segments $segments -MaxBytes $MaxSegmentBytes)) {
        $needed = Get-RequiredPartCount -Value $value -MaxBytes $MaxSegmentBytes
        throw "單段超過 $MaxSegmentBytes bytes 上限，請改用 -Parts $needed（或更多）。"
    }
    $lengths = ($segments | ForEach-Object { $_.Length }) -join ' + '
    Write-Host "總長 $($value.Length)，拆成 $lengths"

    if ($Destination -eq 'Wrangler') {
        $secretNames = for ($i = 0; $i -lt $segments.Count; $i++) {
            Format-SecretName -Template $SecretNameTemplate -Index ($i + 1)
        }
        $plan = Get-WranglerSyncPlan -Segments $segments `
            -SecretNameTemplate $SecretNameTemplate -Worker $WorkerName
        if ($plan.StaleCheckFailed) {
            $deleteText = '無法列出現有 Secret，舊段落未確認（更新後請手動檢查）'
        }
        elseif ($plan.DeleteNames.Count -gt 0) {
            $deleteText = "將刪除舊段落：$($plan.DeleteNames -join '、')"
        }
        elseif ($plan.StaleNames.Count -gt 0) {
            $deleteText = "偵測到舊段落 $($plan.StaleNames -join '、')，但 Wrangler 版本不支援自動刪除，請手動刪除"
        }
        else {
            $deleteText = '無舊段落需刪除'
        }
        if (-not $Force) {
            Read-Host ("即將更新 Worker「$WorkerName」的 Secret：" +
                ($secretNames -join '、') + "。$deleteText。" +
                '按 Enter 繼續，Ctrl+C 取消') | Out-Null
        }
        else {
            Write-Host $deleteText
        }

        $result = Sync-WranglerSecret -Segments $segments `
            -SecretNameTemplate $SecretNameTemplate -Worker $WorkerName `
            -Plan $plan
        if ($result.WranglerOutput) { Write-Host $result.WranglerOutput }
        foreach ($warning in $result.Warnings) { Write-Warning $warning }
        if ($result.DeletedNames.Count -gt 0) {
            Write-Host "已刪除舊的多餘段落：$($result.DeletedNames -join '、')"
        }
        Write-Host "完成，已更新 $($secretNames -join '、')，cookie 檔案保留未刪除：$Path"
        return
    }

    if (-not (Get-Command Set-Clipboard -ErrorAction SilentlyContinue)) {
        throw '這個環境沒有 Set-Clipboard，請在 Windows 上執行。'
    }

    Write-Host '提醒：若之前拆的段數比這次多，請到 Cloudflare 後台手動刪除多餘的舊段落 Secret。'
    $clipboardTouched = $false
    try {
        for ($i = 0; $i -lt $segments.Count; $i++) {
            $secretName = Format-SecretName -Template $SecretNameTemplate -Index ($i + 1)
            Set-Clipboard $segments[$i]
            $clipboardTouched = $true
            Read-Host "第 $($i + 1) 段已複製，貼到 Secret「$secretName」存好後按 Enter" | Out-Null
        }
    }
    finally {
        if ($clipboardTouched) {
            Clear-ClipboardContent
        }
    }

    Write-Host "完成，剪貼簿已清掉，cookie 檔案保留未刪除：$Path"
}
catch {
    Write-Host "錯誤：$($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
