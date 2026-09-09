# Workout slice release record — 2026-09-09

**State:** draft [PR #60](https://github.com/OlliePage/ironroad/pull/60), local
qualification complete for automatic iPhone-to-Watch configuration, independent
Watch use and shared honeycomb routes. The tighter workout loop passes current
regression and configured acceptance inside the existing phone shell under
`sh-unified-phone-app`; the
production and physical-device gates below remain open. Ollie has now authorised
final verification, PR completion, Fly deployment, real Hevy ingestion,
physical iPhone/Watch updates and real push testing. The authorised release
window is being prepared; completed actions are recorded below as they occur.
Implementation branch: `codex/workout-slice-integration`. W7 is the
integration work order; the
[notification amendment](../superpowers/plans/2026-09-09-level-up-notification-channels.md)
adds required Watch and push artwork/delivery. The latest Watch correction
requires configuration on iPhone and automatic transfer to Watch, direct
Workouts/Stats/results and recovery without a nearby phone, and the phone's
non-game destinations in the slotted honeycomb. It supersedes manual Watch
setup, opt-in companion sync and the unapproved Journey launcher. Read the
[parity work order](../superpowers/plans/2026-09-09-watch-phone-parity.md).
The phone's separate Workouts/Journey mode is withdrawn. Keep its accepted top
and bottom tabs, stone pillars and saved navigation, with shared workout services
feeding Home, Skills, Adventure Log, Settings and the eventual finished game.
The [single-app work order](../superpowers/plans/2026-09-09-unified-phone-workout-loop.md)
records current-source phone validation.
The original plan is already on master through
PR #54; W1/W2 are merged through PRs #55/#56.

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
| Current release | `v6`, metadata updated 2026-09-07 07:40 UTC; its image is the same image first successfully deployed September 3 |
| Current image | `registry.fly.io/ironroad:deployment-01M1MBRFZXR89MYXMVE8T760E9` |
| Health | HTTP 200 |
| Existing push gate | `PUSH_ENABLED=false` |
| Snapshot settings | Scheduled snapshots on, five-day retention; runbook target is fourteen |
| Required application secrets | All six names deployed: Hevy API/webhook, configured body mass, read, app-write, notification-write |
| APNs provider secrets | Missing in the September 9 read-only audit; `nt-apple-setup` remains open for its token-auth key |

The later September 9 read-only ingress audit rechecked the actual live data:

- Authenticated Ironroad `/skills` returns total level **15** and
  `/workouts?limit=10` returns **no workouts**. The stable copied database has
  migrations v1–v10, zero ingests/workouts/awards/templates and no webhook archive
  files. The workout slice and periodic source discovery are not deployed.
- Hevy's authenticated API returns the September 4 **Ollie & Chris** workout,
  ending at `2026-09-04T13:34:20Z`, ID
  `45c1caf4-fe86-47ba-be36-3d4290d2ba1b`. The user confirms this is the latest
  workout and currently sees `https://ironroad.fly.dev/webhooks/hevy`, a filled
  Authorization field and a successful subscription in Hevy settings.
- `fitness-xp` has one completed September 1 ingest; it also lacks September 4.
  Its Hevy API-key digest matches Ironroad's; their webhook-secret digests differ.
  The local development `.env` token plus literal `Bearer ` matches only
  **fitness-xp**, not Ironroad; the raw token matches neither (checked 14:55 UTC,
  equality flags only). This would explain a 401 **if** Hevy was configured from
  that file; the actual saved Hevy value is not known.
- Both currently deployed servers require their configured complete Authorization
  header, including `Bearer `. The receiver compares it literally. Auth
  rejection happens before the durable ledger/archive, so empty ingest records
  do not distinguish a rejected delivery from no delivery. Subscription timing
  relative to September 4 is still unconfirmed. A successful subscription is
  not recorded here as proof that this workout reached Ironroad. Hevy's public
  web client shows success after its subscription-save call resolves and describes
  notifications for newly saved workouts. The client does not verify delivery to
  our server; unobserved Hevy backend behavior is unknown.

Private evidence: `/tmp/ironroad-live-workout-comparison.json`,
`/tmp/ironroad-ingress-readonly/diagnosis.json`,
`/tmp/ironroad-ingress-readonly/followup-diagnosis.json`,
`/tmp/ironroad-ingress-readonly/webhook-secret-equality.json` and public-source
excerpts/hashes in `/tmp/ironroad-hevy-public-source/webhook-excerpts.json`. No secret values
or digests belong in this record. The audit did not change either Fly app or
Hevy settings. These read-only database copies are not a verified Fly snapshot
and restore drill. Refresh the live baseline again during release preflight.

The implemented recovery policy can select the latest completed workout from
the fourteen days before its first import-enabled connection. September 4 is
currently eligible, subject to the actual deployment time and source scans.
Keep its identity in the release proof; do not manufacture a new workout or
inject a second XP award to compensate for the missing webhook.

## Current local evidence

The September 9 presentation follow-up is qualified at test candidate `9fd66fa`,
with production phone changes from `58fc9ef`: visible current/base slashes,
app-wide top congratulations and the finished journal artwork. Its **34 focused
checks** and **one configured native acceptance case** pass, with no failures or
skips. The configured test proves the same notice over Skills and Home, real
history/detail/result navigation, Stats **15 → 151 → 15**, manual **82.4 kg** and
unseen **0**. Current artifacts are `/tmp/ironroad-phone-review-focused-summary.json`,
`/tmp/ironroad-phone-review-top-final.json` and their `.xcresult` bundles.

The rebuilt signed combined Simulator Release and extension/project audits
also pass at `9fd66fa`, including the shared slash in Watch. See
`/tmp/ironroad-phone-review-release.json`, `.log`,
`/tmp/ironroad-phone-review-extension-audit.log` and
`/tmp/ironroad-phone-review-project-check.log`. The earlier single-app and Watch
proof below remains historical evidence; the new Watch executable has its own
recorded hash.

Final unfiltered macOS package qualification at `9fd66fa` passes **2,080 tests /
238 suites**, zero failures or skips. The accepted-formula regressions run and
match their existing recorded outputs. `/tmp/ironroad-slice-final-macos.json`
and `.log` retain the exact command/source and counts. Pinned Linux and the
production **linux/amd64** image are being qualified separately; this does not
turn the older calibration-failing runs into passes.

| Gate | Evidence and limit |
|---|---|
| Full macOS / pinned Swift 6.2.4 Linux | Backend checkpoint `0578e51`: each executes **2,078 tests / 238 suites**, 2,077 pass and exactly one real calibration failure. Linux has zero skips and unchanged frozen inputs. `/tmp/ironroad-final-skill-macos-complete.log`, `/tmp/ironroad-per-skill-linux-0578e51/result.json` |
| Release server / QA server | macOS Release and QA-server builds pass. `/tmp/ironroad-final-skill-macos-release.log`, `/tmp/ironroad-final-skill-qa-server.log`. Earlier command-process proof remains applicable: real rescore refusal before DB/listener, stable duplicate audit and conflict refusal; `/tmp/ironroad-w7-rescore-release-proof.json` |
| Real HTTPS QA commands | Replay/edit/retry, exact millisecond weigh-in/retry/conflict and delete pass. `/tmp/ironroad-w7-progression-cli-final.json`; per-skill notifications do not change this command contract |
| Linux production runtime | Actual image below runs as UID 10001 with network disabled. Health/auth/scoped reads, 82.4 kg mass round trip, stable duplicate audit, all **30 migrations**, FK/integrity and graceful shutdown pass. `/tmp/ironroad-final-skill-runtime.json` |
| Copied migration rehearsal | Synthetic v22 and v33-before-v23 copies: all 30 registrations, 35 protected business tables, unchanged ledger prefix, exact second application, FK/integrity, zero retroactive notices/deliveries, and typed missing-provenance rescore refusal with zero writes. `/tmp/ironroad-per-skill-migration/qualification.json`. Not a live Fly snapshot drill |
| Signed phone components | Message-only banners, service/content extensions and per-skill sequences qualified; the final strict fallback-icon change adds a passing 46 Swift / 21 hosted focused gate. See `2026-09-09-phone-level-up-notifications.md` for source revisions, capture paths and the earlier OCR retry. The final combined Release signature/resource audit also covers both notification extensions |
| Shared phone shell | Production source `11f2fa7`: **115 affected tests pass** (94 hosted/model, 21 native), zero failures/skips/expected failures. Existing eight tabs, retained screens, reversal, game access and unchanged Skills density gate pass alongside scoped refresh/receipt regressions. The QA runner’s **12 negative controls pass**. `/tmp/ironroad-unified-phone-final-summary.json` and `.xcresult` |
| Configured signed phone | Candidate `cbe85bd` keeps production source `11f2fa7` and repairs native test scrolling/touch evidence. Normal Settings setup and a real HTTPS captured workout pass: separate banners, canonical Continue/Skip and stored View levels/seen, Stats **15 → 151**, saved history → known canonical result → retained detail, manual **82.4 kg** with visibly confirmed receipt, deletion correction → **15**, unseen **0**. One exact case, zero skips/failures/expected failures, no app fixture mode. `/tmp/ironroad-unified-phone-retained-form-20260909.json` and `.xcresult`; actual inspected captures in the phone gallery. The older `/tmp/ironroad-native-watch-integrated-phone-loop` bundle is a pre-single-app checkpoint |
| Native iPhone system presentation | The final exact two-skill case **passes**, zero skips/failures: separate system banners, installed parchment extension and actual default taps. Assertions and inspected screenshots confirm Chest 30 then Triceps 2, their matching fallback icons and distinct final-level bodies. `/tmp/ironroad-native-notification-final-watch.json` and `.xcresult`. QA waits for app background and taps the noninteractive card's actual coordinates; earlier failed attempts remain excluded. The unconfigured app truthfully offers server setup. Local `simctl push` does not prove APNs or native service-attachment delivery |
| Watch notification components | Final strict fallback skill art, native message-only notifications and canonical cards: **38 tests / 3 suites** and generic Watch Release pass. `/tmp/ironroad-watch-fallback-skill-art-green.log`, `/tmp/ironroad-watch-fallback-skill-art-release.log`. Real Simulator Chest/Triceps notifications and native tap captured; no physical APNs proof |
| Watch configuration | Current source `56ddab9` makes iPhone saves, changes and clears authoritative on delivery. The affected iPhone/Shared gate passes **62 tests / 6 suites**; the full Watch gate passes **72 tests / 6 suites**, including actual adapter recovery and detached callback regressions. `/tmp/ironroad-watch-phone-parity-shared-green-2.log` and `/tmp/ironroad-watch-phone-parity-watch-green.log`. The older opt-in ownership policy is superseded; current native transport evidence belongs to the parity work order |
| Independent Watch experience | Source `56ddab9` passes actual paired iPhone Settings Paste/Save → automatic Watch adoption, fresh scoped workout **151**, native Refresh and termination/relaunch with phone shut down and advancing cache timestamps. All nine honeycomb routes, native Back and floating centre action pass. Home → workout → canonical result acknowledges unseen **1 → 0**. `/tmp/ironroad-watch-auto-sync-proof-xbe4qd1m/receipt.json`, `/tmp/ironroad-watch-phone-parity-gallery` and the checked-in Watch gallery. No Watch profile injection; no physical/APNs claim |
| Watch visual alignment | Charcoal/bronze surfaces and bundled pixel art carry through connection status, history, Results and gear. Source `56ddab9` passes the full Watch gate **72 / 6**, including actual workout and gear component exports at small/wide/large text sizes. The gallery distinguishes native captures from controlled fixture exports; obsolete manual setup/Journey images and unsupported renderer outputs are excluded |
| Watch honeycomb and phone parity | Seven shared non-game phone destinations plus Results/Energy retain equal regular hexagons and native two-axis panning. Journey is removed; a floating control returns to Home. Geometry and destination checks pass **13 tests / 2 suites**, including all sixteen seams and every cell reaching centre. `/tmp/ironroad-watch-phone-parity-geometry.log`; current native proof is in the parity work order |
| Initial signed Apple Release | Candidate `cbe85bd` builds in Release for iOS Simulator with the independent Watch and both notification extensions embedded. Phone/Watch signatures, matching versions, independent-Watch flag, extension signatures/assets/whitelists, absence of bundled world credentials and project generation all pass. `/tmp/ironroad-unified-phone-release.json`, `.log`, `/tmp/ironroad-unified-phone-extension-audit.log` and `/tmp/ironroad-unified-phone-project-check.log`. The Watch executable hash matches the earlier qualified `56ddab9` Release. No physical install or APNs transport is implied |

The qualified backend runtime artifact is `ironroad-final-skill-check:0578e51`,
image `sha256:7f387cc72ad64470f48e3f88724928824e7a58e316f16c01a850331c09164e0c`,
server SHA-256
`d3864c846004948eaca53d3cfa07404eaccf6b966b9df62d101f0af19c1b666f`.
Frozen context/source evidence is
`/tmp/ironroad-final-skill-image-input-0578e51.json`; build and runtime receipts
are `/tmp/ironroad-final-skill-image-build.json` and
`/tmp/ironroad-final-skill-runtime.json`. This includes v36 per-skill delivery.
The Watch gates qualify `56ddab9`; the current phone gates qualify `11f2fa7`
with test-only follow-up `cbe85bd`. The shared Core honeycomb change also changes
a production build input; requalify the runtime from the final
merged source before deployment. The artifact above remains an exact historical
backend checkpoint, not a claim that a newer image has already been tested.

## Outstanding decisions and gates

- **Resolved by Ollie, September 9:** retain the current XP formula and defer
  pacing calibration. The old **1.1 ± 0.15** estimate is not a slice release
  target. Actual generalist results remain level 80 at **1.4246575 years** and
  level 99 at **4.5616438 years**. The historical failed runs above remain
  unchanged; both real-fold tests continue as accepted-formula regressions,
  without changing production constants or skipping execution. See the
  [decision and exact baselines](2026-09-09-xp-calibration-deferred.md).
  `qa-workout-slice-e2e` is active for final qualification and rollout.
- Review and merge the integrated candidate with the evidence above. The current
  parity work order owns native iPhone setup/automatic transfer and Watch route
  proof. Affected Apple tests, the signed combined Release and project generation
  pass locally; production and physical-device execution remain separate.
- Create the APNs key authorised for the selected environment and both app topics,
  and prepare matching signed phone/Watch/notification-extension products. Existing
  App ID capability evidence is recorded under `nt-apple-setup`; do not repeat
  portal changes simply because the key is still missing.
- The paired real iPhone and Watch currently have disconnected development
  tunnels. Existing phone/Watch development profiles have the development APNs
  entitlement; the two new notification extensions have no local profiles yet.
  Physical signed installation and actual APNs delivery remain outstanding.
- The user authorised deployment and device/push work in this session. Complete
  the snapshot/rehearsal and actual engineering checks before each dependent
  operation; no second permission request is needed for this authorised scope.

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
   connection entry on iPhone, automatic transfer and subsequent direct Watch
   reads with the phone away, and device registrations.
   Confirm the correct Hevy URL and literal deployed Authorization value without
   exposing the secret. Verify recovery of the eligible missed workout once,
   then complete an actual new Hevy workout with Ironroad closed. Capture
   native banner/expanded/Watch art on the device Apple routes it to, then open the
   result and match canonical receipt and Stats. Check the other device's own
   notification/registration path separately; do not promise simultaneous alerts.
6. Repeat delivery: same XP/event/receipt identity. Verify permission-denied
   foreground discovery, readable offline Stats, phone full-detail navigation,
   Watch-native result recovery without iPhone and physical VoiceOver. Notification
   cards keep native dismissal and have no Continue/Skip actions. Record the new
   release/image, source workout/event IDs and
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
