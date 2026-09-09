# [Size M] Manual body mass in Ironroad Settings — W5 phone work order

> **September 9 single-app correction:** all configuration and body-weight entry
> belong in the existing Ironroad Settings. `PhoneRootScreen` retains one shared
> `PhoneWorkoutRefreshCoordinator`; there is no Workouts/Journey mode or separate
> app root. The [single-app work order](2026-09-09-unified-phone-workout-loop.md)
> owns current integrated acceptance. Earlier mode-specific test names, counts
> and captures below are dated historical evidence, not instructions to restore
> the withdrawn composition.

**State:** the body-mass service and Settings page are integrated into the shared
phone shell on `codex/workout-slice-integration`. Its current configured Settings
action proof and final integrated gates remain pending in the single-app work order.
**Historical implementation checkpoints:** `codex/workout-mini-app`, node
`sh-workout-mini-app`; transport/storage `137a70a`, independently reviewed
model/cadence `d02a3b2` and the focused signed tests recorded below.
The stable S2 route/DTO was integrated at `1e94b5b` before this work began.
**Owner:** phone agent owns Shared/iOS clients, models, Settings composition,
matching tests/project and this file. Root owns backend, QA CLI, shared plans,
roadmap, release and final configured proof. Body-mass HealthKit import remains deferred.

## Contract and exact seams

- `BodyMassClient` uses the saved HTTPS origin, raw READ for GET `/body-mass`
  and raw APP_WRITE for POST `/body-mass`; never substitute notification/read
  credentials for writes. Use **APIJSONCoding RFC3339 string dates** on both
  paths, independently of `/sync`'s numeric date codec. Bound request/response
  bytes and expose sanitized typed errors, never arbitrary server text.
- POST body is exactly `readingID,kilograms,measuredAt,source` with
  `source:manual`, `mass-` plus a lowercase UUID, 40…250 kg inclusive and a
  representable measurement date. Freeze encoded bytes and decode their
  canonical date before persistence so retries and response comparisons use
  the exact original request, including date precision. The server is the
  authority for its five-minute future-skew validation.
- `PhoneBodyMassIntentPersistence` stores one pending request per read scope
  in Application Support with atomic protected writes. Store schema, scope,
  exact body/ID; **no raw write credential**. Save intent before POST, retain it
  through transport/unknown-response failure, process reconstruction, offline
  state and same-scope key rotation. Retry with current authorized credentials
  only when the read/account scope matches. Refuse to replace unreadable data
  or start a second reading while the first is unresolved.
- Validate every successful state/receipt response before publication: schema,
  finite positive configured average or 40…250 measured/latest mass, dates,
  canonical reading ID/source, seven-day window and
  configured-vs-measured state consistency. A POST receipt must match the
  original ID, mass, canonical date and manual source; its original projection
  run is positive. `duplicate`/`replayed` are not claims that levels increased.
  The returned state is a current server snapshot and can differ from the raw
  just-entered measurement. `latest:null` is valid configured fallback.
- `PhoneBodyMassStore` is owned by `PhoneWorkoutRefreshCoordinator`. It keeps
  separate read/write request ownership plus saved scope/configuration identity.
  A stale completion cannot publish, cache or retire durable intent; accepted
  operation identity is checked before **all** those writes. Cache the validated
  last successful state through a scoped `ReadSnapshotCache` kind. A late GET
  started before an accepted POST must not overwrite that newer state.
- The existing coordinator cycle refreshes this model and retries pending work;
  there is no extra timer. App backgrounding/configuration change cancels and
  invalidates its work. A successful matching mutation emits a local mutation
  revision that forces Stats/history to read after the arrival, even when an
  older coordinator pass is in flight. Do not manufacture an inbox event/revision.
- `PhoneRootScreen` injects its retained coordinator's store into the existing
  **Settings** through the optional `bodyMassStore` parameter and shared refresh
  callback. Its Body weight destination does not depend on Energy availability
  or HealthKit consent. Home, Skills and Adventure Log consume the same progress
  owner; changing tabs does not replace it. The page reads the saved
  connection, never unsaved server/key fields from the Settings form.
- UI shows current scoring average and server `asOf` separately from the raw
  latest measurement and its `measuredAt`. Explain configured default vs
  measured/last-known input neutrally. Form accepts kilograms and measured date,
  saves a reading, exposes progress/retry and last successful read/offline state.
  Unknown write result stays visibly pending; it is not labelled saved. Missing
  APP_WRITE directs the user to saved connection setup. No weight reward,
  penalty, coaching, HealthKit prompt, countdown or exact delivery promise.
- The Record weight action captures the current connection/lifecycle identity
  synchronously before creating its task. A queued form action cannot start a
  write after the saved connection or active lifecycle has changed. The screen
  uses the coordinator's refresh callback for entry and Retry; no view-owned
  read or write service is constructed. Confirmation is scoped separately from
  the monotonic mutation revision and clears when the read account changes.
- Implemented reachable UI identifiers: `phone.settings.body-mass` (Body weight),
  `phone.body-mass.screen`, `phone.body-mass.kilograms` (Weight (kg)),
  `phone.body-mass.measured-at` (Measured at), `phone.body-mass.save`
  (Record weight), `phone.body-mass.keyboard-done`, `phone.body-mass.retry`,
  `phone.body-mass.pending`, `phone.body-mass.save-status` (Weight recorded.),
  `phone.body-mass.average`, and `phone.body-mass.latest`. Root owns the existing
  configured UI acceptance file and its real route/action proof; the phone
  agent owns the screen and hosted presentation controls.
- The rendered average, raw latest and phone-read timestamp are distinct. A
  configured fallback says Server default and No measurement used yet, so a
  future accepted reading need not falsely appear in the current snapshot.
  Pending copy says Retry keeps this same measurement; it does not assert a
  disk write before the persistence operation has completed. A storage error
  remains visible, and an unknown result cannot be discarded as a rejection.
- Reused inbox/fallback history actions lead to **Adventure Log** in the same
  shell. The optional `historyActionLabel` retains its Adventure Log default.

## State/write matrix

| Done | Input | Required result | Proof to add |
|---|---|---|---|
| [x] | Valid GET/POST and duplicate receipt | Correct raw credential, exact ISO8601 bytes; compare full original request | `readsAndRecordsExactCanonicalBytes`, `duplicateAndStaleLatestAreValid` |
| [x] | Missing/wrong key, bad ID/range/date, invalid state or mismatched receipt | Bounded sanitized error; no wrong-scope write or confirmation | `validatesInputAndKeyBoundariesBeforeTransport`, `rejectsInvalidStateAndReceipt`, `sanitizesHTTPErrors`, `rejectsInvalidIDsAndDates`, `validatesOriginsAndByteBounds` |
| [x] | Save with held POST | Intent exists on disk before transport starts; second save cannot replace it | `savesBeforePostAndRejectsConcurrentNewReading`, `staleFormSubmissionCannotStartWrite` |
| [x] | Lost response/offline/relaunch | Retry exact same bytes/UUID under matching active credentials; confirm once | `unknownWriteRetriesAcrossRelaunch`, `confirmedStatusDoesNotCrossScope` |
| [x] | Read scope changes or key rotates while GET/POST is held | Reject old success/failure/cleanup; new scope untouched; same scope retry preserved | `heldReadRejectsChangedIdentity` (four variants), `heldWriteRejectsChangedScope`, `keyRotationPreservesPendingAndReplacementOwnership` |
| [x] | Persistence unreadable/write/retirement failure | Preserve unknown intent; do not pretend saved; allow stable retry after repair | `unreadableIntentRecoversWithoutAnotherSave`, `storageFailuresKeepExactIntent`, `inactiveAndRejectedSavePolicy`; actual UI copy remains below |
| [x] | Held old GET completes after accepted POST | Neither model publication nor recreated cache regresses | `heldReadCannotReplaceConfirmedWrite` (late success and error) |
| [x] | POST succeeds during held Skills/history cycle | A fresh post-arrival cycle becomes final grid/history; one timer remains | `bodyMassMutationForcesFollowUp`, `bodyMassUsesExistingCadence`; existing twelve-test coordinator suite remains green |
| [x] | Configured default, current measured mean, stale raw latest and offline cache | Each label/date/value remains truthful | `testConfiguredFallbackDoesNotInventAMeasurement`, `testCurrentAverageAndRawLatestHaveDistinctDates`, `testOfflineCacheRetainsLastKnownMeasurementAndPhoneReadTime` |
| [ ] | Actual shared Settings link/form/action | Saved connection used, no Energy prerequisite, visible pending/success/retry | Current single-app configured QA proof |
| [x] | Actual pending, confirmed and storage-failure screen states | Unknown result stays pending; confirmed receipt and uncleared retry remain separate | `testUnknownWriteStaysPendingUntilMatchingReceiptArrives`, `testStorageFailureDoesNotClaimADurableSave`, `testConfirmedWriteWithUnclearedRetryKeepsBothFacts` |
| [x] | Locale decimal separator, grouping and trailing text | Accept valid local decimal input without reinterpreting another value | `localeAndAmbiguousInput` |

## Mini tasks

### 1. Strict transport and durable intent

- [x] Add failing APIJSONCoding transport fixtures and exact durable round-trip,
  replacement/retirement and unreadable-file tests before implementation.
- [x] Implement bounded read/write client and exact body preparation/validation.
- [x] Implement scoped atomic pending-intent storage; preserve unreadable files.
- [x] Run focused signed transport/storage tests and commit a coherent checkpoint.

### 2. Model and existing cadence

- [x] Add meaningful RED for relaunch retry, old GET after POST, held old scope
  completion and mutation arriving during an active coordinator read.
- [x] Implement read/write ownership, accepted cache publication and durable
  retirement; use active saved credentials only within the matching scope.
- [x] Inject the model into the single coordinator cycle and add a distinct
  mutation revision follow-up. Cancel and invalidate it when the app becomes inactive.

### 3. Usable manual Settings entry

- [x] Add actual hosted-view regressions for configured/mean/latest/offline and
  pending/confirmed/storage states, plus locale form validation.
- [x] Add the optional Settings seam and neutral body-mass page/form.
- [x] Preserve the original eight hosted controls at the historical checkpoint;
  regenerate the project, run focused signed tests, and export/inspect the real screen.
- [ ] Root proves the reachable link/form/save/receipt through the real configured
  single-app UI test, retaining setup, saved panels and game navigation in the final gate.

### 4. Handoff

- [x] Record focused tests/logs/screens and independent model review.
- [ ] Root runs integrated configured QA using the real mass route, complete
  platform gates and release. No physical/live evidence is claimed here.

## Gates and HANDOFF NOTES

Current gate commands and isolated device ownership are in the single-app work
order. The historical September 9 runs below used phone
`9C448242-A4D0-4C57-BF38-EC74FB857CB0`, DD `/tmp/ironroad-w3-derived-data`,
jobs 2, parallel testing NO and one destination. Their counts and captures
remain checkpoint evidence; they do not qualify the current shell by themselves.
Do not merge while an Xcode build is active. Root's configured QA log may contain
ephemeral setup input; inspect only filtered test status, never raw Type lines.
Focused suites and RED/GREEN paths are recorded below. The actual configured
action and final platform gates remain root-owned acceptance evidence.

- Client RED `/tmp/ironroad-mass-client-red.log`: 5 tests / 25 issues against
  the initial unavailable client boundary. GREEN `/tmp/ironroad-mass-client-green.log`:
  5 tests / 1 suite. Dates are verified as RFC3339 strings, including canonical
  millisecond precision before a request is frozen; original receipt fields and
  the separate current mean are checked independently.
- Storage RED `/tmp/ironroad-mass-persistence-red.log`: 3 tests / 6 issues
  against the initial non-persistent methods. The implementation now preserves
  exact request bytes per scope, checks the old document before every save,
  rejects replacement/wrong retirement, and retains an unreadable file.
- Combined signed GREEN `/tmp/ironroad-mass-transport-storage-green.log`:
  **8 Swift tests / 2 suites**. Bundle:
  `/tmp/ironroad-w3-derived-data/Logs/Test/Test-Ironroad-2026.09.09_12-04-34-+0100.xcresult`.
  `PhoneBodyMassStore` and its coordinator/Settings integration remain in progress;
  this checkpoint alone does not provide a usable Save flow.
- Model RED `/tmp/ironroad-mass-model-red.log`: 8 tests, 3 failing tests / 7
  issues. A held pre-save GET could replace confirmed POST state/cache (both
  success and error variants), an unreadable intent did not recover after its
  file became readable, and scope reset retained an old last-known flag. Those
  regressions and a captured-form-action control pass in the subsequent run.
- Coordinator RED `/tmp/ironroad-mass-coordinator-red.log`: **21 tests / 2
  suites**, with 20 passing controls and the new mutation intersection failing
  on four assertions. A confirmed POST during held Skills/history reads left
  total level 16 and `workout-a`; the required later pass yields total level 17
  and `after-weigh-in`. These are synthetic model fixtures. The initial compile
  correction to split an actor-isolated combined assertion is not RED evidence.
- Model/cadence signed GREEN
  `/tmp/ironroad-mass-model-coordinator-verified-green.log`: **33 Swift tests /
  4 suites** (11 model, 12 coordinator, 7 client and 3 persistence). The mutation
  observer queues the required later read without changing the inbox revision;
  all existing cadence/cancellation/source-status controls pass. The preceding
  combined run exposed a test-clock registration race: its sleep count was
  visible before its continuation could be advanced. Publishing the count
  atomically with registration fixes that test double; this is not claimed as
  a production regression. Bundle:
  `/tmp/ironroad-w3-derived-data/Logs/Test/Test-Ironroad-2026.09.09_12-28-54-+0100.xcresult`.
- Independent review: root found no blocker in `137a70a` transport/persistence;
  Tesla found no blocker in `d02a3b2` after reviewing exact pending intent,
  GET/POST scope/key ownership and the mutation/cadence intersection. The source
  review did not claim UI action proof.
- UI RED `/tmp/ironroad-mass-ui-red.log`: **6 hosted XCTest tests / 13 failed
  assertions**, plus **1 Swift form test / 4 issues**, against the minimal Body
  weight view and initial unavailable parser. The final storage-screen control
  asserts the visible persistence failure without claiming that an unknown
  prior request was never sent.
- UI GREEN `/tmp/ironroad-mass-ui-green.log`: **14 hosted XCTest tests** (the six
  new screen controls and all eight existing Workouts/Journey hosted controls)
  plus **1 Swift test / 1 suite**. Final pending-copy verification
  `/tmp/ironroad-mass-ui-final-green.log`: **6 hosted XCTest tests** plus
  **1 Swift test / 1 suite**. Final bundle:
  `/tmp/ironroad-w3-derived-data/Logs/Test/Test-Ironroad-2026.09.09_12-38-03-+0100.xcresult`.
- Final attachments in `/tmp/ironroad-mass-ui-final-attachments/`: current average
  and raw latest `AA5AD0B6-8348-4D56-AA4D-031865558F89.png`, unknown-result pending
  `8239BA7B-FBBC-4FBB-8657-7E76F4DE4F82.png`, confirmed reading
  `82C0D169-46A9-4C3D-A022-63B776D2D377.png`, and failed persistence
  `929F6E19-5311-40D7-A677-BBEA1172D2C9.png`. The phone agent visually inspected
  the current/failed-storage screens and the final pending copy. These are
  synthetic hosted states, separate from root's real route/receipt acceptance.
- Project regeneration includes the two new UI/test files. The final
  `scripts/regenerate-project.sh --check` exited **0**, including its five
  generator tests, in `/tmp/ironroad-mass-project-final-check.log`. This was run
  after staging the generated references because the script compares the
  generated file to the index. `git diff --check` and the staged diff check are
  clean. No phone Xcode run remains active at handoff.
