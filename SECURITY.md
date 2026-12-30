# Security Policy

## Handling cookies

This tool exists to move a live session cookie into a secret store.
Treat every real cookie file exactly like a password:

- Never commit a real cookie to git, paste it into an issue, or share
  a screenshot that shows it. The `.gitignore` blocks common cookie files, credential exports and
  local configuration, but it cannot protect every filename or already
  tracked files. Review `git status` and run
  `./tools/Test-RepositorySecrets.ps1` before pushing.
- If a real cookie is ever exposed (pushed, pasted, screenshotted),
  assume it is compromised: revoke the affected session using the
  service's session-management settings, then obtain a fresh cookie.
  Deleting the file or the commit is not enough.
- The sample files under `samples/` are intentionally empty. Keep
  them that way.

## What the tool does with your cookie

- Reads it from a local file you select.
- In clipboard mode, copies each segment to your local clipboard,
  one at a time, and clears the clipboard when it finishes, fails,
  or is interrupted. Note that clipboard history (Win+V) or cloud
  clipboard sync may still retain copies; disable them if that
  matters to you.
- In Wrangler mode, pipes the segments to your locally installed
  Wrangler over stdin. No API token is stored by this tool; it
  reuses your existing `wrangler login` session.
- In the GUI, cookie contents are hidden by default. The show option
  reveals them for manual editing only; use the clear button when done.
  Closing the window or clearing also empties the clipboard when it
  still holds the pasted cookie or a segment this tool copied, but
  never a newer copy made for something else. Hiding and clearing
  are not secure memory erasure.
- The tool does not intentionally log secret values. Raw Wrangler bulk
  stdout/stderr is suppressed on success and failure; only a status or
  exit code is shown. Wrangler is an external program with its own
  logging behavior. The tool only sends values to Cloudflare via your
  own Wrangler login in Wrangler mode.
- The source file is never deleted or modified, with one
  exception: the GUI's opt-in "generate cookie file" cleanup
  deletes older files matching the tool's own timestamped
  naming scheme (`cookie_<service>_yyyyMMdd-HHmmss.txt`) in the
  target folder, keeping only the newest. If you load one of
  those generated files as the source, it will be deleted once
  the new file is written. Files you named yourself (for
  example `cookie_muse_backup.txt`) never match that scheme
  and are never touched.

## Reporting a vulnerability

If GitHub's private vulnerability reporting is enabled, use the
repository's Security tab to report a vulnerability privately. If that
option is unavailable, open an issue asking the maintainer for a private
contact channel; do not include exploit details or actual credentials.

If a credential was exposed, revoke or rotate it immediately using the
service's session-management settings; simply deleting a file or signing
out locally may not invalidate every session.

The repository scan checks tracked filenames and selected high-confidence
credential patterns. It is a guardrail, not a guarantee; it cannot verify
arbitrary secrets, binary images, external logs, or old commits.
