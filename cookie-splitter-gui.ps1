<#
.SYNOPSIS
    GUI front end for agent-cookie-splitter.

.DESCRIPTION
    Pick a service (Muse / ChatGPT / Claude / Custom), paste a cookie
    or load a cookie file, and the tool will:

    1. Filter the cookie down to what matters (for Muse, only the
       __Host-hatch_ / hatch_ pairs).
    2. Generate a timestamped cookie file, e.g.
       muse_cookies\cookie_muse_20261228-193500.txt
    3. Split the value and deliver the segments either to the
       clipboard (one at a time, with prompts) or directly to
       Cloudflare via `wrangler secret bulk` over stdin.

    A web page cannot read another site's HttpOnly cookies, so the
    cookie still has to be copied out of the browser once (DevTools >
    Application > Cookies, or copy the Cookie request header). This
    window automates everything after that paste.

    The cookie value is never written to the log area. Use the clear
    button when done; closing the window also clears the clipboard if
    this tool put a segment there.

.PARAMETER Folder
    Base folder for generated cookie files and the file picker.
    Defaults to the folder containing this script.

.PARAMETER WorkerName
    Pre-filled Cloudflare Worker name for Wrangler delivery.

.EXAMPLE
    .\cookie-splitter-gui.ps1 -WorkerName my-worker

.NOTES
    Requires Windows with Windows PowerShell 5.1 or PowerShell 7, and
    an STA thread for WinForms. The bundled run-cookie-splitter-gui.bat
    launcher handles both the execution policy and -STA.
#>
[CmdletBinding()]
param(
    [string]$Folder,

    [string]$WorkerName = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ([System.Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') {
    Write-Warning 'GUI 需要 STA 執行緒，請改用 run-cookie-splitter-gui.bat 啟動，或以 powershell -STA 執行。'
}

Import-Module (Join-Path $PSScriptRoot 'src/CookieSplitter.psm1') -Force

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

if (-not $Folder) {
    if ($PSScriptRoot) { $Folder = $PSScriptRoot }
    else { $Folder = (Get-Location).Path }
}

$script:ClipboardTouched = $false
$script:PastedClipboardHash = $null

function Build-Label {
    param([string]$Text, [int]$X, [int]$Y, [int]$Width = 120)
    $label = New-Object System.Windows.Forms.Label
    $label.Text = $Text
    $label.Location = New-Object System.Drawing.Point($X, $Y)
    $label.Size = New-Object System.Drawing.Size($Width, 24)
    return $label
}

function Build-TextBox {
    param([int]$X, [int]$Y, [int]$Width, [string]$Text = '')
    $box = New-Object System.Windows.Forms.TextBox
    $box.Location = New-Object System.Drawing.Point($X, $Y)
    $box.Size = New-Object System.Drawing.Size($Width, 26)
    $box.Text = $Text
    return $box
}

function Build-Button {
    param([string]$Text, [int]$X, [int]$Y, [int]$Width = 140, [int]$Height = 32)
    $button = New-Object System.Windows.Forms.Button
    $button.Text = $Text
    $button.Location = New-Object System.Drawing.Point($X, $Y)
    $button.Size = New-Object System.Drawing.Size($Width, $Height)
    return $button
}

$form = New-Object System.Windows.Forms.Form
$form.Text = 'agent-cookie-splitter'
# Window/taskbar icon: icon.ico next to this script (exe extracts it there,
# zip ships it at the root); fall back to the launcher source copy.
foreach ($iconPath in @((Join-Path $PSScriptRoot 'icon.ico'),
                        (Join-Path $PSScriptRoot 'tools/launcher/icon.ico'))) {
    if (Test-Path -LiteralPath $iconPath) {
        try { $form.Icon = New-Object System.Drawing.Icon($iconPath); break }
        catch { Write-Verbose "icon load failed: $iconPath" }
    }
}
$form.ClientSize = New-Object System.Drawing.Size(780, 690)
$form.MinimumSize = New-Object System.Drawing.Size(720, 640)
$form.StartPosition = 'CenterScreen'
$form.Font = New-Object System.Drawing.Font('Segoe UI', 10)

$title = Build-Label -Text 'agent-cookie-splitter' -X 16 -Y 10 -Width 400
$title.Font = New-Object System.Drawing.Font('Segoe UI', 14, [System.Drawing.FontStyle]::Bold)
$form.Controls.Add($title)

# --- service selection ---
$form.Controls.Add((Build-Label -Text '服務' -X 16 -Y 52 -Width 60))
$serviceCombo = New-Object System.Windows.Forms.ComboBox
$serviceCombo.Location = New-Object System.Drawing.Point(80, 48)
$serviceCombo.Size = New-Object System.Drawing.Size(180, 28)
$serviceCombo.DropDownStyle = 'DropDownList'
[void]$serviceCombo.Items.AddRange(@('Muse', 'ChatGPT', 'Claude', 'Custom'))
$serviceCombo.SelectedIndex = 0
$form.Controls.Add($serviceCombo)

$serviceHint = Build-Label -Text 'Muse 會自動只保留 __Host-hatch_ / hatch_ cookie' `
    -X 275 -Y 52 -Width 490
$form.Controls.Add($serviceHint)

# --- cookie content ---
$form.Controls.Add((Build-Label -Text 'Cookie 內容（貼上 Cookie header，或從檔案載入）' `
    -X 16 -Y 88 -Width 500))
$contentBox = New-Object System.Windows.Forms.TextBox
$contentBox.Location = New-Object System.Drawing.Point(16, 114)
$contentBox.Size = New-Object System.Drawing.Size(748, 168)
$contentBox.Multiline = $true
$contentBox.MaxLength = 0
$contentBox.WordWrap = $true
$contentBox.ScrollBars = 'Vertical'
$contentBox.Anchor = 'Top, Left, Right'
$form.Controls.Add($contentBox)

# WinForms password masking does not support multiline text boxes.
# Hide the entire editor instead, preserving the original long value.
$showCookie = New-Object System.Windows.Forms.CheckBox
$showCookie.Text = '顯示 Cookie'
$showCookie.Location = New-Object System.Drawing.Point(600, 85)
$showCookie.Size = New-Object System.Drawing.Size(162, 26)
$showCookie.Anchor = 'Top, Right'
$showCookie.Checked = $false
$form.Controls.Add($showCookie)

$hiddenCookie = New-Object System.Windows.Forms.Label
$hiddenCookie.Location = $contentBox.Location
$hiddenCookie.Size = $contentBox.Size
$hiddenCookie.Anchor = 'Top, Left, Right'
$hiddenCookie.BorderStyle = 'FixedSingle'
$hiddenCookie.TextAlign = 'MiddleCenter'
$hiddenCookie.Text = 'Cookie 內容已隱藏。請使用下方貼上／載入，或勾選「顯示 Cookie」。'
$form.Controls.Add($hiddenCookie)
$contentBox.Visible = $false

$contentBox.Add_TextChanged({
    if ($contentBox.TextLength -gt 0) {
        $hiddenCookie.Text = "Cookie 內容已隱藏（長度 $($contentBox.TextLength)）。"
    }
    else {
        $hiddenCookie.Text = 'Cookie 內容已隱藏。請使用下方貼上／載入，或勾選「顯示 Cookie」。'
    }
})
$contentBox.Add_KeyDown({
    param($eventSender, $keyEventArgs)
    [void]$eventSender
    if ($keyEventArgs.Control -and
        $keyEventArgs.KeyCode -eq [System.Windows.Forms.Keys]::V) {
        try {
            $clip = Get-Clipboard -Raw
            if ($clip) { $script:PastedClipboardHash = Get-TextHash $clip }
        }
        catch { Write-Verbose 'Clipboard unavailable while capturing paste source.' }
    }
})
$showCookie.Add_CheckedChanged({
    $contentBox.Visible = $showCookie.Checked
    $hiddenCookie.Visible = -not $showCookie.Checked
    if ($showCookie.Checked) { $contentBox.Focus() | Out-Null }
})

$loadButton = Build-Button -Text '從檔案載入…' -X 16 -Y 292
$pasteButton = Build-Button -Text '從剪貼簿貼上' -X 166 -Y 292
$clearButton = Build-Button -Text '清除內容' -X 316 -Y 292
$form.Controls.AddRange(@($loadButton, $pasteButton, $clearButton))

# --- generated cookie file ---
$saveCheck = New-Object System.Windows.Forms.CheckBox
$saveCheck.Text = '自動生成 cookie 檔案（只留最新）'
$saveCheck.Location = New-Object System.Drawing.Point(16, 338)
$saveCheck.Size = New-Object System.Drawing.Size(240, 26)
$saveCheck.Checked = $false
$form.Controls.Add($saveCheck)

$folderBox = Build-TextBox -X 262 -Y 336 -Width 388 -Text $Folder
$folderBox.Anchor = 'Top, Left, Right'
$form.Controls.Add($folderBox)

$browseButton = Build-Button -Text '瀏覽…' -X 660 -Y 334 -Width 104 -Height 30
$browseButton.Anchor = 'Top, Right'
$form.Controls.Add($browseButton)

# --- secret naming / parts ---
$form.Controls.Add((Build-Label -Text 'Secret 名稱範本' -X 16 -Y 378 -Width 130))
$secretBox = Build-TextBox -X 150 -Y 374 -Width 300
$form.Controls.Add($secretBox)

$form.Controls.Add((Build-Label -Text '拆成幾段' -X 475 -Y 378 -Width 80))
$partsBox = New-Object System.Windows.Forms.NumericUpDown
$partsBox.Location = New-Object System.Drawing.Point(555, 374)
$partsBox.Size = New-Object System.Drawing.Size(64, 26)
$partsBox.Minimum = 1
$partsBox.Maximum = 10
$partsBox.Value = 2
$form.Controls.Add($partsBox)

# --- destination ---
$form.Controls.Add((Build-Label -Text '送到' -X 16 -Y 416 -Width 60))
$clipboardRadio = New-Object System.Windows.Forms.RadioButton
$clipboardRadio.Text = '剪貼簿（手動貼上）'
$clipboardRadio.Location = New-Object System.Drawing.Point(80, 414)
$clipboardRadio.Size = New-Object System.Drawing.Size(190, 26)
$clipboardRadio.Checked = $true
$form.Controls.Add($clipboardRadio)

$wranglerRadio = New-Object System.Windows.Forms.RadioButton
$wranglerRadio.Text = 'Wrangler 直送'
$wranglerRadio.Location = New-Object System.Drawing.Point(280, 414)
$wranglerRadio.Size = New-Object System.Drawing.Size(150, 26)
$form.Controls.Add($wranglerRadio)

$form.Controls.Add((Build-Label -Text 'Worker 名稱' -X 445 -Y 416 -Width 100))
$workerBox = Build-TextBox -X 550 -Y 412 -Width 214 -Text $WorkerName
$workerBox.Enabled = $false
$workerBox.Anchor = 'Top, Right'
$form.Controls.Add($workerBox)

# --- run + log ---
$runButton = Build-Button -Text '生成檔案並拆分' -X 16 -Y 452 -Width 748 -Height 42
$runButton.Font = New-Object System.Drawing.Font('Segoe UI', 11, [System.Drawing.FontStyle]::Bold)
$runButton.Anchor = 'Top, Left, Right'
$form.Controls.Add($runButton)

$form.Controls.Add((Build-Label -Text '紀錄（不會顯示 cookie 內容）' -X 16 -Y 506 -Width 300))
$logBox = New-Object System.Windows.Forms.TextBox
$logBox.Location = New-Object System.Drawing.Point(16, 532)
$logBox.Size = New-Object System.Drawing.Size(748, 142)
$logBox.Multiline = $true
$logBox.MaxLength = 0
$logBox.ReadOnly = $true
$logBox.ScrollBars = 'Vertical'
$logBox.Anchor = 'Top, Bottom, Left, Right'
$form.Controls.Add($logBox)

function Write-GuiLog {
    param([string]$Message)
    $stamp = Get-Date -Format 'HH:mm:ss'
    $logBox.AppendText("[$stamp] $Message`r`n")
}

function Get-TextHash {
    param([string]$Text)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text.Trim())
        return ([System.BitConverter]::ToString($sha.ComputeHash($bytes)))
    }
    finally { $sha.Dispose() }
}

function Clear-ClipboardIfOwn {
    # Clear the clipboard only when it still holds something this
    # tool put there or the cookie the user pasted in, never a
    # newer copy the user made for something else.
    param([switch]$Force)
    try {
        $clipNow = Get-Clipboard -Raw
        if (-not $clipNow) { return $false }
        $isOwn = $Force -or
            ($contentBox.Text -and
                $clipNow.Trim() -eq $contentBox.Text.Trim()) -or
            ($script:PastedClipboardHash -and
                (Get-TextHash $clipNow) -eq $script:PastedClipboardHash)
        if ($isOwn) {
            Clear-ClipboardContent
            $script:PastedClipboardHash = $null
            return $true
        }
    }
    catch { Write-Verbose 'Clipboard unavailable while clearing.' }
    return $false
}

function Sync-ServiceDefault {
    $serviceProfile = Get-CookieServiceProfile -Name $serviceCombo.SelectedItem
    $secretBox.Text = $serviceProfile.SecretNameTemplate
    switch ($serviceProfile.Name) {
        'Muse' {
            $serviceHint.Text = 'Muse 會自動只保留 __Host-hatch_ / hatch_ cookie'
        }
        'ChatGPT' {
            $serviceHint.Text = 'ChatGPT 會自動擷取並接回分段的 session-token'
        }
        'Claude' {
            $serviceHint.Text = 'Claude 會自動只保留 sessionKey / lastActiveOrg cookie'
        }
        default {
            $serviceHint.Text = '自訂：原樣拆分貼上的內容'
        }
    }
}

$serviceCombo.Add_SelectedIndexChanged({ Sync-ServiceDefault })
$wranglerRadio.Add_CheckedChanged({ $workerBox.Enabled = $wranglerRadio.Checked })

$loadButton.Add_Click({
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    try {
        if (Test-Path -LiteralPath $folderBox.Text -PathType Container) {
            $dialog.InitialDirectory = $folderBox.Text
        }
        $dialog.Title = '選擇 cookie 檔案（點兩下確認）'
        $dialog.Filter = '文字檔 (*.txt)|*.txt|所有檔案 (*.*)|*.*'
        if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            $contentBox.Text = Get-Content -LiteralPath $dialog.FileName -Raw
            Write-GuiLog "已載入檔案：$($dialog.FileName)"
        }
    }
    catch {
        Write-GuiLog "載入失敗：$($_.Exception.Message)"
    }
    finally {
        $dialog.Dispose()
    }
})

$pasteButton.Add_Click({
    $clip = Get-Clipboard -Raw
    if ([string]::IsNullOrWhiteSpace($clip)) {
        Write-GuiLog '剪貼簿是空的。'
        return
    }
    $contentBox.Text = $clip
    Clear-ClipboardContent
    Write-GuiLog "已從剪貼簿貼上（長度 $($clip.Length)），剪貼簿已清掉。"
})

$clearButton.Add_Click({
    [void](Clear-ClipboardIfOwn -Force:$script:ClipboardTouched)
    $script:ClipboardTouched = $false
    $contentBox.Clear()
    $showCookie.Checked = $false
    Write-GuiLog '已清除內容。'
})

$browseButton.Add_Click({
    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
    try {
        $dialog.Description = '選擇 cookie 檔案的存放資料夾'
        if (Test-Path -LiteralPath $folderBox.Text -PathType Container) {
            $dialog.SelectedPath = $folderBox.Text
        }
        if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            $folderBox.Text = $dialog.SelectedPath
        }
    }
    finally {
        $dialog.Dispose()
    }
})

$runButton.Add_Click({
    try {
        if ([string]::IsNullOrWhiteSpace($contentBox.Text)) {
            throw '請先貼上 cookie 內容，或從檔案載入。'
        }

        $showCookie.Checked = $false
        $resolved = Resolve-CookieInput -Content $contentBox.Text `
            -ProfileName $serviceCombo.SelectedItem
        $serviceProfile = $resolved.Profile
        $value = $resolved.Value

        if ($value.Length -lt 100) {
            throw "處理後長度 $($value.Length)，看起來不像 session token，請確認內容。"
        }
        Write-GuiLog "$($serviceProfile.Name)：處理後長度 $($value.Length)。"

        if ($saveCheck.Checked) {
            $targetFolder = Join-Path $folderBox.Text $serviceProfile.FolderName
            if (-not (Test-Path -LiteralPath $targetFolder -PathType Container)) {
                [void](New-Item -ItemType Directory -Path $targetFolder -Force)
            }
            $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
            $filePath = Join-Path $targetFolder "$($serviceProfile.FilePrefix)_$stamp.txt"
            [System.IO.File]::WriteAllText(
                $filePath, $resolved.FileContent,
                (New-Object System.Text.UTF8Encoding($false)))
            Write-GuiLog "已生成 cookie 檔案：$filePath"
            # Keep only the newest generated file: every extra copy
            # is another plaintext credential on disk. Only the
            # tool's own timestamped names are pruned; user-named
            # files such as cookie_muse_backup.txt are never touched.
            $oldFiles = @(Get-StaleGeneratedFile -Folder $targetFolder `
                -FilePrefix $serviceProfile.FilePrefix -KeepPath $filePath)
            foreach ($oldFile in $oldFiles) {
                Remove-Item -LiteralPath $oldFile.FullName -Force
            }
            if ($oldFiles.Count -gt 0) {
                Write-GuiLog "已刪除 $($oldFiles.Count) 份舊的生成檔案（只保留最新）。"
            }
        }

        $segments = @(Split-String -Value $value -Parts ([int]$partsBox.Value))
        if (-not (Test-SegmentSize -Segments $segments -MaxBytes 5000)) {
            $needed = Get-RequiredPartCount -Value $value -MaxBytes 5000
            throw "單段超過 5000 bytes 上限，請把「拆成幾段」改成 $needed（或更多）。"
        }
        $secretNames = for ($i = 0; $i -lt $segments.Count; $i++) {
            Format-SecretName -Template $secretBox.Text -Index ($i + 1)
        }
        $lengths = ($segments | ForEach-Object { $_.Length }) -join ' + '
        Write-GuiLog "拆成 $lengths，Secret：$($secretNames -join '、')"

        if ($wranglerRadio.Checked) {
            if (-not $workerBox.Text.Trim()) {
                throw 'Wrangler 模式需要填 Worker 名稱。'
            }
            $plan = Get-WranglerSyncPlan -Segments $segments `
                -SecretNameTemplate $secretBox.Text -Worker $workerBox.Text.Trim()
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
            $confirm = [System.Windows.Forms.MessageBox]::Show(
                "即將更新 Worker「$($workerBox.Text.Trim())」的 Secret：`n" +
                ($secretNames -join "`n") +
                "`n$deleteText`n`n確定要繼續嗎？",
                '確認更新 Secret', 'YesNo', 'Question')
            if ($confirm -ne [System.Windows.Forms.DialogResult]::Yes) {
                Write-GuiLog '已取消更新。'
                return
            }

            $result = Sync-WranglerSecret -Segments $segments `
                -SecretNameTemplate $secretBox.Text -Worker $workerBox.Text.Trim() `
                -Plan $plan
            if ($result.WranglerOutput) { Write-GuiLog $result.WranglerOutput }
            foreach ($warning in $result.Warnings) { Write-GuiLog "警告：$warning" }
            if ($result.DeletedNames.Count -gt 0) {
                Write-GuiLog "已刪除舊的多餘段落：$($result.DeletedNames -join '、')"
            }
            Write-GuiLog "完成，已更新 $($secretNames -join '、')。"
        }
        else {
            Write-GuiLog '提醒：若之前拆的段數比這次多，請到 Cloudflare 後台手動刪除多餘的舊段落 Secret。'
            try {
                for ($i = 0; $i -lt $segments.Count; $i++) {
                    Set-Clipboard $segments[$i]
                    $script:ClipboardTouched = $true
                    $answer = [System.Windows.Forms.MessageBox]::Show(
                        "第 $($i + 1) 段已複製到剪貼簿。`n" +
                        "貼到 Secret「$($secretNames[$i])」存好後按確定繼續，取消則停止。",
                        '複製段落', 'OKCancel', 'Information')
                    if ($answer -ne [System.Windows.Forms.DialogResult]::OK) {
                        Write-GuiLog '已停止，剪貼簿已清掉。'
                        return
                    }
                }
                Write-GuiLog '完成，剪貼簿已清掉。'
            }
            finally {
                if ($script:ClipboardTouched) {
                    Clear-ClipboardContent
                    $script:ClipboardTouched = $false
                }
            }
        }
    }
    catch {
        Write-GuiLog "錯誤：$($_.Exception.Message)"
        [void][System.Windows.Forms.MessageBox]::Show(
            $_.Exception.Message, '錯誤', 'OK', 'Error')
    }
    finally {
        if (Clear-ClipboardIfOwn) {
            Write-GuiLog '剪貼簿裡的原始 cookie 已清掉。'
        }
    }
})

$form.Add_FormClosing({
    [void](Clear-ClipboardIfOwn -Force:$script:ClipboardTouched)
    $script:ClipboardTouched = $false
    $contentBox.Clear()
})

Sync-ServiceDefault
Write-GuiLog '就緒。貼上 cookie 後按「生成檔案並拆分」。'
[void]$form.ShowDialog()
