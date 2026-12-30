#!/bin/sh
# Build agent-cookie-splitter.exe (Windows amd64) from Linux/macOS.
# Embeds icon.ico + versioninfo.json when goversioninfo is on PATH:
#   go install github.com/josephspurrier/goversioninfo/cmd/goversioninfo@latest
set -eu
cd "$(dirname "$0")"
cp ../../cookie-splitter-gui.ps1 payload/
cp ../../src/CookieSplitter.psm1 payload/src/
cp icon.ico payload/ 2>/dev/null || { python3 make_icon.py && cp icon.ico payload/; }
if command -v goversioninfo >/dev/null 2>&1; then
  goversioninfo -64 -o resource.syso versioninfo.json
  trap 'rm -f resource.syso' EXIT
fi
GOOS=windows GOARCH=amd64 CGO_ENABLED=0 go build -trimpath -ldflags "-s -w -H windowsgui" -o agent-cookie-splitter.exe .
