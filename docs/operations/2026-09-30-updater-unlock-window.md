# Updater unlock window — 30 September 2026

Ironroad already builds with generic iOS/watchOS destinations and checks lock
state only immediately before a direct install. This change makes that contract
visible in the build log and limits the unlock request to that device's own
installation, rather than the entire phone-and-Watch update.

Regression coverage checks the generic destination and that installed-app and
lock-state reads occur only after build and provisioning audit. Device selection
and hardware UDID lookup remain early so ambiguous selections still fail before
an expensive build. The existing two-minute wait, eventual install attempt,
version read-back, Watch delivery handling and failure receipts are unchanged.

## Validation

- RED: 81 updater tests, two expected failures for the missing build guidance and
  overbroad unlock wording.
- GREEN: 81 updater tests passed with the build/install-order regression included.
- `git diff --check` passed.
- No Swift/app sources changed; no Xcode build, install, launch or release run.
  Physical-device acceptance remains for the owner's next update.

## Storage receipt

Owner: Codex updater-late-unlock, 30 September 2026.
SSD UUID verified: `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`, writable.
Worktree: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/updater-late-unlock`.
Scratch: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/updater-late-unlock`.
Tests use that scratch directory as process-local `TMPDIR`, disable Python bytecode,
and require no installed environment or new compiler cache. Temporary unittest
fixtures clean up automatically. Red/green logs and roadmap preview are retained
for review; no diagnostic source copies were made. Git control metadata remains
in the existing primary checkout. Initial free capacity: SSD 81 GiB, internal
164 GiB; post-tests: SSD 80 GiB, internal 163 GiB (shared concurrent machine).
Measured retained size: worktree 944 MiB; scratch 484 KiB. Subsequent concurrent
activity reduced SSD free capacity to 43 GiB; internal remained 163 GiB.
Retain this report; review scratch logs after PR acceptance, no earlier than
2 October 2026. The worktree remains available for PR review.
