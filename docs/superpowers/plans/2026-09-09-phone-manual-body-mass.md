# [Size M] Manual body mass in Workouts Settings — W5 phone work order

**State:** contract ready after root integrated the stable S2 route/DTO at
`1e94b5b`; implementation follows the mixed inbox checkpoint on
`codex/workout-mini-app`, active node `sh-workout-mini-app`.
**Owner:** phone agent owns Shared/iOS clients, models, Settings composition,
matching tests/project and this file. Root owns backend, QA CLI, shared plans,
roadmap, release and final configured proof. HealthKit remains deferred.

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
  there is no extra timer. Experience exit/configuration change cancels and
  invalidates its work. A successful matching mutation emits a local mutation
  revision that forces Stats/history to read after the arrival, even when an
  older coordinator pass is in flight. Do not manufacture an inbox event/revision.
- Inject the store into **Workouts Settings** through an optional Settings
  parameter. Its Body mass destination is usable without Energy. Journey
  composition remains unchanged; moving the store to shared composition for
  both experiences is a later task approved by root. The page reads the saved
  connection, never unsaved server/key fields from the Settings form.
- UI shows current scoring average and server `asOf` separately from the raw
  latest measurement and its `measuredAt`. Explain configured default vs
  measured/last-known input neutrally. Form accepts kilograms and measured date,
  saves a reading, exposes progress/retry and last successful read/offline state.
  Unknown write result stays visibly pending; it is not labelled saved. Missing
  APP_WRITE directs the user to saved connection setup. No weight reward,
  penalty, coaching, HealthKit prompt, countdown or exact delivery promise.

## State/write matrix

| Done | Input | Required result | Proof to add |
|---|---|---|---|
| [x] | Valid GET/POST and duplicate receipt | Correct raw credential, exact ISO8601 bytes; compare full original request | `readsAndRecordsExactCanonicalBytes`, `duplicateAndStaleLatestAreValid` |
| [ ] | Missing/wrong key, bad ID/range/date, invalid state or mismatched receipt | Bounded sanitized error; no wrong-scope write or confirmation | `validatesInputAndKeyBoundariesBeforeTransport`, `rejectsInvalidStateAndReceipt`, `sanitizesHTTPErrors` pass; extra ID/date/bounds variants remain to add |
| [ ] | Save with held POST | Intent exists on disk before transport starts; second save cannot replace it | Real-file model regression |
| [ ] | Lost response/offline/relaunch | Retry exact same bytes/UUID under matching active credentials; confirm once | Reconstructed model and held transport |
| [ ] | Read scope changes or key rotates while GET/POST is held | Reject old success/failure/cleanup; new scope untouched; same scope retry preserved | Request-ownership regression |
| [ ] | Persistence unreadable/write/retirement failure | Preserve unknown intent; do not pretend saved; allow stable retry after repair | Injected storage + real-file regressions |
| [ ] | Held old GET completes after accepted POST | Neither UI nor recreated cache regresses | Direct cache reconstruction proof |
| [ ] | POST succeeds during held Skills/history cycle | A fresh post-arrival cycle becomes final grid/history; one timer remains | Coordinator intersection regression |
| [ ] | Configured default, current measured mean, stale raw latest and offline cache | Each label/date/value remains truthful | Hosted actual body-mass screen |
| [ ] | Actual Workouts Settings link/form/action | Saved connection used, no Energy construction, visible pending/success/retry | Reachable UI or hosted action + configured QA proof |

## Mini tasks

### 1. Strict transport and durable intent

- [x] Add failing APIJSONCoding transport fixtures and exact durable round-trip,
  replacement/retirement and unreadable-file tests before implementation.
- [x] Implement bounded read/write client and exact body preparation/validation.
- [x] Implement scoped atomic pending-intent storage; preserve unreadable files.
- [x] Run focused signed transport/storage tests and commit a coherent checkpoint.

### 2. Model and existing cadence

- [ ] Add meaningful RED for relaunch retry, old GET after POST, held old scope
  completion and mutation arriving during an active coordinator read.
- [ ] Implement read/write ownership, accepted cache publication and durable
  retirement; use active saved credentials only within the matching scope.
- [ ] Inject the model into the single coordinator cycle and add a distinct
  mutation revision follow-up. Cancel it with the outgoing experience.

### 3. Usable manual Settings entry

- [ ] Add actual view/action regressions for configured/mean/latest/offline and
  pending/save/retry states; no implementation diagnostics in the user flow.
- [ ] Add optional Workouts Settings seam and neutral body-mass page/form.
- [ ] Keep existing setup/experience/Journey tests green; regenerate project and
  run focused signed tests, export and inspect the real screen.

### 4. Handoff

- [ ] Record exact tests/logs/screens and any independent review corrections.
- [ ] Root runs integrated configured QA using the real mass route, complete
  platform gates and release. No physical/live evidence is claimed here.

## Gates and HANDOFF NOTES

Only phone `9C448242-A4D0-4C57-BF38-EC74FB857CB0`, DD
`/tmp/ironroad-w3-derived-data`, jobs 2, parallel testing NO and one destination.
Do not merge while an Xcode build is active. Root's configured QA log may contain
ephemeral setup input; inspect only filtered test status, never raw Type lines.
Concrete new suite names and RED/GREEN paths will be recorded as they land.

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
