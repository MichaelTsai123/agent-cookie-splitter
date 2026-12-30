<#
.SYNOPSIS
    Pure, testable helpers for agent-cookie-splitter.

.DESCRIPTION
    The extraction/splitting helpers are side-effect free and never
    print the cookie value. Send-SecretsToWrangler is the one
    delivery helper shared by the CLI and the GUI; interactive
    concerns live in split-cookie.ps1 and cookie-splitter-gui.ps1.
#>

Set-StrictMode -Version Latest

function Get-CookieValue {
    <#
    .SYNOPSIS
        Extracts the value to split from raw cookie file content.
    .PARAMETER Content
        Raw text read from the cookie file.
    .PARAMETER Mode
        ChatGPT: extract and reassemble the (possibly chunked)
        __Secure-next-auth.session-token value; if no such cookie is
        present, fall back to treating the whole content as the token.
        Raw: use the content as-is (only the leading "cookie:" prefix and
        line breaks are removed), for any other cookie or token.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Content,

        [ValidateSet('ChatGPT', 'Raw')]
        [string]$Mode = 'ChatGPT',

        [string]$CookieName = '__Secure-next-auth.session-token'
    )

    $text = $Content.Trim() -replace '^\s*cookie:\s*', ''
    if ([string]::IsNullOrWhiteSpace($text)) {
        throw 'Cookie file is empty.'
    }

    if ($Mode -eq 'Raw') {
        return ($text -replace '[\r\n]', '')
    }

    # NextAuth splits long session tokens into chunked cookies:
    #   __Secure-next-auth.session-token.0=...; __Secure-next-auth.session-token.1=...
    # The lookbehind keeps a longer cookie name that merely ends with
    # the same suffix from being mistaken for the session token.
    $pattern = '(?<![A-Za-z0-9_.\-])' + [regex]::Escape($CookieName) +
        '(?:\.(\d+))?=([^;]*)'
    $found = [regex]::Matches($text, $pattern)

    if ($found.Count -gt 0) {
        $chunked = @($found | Where-Object { $_.Groups[1].Success })
        if ($chunked.Count -gt 0) {
            # A partial or duplicated chunk set would reassemble into
            # a corrupt token and silently overwrite a good secret,
            # so anything but exactly .0, .1, .2, ... is refused.
            if ($chunked.Count -ne $found.Count) {
                throw 'session-token 同時出現未分段與分段 cookie，請確認貼上的內容。'
            }
            $indices = @($chunked | ForEach-Object { [int]$_.Groups[1].Value })
            $duplicates = @($indices | Group-Object |
                Where-Object { $_.Count -gt 1 } |
                ForEach-Object { ".$($_.Name)" })
            if ($duplicates.Count -gt 0) {
                throw "session-token 分段序號重複：$($duplicates -join '、')，請確認貼上的內容。"
            }
            $missing = @(0..($indices | Measure-Object -Maximum).Maximum |
                Where-Object { $_ -notin $indices } |
                ForEach-Object { ".$_" })
            if ($missing.Count -gt 0) {
                throw "session-token 分段不完整，缺少 $($missing -join '、')，請複製完整的 cookie header。"
            }
            $ordered = $chunked | Sort-Object { [int]$_.Groups[1].Value }
            $values = @($ordered | ForEach-Object { $_.Groups[2].Value.Trim() })
            if ($values -contains '') {
                throw 'session-token 分段中有空值，請確認貼上的內容。'
            }
            return ($values -join '')
        }
        if ($found.Count -gt 1) {
            throw 'session-token cookie 出現多次，請確認貼上的內容。'
        }
        $value = $found[0].Groups[2].Value.Trim()
        if (-not $value) {
            throw 'session-token cookie 是空的，請確認貼上的內容。'
        }
        return $value
    }

    # No session-token cookie found. Accept the content only if it
    # looks like a bare token (possibly quoted / wrapped across
    # lines); anything cookie-shaped means the wrong thing was pasted
    # and must not silently overwrite a good secret.
    $candidate = ($text -replace '\s', '').Trim('"')
    if ($candidate -notmatch '^[A-Za-z0-9+/_.\-]+={0,2}$') {
        throw '找不到 session-token cookie，請確認貼上的內容。'
    }
    return $candidate
}

function Split-String {
    <#
    .SYNOPSIS
        Splits a string into at most -Parts near-equal segments.
    .DESCRIPTION
        Concatenating the segments in order reproduces the original
        string exactly. Wrap the call in @(...) to always get an array,
        including when -Parts is 1.
    #>
    [CmdletBinding()]
    [OutputType([string[]], [System.Object[]])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Value,

        [ValidateRange(1, 100)]
        [int]$Parts = 2
    )

    if ($Parts -eq 1) {
        return @($Value)
    }

    $chunkSize = [Math]::Ceiling($Value.Length / $Parts)
    $segments = [System.Collections.Generic.List[string]]::new()

    for ($i = 0; $i -lt $Parts; $i++) {
        $start = $i * $chunkSize
        if ($start -ge $Value.Length) { break }
        $length = [Math]::Min($chunkSize, $Value.Length - $start)
        $segments.Add($Value.Substring($start, $length))
    }

    return $segments.ToArray()
}

function Format-SecretName {
    <#
    .SYNOPSIS
        Builds the destination secret name for one segment.
    .DESCRIPTION
        The template may contain {0}, replaced by the 1-based segment
        index (e.g. 'CHATGPT_WEB_COOKIE_{0}' -> 'CHATGPT_WEB_COOKIE_1').
        A template without {0} is only valid for the first segment.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Template,

        [Parameter(Mandatory = $true)]
        [ValidateRange(1, 100)]
        [int]$Index
    )

    # Cloudflare secret names are environment-variable shaped. Reject
    # anything else up front instead of failing (or deleting stale
    # names) against a template Wrangler would never accept.
    $probe = $Template.Replace('{0}', '1')
    if (([regex]::Matches($Template, '\{0\}')).Count -gt 1 -or
        $probe -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') {
        throw "Secret 名稱範本格式不正確：$Template（只允許英文字母、數字、底線與一個 {0}）"
    }
    if ($Template.Contains('{0}')) {
        return ($Template -f $Index)
    }
    if ($Index -eq 1) {
        return $Template
    }
    throw "Secret name template '$Template' must contain {0} when splitting into multiple parts."
}


function ConvertTo-SecretBulkJson {
    <#
    .SYNOPSIS
        Builds the JSON payload for `wrangler secret bulk` (stdin).
    .DESCRIPTION
        Returns a compact JSON object mapping each secret name to its
        segment, e.g. {"CHATGPT_WEB_COOKIE_1":"...","CHATGPT_WEB_COOKIE_2":"..."}.
        The caller pipes this to Wrangler over stdin so the values never
        land in a temp file or on a command line.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string[]]$Segments,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$SecretNameTemplate,

        [string[]]$DeleteNames = @()
    )

    $payload = [ordered]@{}
    for ($i = 0; $i -lt $Segments.Count; $i++) {
        $name = Format-SecretName -Template $SecretNameTemplate -Index ($i + 1)
        $payload[$name] = $Segments[$i]
    }
    # A null value deletes the secret (wrangler >= 4.97), used to
    # remove stale higher-numbered segments in the same deployment.
    foreach ($name in $DeleteNames) {
        $payload[$name] = $null
    }
    return ($payload | ConvertTo-Json -Compress)
}


function Get-FilteredCookie {
    <#
    .SYNOPSIS
        Keeps only the cookie pairs whose name starts with a prefix.
    .DESCRIPTION
        A full Muse cookie header is ~8 KiB of mostly unrelated
        cookies; only the __Host-hatch_ / hatch_ pairs carry the
        session. Filtering first keeps the generated cookie file and
        the resulting secrets as small as possible.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Content,

        [string[]]$Prefix = @(),

        [string[]]$Name = @()
    )

    if ($Prefix.Count -eq 0 -and $Name.Count -eq 0) {
        throw 'Get-FilteredCookie needs at least one -Prefix or -Name.'
    }

    $text = $Content.Trim() -replace '^\s*cookie:\s*', ''
    $kept = foreach ($pair in ($text -split ';')) {
        $pair = $pair.Trim()
        if (-not $pair) { continue }
        $cookieName = ($pair -split '=', 2)[0].Trim()
        $keep = $false
        foreach ($p in $Prefix) {
            if ($cookieName.StartsWith($p, [System.StringComparison]::OrdinalIgnoreCase)) {
                $keep = $true
                break
            }
        }
        if (-not $keep) {
            foreach ($n in $Name) {
                if ($cookieName -eq $n) { $keep = $true; break }
            }
        }
        if ($keep) { $pair }
    }

    if (-not $kept) {
        $wanted = @($Prefix | ForEach-Object { "$_*" }) + @($Name)
        throw "找不到 $($wanted -join ' / ') cookie，請確認貼上的內容。"
    }
    return (@($kept) -join '; ')
}

function Get-CookieServiceProfile {
    <#
    .SYNOPSIS
        Built-in per-service defaults used by the CLI and GUI.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('Muse', 'ChatGPT', 'Claude', 'Custom')]
        [string]$Name
    )

    switch ($Name) {
        'Muse' {
            return [pscustomobject]@{
                Name               = 'Muse'
                Mode               = 'Raw'
                CookiePrefixes     = @('__Host-hatch_', 'hatch_')
                CookieNames        = @()
                SecretNameTemplate = 'MUSE_WEB_COOKIE_{0}'
                FolderName         = 'muse_cookies'
                FilePrefix         = 'cookie_muse'
            }
        }
        'ChatGPT' {
            return [pscustomobject]@{
                Name               = 'ChatGPT'
                Mode               = 'ChatGPT'
                CookiePrefixes     = @()
                CookieNames        = @()
                SecretNameTemplate = 'CHATGPT_WEB_COOKIE_{0}'
                FolderName         = 'chatgpt_cookies'
                FilePrefix         = 'cookie_chatgpt'
            }
        }
        'Claude' {
            return [pscustomobject]@{
                Name               = 'Claude'
                Mode               = 'Raw'
                CookiePrefixes     = @()
                CookieNames        = @('sessionKey', 'lastActiveOrg')
                SecretNameTemplate = 'CLAUDE_WEB_COOKIE_{0}'
                FolderName         = 'claude_cookies'
                FilePrefix         = 'cookie_claude'
            }
        }
        default {
            return [pscustomobject]@{
                Name               = 'Custom'
                Mode               = 'Raw'
                CookiePrefixes     = @()
                CookieNames        = @()
                SecretNameTemplate = 'CUSTOM_COOKIE_{0}'
                FolderName         = 'cookies'
                FilePrefix         = 'cookie_custom'
            }
        }
    }
}

function Resolve-CookieInput {
    <#
    .SYNOPSIS
        Turns pasted/loaded cookie content into the value to split
        plus the content to store in the generated cookie file.
    .DESCRIPTION
        Muse / Claude: both are the filtered cookie string.
        ChatGPT: both are the extracted session token. The original
        header (with its unrelated cookies) is deliberately not kept.
        Custom: both are the raw value.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Content,

        [Parameter(Mandatory = $true)]
        [ValidateSet('Muse', 'ChatGPT', 'Claude', 'Custom')]
        [string]$ProfileName
    )

    $serviceProfile = Get-CookieServiceProfile -Name $ProfileName

    if ($serviceProfile.CookiePrefixes.Count -gt 0 -or $serviceProfile.CookieNames.Count -gt 0) {
        $filtered = Get-FilteredCookie -Content $Content `
            -Prefix $serviceProfile.CookiePrefixes -Name $serviceProfile.CookieNames
        $value = $filtered
        $fileContent = $filtered
    }
    elseif ($serviceProfile.Mode -eq 'ChatGPT') {
        $value = Get-CookieValue -Content $Content -Mode ChatGPT
        $fileContent = $value
    }
    else {
        $value = Get-CookieValue -Content $Content -Mode Raw
        $fileContent = $value
    }

    return [pscustomobject]@{
        Profile     = $serviceProfile
        Value       = $value
        FileContent = $fileContent
    }
}

function Assert-WorkerName {
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Worker
    )
    if ($Worker -notmatch '^[A-Za-z0-9][A-Za-z0-9_-]*$') {
        throw "Worker 名稱格式不正確：$Worker"
    }
}

function Clear-ClipboardContent {
    <#
    .SYNOPSIS
        Empties the clipboard instead of leaving a placeholder space.
    .DESCRIPTION
        Uses WinForms Clipboard.Clear on an STA thread; falls back to
        writing a single space where WinForms is unavailable. Note
        that clipboard history (Win+V) and cloud clipboard sync can
        still retain earlier copies.
    #>
    [CmdletBinding()]
    param()
    try {
        Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
        [System.Windows.Forms.Clipboard]::Clear()
    }
    catch {
        Set-Clipboard ' '
    }
}

function Send-SecretsToWrangler {
    <#
    .SYNOPSIS
        Updates Worker secrets via `wrangler secret bulk` over stdin.
    .DESCRIPTION
        The JSON payload is piped over stdin so secret values never
        appear in a command line, a temp file, or the clipboard.
        Reuses the existing `wrangler login` session; this tool stores
        no Cloudflare credential of its own.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Json,

        [Parameter(Mandatory = $true)]
        [string]$Worker
    )

    Assert-WorkerName -Worker $Worker
    if (-not (Get-Command wrangler -ErrorAction SilentlyContinue)) {
        throw '找不到 wrangler。請先安裝 Wrangler 並執行 wrangler login，或改用剪貼簿模式。'
    }

    # Force UTF-8 so Windows PowerShell 5.1 does not mangle
    # non-ASCII values when piping to a native command.
    $previousEncoding = $OutputEncoding
    try {
        $OutputEncoding = New-Object System.Text.UTF8Encoding($false)
        # Native tools can echo request contents in either stream.
        # Suppress both completely, including on failure. Do not log
        # the raw output, PowerShell error message, or request JSON.
        $ErrorActionPreference = 'Continue'
        if (Test-Path Variable:PSNativeCommandUseErrorActionPreference) {
            Set-Variable -Name PSNativeCommandUseErrorActionPreference -Value $false -Scope Local
        }
        Set-Variable -Name LASTEXITCODE -Scope Global -Value $null
        try {
            $Json | & wrangler secret bulk --name $Worker 2>&1 | Out-Null
            $exitCode = Get-Variable -Name LASTEXITCODE -Scope Global -ValueOnly
        }
        catch {
            throw '無法執行 wrangler secret bulk。請確認 Wrangler 安裝、登入與權限；原始輸出已隱藏。'
        }
        if ($null -eq $exitCode -or $exitCode -ne 0) {
            throw "wrangler secret bulk 失敗（exit code $exitCode）。請確認登入、Worker 名稱及權限；原始輸出已隱藏。"
        }
        return 'Wrangler Secret 更新成功。'
    }
    finally {
        $OutputEncoding = $previousEncoding
    }
}


function Get-StaleSecretName {
    <#
    .SYNOPSIS
        Finds existing segment secrets beyond the current part count.
    .DESCRIPTION
        If a previous run split into 3 parts and this run splits into
        2, the old _3 secret would linger and a backend that reads
        "however many segments exist" would reassemble a corrupt
        cookie. This returns those stale names so the caller can
        delete them in the same bulk update.
    #>
    [CmdletBinding()]
    [OutputType([string[]], [System.Object[]])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [string[]]$ExistingNames,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$SecretNameTemplate,

        [Parameter(Mandatory = $true)]
        [ValidateRange(1, 100)]
        [int]$Parts
    )

    if (-not $SecretNameTemplate.Contains('{0}')) {
        return @()
    }
    $pattern = '^' + [regex]::Escape($SecretNameTemplate).Replace('\{0}', '(\d+)') + '$'
    $stale = foreach ($name in $ExistingNames) {
        if ($name -match $pattern -and [int]$Matches[1] -gt $Parts) {
            $name
        }
    }
    return @($stale | Sort-Object)
}

function Test-SegmentSize {
    <#
    .SYNOPSIS
        Checks every segment fits the secret store's byte limit.
    .DESCRIPTION
        Cloudflare Worker secrets are limited to about 5.1 KiB per
        value. Checking UTF-8 byte length before delivery turns a
        late Wrangler/paste failure into an early, clear error that
        says how many parts are needed. -MaxBytes 0 disables the check.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string[]]$Segments,

        [ValidateRange(0, 1048576)]
        [int]$MaxBytes = 5000
    )

    if ($MaxBytes -eq 0) { return $true }
    foreach ($segment in $Segments) {
        if ([System.Text.Encoding]::UTF8.GetByteCount($segment) -gt $MaxBytes) {
            return $false
        }
    }
    return $true
}

function Get-RequiredPartCount {
    <#
    .SYNOPSIS
        Minimum part count so each segment fits -MaxBytes.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Value,

        [ValidateRange(1, 1048576)]
        [int]$MaxBytes = 5000
    )

    $bytes = [System.Text.Encoding]::UTF8.GetByteCount($Value)
    return [Math]::Max(1, [Math]::Ceiling($bytes / $MaxBytes))
}

function Get-WranglerSecretName {
    <#
    .SYNOPSIS
        Lists existing secret names on a Worker via Wrangler.
    #>
    [CmdletBinding()]
    [OutputType([string[]], [System.Object[]])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Worker
    )

    Assert-WorkerName -Worker $Worker
    $output = & wrangler secret list --name $Worker 2>$null
    if ($LASTEXITCODE -ne 0) {
        throw "wrangler secret list 失敗（exit code $LASTEXITCODE）。"
    }
    $parsed = ($output -join "`n") | ConvertFrom-Json
    return @($parsed | ForEach-Object { $_.name })
}

function Get-WranglerVersion {
    [CmdletBinding()]
    [OutputType([version])]
    param()

    $output = & wrangler --version 2>$null
    if ($LASTEXITCODE -ne 0 -or ($output -join ' ') -notmatch '(\d+\.\d+\.\d+)') {
        return $null
    }
    return [version]$Matches[1]
}

function Get-WranglerSyncPlan {
    <#
    .SYNOPSIS
        Works out which stale segment secrets a sync would delete.
    .DESCRIPTION
        Call this before asking the user to confirm, so the
        confirmation can name every secret that will be deleted
        instead of mentioning deletion in the abstract. Pass the
        resulting plan to Sync-WranglerSecret so exactly the
        confirmed names are deleted.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string[]]$Segments,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$SecretNameTemplate,

        [Parameter(Mandatory = $true)]
        [string]$Worker
    )

    Assert-WorkerName -Worker $Worker
    # Validate the template (and every resulting name) before any
    # Wrangler call, so a bad template fails before confirmation.
    $updated = for ($i = 0; $i -lt $Segments.Count; $i++) {
        Format-SecretName -Template $SecretNameTemplate -Index ($i + 1)
    }
    if (-not (Get-Command wrangler -ErrorAction SilentlyContinue)) {
        throw '找不到 wrangler。請先安裝 Wrangler 並執行 wrangler login，或改用剪貼簿模式。'
    }

    $warnings = [System.Collections.Generic.List[string]]::new()
    $stale = @()
    $deleteNames = @()
    $staleCheckFailed = $false
    try {
        $existing = @(Get-WranglerSecretName -Worker $Worker)
        $stale = @(Get-StaleSecretName -ExistingNames $existing `
            -SecretNameTemplate $SecretNameTemplate -Parts $Segments.Count)
        if ($stale.Count -gt 0) {
            $version = Get-WranglerVersion
            if ($null -ne $version -and $version -ge [version]'4.97.0') {
                $deleteNames = $stale
            }
            else {
                $warnings.Add(
                    "偵測到舊的多餘段落 $($stale -join '、')，但目前 Wrangler 版本" +
                    "不支援 bulk 刪除，請到 Cloudflare 後台手動刪除。")
            }
        }
    }
    catch {
        $staleCheckFailed = $true
        $warnings.Add('無法列出現有 Secret 檢查舊段落；請手動確認是否有舊段落（原始錯誤已隱藏）。')
    }

    return [pscustomobject]@{
        Worker           = $Worker
        SecretNameTemplate = $SecretNameTemplate
        Parts            = $Segments.Count
        UpdatedNames     = @($updated)
        StaleNames       = @($stale)
        DeleteNames      = @($deleteNames)
        Warnings         = @($warnings)
        StaleCheckFailed = $staleCheckFailed
    }
}

function Sync-WranglerSecret {
    <#
    .SYNOPSIS
        Updates segment secrets and removes stale higher segments.
    .DESCRIPTION
        Lists existing secrets, finds stale segments beyond the
        current part count, and deletes them in the same bulk request
        (null values, requires wrangler >= 4.97). When cleanup is not
        possible, the stale names are returned as warnings for manual
        deletion instead of failing the update. Pass -Plan from
        Get-WranglerSyncPlan to delete exactly the names the user
        confirmed.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string[]]$Segments,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$SecretNameTemplate,

        [Parameter(Mandatory = $true)]
        [string]$Worker,

        [pscustomobject]$Plan
    )

    Assert-WorkerName -Worker $Worker
    if ($null -eq $Plan) {
        $Plan = Get-WranglerSyncPlan -Segments $Segments `
            -SecretNameTemplate $SecretNameTemplate -Worker $Worker
    }
    elseif ($Plan.Worker -ne $Worker -or
        $Plan.SecretNameTemplate -ne $SecretNameTemplate -or
        $Plan.Parts -ne $Segments.Count) {
        throw 'Wrangler 更新計畫與目前的 Worker／Secret 名稱範本／段數不一致，請重新確認。'
    }

    $json = ConvertTo-SecretBulkJson -Segments $Segments `
        -SecretNameTemplate $SecretNameTemplate -DeleteNames $Plan.DeleteNames
    $wranglerOutput = Send-SecretsToWrangler -Json $json -Worker $Worker

    return [pscustomobject]@{
        UpdatedNames     = @($Plan.UpdatedNames)
        DeletedNames     = @($Plan.DeleteNames)
        StaleNames       = @($Plan.StaleNames)
        StaleCheckFailed = $Plan.StaleCheckFailed
        Warnings         = @($Plan.Warnings)
        WranglerOutput   = $wranglerOutput
    }
}


function Get-StaleGeneratedFile {
    <#
    .SYNOPSIS
        Lists older tool-generated cookie files eligible for pruning.
    .DESCRIPTION
        Only files matching the tool's own timestamped naming scheme
        (<prefix>_yyyyMMdd-HHmmss.txt) are returned. A user-named file
        such as cookie_muse_backup.txt never matches and is never
        deleted. The file to keep (usually the one just generated) is
        excluded by file name, so a relative -KeepPath works too.
    #>
    [CmdletBinding()]
    [OutputType([System.IO.FileInfo[]], [System.Object[]])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Folder,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$FilePrefix,

        [string]$KeepPath
    )

    if (-not (Test-Path -LiteralPath $Folder -PathType Container)) {
        return @()
    }
    $pattern = '^' + [regex]::Escape($FilePrefix) + '_\d{8}-\d{6}\.txt$'
    # Compare by file name, not full path: cleanup only happens inside
    # one folder, and a relative -KeepPath (from a relative folder
    # field in the GUI) would never equal the absolute FullName, so
    # the just-generated file would be pruned as if it were stale.
    $keepName = if ($KeepPath) { Split-Path $KeepPath -Leaf } else { '' }
    $stale = Get-ChildItem -LiteralPath $Folder -File |
        Where-Object { $_.Name -match $pattern -and $_.Name -ne $keepName }
    return @($stale)
}

Export-ModuleMember -Function Get-CookieValue, Split-String, Format-SecretName, ConvertTo-SecretBulkJson, Get-FilteredCookie, Get-CookieServiceProfile, Resolve-CookieInput, Clear-ClipboardContent, Send-SecretsToWrangler, Get-StaleSecretName, Test-SegmentSize, Get-RequiredPartCount, Get-WranglerSyncPlan, Sync-WranglerSecret, Get-StaleGeneratedFile
