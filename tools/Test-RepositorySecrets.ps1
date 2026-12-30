<#
.SYNOPSIS
    Check tracked working-tree files for common credential exports and
    high-confidence secret patterns. Never print matched secret values.
.NOTES
    Run from a clean checkout in CI. This is not a history or binary scan.
#>
[CmdletBinding()]
param(
    [string]$RepositoryRoot = (Split-Path -Parent $PSScriptRoot)
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$rawPaths = @(git -C $RepositoryRoot ls-files -z)
if ($LASTEXITCODE -ne 0) { throw 'Unable to list tracked repository files.' }
$paths = @(($rawPaths -join "`n") -split [char]0 | Where-Object { $_ })
$findings = [System.Collections.Generic.List[string]]::new()
$patterns = [ordered]@{
    GitHubToken = '\b(?:gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,})\b'
    ApiKey = '\b(?:sk-(?:proj-)?[A-Za-z0-9_-]{30,}|AIza[A-Za-z0-9_-]{35}|AKIA[A-Z0-9]{16}|xox[baprs]-[A-Za-z0-9-]{20,})\b'
    Jwt = '\beyJ[A-Za-z0-9_-]{15,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\b'
    PrivateKey = '-----BEGIN (?:[A-Z]+ )?PRIVATE KEY-----'
    SessionCookie = '(?i)(?:__Secure-next-auth\.session-token(?:\.\d+)?|sessionKey|(?:__Host-)?hatch_[\w-]+)\s*=\s*[A-Za-z0-9._+/=-]{40,}'
}
$checked = 0
foreach ($path in $paths) {
    $name = [System.IO.Path]::GetFileName($path)
    $file = Join-Path $RepositoryRoot $path
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
        $findings.Add("${path}: tracked file missing from working tree")
        continue
    }

    if ($path -match '^samples/[^/]+_sample_cookie\.txt$') {
        if ((Get-Item -LiteralPath $file).Length -ne 0) {
            $findings.Add("${path}: cookie sample must remain empty")
        }
        continue
    }

    $isEnv = $name -match '^(?:\.env|\.dev\.vars)(?:\.|$)' -and
        $name -notin @('.env.example', '.dev.vars.example')
    $isCredentialExport = $path -match '(?i)(?:^|/)(?:[^/]*_cookies|[^/]*_tokens|\.wrangler)/' -or
        $name -match '(?i)cookie.*\.(?:txt|json|csv|log|bak)$' -or
        $name -match '(?i)\.(?:har|pem|key|pfx|p12|kdbx|log)$' -or
        $name -match '(?i)\.local\.(?:txt|json)$'
    if ($isEnv -or $isCredentialExport) {
        $findings.Add("${path}: credential-shaped file must not be tracked")
        continue
    }

    # Known binary images are reviewed separately by the maintainer.
    if ($name -match '(?i)\.(?:png|jpe?g|gif|webp|ico)$') { continue }
    $bytes = [System.IO.File]::ReadAllBytes($file)
    if ($bytes.Length -eq 0) { continue }
    $content = [System.Text.Encoding]::UTF8.GetString($bytes)
    if ($content.Contains([char]0)) {
        $findings.Add("${path}: unreviewed binary or non-UTF-8 file")
        continue
    }
    $checked++
    foreach ($rule in $patterns.GetEnumerator()) {
        if ([regex]::IsMatch($content, $rule.Value)) {
            $findings.Add("${path}: $($rule.Key) pattern detected")
        }
    }
}

if ($findings.Count -gt 0) {
    foreach ($finding in $findings) { Write-Warning $finding }
    throw "Repository credential check failed ($($findings.Count) finding(s)). Values omitted."
}
Write-Host "Repository credential check passed ($checked text files checked; image pixels and history not scanned)."
