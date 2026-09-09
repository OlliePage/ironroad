# [Size M] Prove the workout-only closed loop — W7

> **Superseded shell policy — September 9:** Ollie clarified that this is a
> tighter loop in the same app. The alternate Workouts/Journey roots and
> mode preference below are historical and must not be restored. Preserve
> the reliable services in the accepted top/bottom stone shell. Current
> contract and verification: [single-app work order](2026-09-09-unified-phone-workout-loop.md).

**Date:** 2026-09-09. **State:** blocked on the calibration decision below; the shared phone/Watch implementation is locally qualified.
**Node:** `qa-workout-slice-e2e`.
**Current qualification record:**
[September 9 release record](../../operations/2026-09-09-workout-slice-release.md).
The handoff below retains the chronology of earlier gates; the release record
distinguishes the final per-skill backend checkpoint from earlier artifacts and
records the completed independent Watch loop and restored slotted launcher,
with production, physical-device and calibration gates still open.

**Current checkpoint:** the single-app correction passes 115 affected phone
checks and the exact configured HTTPS case (Stats 15 → 151 → 15, manual 82.4 kg,
separate skill banners, saved canonical result reopening and unseen 0). Candidate
`cbe85bd` passes the signed combined Simulator Release, extension/signature audit
and project check. The current Watch parity work order records 72 Watch, 62
Shared/phone and 13 geometry checks plus automatic paired setup and independent
native navigation. These local Apple gates are complete.

**Named blocker:** Ollie must resolve the accepted formula versus the older
level-80 estimate. Both full backend suites retain the real single failure:
1.4246575 years versus 1.1 ± 0.15. Do not change the formula or tolerance to hide
it. After the decision, finish the full-package/final-source runtime gate before
releasing W7. Physical signing/APNs, the production snapshot and deployment stay
with the separate release work order.
**Binding scope:** [first slice](../../product/2026-09-08-workout-only-first-slice.md),
[programme](2026-09-08-workout-only-first-slice.md), reviewed S1-R/S2 and W1–W6
work orders. The coordinator integrates the existing isolated branches, reviews
their source and evidence, and runs final gates on the actual combined revision.
No Fly deployment, production rescore/reset or physical-device proof is implied.

## Integration seams

1. **History policy.** `RecoveryEnergyXPOutcomePayload.finalizationPolicy` is an
   optional `WorkoutXPFinalizationPolicy`, read from the workout's existing v33
   column. New summary/detail reads expose that saved fact. Legacy cached payloads
   omit it and retain their prior interpretation. The current phone mode is never
   evidence of the workout's policy. Immediate-policy history cannot claim an
   evidence-based Energy bonus. The phone uses this field for truthful immediate
   XP explanation; existing terminal event JSON/presentation is not rewritten.
2. **Historical receipts.** S1-R's explicit schema 2 separates nonnegative raw
   workout XP from the full effective Stats snapshot before/after the transaction.
   Current changes may be signed; celebration requires actual level increases.
   Schema 1 keeps its existing rules and terminal identity. The integrated phone
   and Watch readers must accept both versions and preserve durable seen intent.
3. **Source status.** W6's `/sync` read joins W3's one foreground refresh cycle.
   Source contact, completed scan and successful import remain distinct from the
   phone's own successful read. Unconfigured/unsupported/offline responses keep
   their truthful states; they do not erase already saved Stats or history.
4. **Body mass.** S2's raw app-write-authenticated POST records a stable reading
   identity and full causal replay together. W5 manual phone entry and the QA
   command call this route; seven-day averaging does not cap replay to a week.
   HealthKit mass collection remains the separately deferred task.

## Operator and QA command contract

`ironroad-server rescore --to <version> --operation <stable-name>` validates its
entire grammar and `ProjectionOperations.validateRescore` before opening a
database, creating clients or starting a listener. The name is 1–128 ASCII
letters, digits, `.`, `_` or `-`. Invalid/missing/unknown arguments exit 64.
A valid explicit command opens the configured database and calls the public
projection store once, writes a JSON audit receipt, then exits. The same name
and target returns the original receipt; another target conflicts. This is an
announced maintenance action, never a startup migration or automatic rescore.

QA adds the following routes, authenticated with the existing raw webhook
secret. Both use the real composed stores/processor and a server-controlled
clock; production absence is tested. JSON bodies are bounded to 2 KiB.

| Route | Request | Domain action and response |
|---|---|---|
| `POST /dev/projection/replay` | `{fromWorkoutID?: String, reason: "dev_replay"}` | Resolve a supplied anchor through scoped workout history; unknown anchor is 400. Call `ProjectionStore.replay` and return its audit receipt. |
| `POST /dev/projection/revision` | `{workoutID: String, revisionID: String, kind: "updated" \| "deleted"}` | Call `ScoringWorkoutProcessor.reingest` or `markDeleted`, cause `qa-revision:<revisionID>`. Return `{applied: Bool, run: receipt \| null}`. A repeated/absent cause is a no-op; a reused cause on another workout conflicts with 409. |

An unknown kind/reason or invalid ID is 400, oversized body 413, wrong/missing
secret 401, unavailable component/storage 503. Raw source errors or credentials
are never returned. No route writes source/XP tables itself. Revisions use a
1–128-character stable identifier with the same ASCII grammar as rescore.

The QA CLI exposes `replay [--from <workout-id>]` and
`revise <fixture-name> --revision <stable-id> [--delete]`. Revision reads the
fixture's original workout ID without rebasing it. An update stages that exact
fixture before invoking real reingest; deletion calls the same domain deletion
path used by reconciliation. A repeated revision keeps its ID. Re-sending an
already completed webhook alone is not claimed as an edit.

`weigh-in <kg> [--at <ISO8601>] [--id <mass-uuid>]` uses S2's app-write route
and prints its audit/average response. Omitted dates use the QA clock; omitted
IDs are minted once. The resolved ID/date are printed before submission, and a
retry must reuse both so a lost response cannot create another reading. Parser
and request-building tests pin these exact grammars and identities.

The QA command uses the body-mass route's explicit `APIJSONCoding` RFC3339
millisecond codec. It preserves explicit milliseconds and refuses an explicit
date that cannot round-trip at that precision. Default clock dates are
canonicalised once. The printed retry recreates the identical production
request, even after the QA clock moves.
Audit wire type `ProjectionRunPayload` is Core schema 1 with positive `runID`,
nonnegative `workoutsReplayed` and known-skill `levelsChanged` containing actual
distinct before/after levels. The server domain receipt converts once; clients
do not calculate an audit or a level.

## Acceptance and mini tasks

| Done | Boundary | Required evidence |
|---|---|---|
| [x] | Immediate/evidence history after mode changes | Real SQLite summary/detail reads retain each policy; legacy decode and impossible policy/bonus guards; actual phone copy |
| [x] | Rescore process starts with invalid arguments | `tools/qa/check_rescore_mode.py`: four invalid invocations exit 64 before DB creation; valid/repeat/conflict retain one audit, with configured listener port held throughout |
| [x] | QA replay/revision auth, validation and failures | Real composed replay/edit/delete, stable revision retry and unchanged state on refusal; production routes absent |
| [x] | New dated mass and duplicate/conflicting retry | Real composed route/store/replay, manual phone submit and same current average in both consumers |
| [x] | Empty connection, one bootstrap, missed/racing webhook | Real captured fixture through discovery/router/SQLite, one award and one outcome |
| [x] | Late older workout, edit and delete | Chronological projection and current Stats agree; one correction per cause; played world state preserved |
| [x] | Zero XP, one/multiple skill increases, decreases after correction | Canonical versioned receipt drives copy; no fabricated level-up; mixed v1/v2 decode and seen retry |
| [x] | Resume, offline, credential change and departing scoped reads | Signed phone runtime and scoped durable-cache tests; one refresh owner |
| [x] | Source replay and several queued receipts | No duplicate award/event/presentation; stored View levels reaches matching Stats |
| [x] | Fresh/legacy/already-v33 SQLite upgrade | macOS and pinned Linux migrations; rollback retains source, receipt and FK integrity |
| [ ] | Final integrated code | Full package, production image, signed Apple runtime/compile and generated-project checks |
| [x] | RUNBOOK DELTA | Production/QA command syntax, snapshot/migration/image gates, policy/source/body-mass semantics and truthful remaining physical proof |

Use `./scripts/test.sh --jobs 1 --filter '<actual suite or method>'` for focused
behavioral RED/GREEN, with a nonzero test count. Final macOS gate is
`./scripts/test.sh --jobs 1`; Linux runs the same script in the Dockerfile's pinned
Swift environment. Release products and production image follow
`docs/operations/production-runbook.md` §1. Apple uses the programme's signed
iPhone/Watch gates, owned DerivedData, and `scripts/regenerate-project.sh --check`.
Run final broad gates once on the integrated source, then repeat only for relevant
new changes or unresolved failures. Hosted Actions remains disabled.

## HANDOFF NOTES

- Root owns `/Users/ollie/Developer/fitscape-workout-slice-integration`, branch
  `codex/workout-slice-integration`; claim `f003c8c` published as `858ac04`.
- Initial base includes W6 backend `004fd60`; its draft PR is #57. S1 stable
  causal API checkpoint is `02f0bd7`; schema 2/corrections remain in progress.
- W3's outgoing Journey history race is fixed at `6dfa91c` and independently
  re-reviewed. Phone source status, S2 and the final integrated gates remain open.
- History policy regression: `/tmp/ironroad-w7-history-policy-red.log` executed
  one real SQLite test with four failed assertions: both summary/detail reads
  omitted each workout's saved policy. `/tmp/ironroad-w7-history-policy-green.log`
  passes fifty tests/six suites after the additive metadata change. It includes
  legacy decode, invalid policy/bonus validation, history/XP routes and existing
  immediate/terminal behavior. The enum now lives in Core with a server typealias;
  Swift Testing's parameterised store tests name the Core type explicitly.
  The phone presentation change remains to integrate; terminal event payloads
  and their saved presentation are unchanged by this history-only amendment.
- Physical phone workout, VoiceOver and APNs proof are operator evidence under
  W8/W9. Prepare reviewed artifacts and literal release IDs before requesting
  the maintenance window required by the production runbook.
- Integration checkpoint: S1 through `f6e8f47`, S2 `b1944f9`, W6 and the new
  QA/administrative surfaces passed **46 tests / 10 suites** in
  `/tmp/ironroad-w7-integrated-progression-green5.log`. This includes real
  missed/racing webhook import with the single configured mass shared by the
  test's StoreSet and Settings, fresh migration ledger, dated mass/routes,
  historical scoring agreement, QA auth/validation/replay/edit/delete/retry and
  absent production dev routes. The initial integration failure exposed a
  missing mass resolver in the W6 test fixture; production/QA entrypoints already
  passed the configured fallback. No scoring constant changed to fix that setup.
- QA grammar runtime RED: two tests, six rejected valid invocations in
  `/tmp/ironroad-w7-qa-grammar-red.log`. Route runtime RED: one parameterised
  test, four 404-versus-auth/unavailable assertions in
  `/tmp/ironroad-w7-projection-routes-red.log`. Compile-only setup errors are
  not counted as behavioral RED. The weigh-in retry regression reconstructs
  the exact original request from printed arguments after the clock advances.
- Independent QA/admin review of `10f3c10` found the weigh-in client used the
  wrong request/response date codec and discarded explicit milliseconds. The
  real HTTPS QA server rejected the pre-fix CLI request with HTTP 400 in
  `/tmp/ironroad-w7-real-cli-red.log`. The client and printed receipt now use
  `APIJSONCoding`; explicit millisecond dates survive and finer precision is
  refused. `/tmp/ironroad-w7-cli-review-fix-green.log` passes **49 tests / 10
  suites**, including the current-master migration ledger.
  `tools/qa/check_progression_cli.py` passes against the built server and CLI
  in `/tmp/ironroad-w7-real-cli-green.log`: actual replay, edit and same-cause
  retry, millisecond weigh-in, identical retry retaining one reading/audit,
  conflicting retry refusal, and deletion returning current total level 15.
  The isolated server is stopped and its disposable data removed on every exit.
- The S1 correction outbox and S2 weigh-in composition initially dropped the
  delivery-creation flag. A real composed, four-case preference/release-gate
  regression recorded two runtime failures in
  `/tmp/ironroad-w7-weigh-in-delivery-red2.log` (the initial compile-only test
  setup is not behavioral evidence). `SQLiteStoreSet` and the body-mass writer
  now forward that flag into the same correction transaction. **22 tests / 5
  suites** pass in `/tmp/ironroad-w7-weigh-in-delivery-green.log`, including
  real correction worker delivery, duplicate receipt/outbox preservation,
  cancellation, route composition and dated causal replay. Push remains
  disabled unless explicitly configured and allowed by notification preference.
- The combined S1/S2 nightly regression initially used an instant inside
  lifting's 21-day grace and correctly found no decay; that setup was corrected
  before counting behavioral evidence. At day 75, the real StoreSet test
  demonstrated different Stats and thirteen decay rows between nightly and
  replay in `/tmp/ironroad-w7-dated-nightly-red2.log`. Nightly now receives
  the same dated-mass resolver as ingestion, replay and standards. The combined
  gate also exposed two old clue fixtures using v29's removed expiry column;
  their setup now matches the current schema without changing preservation
  assertions. **54 tests / 9 suites** pass in
  `/tmp/ironroad-w7-dated-nightly-green2.log`, including actual dated replay,
  canonical decay, source edits, correction outbox, import, QA routes,
  migrations and unopened-reward preservation after the current master merge.
- Full macOS at backend checkpoint `b1a0df6` executed **2,047 tests / 235
  suites**, with two failures (`/tmp/ironroad-w7-full-macos.log`). The exact
  pending-Energy notification expectation predated S2's accepted strength term:
  the existing numeric XP assertions already included that term, but copy still
  expected 1,245 XP/10 levels. Split assertions exposed the actual 1,503 XP,
  Chest 9/Triceps 4, 11-level result in
  `/tmp/ironroad-w7-notification-copy-red.log`; updated exact copy checks pass
  all **6 tests / 1 suite** in `/tmp/ironroad-w7-notification-copy-green.log`.
  No production scoring or copy changed for that fix. The separate generalist
  level-80 target remains a real calibration failure pending the owner's
  keep-formula/update-estimate versus rebalance decision; it is not skipped,
  marked expected or hidden behind a broader tolerance.
- Final backend checkpoint `278fdc0` ran **2,048 tests / 235 suites** on macOS
  (`/tmp/ironroad-w7-full-macos-final-backend.log`), with only the unchanged
  level-80 calibration assertion failing. The additional composed discovery
  test proves late/chronological ingestion agrees under dated mass, with stable
  original award/outcome/receipt rows on discovery, webhook and revision retry.
- Configured phone acceptance was extended to record a manual weight through
  Settings and consume a real deletion correction through the normal inbox and
  stored View levels action. The pre-W5 signed binary compiled and completed
  real HTTPS import, Skip, matching Stats, seen receipt and history detail, then
  failed at the absent Body weight Settings action (one executed test,
  `/tmp/ironroad-w7-phone-body-mass-red.xcresult`). The disposable server stopped
  and its data was removed. The first wrapper's post-test summary also used an
  unsupported `state=all` read; that wrapper error is not behavioral evidence.
  The configured W5 GREEN and final Apple integration gates remain pending.
- W5 independent UI review found the exact seven-day lower boundary labelled
  as an average instead of last-recorded fallback. The actual hosted control
  recorded two failed assertions in one test in
  `/tmp/ironroad-w7-mass-boundary-red.log`. The comparator now matches the
  server's left-open interval. Full signed iOS then passed **245 Swift tests /
  35 suites, 40 hosted tests and 20 UI tests** in
  `/tmp/ironroad-w7-full-ios.xcresult`. Three environment-dependent tests were
  skipped: two unrelated fight acceptance cases and the separately configured
  workout acceptance. The latter now runs with the real captured `full-body-a`
  fixture via `tools/qa/check_workout_phone.py`; no configured pass is implied
  by the broad run. Root's simulator is `08D98ABF-284B-48AC-9003-13EA19EC51F9`,
  iPhone 17 Pro/iOS 26.5; DerivedData is `/tmp/ironroad-w7-ios-derived-data`.
- The macOS Release server build passes in `/tmp/ironroad-w7-macos-release.log`.
  The real Release rescore process again proves grammar-before-database,
  repeat-same-audit, conflict refusal and no listener in
  `/tmp/ironroad-w7-rescore-release-proof.json`. The actual HTTPS QA CLI passes
  replay/edit/retry/millisecond-weigh-in/conflict/delete again in
  `/tmp/ironroad-w7-progression-cli-final.json`; both rigs clean up their data.
- Full configured phone acceptance passes in
  `/tmp/ironroad-w7-phone-captured-green2.xcresult` (one real UI test, 81.312s):
  captured `full-body-a`, ordinary authenticated webhook, Stats **15 → 151**,
  canonical Skip/View levels/seen, refreshed stored history, actual Settings
  entry and confirmed **82.4 kg** from GET `/body-mass`, then one stable deletion
  correction returning Stats to **15** and unseen count to **0**. The first
  configured W5 attempt had an incorrect test assumption that a confirmation
  container must disappear; it now asserts actual pending copy/Retry are absent
  and the form is unlocked. Production UI needed no change for that assertion.
  Summary: `/tmp/ironroad-w7-phone-captured-green2.json`. The wrapper now boots
  its explicitly selected dedicated QA Simulator when a prior test shut it down.
  Its teardown checks actual failure count instead of pre-completion success.
- This full loop proof precedes Ollie's new OSRS parchment direction. The phone
  builder is adding a compact per-raised-skill introduction with Continue/Skip;
  it uses canonical level facts and preserves the existing detailed/stored-action
  boundary. Final integration must rerun the configured UI with that refinement.
- After the pinned Linux compiler rejected escaping non-Sendable `GRDB.Row`
  snapshots, `24dfac2` retained complete ordered columns/DatabaseValue values
  across async boundaries. SQL and all field/equality assertions are unchanged;
  an inferred `Void == Void` comparison is now a real preserved-state assertion.
  Independent source review is clean; 91 tests / 8 affected suites pass on macOS.
  Full macOS again runs **2,048 / 235** with only the explicit calibration issue
  (`/tmp/ironroad-w7-full-macos-portable.log`). Linux compiles without inferred
  Void/discarded-fetch errors; its full run also exposed a cancellation-test
  scheduling timeout, under repair before the final full rerun.
- Offline copied-database proof uses Linux SQLite **3.37.2**, the pinned builder
  and actual nonroot runtime image, all with network disabled. Synthetic v22 and
  v33-before-v23 copies reach all **29** migrations, preserve **35** existing
  business tables (**21** nonempty), and pass exact second-migration, FK and
  integrity checks. Unknown source provenance refuses actual named rescore
  without changing any row or inventing an audit/input. Runtime first-open and
  repeated refusal also pass. Receipts are under
  `/tmp/ironroad-w7-migration-rehearsal/`; these are not live snapshot proof.
  The existing rehearsal's ledger checker now preserves the historical applied
  prefix before appending missing registrations. Its six unit tests and actual
  copied-ledger checks pass; the complete macOS REPL workflow was not run.
- Integrated Watch at `9ad9049` passes the full signed **29 / 2** and generic
  Release build. See the Watch work order and
  `/tmp/ironroad-w7-watch-integrated.xcresult`. Physical delivery, haptics and
  VoiceOver remain separate operator evidence.
- Final pre-notification-amendment macOS and pinned Linux both execute **2,048
  tests / 235 suites**, with exactly the unchanged level-80 calibration issue:
  `/tmp/ironroad-w7-final-macos.log` and
  `/tmp/ironroad-w7-full-linux-cancellation-handshake.log`. The cancellation test
  now awaits writer entry asynchronously; its real transactional hold and rollback
  checks remain intact. No production scoring code changed for this test repair.
- `867f4cc` hardens the phone runner with actual xcresult case/count verification,
  confirmed final server state, checked profile removal and preserved fixture
  subsecond intervals. Independent source review and 12 negative/control tests
  pass (`/tmp/ironroad-w7-runner-reviewed.log`). Mocked process boundaries are
  runner tests, not a fresh real phone loop.
- Native phone parchment is integrated through `0d3208f`, including independent
  review of the same-event no-level-to-gain upgrade. Its Continue/Skip no longer
  waits for an earlier reveal timer: meaningful hosted RED, then **24 hosted +
  11 sequence tests** pass. Root's configured test now taps actual Continue to
  advance page 1 → 2 before Skip and stored View levels; its new real run is owed.
- Ollie's later September 9 requirement includes Watch, notification banners and
  push with scaled art. The [channel work order](2026-09-09-level-up-notification-channels.md)
  owns three claimed parallel implementations. This supersedes the earlier optional
  Watch/APNs wording for that experience. New payload/native source must receive
  relevant final gates; earlier artifacts are retained with their original scope.
- Per-skill notification backend `0578e51` now runs **2,078 tests / 238 suites**
  on both macOS and pinned Linux: 2,077 pass, zero Linux skips, and only the same
  unresolved calibration assertion fails. Full logs, immutable input checks,
  all **30** migration registrations and the newly qualified production image
  are linked in the release record. Native service/content extension code and
  local native presentation are separate from physical APNs delivery.
- The final captured-workout phone case with per-skill banners passes against
  real HTTPS: dismissal advances Chest to the next distinct skill, tapping opens
  canonical detail, Continue/Skip reaches facts and stored View levels/seen/history
  agree with Stats **15 → 151 → 15**. Manual mass is **82.4 kg**, deletion creates
  one neutral correction and final unseen count is **0**. Evidence:
  `/tmp/ironroad-final-workout-skills-first.json` and `.xcresult`, one exact case,
  zero skips/failures, no app fixture mode.
- The real iPhone Simulator notification case now passes separate Chest 30 and
  Triceps 2 banners, content-extension parchment and native default taps:
  `/tmp/ironroad-final-native-skills-background3.json` and `.xcresult`. The test
  waits for actual app background before injection and uses a physical coordinate
  touch on the deliberately noninteractive extension content. Captures confirm
  both final-level sentences and matching skill icons after opening the app;
  the subsequent integration test also asserts those distinct fallback bodies.
  This does not prove APNs or native service-extension thumbnail delivery.
- Ollie now requires broad Watch use without an iPhone. The separate
  [Watch work order](2026-09-09-independent-watch-workouts.md) and connection
  ownership node add native setup, direct Stats/history/results, scoped cache
  retirement and durable seen retry. The existing notification artwork component
  is branch-qualified at 38 tests / 3 suites plus generic Release; the new Watch
  scope remains active and must be integrated before the final Apple release.
- September 9 read-only production proof finds live Ironroad on its old v10-era
  image with no ingests/workouts; Hevy exposes September 4. The correct Hevy URL
  and saved-subscription success are confirmed by Ollie. Local credentials match
  only the old server when formed as a complete Bearer header, but Hevy's saved
  header and subscription timing are unknown. The release record preserves these
  conditional findings and the existing fourteen-day bootstrap recovery path.
  No live replay, secret change, deployment or physical install has occurred.

- Final Apple integration retains the independent Watch connection and no-push
  result recovery. Ordinary native setup/Test/Save works with the companion off:
  total 151, canonical per-skill cards, unseen 1 → 0 and retained state after
  relaunch. The signed Watch gate passes 57 tests / 5 suites; final affected
  presentation exports pass separately. The configured phone and strict native
  notification tests also pass after Shared/Watch integration; exact final
  receipts are in the release record.
- Ollie's final Watch correction restores the seven-cell slotted honeycomb from
  `320a2e5`, which the separate workout root had bypassed. `a1bbd36` shares the
  actual canvas, geometry and hexagon between workout home and Journey. Native
  40 mm launch, pan/recentre and all seven actions work with the existing hub;
  the geometry gate passes 7 tests / 1 suite and final combined signed Release
  verifies the phone, independent Watch and both minimal notification extensions.
  The dashboard work order and saved screenshot gallery distinguish native
  captures from component exports. This does not close physical/APNs or the
  outstanding calibration gate, so W7 is not released as complete.
