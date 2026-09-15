# Workout slice release record — 2026-09-09

**State:** [PR #60](https://github.com/OlliePage/ironroad/pull/60) merged at
`8beeed06a5633fb9f04a7d16ee879241bbc3bc8d` (21:25 UTC). Fly **v8** is healthy with
real September 4 recovery, total level **126**, and push delivery enabled. Both
updated physical apps have enabled sandbox registrations. The packaging repair
and rollout evidence are in [PR #61](https://github.com/OlliePage/ironroad/pull/61).
Actual APNs delivery is now proved by a fresh Hevy test: six per-skill deliveries
were accepted and Ollie confirmed notifications on both devices. Its later deletion
restored total level 126. The [live proof and scoring investigation](2026-09-09-real-workout-push-proof.md)
records the exact sets, XP and cleanup. The test used periodic discovery;
Hevy-origin webhook delivery, phone-away physical Watch use and physical
accessibility remain to verify. Current local/native qualification
passes inside the existing phone shell and shared Watch honeycomb. Ollie has now authorised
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
- the pre-cutover deployment has one completed September 1 ingest; it also lacks September 4.
  Its Hevy API-key digest matches Ironroad's; their webhook-secret digests differ.
  The local development `.env` token plus literal `Bearer ` matches only
  **the pre-cutover deployment**, not Ironroad; the raw token matches neither (checked 14:55 UTC,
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

Final unfiltered macOS and pinned Swift 6.2.4 Linux package qualification at
`9fd66fa` each pass **2,080 tests / 238 suites**, zero failures or skips. The
accepted-formula regressions run and match their existing recorded outputs.
`/tmp/ironroad-slice-final-macos.json`, `.log` and
`/tmp/ironroad-slice-final-linux-9fd66fa/result.json` retain exact commands,
source/input manifests and counts. All 483 Linux source files, one symlink and
26 pinned dependencies remain unchanged. macOS server Release also passes:
`/tmp/ironroad-slice-final-macos-release.json`. These results do not rewrite the
older calibration-failing runs.

The exact production **linux/amd64** image is now qualified:
`registry.fly.io/ironroad@sha256:d8052b90e00ec1b74ac3c7f494cb7262e2b5fbaf34f5338ab80f519c6a0de1ba`,
server SHA-256 `52033634400fe053d0fd97f1fd470ef78663bc5d81beaed2e4f4de99c532e78c`.
It was built remotely from frozen `9fd66fa` Docker inputs, pulled by digest and
tested locally with network disabled as UID/GID 10001. Health, authenticated
reads, body-mass round trip, duplicate audit identity, all 30 migrations,
integrity/FKs and graceful shutdown pass. `/tmp/ironroad-slice-amd64-runtime.json`
and `/tmp/ironroad-slice-deploy-input-9fd66fa.json` retain the proof. This is the
deploy candidate; the older ARM image below is historical evidence.

The normally signed physical Debug products also pass their audit at `9fd66fa`:
iPhone and Watch have development APNs and explicit matching profiles; both
notification extensions have valid matching team wildcard profiles, the exact
skill assets, and the content font. Phone HealthKit/background delivery remains;
Watch and extensions acquire none. All signatures, versions and the independent
Watch flag match, and there are no bundled connection credentials.
`/tmp/ironroad-slice-device-signing.json` records actual executable/debug-library
hashes and profile evidence. Installation and delivery are separate next steps.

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
The historical Watch gates qualify `56ddab9`; the initial phone gates qualify `11f2fa7`
with test-only follow-up `cbe85bd`. The shared Core honeycomb change also changes
a production build input; requalify the runtime from the final
merged source before deployment; the final `9fd66fa` qualification above now
supplies that evidence. The older artifact remains an exact historical
backend checkpoint, not a claim that a newer image has already been tested.

## Outstanding decisions and gates

- **Resolved by Ollie, September 9:** retain the current XP formula and defer
  pacing calibration. The old **1.1 ± 0.15** estimate is not a slice release
  target. Actual generalist results remain level 80 at **1.4246575 years** and
  level 99 at **4.5616438 years**. The historical failed runs above remain
  unchanged; both real-fold tests continue as accepted-formula regressions,
  without changing production constants or skipping execution. See the
  [decision and exact baselines](2026-09-09-xp-calibration-deferred.md).
  `qa-workout-slice-e2e` is merged after passing final qualification;
  `pl-workout-slice-release` owns the active rollout.
- PR #60 is merged. The current
  parity work order owns native iPhone setup/automatic transfer and Watch route
  proof. Affected Apple tests, the signed combined Release and project generation
  pass locally; production and physical-device execution remain separate.
- Ollie supplied APNs key `Z97SZ38BJ6`; its valid private file is mode 0600,
  untracked and excluded from Git. The three provider secret names are securely
  staged on Fly for team `4YXXQUP56L`, with existing app credentials preserved.
  No private value is recorded here. The completed Apple download page confirms
  the key identity; sandbox/both-topic authorization still needs delivery proof.
- Both physical iPhone and Watch now appear as available Xcode USB destinations.
  The signed products/profile/resource audit passes as recorded above. Install
  after the compatible server, then prove automatic configuration, registration
  and real APNs delivery. Staged credentials do not enable push by themselves.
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
manual SQL repair, automatic rescore or reuse of the pre-cutover deployment is included here.

## Final window record

Completed release preparation:

- The user authorised rollout in this session and supplied the push key.
- Canonical Machine `7811d23eb2e278` is x86_64, attached only to
  `vol_re1edo289g9k26l4`. Its pre-deploy v6 image and healthy Stats 15/history 0
  baseline are preserved in the private operator receipt.
- Snapshot `vs_gkzLV2gvB11kFoz1zD91o`, created at `2026-09-09T20:42:19Z`, was
  restored to distinct volume `vol_458n8ezommz580q4`. Isolated rehearsal Machine
  `48e4527f24e328` has no services/DNS/restart and is now stopped. Preserve both
  rehearsal resources during canonical deployment. Retention is verified at
  fourteen days; no canonical ownership or data change was needed.
- Every existing main/WAL/SHM file was copied from the restored snapshot and
  consolidated on FileVault-protected storage. Frozen source SHA-256 is
  `02d29d4e163731331daf85ebf9486517a5e363df5f4d898dc91006b5906339d8`.
- The actual disposable copy passes migration through all 30 registrations with
  its original ten-entry prefix intact. All original columns/values in nineteen
  existing tables survive, including the one notification-preference row.
  No training, award, outcome, notice or import row is generated. The second
  pass preserves the complete logical schema/data/ledger; integrity and FKs pass.
  GRDB WAL initialization changes physical file bookkeeping, so raw-byte
  equality is explicitly not claimed. Evidence:
  `/tmp/ironroad-slice-final-linux-9fd66fa/migration/qualification.json`.
- Final package, signed Apple and exact amd64 runtime qualification pass above;
  independent review found no remaining source blocker in `9fd66fa`.

Completed: PR #60 merged at `8beeed06` with qualified runtime and Apple inputs
unchanged from `9fd66fa`. Exact UID/GID 10001 read/write access to the database and
volume passes; the absent archive can be created under that identity. No ownership
transition was needed.

The canonical deployment completed as **Fly release v7**, with the exact
qualified amd64 digest and original canonical volume. At 21:32:52 UTC the
Machine was started with passing health checks, `immediateNeutral`, 300-second
discovery and push disabled. Authenticated route checks pass; initial Stats
were 15 while the normal bootstrap scan was pending. Automatic discovery then
selected the exact September 4 workout at **21:42:00 UTC**, completing its import
at **21:42:01**. The history contains it once and Stats are **126**. The canonical
schema-2 result is `evt_229e781744bf48a2be267825115fc00b`, with total level **15 → 126**,
**26,032.29738911912 XP**, four exercises and nine raised skills. Immediate neutral
Energy is 1:1, with one debit and no pending challenge. `/sync` reports no queued,
processing or failed work, no source error and a completed bootstrap.

Stable read-only main/WAL/SHM copies match their source hashes before and after
transfer. The final copy verifies all 30 migrations, integrity OK, zero foreign-key
violations, one completed ingest, one history row, one earned-award sentinel,
nine skill XP rows and one terminal canonical event. Nine skill notices exist,
with no delivery rows while push is disabled. All authenticated feeds, negative
read/scope checks and non-mutating malformed-write auth checks pass. The new image
has no SQLite CLI; these checks used the stable private copy without installing
server tooling. Evidence: `/tmp/ironroad-production-readiness-imcc4_z5/after-verified.json`.

The signed iPhone and Watch applications are installed on the physical pair;
`devicectl` confirms both bundle IDs and versions. The iPhone launches. The first
remote Watch launch was refused by watchOS because its current system state
prevents leaving the clock. Ollie subsequently opened Watch Settings, proving
native launch, and reported notifications as **Unavailable in this build**. Receipts are in `/tmp/ironroad-physical-rollout/`. The phone initially had the
Prod URL but no access key. The existing deployed client keys were encoded only
in memory and transferred through the normal setup-code/Paste/Done flow; Ollie
then confirmed **fully connected**. The setup clipboard was cleared afterward.
No app key or server credential was rotated. Both signed products have
`aps-environment=development`, but the generated Info.plists omit
`IronroadAPSEnvironment`; their runtime capability check therefore returns nil.
The explicit plist-input fix is committed at **3450c2c**, independently reviewed
and qualified: **11 iPhone + 26 Watch hosted tests**, no failures/skips; signed
physical products pass metadata-versus-entitlement checks, with every previous
Info value preserved and only the custom key added. The full four-product audit
passes **85 checks**, including profiles, extension resources and HealthKit
isolation. Signed Simulator Release also builds with production metadata and
valid extension/resource audits. A Release hosted-test attempt could not compile
the pre-existing non-testable Release module; it executed no tests and is not
counted as a pass. Debug hosted tests and the separate Release product checks
provide the qualification. Evidence is in `/tmp/ironroad-physical-rollout/`.

The corrected products are installed on both physical devices, and Watch now
launches successfully. Ollie confirmed the updated flow. A fresh stable copy at
**21:56:47 UTC** proves two enabled registrations, both revision 1 and sandbox:
`ios` / `uk.co.ollie.ironroad` and `watchos` / `uk.co.ollie.ironroad.watch`. The
Watch registered without any manual Watch credential entry. No tokens were
selected or copied into the report. The independently reviewed configuration was
then deployed as **Fly v8** to only the canonical Machine, retaining the exact
qualified image and volume. `PUSH_ENABLED=true`, immediate neutral policy,
300-second discovery and passing health are verified in
`/tmp/ironroad-physical-rollout/fly-push-enabled.json`. Post-enable reads retain
total level 126 and the September 4 workout once, with no source failure. The
provider secrets are deployed and parsed by the enabled server; this establishes
readiness, not an APNs provider response or observed device delivery.

The Hevy form was corrected to the exact in-memory deployed header before
Subscribe was invoked. Its subsequent reload retained the correct URL and a
filled masked header; a success toast and exact persisted header equality were
not observed. Automatic API discovery is proved above; a fresh Hevy-origin
webhook delivery remains separate proof. No secret value is recorded here.

Pending execution: verify a fresh Hevy webhook, actual native push, phone-away
Watch reads and physical accessibility. Automatic Hevy discovery, one-award identity and both independent
registrations are proved. Use
`--only-machines 7811d23eb2e278 --update-only --ha=false --strategy immediate`
with the qualified registry digest to preserve the stopped rehearsal Machine.
Keep push off during first migration/import checks. The September 4 bootstrap
receipt will not acquire retroactive delivery rows when push is enabled later;
use a new actual workout after registration for complete live push proof.
