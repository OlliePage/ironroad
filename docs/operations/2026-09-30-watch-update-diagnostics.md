# Watch update diagnostics — 30 September 2026

The owner run `20260930T120823Z-8539ec68` verified iPhone build 3508,
read Watch build 3505 six times, then hit CoreDevice tunnel errors. Failed
reads cannot establish whether the phone delivered the Watch app.

The updater now reports each polling observation, keeps recoverable command
errors in the full log, labels unavailable verification explicitly, and says
“delivery not confirmed” before direct installation. Receipts retain the last
observed version separately from installation success. A later mismatched
readback replaces that observation before the update is rejected. The final
summary gives connection recovery guidance when the Watch remains unverified.
The second polling window is announced, including possible timeout overrun.

Signing, device selection, direct-install count, install-record fallback and
matching-version requirements are unchanged. No physical install was run for
this change. This tooling change does not require a player release-log entry.

## Verification

- `make test-updater`: 80 tests passed after integrating current master (including PR #258), including failed polls, empty listings,
  process timeout, later delivery recovery and mismatched direct readback.
- New logging regressions were observed failing before their implementation.
- `git diff --check`: passed.
- Independent static review found and then cleared the stale-observation issue.
- Native apps and the Swift suite were not rebuilt for this Python-only change.

## Storage receipt

Owner: Codex chat, branch `Codex/watch-update-diagnostics`.
Created: 2026-09-30. No diagnostic copy of application or agent state was made.
SSD UUID: `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`, mounted writable.
Estimated new scratch growth: under 10 MiB; no dependencies or build caches added.
Actual scratch: 980 KiB before final publication, at
`/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/pl-watch-update-diagnostics`.
Test temporary files use its `tmp` directory and are cleaned by unittest.
Retained: red/green test logs and generated roadmap previews; hold for PR review.
Review deadline: 2026-10-14; owning chat to reconcile after acceptance. Keep this
small durable report at least 90 days. No other session's outputs were removed.
Free space before: internal 180 GiB, SSD 51 GiB; after tests: internal 179 GiB,
SSD 85 GiB. Concurrent activity changed disk totals; this task produced under
1 MiB of retained scratch, entirely on the verified SSD. Python bytecode writes
were disabled. No internal bulk storage was created by these tests.

Roadmap claim reached master and its GitHub Pages mirror via HTTPS after SSH
key authentication failed. No compatible Claude Artifact publisher is available
in this chat; that separate preview cannot be refreshed here.
