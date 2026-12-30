# Build agent-cookie-splitter.exe (Windows amd64). Requires Go;
# embeds icon + version info when goversioninfo is on PATH:
#   go install github.com/josephspurrier/goversioninfo/cmd/goversioninfo@latest
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
Copy-Item ../../cookie-splitter-gui.ps1 payload/ -Force
Copy-Item ../../src/CookieSplitter.psm1 payload/src/ -Force
if (-not (Test-Path icon.ico)) { python make_icon.py }
Copy-Item icon.ico payload/ -Force
if (Get-Command goversioninfo -ErrorAction SilentlyContinue) {
    goversioninfo -64 -o resource.syso versioninfo.json
}
$env:GOOS = 'windows'; $env:GOARCH = 'amd64'; $env:CGO_ENABLED = '0'
go build -trimpath -ldflags "-s -w -H windowsgui" -o agent-cookie-splitter.exe .
Remove-Item resource.syso -ErrorAction SilentlyContinue
