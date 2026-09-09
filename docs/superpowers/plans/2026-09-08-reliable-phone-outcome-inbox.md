# [Size M] Reliable phone workout outcomes — W2 work order

> **For agentic workers:** implement this plan task by task with failing behavioural
> tests, then the smallest production change that passes them. Tick a checkbox only
> after its named evidence exists. Keep implementation, tests and this checklist in
> the same PR. Read `HANDOVER.md` and `docs/lessons-learned.md` first.

**Date:** 2026-09-08. **State:** W2 implementation and required Simulator/QA gates passed on integrated source `a95fb8c`; the roadmap node is released to `branch`. Physical VoiceOver/live-loop proof remains W8 operator work; physical APNs delivery belongs to W9.
**Goal:** a terminal workout discovered by an existing foreground refresh or push
reaches the phone once, waits its turn, updates Stats, and can acknowledge being
seen after a connection failure without requiring the view to appear again.
**Dependency:** current master only; no unmerged prerequisite and no wave tag.
W1's immediate-neutral server policy and W3's workout root/polling are independent
cards. W2 works with the terminal outcomes the current server already produces.
**Architecture:** keep canonical server payloads; extend the main-actor inbox with
connection identity, a presentation queue and a scoped durable receipt outbox.
**Stack:** existing Swift 6, SwiftUI, Combine, Foundation, swift-testing/XCTest and
XcodeGen. No new package dependency, server migration, endpoint or entitlement.

## Authority, baseline and ownership

Read the notification sections of `ironroad-app-spec.md`, the shipped
`2026-09-02-live-workout-outcomes-design.md` and
`2026-09-02-live-workout-notifications.md` in this directory, and the existing
banner/reveal treatment in `design/Ironroad Mockups.dc.html` sections 4b–4c.
The September 8 [slice assessment](../../roadmap/2026-09-08-hevy-levels-mini-app.md)
is context. This card changes delivery reliability, not XP, historical outcomes,
the content catalogue, launch presentation thresholds or the Energy policy.
The Foundry-specific README agent contract and `docs/protocol.md` are absent from
this repository; its actual `AGENTS.md`, handover and roadmap contract apply.

| Owner | Allowed production files | Matching proof |
|---|---|---|
| W2 builder | `Apps/iOS/PhoneOutcomeInbox.swift`, `PhoneNotificationCoordinator.swift`, `PhoneOutcomeBanner.swift`, `PhoneWorkoutOutcomeScreen.swift`; new `PhoneOutcomeReceiptPersistence.swift`; `CachedNotificationEnvelope.swift` only for scope clearing | `AppsTests/iOS/PhoneOutcomeInboxTests.swift`, `PhoneNotificationCoordinatorTests.swift`; new receipt/presentation tests in the same directory |
| W2 builder, tiny integration exception | `Apps/iOS/PhoneRootScreen.swift`: observe `canonicalRevision` and refresh the existing Skills model; an injected async callback defaulting to that refresh is allowed for its integration test | Hosted current-root test that observes a newly accepted outcome and the refresh callback, including repeat and disabled-refresh cases |
| Integrator | Regenerate `Ironroad.xcodeproj` after file additions; update the runbook and roadmap evidence; complete this work order. The small `PhoneRootScreen.routeStoredAction` guard is also authorized: preserve/open the selected action destination when already selected, while ordinary navigation-button toggles retain their behavior. | Reproducible project, full gates, completed handoff; configured `IronroadWorkoutOutcomeAcceptanceTests.testRealWorkoutSkipAndStoredLevelActionReachStats` |

Do not edit `IronroadApp`, Stats/history models, Settings, shared clients or Watch
code. Do not introduce periodic polling, an alternate root, new copy, scoring,
loot, HealthKit work or a live-deployment claim here. W3 owns those phone lifecycle
changes and consumes the working inbox interface delivered here.

The archived baseline had unguarded reads, poisoned foreground/receipt retry
sets, a replaceable single banner, render-dependent receipt retry, stale unseen
rows and a reveal phase shared across events. Tasks 1–4 replaced those paths.
Review also exposed cancellation ownership, deferred launch and queued-fallback
ordering intersections; their fixes have failing-first and passing evidence below.
Configured UI acceptance also exposed and now proves the stored-action routing
guard, including the case where Stats was already open before the reveal.

## Binding interfaces and production call sites

- The inbox retains `refresh(evaluateLaunchRule: Bool = false)`, `handle`,
  `open`, `openOldest`, `openInbox`, `selectBanner` and `dismissBanner`.
  `didRenderCanonical(_:)` accepts only `PhoneRenderedOutcome`, containing the
  payload and captured `PhoneOutcomePresentationIdentity`; no raw-payload render
  overload remains. Both banner and detail callers carry the identity captured
  when the view was constructed.
- Read-only `canonicalRevision: Int` advances once per first accepted canonical
  event ID in the current read scope, from either list or exact-event reads.
  Repeated reads, receipts and envelopes do not advance it. A read-scope change
  clears event membership; late old-identity results cannot advance the revision.
- List and exact-event operations have inbox-owned tasks and request tokens.
  Atomic joining preserves a later live caller's intent across original-caller
  cancellation; a cancelled owner can be replaced. Scope reset cancels owned
  tasks, and context/token guards reject stale results, errors and cleanup.
- `PhoneNotificationCoordinator.configure(settings:)` supplies the inbox with a
  dynamic identity provider as well as its existing client provider. The identity
  is `(readScope, configurationVersion)`, with `readScope` derived by
  `RecoveryEnergyScopeIdentity.make(baseURL:readKey:)`. Receipt storage contains
  no raw credentials.
  Production observes saved `settings.configurationVersion` changes and resets
  visible inbox state synchronously; asynchronous methods also validate the
  provider before publishing or starting the next request.
- `PhoneNotificationCoordinator.shared` explicitly supplies disk receipt
  persistence. Default/injected test inboxes use isolated in-memory persistence.
  Production therefore uses the file-backed store rather than a test default.
- `PhoneRootScreen` observes `outcomeInbox.canonicalRevision`, checks
  `runsLiveRefreshes`, then invokes `viewModel.refresh()` through its normal
  production default. Existing launch/resume refreshes and banner/inbox/detail
  presentation remain wired. Stored-action selection preserves/opens its
  destination even when that panel is already selected. The configured acceptance
  test proves that routing guard; ordinary navigation-button toggles are unchanged.
- `PhoneOutcomeBanner` and `PhoneWorkoutOutcomeScreen` call
  `didRenderCanonical` only after canonical content is in the view hierarchy and
  the render task is still current. Their captured identity guards reject an old
  constructed view even when the new scope returns the same event ID. Task IDs
  distinguish fallback from canonical content for the same ID, so a mounted
  fallback can acknowledge its later canonical render. Inbox rows, fetched
  payloads, envelopes and waiting queue entries do not acknowledge themselves.
- Inbox-owned presentation setters resume the waiting banner queue after detail
  or inbox dismissal. Queue drain sorts by the current canonical finalization
  time and ID, including entries upgraded from an envelope.
- Receipt-sync failure is separate from read failure: a successful list read
  does not erase a pending receipt/storage error. The inbox screen displays the
  receipt-sync status even when its canonical rows are nonempty.

The sole source for XP, levels, title/body, icon and destination is the validated
`WorkoutOutcomePayload` returned by `WorkoutOutcomeClient`. Its existing list and
exact-event validators enforce ordering, IDs and payload shape. No alert envelope
may be converted into canonical facts. The visible count is an inbox projection
of the latest authoritative list with locally rendered IDs removed only when
their membership in that list is known; do not subtract an unconfirmed pending
ID from the server's total a second time.

## Presentation and concurrency contract

Each checked cell has the passing methods listed below. Unqualified method names
belong to `PhoneOutcomeInboxTests`; other suites are named explicitly. The final
configured iOS run on `a95fb8c` executed both direct variants added in `8db1a43`
and the real Skip/stored-action acceptance test. Physical VoiceOver traversal is
separate, unverified W8 operator work below.

| Done | Input / live state | Observable result | Passing proof |
|---|---|---|---|
| [x] | First list: 0 / 1 / 2–3 / 4+ unseen; initial read fails or push already occupies the presentation | None / sole detail / waiting callout / inbox. A later plain refresh or dismissal retains launch intent. | `launchRulesSurviveInitialFailure`, `scopeResetRearmsLaunchWithoutRootFlag`, `activePushDefersLaunchEvaluation`, `largeQueueOpensInbox` |
| [x] | After launch, list refresh discovers a new canonical event | One stored-content banner and one revision advance; no new timer. | `refreshDiscoversForegroundOutcome`, `pushAndPollShareEventIdentity` |
| [x] | Other events arrive behind a visible banner, including recovered queued envelopes | Active banner stays visible. Waiting entries drain by `(finalizedAt, id)`; no queued/list-only seen writes. | `twoArrivalsQueueWithoutOverwriting`, `queuedFallbackUpgradesDuringLaunchDiscovery`, `queuedFallbackRecoveryReordersOtherWaitingEvents` |
| [x] | Push and poll discover one event in either order | One logical queue entry and one revision; rediscovery does not replay it. | `pushAndPollShareEventIdentity` |
| [x] | Foreground exact fetch is in flight; duplicate delivery or explicit response arrives | Coalesced fetch retains response intent, including cancellation before or after joining. Old cleanup cannot retire its replacement. | `responseIntentSurvivesInFlightForegroundFetch`, `joinedResponseSurvivesOriginalCallerCancellation`, `cancelledFetchCannotConsumeNewRequest` |
| [x] | Detail or inbox is open when another event arrives | Automatic banner waits. Explicit selection can open a requested detail; closing resumes the queue. | `arrivalsWaitBehindDetailAndInbox`, `explicitAlreadySeenTap` |
| [x] | Explicit response selects an already-seen event | Historical detail opens without automatic celebration or a receipt write. | `explicitAlreadySeenTap` |
| [x] | Exact read fails with transport / 404, or route metadata is malformed | Bounded envelope / unavailable detail / inbox route; no fabricated facts or seen write. Canonical recovery upgrades mounted fallback content. | `failedFetchUsesNonAuthoritativeEnvelope`, `unknownEvent`, `malformedRouteFallback`, `fallbackRemainsNonAuthoritativeAndRetryable`, `boundedEnvelopeCache`; `PhoneOutcomePresentationTests.testMountedFallbackAcknowledgesOnlyAfterCanonicalUpgrade`, `PhoneOutcomePresentationTests.testMountedFallbackBannerRendersCanonicalUpgrade` |
| [x] | Client is missing before a foreground or response exact read | Envelope-only fallback stays unseen; restoring the client permits canonical read and later render acknowledgement. | `missingClientExactDeliveryRemainsUnseenAndRetryable` (`8db1a43`), executed in the final configured iOS run. |
| [x] | List reads overlap, an owner is cancelled, or a read overlaps acknowledgement | Live requests coalesce or replace the cancelled owner. Old success/error/cleanup cannot win; pre-render snapshots cannot resurrect locally seen rows. | `staleListCannotResurrectRenderedEvent`, `cancelledListOwnerCannotLoseLaterRefresh`, `cancelledListCleanupCannotRetireReplacement`, `joinedListRefreshSurvivesOriginalCancellation` |
| [x] | Read endpoint/key scope changes during list, exact fetch or receipt work | Old presentation, queue and envelopes reset; old-scope pending IDs remain isolated. Late work is rejected and plain refresh re-arms launch. | `scopeChangeRejectsLateListCompletion`, `scopeChangeRejectsLateExactCompletion`, `scopeChangeRejectsLateReceiptCompletion`, `scopeResetRearmsLaunchWithoutRootFlag`; `PhoneNotificationCoordinatorTests.savedConnectionResetsInboxSynchronously` |
| [x] | Old constructed view renders after a scope switch using the same event ID | Captured old identity is rejected; no current-scope receipt is created. | `PhoneOutcomePresentationTests.testConstructedBannerCannotAcknowledgeAnotherScope`, `PhoneOutcomePresentationTests.testConstructedDetailCannotAcknowledgeAnotherScope` |
| [x] | Notification-write key changes after a failed receipt, with the same read scope | Pending IDs remain; the next refresh retries through the new client without another celebration. | `notificationKeyRotationPreservesPendingReceipts` |
| [x] | Old-key receipt remains in flight during same-read-scope notification-key rotation | Its late success cannot retire the new configuration's pending retry or clear its error; current-client retry can later retire it. | `notificationKeyRotationRejectsHeldOldReceiptCompletion` (`8db1a43`), executed in the final configured iOS run. |
| [x] | Work is cancelled before completion or factual render and has no surviving joined intent | No new presentation, receipt or stale error; a newer owner's marker survives old cleanup. | `cancelledWorkCannotPublishOrAcknowledge`, `cancelledRenderCannotAcknowledge`, `cancelledFetchCannotConsumeNewRequest`, `cancelledListCleanupCannotRetireReplacement` |
| [x] | Notifications denied but canonical reads succeed | Permission does not gate list discovery or seen receipts. | `PhoneNotificationCoordinatorTests.deniedPermissionStillDiscoversOutcomes` |
| [x] | More than the existing 20-row page remains | Existing page limit is retained. Acknowledgement refills remaining rows without auto-acknowledging them or looping indefinitely. | `acknowledgementRefillsCappedBacklog`, `largeQueueOpensInbox`; `WorkoutOutcomeClientTests.readsFrozenOutcomesWithReadKey` |
| [x] | First page is locally rendered but its receipts fail | Pending work, truthful remaining count and sync/backlog text remain visible, including when no rows are displayed. | `failedReceiptsDoNotSpinOnFullPage`; `PhoneOutcomePresentationTests.testReceiptFailureAndRemainingBacklogAreVisibleWithNoRows`, `PhoneOutcomePresentationTests.testReceiptFailureRemainsVisibleBesideCanonicalRows` |
| [x] | Ordinary XP / single crossing / several levels and skills / reaching or staying at 99 | Stored titles, bodies, XP totals and transitions render unchanged; no invented level 100 or milestone rule. | `PhoneOutcomePresentationTests.testCanonicalPresentationVariantsRenderStoredFacts`, `PhoneOutcomePresentationTests.testReducedMotionRendersCanonicalFacts` |
| [x] | Next detail opens, Reduce Motion is enabled, or receipt response is delayed | Reveal resets per detail; Reduce Motion shows final facts immediately; receipt latency does not block reveal. | `PhoneOutcomePresentationTests.testNextDetailResetsRevealBeforeItsReceiptCompletes`, `PhoneOutcomePresentationTests.testReducedMotionRendersCanonicalFacts`, `PhoneOutcomePresentationTests.testReceiptNetworkWaitDoesNotBlockReveal` |
| [x] | Current full-game root observes new canonical revisions | Two separately observed arrivals refresh Skills; rediscovery and disabled live refresh do not. Production default calls the existing Skills model. | `PhoneOutcomePresentationTests.testCurrentRootRefreshesSkillsForNewCanonicalRevisionsOnly` |
| [x] | User taps Skip and the stored View levels action, including when Stats is already selected | Skip exposes final facts; the action preserves/opens Stats rather than toggling it closed. Normal navigation toggles retain their behavior. | `IronroadWorkoutOutcomeAcceptanceTests.testRealWorkoutSkipAndStoredLevelActionReachStats`: configured routing red on `d96d94a`, green on `a95fb8c` (38.538 seconds). |

Launch thresholds and page size preserve shipped behavior, not new tuning. Waiting
queues hold identities/canonical payloads in process; the server remains the
durable source of unrendered outcomes. Large launch backlogs stay in the inbox,
rather than becoming an automatic chain of full-screen reveals.

Worked fixture: `phoneOutcomeFixture` in the existing inbox tests carries Chest
`1 → 4`, Triceps `1 → 2`, total level `15 → 19`, and
`374.10689745911264 + 123.45527616150717 = 497.5621736206198` XP to floating-point
precision. Its stored body says `Chest 1 → 4 · Triceps 1 → 2 · +497 XP.` Preserve
that exact stored body, while the existing factual tiles retain their own
validated numeric display. Two IDs made with `phoneEventID(1)` and `(2)` represent
two queue entries, never four skill notifications. This historical fixture's
Energy multiplier is not a request to change W1's new-workout policy.

## Durable seen-write contract

`PhoneOutcomeReceiptPersisting` provides injectable load/save operations for valid
event IDs under one read scope; `PhoneOutcomeReceiptPersistence` is the production
file implementation. Production uses an
atomic, versioned file under Application Support with
`completeFileProtectionUntilFirstUserAuthentication`; filenames use a digest of
the scope, not a credential. The document contains schema version and IDs only.
Absent file means empty. Decode/I/O failure is visible and must not overwrite an
unreadable document as if it were empty. Never expire or silently evict a pending
receipt. Test persistence uses a temporary directory or an in-memory fake.

| Done | Trigger / exact state | Behavior and writes | Failure / identity guard | Passing proof |
|---|---|---|---|---|
| [x] | Canonical banner/detail renders with no `seenAt` and no local render membership | `didRenderCanonical(PhoneRenderedOutcome)` saves pending `(readScope, eventID)` before `POST /outcomes/:eventID/seen`; one in-flight receipt per ID. | Captured scope/version and task guards apply before persistence and receipt handling. No XP allocation occurs. | `renderPersistsBeforeSeenRequest`, `oneForegroundBannerAndDeferredReceipt`, `cancelledRenderCannotAcknowledge`; `WorkoutOutcomeClientTests.notificationMutationsUseNotificationWriteKey` |
| [x] | Client/write key is unavailable or persistence load/save fails | Content remains visible; pending intent and receipt-sync error remain. A later refresh retries without remount. | No POST before durable save, and no credential fallback when the notification key is absent. | `missingClientRemainsRetryable`, `missingClientOrStorageRemainsRetryable`, `receiptErrorsNeverPretendAcknowledged`; `WorkoutOutcomeClientTests.missingAndWrongScopedKeys`; `PhoneOutcomePresentationTests.testReceiptFailureRemainsVisibleBesideCanonicalRows` |
| [x] | Pending ID exists when inbox/process state is reconstructed | Refresh retries the same ID without replaying the celebration. File reconstruction retains IDs and separates read scopes. | One attempt per ID per pass; other scopes are excluded; pending work does not expire. | `receiptRetriesWithoutRemount`, `receiptRetriesWithoutRemountAndAcrossRestart`, `scopeChangeRejectsLateReceiptCompletion`, `failedReceiptsDoNotSpinOnFullPage`; `PhoneOutcomeReceiptPersistenceTests.reconstructionAndIsolation` |
| [x] | POST succeeded but response was lost, or local retirement save failed | Retry state remains and the same idempotent POST is reused; removal requires successful response and durable save. | Local membership suppresses another automatic celebration; failed retirement cannot erase durable intent. | `lostResponseAndRetirementFailureRetryIdempotently` |
| [x] | POST returns 401 / 404 / transport / malformed response | ID remains pending with receipt-sync error; successful list reads do not hide that error. | No retirement on error and no automatic tight retry loop. | `receiptErrorsNeverPretendAcknowledged`, `failedReceiptsDoNotSpinOnFullPage`; `PhoneOutcomePresentationTests.testReceiptFailureAndRemainingBacklogAreVisibleWithNoRows` |
| [x] | Canonical is already seen, content is only an envelope, or event is queued but unrendered | Historical/fallback/waiting content creates no pending ID or POST. Only the later canonical render can acknowledge an upgraded fallback. | Fetched rows and queued entries do not acknowledge themselves. | `explicitAlreadySeenTap`, `oneForegroundBannerAndDeferredReceipt`, `twoArrivalsQueueWithoutOverwriting`; `PhoneOutcomePresentationTests.testMountedFallbackAcknowledgesOnlyAfterCanonicalUpgrade`, `PhoneOutcomePresentationTests.testMountedFallbackBannerRendersCanonicalUpgrade` |
| [x] | File is absent, valid, corrupt, future-version, invalid-ID or duplicate-ID | Absent means empty; valid replacement/reconstruction works. Unreadable bytes are preserved and sync failure remains visible. | Versioned atomic production writes contain only IDs/schema; load/save failure never treats unreadable data as a fresh empty document. | `PhoneOutcomeReceiptPersistenceTests.reconstructionAndIsolation`, `PhoneOutcomeReceiptPersistenceTests.unreadableDocumentCannotBeOverwritten`, `missingClientOrStorageRemainsRetryable` |

For the current process, keep rendered/acknowledged membership separate from
request-in-flight IDs. On refresh, successfully persisted pending IDs suppress
automatic presentation even when the server still lists them unseen. After a
successful acknowledgement, reconcile list counts once; a late stale snapshot
must not decrement/re-add them twice. Multiple current-scope pending IDs may be
retried in one pass as separate idempotent requests; IDs from other scopes are
never included. Authorization, APNs registration and preferences keep their
existing credential boundaries and behavior.

## Mini tasks and commit points

### Task 1 — connection identity and late-response guards

- [x] Added continuation-controlled list/exact/receipt fakes and the scope,
  cancellation and key-retry proofs listed in the matrices. The stale-list and
  cancelled-exact regressions failed first; counts are in the handoff.
- [x] Implemented dynamic identity plus inbox-owned list/exact tasks and token
  guards. Later live callers retain intent across cancellation; old cleanup
  cannot retire a replacement. List ownership follow-up is `5d788b6`.
- [x] Wired saved-configuration observation through the production
  `PhoneNotificationCoordinator.configure(settings:)` path. The double-configure
  regression exercises synchronous reset; it uses isolated Defaults and restores
  the exact pre-test Keychain account.
- [x] Committed the initial guard checkpoint (`9816a53`) and later interaction
  fixes with failing-first/passing evidence; all 42 inbox tests passed after the
  list ownership follow-up.

### Task 2 — persist and retry rendered receipts

- [x] Added file reconstruction/scope/schema and unreadable-file tests, plus
  durable-before-POST, missing-client/storage, lost-response, retirement, error
  and restart/retry proofs. Missing-client and failed-receipt regressions failed
  before implementation.
- [x] Implemented `PhoneOutcomeReceiptPersisting` and the atomic file store;
  production `PhoneNotificationCoordinator.shared` injects it explicitly.
- [x] Render callbacks persist intent before POST. Requested refreshes retry
  without remount, separate read errors from receipt errors, and preserve scope
  boundaries and pending IDs across restart/key repair.
- [x] Committed receipt and queue implementation (`e958b87`) with passing focused
  gates; the later full iOS run also executed those tests.
- [x] Executed the held same-read-scope key-rotation regression
  `notificationKeyRotationRejectsHeldOldReceiptCompletion` (`8db1a43`) in the
  final configured iOS run; it passed.

### Task 3 — one canonical presentation queue

- [x] Added the push/poll, arrival, launch-retry, stale-list, fallback and backlog
  proofs. Overwritten banners and non-retrying receipt/foreground paths failed
  first; subsequent review intersections have their own red/green logs.
- [x] Unified canonical acceptance, event deduplication and revision changes.
  Active presentation stays stable; waiting entries sort on drain, including
  canonical recovery that changes an envelope's timestamp.
- [x] Preserved launch thresholds, deferred launch intent and capped refill.
  Counts project only known locally rendered membership out of the server page;
  failed first-page receipts expose remaining backlog without a fetch loop.
- [x] Verified one revision for one canonical event, two for two, none for
  envelopes/errors/receipts/rediscovery. The current root consumes the revision.
- [x] Committed passing queue checkpoints (`e958b87`, `543d940`, `1dfb566`) and
  cancellation ownership follow-up (`5d788b6`).
- [x] Executed the missing-client foreground/response exact-delivery regression
  `missingClientExactDeliveryRemainsUnseenAndRetryable` (`8db1a43`) in the final
  configured iOS run; it passed.

### Task 4 — factual render, current-root Stats refresh

- [x] Added 11 hosted SwiftUI tests of real banner/detail/inbox/root views.
  Screenshots and recognized rendered text cover canonical titles/body/numbers,
  ordinary/single/multiple/capped outcomes, constructed stale identities,
  in-place fallback upgrades, and receipt errors with empty or nonempty rows.
- [x] Captured `PhoneRenderedOutcome` identity at view construction and removed
  the raw-payload overload. Render tasks distinguish fallback/canonical state,
  check cancellation after yielding, and leave queued/envelope-only content
  unacknowledged.
- [x] Reset reveal identity/phase per detail and separated animation from receipt
  network latency. Hosted tests prove reset, immediate Reduce Motion facts and
  reveal completion while a receipt response remains held.
- [x] Wired and hosted-tested the current `PhoneRootScreen` revision observer,
  with normal default `await viewModel.refresh()`. Two observed revisions invoke
  it twice, rediscovery invokes none, and disabled live refresh invokes none.
  Settings/Energy storage are isolated from account and HealthKit services.
- [x] Committed the factual view/root changes (`1dfb566`). The final integrated
  iOS run passed 157 Swift tests, 11 hosted tests and 18 UI cases, including the
  configured outcome interaction; two unrelated fight cases were skipped.
- [x] Proved real Skip and stored-action reachability with the same configured
  acceptance test before and after the routing fix: red on `d96d94a`, green in
  38.538 seconds on `a95fb8c`. The integrator's small `routeStoredAction` guard
  preserves/opens its destination if already selected; ordinary navigation
  buttons still toggle as designed. Independent source review found no blocker.
  This closes the existing action destination cell without a navigation refactor.
  Physical VoiceOver traversal is explicitly deferred to W8 below; failed hosted
  accessibility/toolbar probes are not counted as proof.

### Task 5 — integration, runbook and evidence

- [x] Integrator regenerated the project after W2's new source and test files
  were added, including the configured UI acceptance test. The final
  `scripts/regenerate-project.sh --check` exited 0; no manual project edits.
- [x] **RUNBOOK DELTA:** applied to `docs/operations/push-notifications.md` in `49b1ace`:
  foreground/resume/inbox refresh can discover missed pushes; canonical content
  rendered while offline retains scoped seen retries through restart; notification
  key repair retries receipts; server/read-key switching isolates pending work;
  first-page blockage from failed receipts reports sync failure. W2 adds no timer,
  deployment step, key or entitlement. The integrator owns the PR completion
  summary and configured QA rerun instructions; this repository has no configured
  separate runbook PR.
- [x] Required final package, signed iOS/Watch tests, iOS Release/Watch builds
  and project reproducibility gates passed. Counts, logs and result bundles are
  recorded in `HANDOFF NOTES`. No zero-test filter is counted as evidence.
- [x] Check each matrix row against implementation and its actual passing test.
  Review production defaults, not only injected fakes. Confirm the new revision
  has a current root caller and production receipt persistence is durable.
- [x] Released the dedicated W2 roadmap node to `branch` after required gates
  passed. Graph and generated pages accompany this evidence; the integrator
  publishes them under `AGENTS.md`. The Claude Artifact tool is unavailable in
  this session; the roadmap's Pages mirror remains the available publication.

## Gate commands

Run from this implementation checkout with the dedicated phone/Watch destinations
below. Coordinate with the integrator before using either simulator or derived
data directory. Normally signed Simulator tests are required;
`CODE_SIGNING_ALLOWED=NO` is only for the compile gates.

Focused TDD gate (all four suites are registered; zero matched tests are not
evidence). The integrator owns platform/QA runs during concurrent development:

```sh
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
  -destination 'platform=iOS Simulator,id=9C448242-A4D0-4C57-BF38-EC74FB857CB0' \
  -derivedDataPath /tmp/ironroad-w2-derived-data \
  -parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1 \
  -jobs 2 \
  -only-testing:IronroadTests/PhoneOutcomeInboxTests \
  -only-testing:IronroadTests/PhoneNotificationCoordinatorTests \
  -only-testing:IronroadTests/PhoneOutcomeReceiptPersistenceTests \
  -only-testing:IronroadTests/PhoneOutcomePresentationTests test
```

Final gates:

```sh
./scripts/test.sh
scripts/regenerate-project.sh
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
  -configuration Release -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /tmp/ironroad-w2-watch-derived-data -jobs 2 \
  CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
  -destination 'generic/platform=watchOS Simulator' \
  -derivedDataPath /tmp/ironroad-w2-watch-derived-data -jobs 2 \
  CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
  -destination 'platform=iOS Simulator,id=9C448242-A4D0-4C57-BF38-EC74FB857CB0' \
  -derivedDataPath /tmp/ironroad-w2-derived-data -jobs 2 \
  -parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1 test
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
  -destination 'platform=watchOS Simulator,id=E385D653-4B76-40F6-9B32-D8F33E027828' \
  -derivedDataPath /tmp/ironroad-w2-watch-derived-data -jobs 2 \
  -parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1 test
scripts/regenerate-project.sh --check
```

Record ordinary full-suite exclusions/skips honestly: the existing
`IronroadFightAcceptanceTests` needs separate configured QA inputs and is not W2's
outcome proof; its two cases were skipped. W2's
`IronroadWorkoutOutcomeAcceptanceTests` executed with disposable QA inputs in the
final run and passed. For a rerun, follow the configured acceptance instructions in
`docs/operations/push-notifications.md`; an unconfigured skip does not prove the
action cell. All new W2 tests executed in the final run.
The final configured iOS run used the full scheme command above with all seven
runner environment values from the runbook; it did not use an `-only-testing`
filter. The two generic compile commands shared their dedicated build directory
sequentially, after the signed Watch test had finished.
No new Python/art test requirement is added by this phone-only change; existing
required repository gates still apply.

**W8 OPERATOR TODO:** complete physical-phone checks under the
[W8 slice punch card](2026-09-08-workout-only-punch-cards.md), which also owns the
live-loop proof.

- [ ] Traverse canonical totals, level transitions and stored actions with
  physical-device VoiceOver, then activate the stored action. No physical
  VoiceOver traversal has been performed or passed. Hosted UIKit did not expose
  a supported traversal target; the configured UI test proves reachable Skip and
  View levels controls, not VoiceOver behavior.

**W9 OPERATOR TODO:** complete physical APNs delivery proof under the
[W9 slice punch card](2026-09-08-workout-only-punch-cards.md).

- [ ] Prove signed physical-phone/APNs delivery with the operator's configured
  device and service.

W2's code, current-root integration and required Simulator/QA evidence are
complete. This work does not claim live APNs delivery, a deployed server or the
finished workout mini-app. Its branch evidence is released; the roadmap records
the later content-verified merge state.
If implementation narrows any acceptance cell, update this plan, tests, completion
claim and runbook delta together before review.

## HANDOFF NOTES

- **Implementation status:** W2 Tasks 1–4 and the required integration gates are
  complete on integrated source `a95fb8c`. Every W2 state/write matrix row has
  passing evidence, including the configured action test. The roadmap node is
  released to `branch`; physical VoiceOver/live-loop proof is W8
  operator work and physical APNs delivery is W9, with no live-device or
  deployment claim.
- **Implementation branch / base SHA / PR:** `codex/workout-inbox-recovery`,
  base `031d3cb`; archive PR #54 merged as `93fa92b`. Implementation PR #56;
  no unmerged prerequisites.
- **Roadmap node / claim / release:** `nt-inbox-recovery`, claimed in `74680a1`;
  released to `branch` after the final configured gate and independent review.
- **Task checkpoints / commits:** Task 1 connection identity/request guards landed
  first (`9816a53`). Task 2/3 receipt persistence and canonical queue core now
  pass their signed matrix tests (`e958b87`). Independent review reproduced and
  fixed three queue intersections (`543d940`): cancelled foreground owner with a later tap,
  deferred launch evaluation behind a push, and canonical recovery of a queued
  fallback. Task 4 captures render identity, resets reveal independently of
  receipt network latency, displays sync/backlog truth and wires the current
  root to Skills refresh (`1dfb566`). Queue consumption also re-sorts canonical
  recovery; list cancellation ownership landed in `5d788b6`. Direct missing-client
  and held-receipt key-rotation variants were added in `8db1a43`. The same real
  configured action test exposed the already-open Stats routing failure on
  `d96d94a`; the app-only `routeStoredAction` guard in `a95fb8c` passed that test
  and independent source review.
- **Final configured iOS gate:**
  `/tmp/ironroad-w2-ios-final-configured-tests.log`, exit 0, **157 Swift tests in
  21 suites + 11 hosted XCTest tests + 18 UI cases passed**. The 18 UI passes are
  17 existing smoke cases and
  `IronroadWorkoutOutcomeAcceptanceTests.testRealWorkoutSkipAndStoredLevelActionReachStats`
  (**38.538 seconds**). Two unrelated configured fight cases were skipped, so the
  UI runner reports 20 executed, two skipped, zero failures. Both
  `missingClientExactDeliveryRemainsUnseenAndRetryable` and
  `notificationKeyRotationRejectsHeldOldReceiptCompletion` explicitly passed.
  Result bundle:
  `/tmp/ironroad-w2-derived-data/Logs/Test/Test-Ironroad-2026.09.09_01-22-07-+0100.xcresult`.
  Evidence was checked using filtered test-status lines; configured UI logs can
  contain ephemeral setup credentials and must not be copied into PRs or docs.
- **Final platform/reproducibility gates:** package gate
  `/tmp/ironroad-w2-full-suite.log`, **1,838 tests in 207 suites passed**, exit 0.
  Signed Watch gate `/tmp/ironroad-w2-watch-tests.log`, **12 tests in two suites
  passed**, exit 0; bundle
  `/tmp/ironroad-w2-watch-derived-data/Logs/Test/Test-IronroadWatch-2026.09.09_00-52-10-+0100.xcresult`.
  These package/Watch runs preceded the final iOS-only routing guard; their
  relevant source is unchanged. Final iOS Release and generic Watch compile gates
  both exited 0 with `BUILD SUCCEEDED`, recorded in
  `/tmp/ironroad-w2-ios-release-build.log` and `/tmp/ironroad-w2-watch-build.log`.
  The final `scripts/regenerate-project.sh --check` exited 0 in
  `/tmp/ironroad-w2-project-final-check.log`; the integrator also confirmed
  `git diff --check` exited 0.
- **Final configured visual evidence:** the integrator inspected
  `/tmp/ironroad-w2-qa/final-attachments/C3284F03-BD0A-41DD-ADFE-F586DD67D3C1.png`
  (canonical rows, level transitions and on-screen View levels) and
  `/tmp/ironroad-w2-qa/final-attachments/23E0ECC6-B2BE-4CC4-ACA9-70741E26AA7B.png`
  (the actual open Stats panel, total level 96 matching all visible levels).
  This supplements the passing real-control acceptance test; it does not claim
  physical VoiceOver traversal.
- **Failing-first evidence:** `/tmp/ironroad-w2-task1-red.log`: 12 tests executed,
  new stale-list and cancelled-exact-fetch regressions failed (4 assertions);
  10 existing tests passed. Exit 65.
  `/tmp/ironroad-w2-task23-red.log`: 18 tests executed; five new receipt/queue
  regressions failed (8 assertions), exit 65.
  `/tmp/ironroad-w2-intersections-red.log`: 36 inbox tests executed; all three
  reviewer interaction regressions failed (4 assertions), exit 65.
  `/tmp/ironroad-w2-render-red.log`: seven hosted XCTest tests ran; six
  regressions failed 11 assertions, while the reduced-motion canonical numeric
  render passed. `/tmp/ironroad-w2-reorder-red.log`: corrected live-envelope
  clock, 38 inbox tests ran and the three-entry canonical reorder failed one
  assertion. Both exited 65. The earlier expired-envelope version is not
  ordering evidence.
  `/tmp/ironroad-w2-real-outcome-ui-routing-red.log`: the configured workout
  test failed at the actual Stats overlay assertion on `d96d94a`; unchanged test
  code passed after the app-only routing guard in `a95fb8c`.
- **Earlier passing TDD evidence / counts / result bundles / rendered screenshots:**
  `/tmp/ironroad-w2-task1-green.log`: 21 tests in 2 suites passed, exit 0; includes
  saved connection invalidation through `configure(settings:)` and dynamic
  identity/cancelled retry tests. `/tmp/ironroad-w2-task23-green.log`: 28 tests
  passed. Expanded `/tmp/ironroad-w2-matrix.log`: 43 tests in 3 suites passed,
  exit 0, covering durable-before-POST, restart, storage/load/retirement failure,
  lost response, late receipt completion, launch retry/scope reset, push+poll,
  response coalescing and capped backlog.
  `/tmp/ironroad-w2-intersections-green.log`: 47 tests in 3 suites passed,
  exit 0, including the three review regressions plus a response joined before
  its original caller is cancelled. Result bundle:
  `/tmp/ironroad-w2-derived-data/Logs/Test/Test-Ironroad-2026.09.09_00-16-18-+0100.xcresult`.
  The earlier individual-method filter matched zero tests and is not evidence.
  `/tmp/ironroad-w2-render-green.log`: seven hosted XCTest tests plus
  48 Swift tests in three suites passed, exit 0. Hosted proof includes stale
  constructed banner, same-ID mounted fallback upgrade, network-independent
  reveal, second-detail reset, truthful empty-page backlog, numeric facts and
  current-root callback discovery/repeat/disabled cases. Result bundle:
  `/tmp/ironroad-w2-derived-data/Logs/Test/Test-Ironroad-2026.09.09_00-30-56-+0100.xcresult`.
  Attachments exported to `/tmp/ironroad-w2-render-attachments/manifest.json`;
  integrator visually inspected the multi-skill and blocked-backlog images.
  Earlier focused `/tmp/ironroad-w2-focused-final.log`: **11 hosted XCTest +
  50 Swift tests in 3 suites (61 total), all passed**, exit 0. Bundle:
  `/tmp/ironroad-w2-derived-data/Logs/Test/Test-Ironroad-2026.09.09_00-40-22-+0100.xcresult`.
  Export manifest: `/tmp/ironroad-w2-focused-final-attachments/manifest.json`;
  includes ordinary XP, single crossing, level 99 crossing/capped XP, two
  constructed stale view identities, banner/detail same-ID fallback recovery,
  and receipt-sync text beside canonical rows as well as an empty blocked page.
  Unsupported accessibility/toolbar activation probes failed to obtain a
  target and are not shipped or counted as proof. The tiny punctuation-only OCR
  mismatch on a row title was corrected without changing production copy.
  After the precise test-profile restoration fix,
  `/tmp/ironroad-w2-coordinator-isolation.log`: all 9 coordinator tests passed,
  exit 0; bundle
  `/tmp/ironroad-w2-derived-data/Logs/Test/Test-Ironroad-2026.09.09_00-42-19-+0100.xcresult`.
- **Runbook delta applied:** integrator applied the W2 section to
  `docs/operations/push-notifications.md` in `49b1ace`; the implementation
  matches its durable/scoped retry, unreadable-file preservation and full-page
  backlog wording. Configured real Skip/View levels validation now passed;
  physical VoiceOver remains W8 operator work. The integrator owns the configured
  acceptance rerun instructions and completion summary.
- **Focused execution:** dedicated `Ironroad W2 Outcomes` Simulator
  `9C448242-A4D0-4C57-BF38-EC74FB857CB0` (iOS 26.5), derived data
  `/tmp/ironroad-w2-derived-data`; signed tests, jobs 2, parallel testing off.
- **Integration ownership:** parent/integrator alone regenerates shared project
  and publishes roadmap changes during concurrent development.
- **Follow-on seam:** W3 uses `refresh(evaluateLaunchRule:)` and
  `canonicalRevision`; it owns the 15-second active refresh loop, Stats/history
  coordination, offline cache presentation and lightweight root.
- **Test seams:** detail has a default-nil Reduce Motion override because this
  SDK exposes the SwiftUI system environment key read-only. Production uses the
  system setting. Root has an injected async callback whose production default
  invokes the existing `SkillGridViewModel.refresh()`. Render callbacks carry
  `PhoneRenderedOutcome`; no raw-payload production overload remains. Both view
  task identities distinguish fallback from canonical content for the same ID.
  Hosted settings are
  unconfigured; Energy storage uses a temporary root. The configuration-save
  regression uses a unique Defaults suite and restores the exact pre-test
  Keychain account (data/accessibility), deleting only that account when it did
  not exist before. Restoration is asserted without logging credential data.
- **Known limitation:** if the device cannot persist render intent, the server
  keeps the outcome unseen; a later process may show it again. This is reported
  as a receipt-sync/storage failure, never represented as a successful receipt.
- **Remaining work:** W8 retains physical VoiceOver traversal/action and
  live-loop proof; W9 owns physical APNs delivery. There are no uncovered W2
  Simulator state/write or configured action cells; those later operator checks
  are not marked passed. The coordinator verifies merged file contents before
  advancing the roadmap beyond this passing branch evidence.
- **List ownership review follow-up (after W1/master merge `3c58689`):** the
  original refresh caller could be cancelled while a later requested refresh
  waited behind it. Refresh now owns a task and token using the same atomic
  joined-request cancellation boundary as exact fetches. A later live request
  joins and preserves its intent, or replaces an already-cancelled owner; stale
  success, error and cleanup cannot publish over or retire the replacement.
  Scope invalidation cancels joined work too. Red:
  `/tmp/ironroad-w2-list-ownership-red.log`, 42 inbox tests executed; the three
  new regressions failed 16 assertions, exit 65. Green:
  `/tmp/ironroad-w2-list-ownership-green.log`, all 42 inbox tests passed, exit 0.
  Bundle:
  `/tmp/ironroad-w2-derived-data/Logs/Test/Test-Ironroad-2026.09.09_00-49-29-+0100.xcresult`.
  Concrete proofs: `cancelledListOwnerCannotLoseLaterRefresh` (late old success
  and error), `cancelledListCleanupCannotRetireReplacement` (new read remains
  loading), and `joinedListRefreshSurvivesOriginalCancellation` (join before
  cancellation). Source review found no blocker in this delta; the final configured
  iOS gate above also passed these regressions.
- **Earlier full iOS supporting evidence:**
  `/tmp/ironroad-w2-ios-full-tests.log` passed with **155 Swift tests in 21 suites,
  11 hosted XCTest tests**, and 19 UI tests of which two configured fight tests
  were skipped (17 UI cases passed). Result bundle:
  `/tmp/ironroad-w2-derived-data/Logs/Test/Test-Ironroad-2026.09.09_00-51-50-+0100.xcresult`.
  This run predates the two `8db1a43` variants and the configured action-routing
  fix. It is supporting evidence, not completion of the final all-platform gate.
- **Doc audit / direct-test additions:** every checked matrix row names concrete
  passing methods. The two direct variants were added test-only in `8db1a43` and
  were subsequently executed by the integrator's final configured iOS run; both
  cells are now checked. Shared-client proofs for request keys, missing write key
  and page limit also passed. This final documentation audit ran no build or
  Simulator; it checked filtered gate-status evidence and preserved the
  integrator's exclusive ownership of roadmap release and merge.
