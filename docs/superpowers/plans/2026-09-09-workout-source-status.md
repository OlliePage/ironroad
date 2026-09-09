# [Size M] Phone workout source status — W6 client work order

> Implement each task with observable regression tests and wired production
> callers. Read HANDOVER, lessons, the accepted slice and W3 work order first.

> **September 9 single-app correction:** `PhoneRootScreen` retains one shared
> workout coordinator and injects source status into the existing Adventure Log.
> There is no Workouts/Journey preference or alternative root. The
> [single-app work order](2026-09-09-unified-phone-workout-loop.md) owns current
> integrated acceptance. Mode-specific tests and captures below remain dated
> historical evidence and must not be used to restore the withdrawn composition.

**State:** transport, scoped durable model, coordinator and rendered source-status
variants are integrated into the shared phone shell on `codex/workout-slice-integration`.
Root owns current configured backend/runtime gates in the single-app work order.
**Historical implementation branch:** `codex/workout-mini-app`; phone node `sh-workout-mini-app`, refreshed
claim `1fca365`. Core-only payload checkpoint `a58be11` matches backend `4fc7f94`.
**Scope:** phone source-status transport, scoped durable read state, the existing
foreground coordinator, Adventure Log presentation and matching app tests. Root owns
backend W6, programme/cards/runbooks/roadmap, integration gates and release.

## Contract and concrete interfaces

- `SkillsAPIClient.workoutSync() async throws -> WorkoutSyncPayload` calls
  `GET /sync` with the existing raw read key, JSON Accept header, 15-second
  timeout and reload-ignoring-cache policy. The route uses Foundation numeric
  dates, matching its router test and the existing Skills/history codec. It is
  separate from outcome routes' RFC3339 codec. An additive injected HTTP transport
  lets tests inspect actual requests and feed server-shaped responses without
  adding a network server, credentials, global URLProtocol state or package.
- `PhoneWorkoutSyncStatusViewModel` owns `snapshot`, `isLoading`,
  `lastSuccessfulUpdate`, sanitized read failure and cache failure. It uses
  `ReadRequestIdentity` and `ReadSnapshotCache<WorkoutSyncPayload>.syncStatus()`.
  Only current generation + configuration version + endpoint/read scope and a
  non-cancelled task may publish or synchronously persist a valid response.
  Scope changes synchronously clear displayed data and load only that scope's
  cache. Same-read-scope key rotation keeps cached facts but invalidates requests.
- Cache validation requires the current schema, nonnegative queue/processing/
  failed counts and finite optional dates. Unknown schema/failure-code or
  malformed values cannot replace a last-good snapshot. Do not invent timestamp
  ordering constraints or assume the phone and source clocks agree. A cached
  status restored before a new successful read is explicitly last-known data.
- A successful `configured: false` response means the backend has no Hevy source
  configured. An unavailable route (404/410), rejected phone credential, malformed
  response or transport error does not establish the backend's configured state.
  A stale cached `configured: true` remains a historical fact with a stale label.
  No raw provider response, URL/key or arbitrary error description is displayed.
- `PhoneRootScreen` retains one `PhoneWorkoutRefreshCoordinator`, which owns the
  status model and refreshes it alongside Stats, history, body mass and the
  canonical inbox. Manual, resume and configuration changes use the same owner;
  app backgrounding cancels it, while tab changes and a full-screen result do not
  create another owner. Canonical follow-up passes reread source status alongside
  Stats/history. There is no second timer. Transport/server status-read failures
  join the existing 30/60 backoff; a valid 200 payload's source `failureCode` is a
  successful phone read and does not itself change the phone cadence. An older
  unavailable route remains neutral and does not delay otherwise healthy reads.
- `PhoneWorkoutSyncStatusView` observes the model and appears in **Adventure Log**
  through the shared history view supplied by `PhoneRootScreen`. Home and Skills
  use that coordinator's retained progress models; Settings uses its body-mass
  store and refresh callback. Show backend configuration, last successful
  source contact, last completed source check, last successful import, pending
  scan and queued/processing/failed counts. Use bounded `FailureCode` messages
  and a generic retry expectation. Never promise a countdown or exact arrival
  time: the payload has no source interval. Local “Status last read” and existing
  Stats/history “Last updated” timestamps are clearly separate from those source
  timestamps. Source failure never clears or fabricates Stats/history.

## Acceptance and write matrix

| Done | Input/state | Required visible/state result | Proof |
|---|---|---|---|
| [x] | Server-shaped numeric-date status and read/app keys | GET `/sync`, raw read key only, expected timeout/cache policy; exact status dates decoded | `numericDatesAndReadCredential` |
| [x] | Unauthorized, missing route, bad JSON/schema/count/date, arbitrary transport text | Named neutral read failure; no provider text or invented configured state | `namedHTTPAndDecodeFailures`, `transportTextIsDiscarded`, `invalidStatusCannotReplaceSavedFacts`, `arbitraryProviderTextIsSanitized` |
| [x] | Successful response with earlier source contact/check/import than phone read | Source dates unchanged; local status-read time advances independently | `sourceTimesAreNotPhoneReadTime`, `testSourceAndPhoneReadDatesRenderSeparatelyBesideRealHistory` |
| [x] | Valid `configured:false` or configured with no completed check | Explicit disconnected/waiting source state; no false import success | `unavailableRouteIsNotDisconnectedSource`, `testUnsupportedDisconnectedAndFirstCheckAreDistinctStates` |
| [x] | Cached connected status then phone/source unavailable | Retain last-known source facts and Stats/history; show stale/read/source failure distinctly | `offlineRelaunchKeepsSavedSourceFacts`, `testOfflineRelaunchShowsSavedSourceFactsAndSeparateReadFailure`, `testSourceFailureLeavesRenderedStatsAndHistoryUsable` |
| [x] | Endpoint/read-key changes during held success or error | Synchronous reset; old result cannot publish, persist or retire replacement loading | `scopeSwitchRejectsHeldSuccessAndFailure` |
| [x] | Notification/app key rotation with same read identity | Keep scoped cache, reject old request generation, retry with current configuration | `keyRotationRetainsSnapshotAndRejectsOldError` |
| [x] | Duplicate manual/resume requests during active read | One coalesced status request in existing pass; all callers await same owner | `enterAndManualCoalesce`, `manualAndResumeBypassBackoff` |
| [x] | Active cadence, failure/backoff/recovery, background, canonical arrival | Status shares 15/30/60 lifecycle; no late publication or extra timer; post-arrival read | `sourceStatusSharesCadenceAndReadBackoff`, `boundedBackoffAndRecovery`, `backgroundRejectsLateCompletionAndPreservesReplacement`, `canonicalArrivalForcesFollowUp`, `inactiveExperienceDoesNotPoll`, `unavailableStatusRouteKeepsHealthyCadence` |
| [x] | Queued/processing/failed imports or scan/source failure | Counts and bounded retry explanation; no countdown or claim that XP is already awarded | `sourceFailureIsNotReadFailure`, `testOfflineRelaunchShowsSavedSourceFactsAndSeparateReadFailure` |
| [x] | Typed cache missing/corrupt or write denied | Neutral unknown/current valid state with truthful offline storage error | `corruptCacheIsNotAConfiguredSource`, `failedPersistenceKeepsCurrentStatus`, `unavailableRouteIsNotDisconnectedSource` |

The only new write is an atomic whole-snapshot replacement under `(sync-status,
readScope)` after a valid current GET. It is not an XP ledger and performs no
Hevy write, import request, connection change or Energy operation. Existing W2
seen writes retain their existing boundary.

## Mini tasks

### Task 1 — transport and guarded durable status

- [x] Add request/codec/error tests and a meaningful missing-status-state RED.
- [x] Add the authenticated client method, typed validation/cache and guarded
  model. Preserve old snapshots only as explicitly last-known source facts.
- [x] Prove held late success/error, cancellation, configuration replacement,
  scope isolation, offline reconstruction and persistence/invalid-value failure.
- [x] Run focused signed tests and checkpoint model/transport evidence.

### Task 2 — one production refresh owner

- [x] Extend the existing controlled coordinator fixture with a status fake and
  meaningful failure for the absent coordinator-owned read.
- [x] Add the status child to the existing cycle, cancellation/reset and backoff.
- [x] Prove coalescing, cadence and canonical follow-up through actual coordinator
  calls with no separate status scheduler. Retain W3/W2 behavior tests.

### Task 3 — useful source state and integration

- [x] Wire the observed status card through the existing root and shared Adventure Log.
- [x] Render configured/unknown/unsupported/offline/pending/failure variants using
  real production views; verify old Stats still display through source failure.
- [x] Retain reachable history/detail and Settings navigation; adjust real UI
  scrolling only if additional source content moves a lazy row below the viewport.
- [x] Regenerate project, run signed focused gates, inspect screenshots and
  document exact pass counts, failures/fixes and unproved runtime cases below.
- [ ] Root integrates the stable backend and runs configured W7 status/ingest
  proof, complete package/platform gates, runbook delta and branch release.

## Gate and runbook delta

Use the current single-app work order for integrated commands and isolated device
ownership. The historical September 9 commands below used session phone
`9C448242-A4D0-4C57-BF38-EC74FB857CB0`, `/tmp/ironroad-w3-derived-data`,
jobs 2, parallel testing disabled and one concurrent destination. Never overlap
a parent build on its simulator/DerivedData.
No unsigned test gate. New file batches require project regeneration before tests.

```sh
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
  -destination 'platform=iOS Simulator,id=9C448242-A4D0-4C57-BF38-EC74FB857CB0' \
  -derivedDataPath /tmp/ironroad-w3-derived-data -jobs 2 \
  -parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1 \
  -only-testing:IronroadTests/WorkoutSyncClientTests \
  -only-testing:IronroadTests/PhoneWorkoutSyncStatusTests \
  -only-testing:IronroadTests/PhoneWorkoutRefreshCoordinatorTests \
  -only-testing:IronroadTests/PhoneWorkoutSyncPresentationTests test
scripts/regenerate-project.sh --check
```

Only registered/runnable suites count. Root owns final full gates. Runbook delta
must explain three distinct dates (source contact/check/import), the separate
phone-read time, last-known status on relaunch/offline, unsupported old servers,
pending/failed counts, generic server retry and the absence of an exact countdown.
Configured logs may contain setup input: read/export only safe status lines and
the deliberately captured non-Settings screenshots. No physical/live proof here.

## HANDOFF NOTES

These are historical September 9 checkpoints before the single-app correction.
Preserve their exact counts and test names; current-shell acceptance is recorded
in the linked single-app work order and is not inferred from these runs.

- Starting source: W3 `8ba0976`, evidence `526ca4b`; W6 Core-only `a58be11`.
- Root retains backend work and roadmap/release ownership; no uncommitted backend
  source was merged into this phone worktree.
- Meaningful UI RED: `IronroadWorkoutMiniAppTests.testWorkoutsExplainsSourceStatusSeparatelyFromStatsReads`
  failed because the actual Workouts destination had no source-status element
  (`/tmp/ironroad-w6-missing-source-status-red.log`, 12.585 seconds). The same
  test passes against the wired card in the presentation gate below (6.640 seconds).
- Meaningful coordinator RED: `sourceStatusSharesCadenceAndReadBackoff` failed
  with five missing-read/backoff assertions in the existing production coordinator
  (`/tmp/ironroad-w6-source-cadence-red.log`, 9 tests/1 suite, 1 failed). The
  production cycle now performs the status read, invalidates it on exit/config
  changes and includes only retryable phone-read failures in cadence backoff.
- Signed GREEN: `/tmp/ironroad-w6-model-cadence-green.log` passed 24 Swift tests
  in 3 suites: `WorkoutSyncClientTests` (3), `PhoneWorkoutSyncStatusTests` (11)
  and `PhoneWorkoutRefreshCoordinatorTests` (10). The latter includes held status
  in manual coalescing, background replacement and canonical follow-up fixtures;
  it asserts no old status cache write and a final post-arrival import timestamp.
  The model suite independently reconstructs offline state, rejects old-scope
  success/error and same-scope old errors, and repairs a corrupt cache only after
  a valid current response. These are local fake transport/source fixtures.
- Presentation GREEN: `/tmp/ironroad-w6-presentation-green.log` passed 24 Swift
  tests/3 suites, 12 hosted tests (8 W3 + 4 source-status) and all 3
  `IronroadWorkoutMiniAppTests` UI tests. The signed bundle is
  `/tmp/ironroad-w3-derived-data/Logs/Test/Test-Ironroad-2026.09.09_08-57-20-+0100.xcresult`.
  Actual UI checks retain default Stats, all three destinations, skill detail/back
  and persisted Journey/Workouts choice, and prove the unconfigured source card.
  Real history rows remain visible beside a full source card in hosted tests;
  source failures retain rendered Stats total 16 and the stored 83 XP row. W3's
  configured workout/detail acceptance is recorded in its work order; W7 owns
  rerunning that route against the integrated source-status backend.
- Exported screenshots were inspected under `/tmp/ironroad-w6-status-attachments/`:
  `2A1E8C26-05C4-47E1-B70D-C085AE7871DD.png` shows distinct source/read dates and
  the retained workout; `CB3E72D4-A49B-4B1B-974C-CF56363D96B9.png` shows saved
  status, pending counts and separate source/read failures. These use controlled
  timestamps, not evidence of a live Hevy connection.
- Pending: integrated runtime/platform gates, final project freshness check,
  runbook delta and root branch release. W8 physical VoiceOver/live loop and W9
  APNs remain separate operator work.
