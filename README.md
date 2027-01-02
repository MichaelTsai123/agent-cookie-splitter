# agent-cookie-splitter

![PowerShell](https://img.shields.io/badge/PowerShell-5.1%20%7C%207-5391FE?logo=powershell&logoColor=white)
![Platform](https://img.shields.io/badge/Platform-Windows-0078D6?logo=windows&logoColor=white)
![Version](https://img.shields.io/badge/Version-1.2.9-pink)
![License](https://img.shields.io/badge/License-MIT-blue)

English | [繁體中文](README.zh-TW.md)

Split an over-long cookie / session token into segments and copy them to the clipboard one at a time, so you can paste them into a secret store with a per-value size limit (e.g. Cloudflare Worker secrets, ~5.1 KiB each). The receiving side concatenates the segments to restore the original value.

## Why split

Some services set very long cookies. The Muse cookie, for example, often exceeds 5.1 KiB and does not fit in a single Cloudflare secret. Split it into `MUSE_WEB_COOKIE_1` + `MUSE_WEB_COOKIE_2`, store each part separately, and concatenate them when reading. ChatGPT's session-token may be chunked by NextAuth into `.0`, `.1`, `.2`, … cookies; this tool first reassembles them in order, then splits as needed (one segment is enough if it is not that long).

## Example use

Split a Muse / ChatGPT cookie into segments, store them as Cloudflare Worker secrets, and concatenate them on the backend to restore the original value.

For a step-by-step walkthrough that needs no background knowledge, see [SOP.md](SOP.md) (currently in Traditional Chinese).

## Quick start

Requirements: Windows + Windows PowerShell 5.1 (built in) or PowerShell 7.

Download **`agent-cookie-splitter.exe`** from the Release and double-click to open it (no install; generated cookie files are written next to the exe), or use the zip version and double-click `run-cookie-splitter-gui.bat`. The exe is an unsigned launcher, so Windows SmartScreen may warn — choose "More info → Run anyway". It embeds this repository's GUI script; the source is in `tools/launcher/` and can be inspected and rebuilt.

<p align="center"><img src="docs/images/gui.png" width="720" alt="agent-cookie-splitter GUI"><br><sub>GUI main window (sample data; cookie contents hidden by default)</sub></p>

1. Pick a service: **Muse / ChatGPT / Claude / Custom**. The secret name template is filled in automatically (editable).
2. Enter the cookie with "Paste from clipboard" / "Load from file"; contents are hidden by default. To edit or paste into the text box directly, tick "Show Cookie" first (the screenshot above uses sample data).
3. Choose a destination and click "Generate file and split":
   - **Wrangler direct delivery (recommended)**: install [Wrangler](https://developers.cloudflare.com/workers/wrangler/) and run `wrangler login` first. Enter the Worker name and the segments are fed via stdin to `wrangler secret bulk`, updating all secrets in one deployment — no clipboard, no temp files. Stale extra segments are cleaned up automatically (e.g. 3 segments last time, 2 this time: `_3` is deleted in the same run; requires Wrangler 4.97+, older versions warn and ask you to delete manually).
   - **Clipboard (manual paste)**: zero dependencies; paste each segment into the Cloudflare dashboard as prompted. Downsides: values pass through the clipboard (other programs can read it, Win+V history may retain it), and stale extra segments must be deleted by hand.
4. The tool filters automatically (Muse keeps only `__Host-hatch_`/`hatch_`, Claude keeps only `sessionKey`/`lastActiveOrg`, ChatGPT extracts and reassembles the chunked session-token). If "Auto-generate cookie file" is ticked (off by default; only the latest file is kept and old tool-generated files are deleted — files you named yourself, e.g. `cookie_muse_backup.txt`, are never touched), a timestamped cookie file is written to the corresponding folder (e.g. `muse_cookies\cookie_muse_20261228-193500.txt`; for ChatGPT only the extracted token is stored, not the full original header).
5. When done, click "Clear contents" and close the window. If the clipboard still holds the cookie you pasted or a segment the tool copied, it is cleared automatically (Win+V history and cloud clipboard sync may still retain copies).

A web page cannot read another site's HttpOnly cookies, so the cookie still has to be copied from the browser once by hand; filtering, saving, splitting, and updating after that are automatic. See [SOP.md](SOP.md) (currently in Traditional Chinese) for the step-by-step flow.

The `-ExecutionPolicy Bypass` in the `.bat` applies only to that single run and does not change system settings; running the `.ps1` directly without that layer may be blocked by the execution policy. The CLI double-click launcher is `tools\run-split-cookie-cli.bat` (file picker + clipboard flow); most users do not need it.

## Advanced usage

```powershell
# Specify a file directly, skipping the file picker
.\split-cookie.ps1 -Path .\cookie_chatgpt.txt

# Pick a file with arrow keys in the console (no mouse)
.\split-cookie.ps1 -ConsoleMenu

# Pick from another folder
.\split-cookie.ps1 -Folder .\local_cookies

# Split another cookie / token as-is (no ChatGPT-specific extraction)
.\split-cookie.ps1 -Mode Raw -SecretNameTemplate 'MUSE_WEB_COOKIE_{0}'

# Split into three segments
.\split-cookie.ps1 -Parts 3
```

| Parameter | Description | Default |
| --- | --- | --- |
| `-Path` | Cookie file path; omit to open the file picker | — |
| `-Folder` | Starting folder for the file picker | Script folder |
| `-Mode` | `ChatGPT` extracts the session token; `Raw` splits as-is | `ChatGPT` |
| `-SecretNameTemplate` | Secret name shown in prompts; `{0}` is the segment number | `CHATGPT_WEB_COOKIE_{0}` |
| `-Parts` | Number of segments | `2` |
| `-MinimumLength` | Shorter than this is treated as the wrong file and refused | `100` |
| `-Destination` | `Clipboard` for manual paste; `Wrangler` to update secrets directly | `Clipboard` |
| `-WorkerName` | Worker to update in Wrangler mode | — |
| `-ConsoleMenu` | Pick a file with arrow keys instead of the file dialog | Off |
| `-Force` | Skip the confirmation before updating in Wrangler mode | Off |
| `-MaxSegmentBytes` | Per-segment UTF-8 byte limit; warns with the required segment count when exceeded (0 = unlimited) | `5000` |

Full help: `Get-Help .\split-cookie.ps1 -Full`.

## How it works

- `src/CookieSplitter.psm1` is a pure-function module (extraction, splitting, naming) that does not touch the clipboard or filesystem and can be tested independently.
- `split-cookie.ps1` is the CLI and `cookie-splitter-gui.ps1` is the GUI; both share the same module.
- The GUI shows only the length by default; contents can be shown manually and are hidden again when running. Raw Wrangler output is never shown in the GUI or CLI; the clipboard is cleared on normal completion, cancellation, or handled errors.

## Security notes

**A cookie is a login credential, on par with a password.**

- **Never commit** a real cookie file to git. `.gitignore` excludes common credential filenames and export formats; already-tracked files still need checking yourself. Before pushing, check `git status` and run `./tools/Test-RepositorySecrets.ps1`.
- Once a real cookie is committed or leaked, deleting it later may not help — git history and other people's clones may retain copies. Immediately revoke or rotate the credential through the service's session management; signing out locally alone may not be enough.
- Clipboard mode makes no network connections. Wrangler mode uploads the segments to Cloudflare (through your local Wrangler login) and contacts no other service.

Also note: using a cookie to automate the ChatGPT / Claude web apps may violate those services' terms and put the account at risk of restriction. Prefer the official API when one is available.

See [SECURITY.md](SECURITY.md) for details.

## Development

```powershell
# Check tracked filenames and common credential formats before pushing
./tools/Test-RepositorySecrets.ps1

# Unit tests (Pester 5)
Invoke-Pester ./tests

# Static analysis (PSScriptAnalyzer)
Invoke-ScriptAnalyzer -Path . -Recurse -Settings ./PSScriptAnalyzerSettings.psd1
```

CI runs the same tests and checks on `windows-latest` (`.github/workflows/ci.yml`).

## License

[MIT](LICENSE)
