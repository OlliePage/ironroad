# Workout slice release record — 2026-09-09

**State:** preparation and local qualification; no production maintenance window
or deployment has been performed. Implementation branch:
`codex/workout-slice-integration`. W7 is the integration work order; the
[notification amendment](../superpowers/plans/2026-09-09-level-up-notification-channels.md)
adds required Watch and push artwork/delivery. The original plan is already on
master through PR #54; W1/W2 are merged through PRs #55/#56.

## Literal production baseline

Read-only inventory at **2026-09-09 09:25:11 UTC**, retained locally as
`/tmp/ironroad-w7-fly-inventory.json`. Refresh this inventory before the window;
these observations do not imply a later deployment.

| Field | Observed value |
|---|---|
| App / origin | `ironroad` / `https://ironroad.fly.dev` |
| Serving Machine | `7811d23eb2e278`, `started`, `lhr`, shared 1 CPU / 256 MB |
| Canonical volume | `vol_re1edo289g9k26l4`, `ironroad_data`, encrypted 1 GB |
| Mount / database | `/data` / `/data/ironroad.sqlite` |
| Current release | `v6`, 2026-09-07 07:40 UTC |
| Current image | `registry.fly.io/ironroad:deployment-01M1MBRFZXR89MYXMVE8T760E9` |
| Health | HTTP 200 |
| Existing push gate | `PUSH_ENABLED=false` |
| Snapshot settings | Scheduled snapshots on, five-day retention; runbook target is fourteen |
| Required application secrets | All six names deployed: Hevy API/webhook, configured body mass, read, app-write, notification-write |
| APNs provider secrets | Missing in the September 9 read-only audit; `nt-apple-setup` remains open for its token-auth key |

`fitness-xp` remains untouched. No secret value belongs in this record. An
authenticated Stats/workout baseline must be refreshed during preflight; the
older total-15/empty-history assessment is not represented as a current read.

## Completed local evidence before the notification amendment

| Gate | Evidence and limit |
|---|---|
| Full macOS / pinned Swift 6.2.4 Linux | Each executes 2,048 tests / 235 suites. Exactly one real failure: generalist level-80 calibration. Logs `/tmp/ironroad-w7-final-macos.log` and `/tmp/ironroad-w7-full-linux-cancellation-handshake.log` |
| Release server / command process | macOS Release builds; actual rescore grammar refuses before DB/listener, repeat keeps audit, conflict refuses. `/tmp/ironroad-w7-macos-release.log`, `/tmp/ironroad-w7-rescore-release-proof.json` |
| Real HTTPS QA commands | Replay/edit/retry, exact millisecond weigh-in/retry/conflict and delete pass. `/tmp/ironroad-w7-progression-cli-final.json` |
| Linux production runtime | Built from `b1a0df6`, UID 10001; actual health/auth/mass/duplicate and all 29 migrations pass. `/tmp/ironroad-w7-runtime-smoke.json` |
| Copied migration rehearsal | Synthetic v22 and v33-before-v23 copies, Linux SQLite 3.37.2; all 29 migrations, 35 protected business tables, exact second application, FK/integrity, refusal without fabricated provenance. `/tmp/ironroad-w7-migration-rehearsal/`. This is not a live Fly snapshot drill |
| Signed phone regression | 245 Swift tests / 35 suites, 40 hosted, 20 UI; two unrelated configured fight cases and the separately run workout case skipped in broad run. `/tmp/ironroad-w7-full-ios.xcresult` |
| Configured signed phone | One actual captured-workout UI test: Stats 15 → 151, stored action/seen/history, manual 82.4 kg, stable deletion correction → Stats 15 and unseen 0. `/tmp/ironroad-w7-phone-captured-green2.xcresult` |
| Native parchment refinement | 24 hosted plus 11 sequence tests pass, including same-event no-level-to-gain Continue/Skip repair. Integrated through `0d3208f`; actual configured final button run remains owed |
| Signed Watch / generic Release | 29 tests / 2 suites and Release build at `9ad9049`. `/tmp/ironroad-w7-watch-integrated.xcresult`; predates the newly requested Watch parchment/notification scene |

The pre-amendment Linux runtime artifact is `ironroad-w7-check:b1a0df6`, image
`sha256:be85f2028de447f96d4a8f98d7a71bf2528cfbec21c060d2051ce745c7630464`,
server SHA-256 `1d1cb7f9b36132c547b7accf114f7d4c8eb519d48306d11b0cf1e98b1210199f`.
Adding the APNs icon metadata changes production inputs: qualify and record a new
image before deployment, rather than reusing this older artifact as final proof.

## Outstanding decisions and gates

- The accepted formula reaches generalist level 80 in **1.4246575 years**, outside
  the old **1.1 ± 0.15** estimate; level 99 is **4.5616438 years**. Ollie must choose
  whether to retain the formula and update the estimate or rebalance it. No
  tolerance, constant, skipped-test marker or production version has been changed.
- Complete the three notification channel tasks, source review, signed native
  captures, configured workout button proof, final affected package/image/Apple
  gates and generated project check. Record final source/image hashes here.
- Create the APNs key authorised for the selected environment and both app topics,
  and prepare matching signed phone/Watch/notification-extension products. Existing
  App ID capability evidence is recorded under `nt-apple-setup`; do not repeat
  portal changes simply because the key is still missing.
- Obtain the maintenance window required by the production/push runbooks after
  the candidate is reviewable. No failing release gate is waived by that window.

## Planned window and proof

Follow [production-runbook.md](production-runbook.md) and
[push-notifications.md](push-notifications.md), using a reviewed clean revision.
Record any newly created resource IDs before the next dependent operation.

1. Refresh the literal Machine/volume/release inventory, all required secret names,
   authenticated redacted Stats/history baseline and active-ingest state. Use a
   no-workout window. Confirm one serving Machine and the original canonical volume.
2. Take and verify a snapshot of `vol_re1edo289g9k26l4`. Restore it to a separately
   named rehearsal volume and isolated non-serving Machine; download the main DB
   and every existing WAL/SHM sidecar. Verify the consolidated copy, run the exact
   migration/input-provenance rehearsal, record integrity and retained-row evidence,
   then stop the isolated Machine. Do not destroy or replace the canonical volume.
3. Check the existing `/data` ownership and actual read/write access for UID/GID
   10001. Perform the runbook's one-time ownership transition only if required and
   only after the verified snapshot. Check access again before the new process boots.
4. Stage the APNs key through the runbook's non-echoing procedure. Deploy the
   qualified image with one-Machine immediate semantics, the reviewed immediate
   workout policy and 300-second recovery interval. Initially keep push off through
   migration/health/auth/data checks; enable delivery only with matching registered
   signed devices and the runbook's release gate. No historical rescore or reset.
5. Install the reviewed signed phone and Watch builds, verify their APNs environments,
   normal connection setup and device registrations, and check the Hevy developer
   webhook setting. Complete an actual Hevy workout with Ironroad closed. Capture
   native banner/expanded/Watch art on the device Apple routes it to, then open the
   result and match canonical receipt and Stats. Check the other device's own
   notification/registration path separately; do not promise simultaneous alerts.
6. Repeat delivery: same XP/event/receipt identity. Verify permission-denied
   foreground discovery, readable offline Stats, Continue/Skip/View levels and
   physical VoiceOver. Record the new release/image, source workout/event IDs and
   inspected screenshots without credentials.

## Recovery

Preserve the pre-deploy image, canonical volume and verified snapshot. Prefer a
schema-compatible forward fix. An old image is not a valid code-only rollback
merely because it previously served this app; compare its migration and scoring
capabilities first. A restore to an earlier snapshot discards later canonical work
and requires explicit acceptance of that loss under the runbook. No destruction,
manual SQL repair, automatic rescore or reuse of `fitness-xp` is included here.

## Final window record

Pending: integrated source/PR, final image/server hashes, authorised window,
refreshed baseline, snapshot/rehearsal IDs, final migration ledger, new Fly release,
signed device/extension build evidence, real Hevy and native push screenshots,
repeat-delivery/seen/VoiceOver results. Fill these from actual execution only.
