# Energy snapshot release — 5 October 2026

This releases the live-policy and snapshot work from PRs #337 and #338.
It gives the phone an authoritative Energy policy and lets it upload dated,
derived Energy readings. It does not enable Energy XP bonuses. Immediate
scoring and background checks remain the next implementation slices.

## Baseline and candidate

- Serving baseline: Server v27, Machine `7811d23eb2e278`, canonical volume
  `vol_re1edo289g9k26l4`, region `lhr`.
- Baseline image: `registry.fly.io/ironroad@sha256:78fcaba9a4332ed2f3845b7fcbca72a60c72e1f9447dd35aab459f9a243182f6`.
- Candidate: reviewed `9d5d9ade72fded5c76061fd5f9dc244f7f1e26d3`, merged by
  PR #338 at `d97a0c62a2614ce83a79fc408ed38b0d733ece43`.
- Production policy stays `immediateNeutral`. This candidate adds only
  `v69-energy-snapshots` to the deployed migration ledger.
- Baseline authenticated reads passed: 15 skills, total level 389,
  18 workouts in the bounded history response, and zero pending challenges.
  Unauthenticated skills, equipment and Energy debit reads returned 401.
  The old `/sync` response had no live-policy field. Serving logs contained
  none of the runbook's blocking ingest/database errors.

## Qualification

[Branch validation](2026-10-05-energy-snapshots-validation.md) records 3,700
package tests, 45 focused phone tests and one actual neutral-policy upload.
Core, server, phone and whole-slice independent reviews approved the source
with no Critical or Important findings. A generic Watch simulator build also
passed. These results do not claim physical-device or paired-Watch acceptance.

Rehearsal `en1005s2` restored snapshot `vs_1G0mNKMBRAAGszmkbPpl`, created at
17:36:09 UTC, to isolated volume `vol_40on023xxzmx86p4` and Machine
`8d96051a20e2d8`. That Machine has no public services and was stopped after
the database and its WAL were downloaded. Native migration attempt 1 passed
through v69: integrity, foreign keys, protected row counts, XP sum and
game-event contents were preserved. The exact Linux image built successfully
and passed both boots, including matching migration ledger, listener startup,
clean shutdown, integrity, foreign keys and unchanged protected records.

Server **v28** was deployed to the existing serving Machine at approximately
17:55 UTC using only that Machine and the immediate strategy. Post-deploy
verification passed: the serving digest is exactly the boot-checked image,
`sha256:5fc56ea1bf009acf93cc2b3206155f39867594c53baba23d83e0d704dbd00d2d`.
No other Machine's image changed. Authenticated reads still report 15 skills,
total level 389, 18 bounded history rows and zero pending challenges. `/sync`
now explicitly returns `immediateNeutral`; negative auth reads remain 401.
The server applies all migrations before listening, and its health check
passed, qualifying the v69 ledger on this exact image.

## Release-note reconciliation

The latest committed older receipt covers v17; the current v27 baseline above
was verified live rather than inferred from that receipt. The intervening
merged PR audit found three missing player notes: diary navigation (#225),
history read retry/cancellation (#229), and chest haptic cancellation (#276).
They are added to today's entry without rewriting earlier entries. The
snapshot slice already announces automatic Energy refresh, not bonuses.
Today's entry is labelled **Server v28**, matching the observed deployment.

## Resources and remaining release gates

Evidence is under
`/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/en-multiplier-on/continuation/release-slice2`.
The per-run Git rehearsal directory is a compatibility link to that SSD
directory; no existing rehearsal state was moved. Receipts record source,
copy paths and preservation checks. Retain small evidence for at least 90 days.

After the SSD disconnect, the existing Colima VM retained revoked disk handles.
A normal stop/start reused its external disks and restored Docker and the
external mount. No containers were running. The script's internal-disk warning
uses the socket location; both actual Colima disk files resolve to the SSD.
Internal capacity remained 28 GiB; builds and durable evidence are external.

Still required: TestFlight availability and real phone snapshot arrivals.
The full scoring/check/real-workout gates remain binding before the later
Energy multiplier switch. The first registry pull returned not found;
a subsequent manifest read found the expected tag, and resuming the saved
rehearsal pulled and verified it without rebuilding. Docker was logged out
and stopped before deployment to prevent a local image re-push.

## Phone release retry: deterministic demo fixture cutoff

TestFlight run `20261005T180129Z-62757274` reserved build 3577 but stopped before archive/upload: 14 Kinetics fixture mismatches appeared after the wall clock crossed the demo workout at 18:00 UTC. The test inherited migration v37’s current-time eligibility cutoff. Test-only commit `a928413f` pins the fixture database cutoff to 5 October 2026 at 00:00 UTC; production behavior is unchanged. All four focused scenarios passed, all 74 JSON fixtures stayed byte-identical, and independent review approved the five-line change. A fresh release run must use the merged repair; do not resume the earlier pinned source. Server v28 does not require redeployment for this test-only fix.

## Phone release available: build 3578

Fresh run `20261005T182748Z-7e1cd6cc` pinned merged source `d1e481e7e65918b3e9abb16a5be1c3b047c45734`. All 224 release-tooling tests and 3,700 package tests passed, including the four deterministic demo scenarios. The iPhone/Watch archive and exported IPA passed the six-bundle audits, then upload completed. Apple reports build `a753f3a1-bdb5-4590-9e40-e57422d92492` as `VALID` / `IN_BETA_TESTING`, available to the existing internal group; the uploader exited 0. The update notice to the iPhone was accepted by Apple, which does not prove notification delivery or installation.

Evidence remains under `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/testflight/runs/20261005T182748Z-7e1cd6cc/`: `upload-state.json`, `receipt.json`, `upload.log`, the pinned source, archive and IPA. Upload was attempted and succeeded; future recovery must resume this exact run, never submit a duplicate build.

Archive SHA-256: `ec050586464fa86c5a20c62d3270023917f250e2724807ef20776e639dcf97e4`. IPA SHA-256: `9380d687262361b33e7e488ce517c08a26d196dde0aec8bd42b9e4571ffa894f`. Recorded preparation output size: 7174510215 bytes. External free space before/after preparation was 432661159936 / 424622841856 bytes; internal free space was 30263939072 / 30213009408 bytes. Relocatable outputs and temporary directories stayed external; Xcode signing diagnostics used its required macOS temporary directory. Retain small receipts for at least 90 days and review only this run's rebuildable outputs after acceptance.

The installed build, Watch companion, real phone snapshot and physical-device behavior remain unverified. The owner has been asked to install 3578 and open Energy. Server v28 remains `immediateNeutral`; this release does not enable Energy bonuses. Immediate scoring/checks and the real snapshot/workout rollout gates continue separately.
