# Live terminal progress for app updates

The raw terminal streaming below is superseded by
[readable progress and error diagnostics](2026-09-13-updater-readable-logs.md),
following Ollie's feedback that the raw stream made results hard to find.

`make update` now stays in the terminal through the final iPhone and Apple Watch
results. Compiler stdout/stderr and device connection/transfer output stream to
both the terminal and the existing run log. Per-device messages identify the
installed-version check, installation, independent verification and notification.
The final summary preserves a verified phone even if the Watch or APNs fails.
Failures return a nonzero status. `make update-background` retains detached use;
`make update-foreground` remains compatible.

The existing signing, source/version checks, device selection, update lock,
private push transport and no-launch behavior are unchanged. A timeout or
Control-C stops the active command's process group before releasing the lock;
an interrupted run retains the results already verified.

## Verification

- `make test-updater`: 28 tests pass. A real subprocess waits for a terminal
  acknowledgement before exiting, proving progress arrives before completion
  in both compiler and device-command modes. Compiler stderr reaches both
  destinations, timeouts stop the subprocess, and nonzero exits retain errors.
- Success, partial Watch failure and interruption tests verify distinct device
  results and exit status; existing product identity, dirty checkout isolation,
  partial-install retry and private-notification checks remain green.
- Make dry runs select foreground output by default and detached output only
  for `update-background`. No app runtime code or signing configuration changed.

Ollie's preceding physical update completed independently on both devices at
**0.1.0 (1268)** from `4c8169ea4f437331ad24b603b52f86248ee14740`, with both APNs
notices accepted. That receipt proves the device release, not the new streaming
implementation: `.git/ironroad-updates/runs/20260913T124436Z-0dc05545/receipt.json`.

The roadmap page mirror is published through the repository script. The separate
Claude artifact preview cannot be published from this session because its
Artifact tool is unavailable.
