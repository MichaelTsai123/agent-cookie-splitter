# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.2.9] - 2026-12-31

### Fixed

- README example corrected: the Muse cookie is the long one that
  needs splitting.
- Release workflow fix; launcher version info bumped to 1.2.9.
  No functional changes from 1.2.8.

## [1.2.8] - 2026-12-30

### Added

- Single-file `agent-cookie-splitter.exe` Windows launcher (source in
  `tools/launcher/`): embeds the GUI script, runs it with the built-in
  Windows PowerShell, and writes generated cookie files next to the
  exe, with a split-cookie icon and version info embedded.
  Unsigned, so SmartScreen may warn on first run.
- Release workflow: pushing a `v*` tag (or manual dispatch) builds
  the exe and zip and publishes a GitHub Release with SHA-256 sums.

### Fixed

- ChatGPT chunked session-token cookies are now validated before
  reassembly: missing, duplicated, empty, or mixed chunked and
  unchunked cookies are refused instead of silently producing a
  corrupt token that overwrites a good secret. A longer cookie name
  ending in the same suffix no longer matches.
- Wrangler delivery now plans first (`Get-WranglerSyncPlan`) so the
  confirmation in both GUI and CLI names every stale segment secret
  that will be deleted, and exactly those confirmed names are
  deleted. Secret name templates and Worker names are validated
  before any Wrangler call.
- Closing the GUI or pressing clear now empties the clipboard when
  it still holds the manually pasted cookie or a copied segment
  (previously only the paste button and segment flow cleared it),
  without touching a newer copy made for something else. Clearing
  empties the clipboard instead of leaving a placeholder space.

### Changed

- README now shows a GUI screenshot with example data; help
  examples use the generic `my-worker` name.

## [1.2.7] - 2026-12-28

### Added

- Hide GUI cookie contents by default, with an explicit show toggle
  for manual editing; the value is hidden again when a run starts.
- A tracked-file credential guardrail in CI and for local pre-push checks.

### Changed

- Expanded ignored credential exports and local secret files.
- Suppress raw Wrangler bulk output on both success and failure;
  retain a safe status/exit code instead.
- Document safe private reporting and credential revocation.

## [1.2.6] - 2026-12-28

### Changed

- Muse profile default secret template is now the generic
  `MUSE_WEB_COOKIE_{0}` (edit the field if your backend reads a
  custom name).

## [1.2.5] - 2026-12-28

### Added

- README usage example section.

## [1.2.4] - 2026-12-28

### Changed

- The repository root now has a single entry point,
  `run-cookie-splitter-gui.bat`; the CLI double-click launcher moved
  to `tools/run-split-cookie-cli.bat`. README quick start is
  GUI-first and includes a screenshot.

### Fixed

- GUI "generate cookie file" checkbox label no longer truncates.

## [1.2.3] - 2026-12-28

### Added

- `SOP.md`: step-by-step operating procedure (copying the cookie
  from DevTools, GUI delivery, verification, troubleshooting, and
  the pre-push checklist), linked from the README.

## [1.2.2] - 2026-12-28

### Fixed

- GUI generated-file cleanup no longer deletes the just-generated
  file when the folder field contains a relative path: the keep
  check compares file names instead of full paths.

## [1.2.1] - 2026-12-28

### Fixed

- GUI generated-file cleanup only deletes the tool's own
  timestamped files (`cookie_<service>_yyyyMMdd-HHmmss.txt`);
  user-named files such as `cookie_muse_backup.txt` are never
  touched. SECURITY.md now documents this exception to the
  "source file is never deleted" rule.

## [1.2.0] - 2026-12-28

### Added

- Wrangler delivery now removes stale higher-numbered segments
  (e.g. an old `_3` after switching from 3 parts to 2) in the same
  bulk update, when Wrangler >= 4.97 supports null deletion;
  otherwise it warns for manual deletion. Clipboard mode warns too.
- Segment size check (`-MaxSegmentBytes`, default 5000): delivery is
  refused early, with the required part count, when a segment would
  exceed the secret store's byte limit.

### Fixed

- ChatGPT mode no longer accepts arbitrary pasted content as a bare
  token: cookie-shaped input without a session-token now errors
  instead of silently overwriting a good secret.
- GUI text boxes no longer truncate pasted headers at 32,767 chars.
- GUI "generate cookie file" is now opt-in, keeps only the newest
  generated file, and ChatGPT files store only the extracted token.
- Pasting from the clipboard in the GUI clears the clipboard, as
  does finishing a run while it still holds the original cookie.

## [1.1.0] - 2026-12-28

### Added

- GUI front end (`cookie-splitter-gui.ps1` +
  `run-cookie-splitter-gui.bat`): pick a service, paste or load a
  cookie, and the tool filters it, generates a timestamped cookie
  file, splits it, and delivers the segments to the clipboard or
  Wrangler.
- Service profiles for Muse (keeps `__Host-hatch_` / `hatch_`
  cookies), ChatGPT (session-token extraction), Claude (keeps
  `sessionKey` / `lastActiveOrg`), and Custom (raw).

## [1.0.0] - 2026-12-28

### Added

- Extract and reassemble chunked NextAuth session-token cookies
  (`__Secure-next-auth.session-token.0/.1/...`), then split the token
  into near-equal segments for size-limited secret stores.
- Windows file picker (double-click to select) with an arrow-key
  console menu fallback (`-ConsoleMenu`), or direct `-Path` input.
- `Raw` mode for splitting any other cookie or token as-is.
- Configurable segment count, secret-name template, start folder,
  and minimum-length sanity check.
- Optional Wrangler delivery (`-Destination Wrangler -WorkerName <name>`):
  segments are piped as JSON to `wrangler secret bulk` over stdin,
  updating all secrets in a single deployment without the clipboard
  or a temp file.
- Clipboard is cleared on completion, error, or Ctrl+C; the token is
  never printed and the source file is never deleted.
- Double-click launcher (`run-split-cookie.bat`), Pester test suite,
  PSScriptAnalyzer settings, and GitHub Actions CI.
- `.gitignore` rules that keep real cookie files out of git.
