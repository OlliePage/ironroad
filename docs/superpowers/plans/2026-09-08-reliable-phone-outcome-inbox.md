# [Size M] Reliable phone workout outcomes — W2 work order

> **For agentic workers:** implement this plan task by task with failing behavioural
> tests, then the smallest production change that passes them. Tick a checkbox only
> after its named evidence exists. Keep implementation, tests and this checklist in
> the same PR. Read `HANDOVER.md` and `docs/lessons-learned.md` first.

**Date:** 2026-09-08. **State:** W2 scoped implementation ready for integration; final gates pending.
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
| Integrator | Regenerate `Ironroad.xcodeproj` once after file additions; update `docs/operations/push-notifications.md` with the runbook delta below; this work order and roadmap evidence | Reproducible project, full gates, completed handoff |

Do not edit `IronroadApp`, Stats/history models, Settings, shared clients or Watch
code. Do not introduce periodic polling, an alternate root, new copy, scoring,
loot, HealthKit work or a live-deployment claim here. W3 owns those phone lifecycle
changes and consumes the working inbox interface delivered here.

Current defects, verified in code: `refresh` has no request/configuration guard;
foreground failures stay in `foregroundEventIDs`; a second event overwrites the
only banner; receipt IDs are inserted before the client guard; a failed receipt
retries only after another render callback; stale list reads can resurrect seen
rows; and the reveal phase is not reset when its event changes.

## Binding interfaces and production call sites

- Preserve `refresh(evaluateLaunchRule: Bool = false)`, `handle`,
  `didRenderCanonical`, `open`, `openOldest`, `openInbox`, `selectBanner` and
  `dismissBanner` as the current operations. The view-only render argument may
  become a typed value containing the payload and an opaque captured presentation
  identity; adapt its existing callers in this PR. Add only the connection,
  persistence and presentation state needed below.
- Publish read-only `canonicalRevision: Int`. It advances once per first accepted
  canonical event ID in the current read scope, whether obtained from list or
  exact-event fetch. Repeated reads, receipts and envelopes do not advance it.
  Scope changes invalidate its event-ID set; no payload from the old identity may
  advance the revision after that change.
- `PhoneNotificationCoordinator.configure(settings:)` supplies the inbox with a
  dynamic identity provider as well as its existing client provider. The identity
  is `(readScope, configurationVersion)`: derive `readScope` with the existing
  `RecoveryEnergyScopeIdentity.make(baseURL:readKey:)`. Never store raw keys.
  Production observes saved `settings.configurationVersion` changes and resets
  visible inbox state synchronously; asynchronous methods also validate the
  provider before publishing or starting the next request.
- `PhoneNotificationCoordinator.shared` explicitly supplies disk receipt
  persistence. Default/injected test inboxes use isolated in-memory persistence.
  The real app must not accidentally use the test store.
- `PhoneRootScreen` observes `outcomeInbox.canonicalRevision`, checks
  `runsLiveRefreshes`, then invokes `viewModel.refresh()` through its normal
  production default. This caller lands in W2. Preserve its existing launch and
  resume outcome refreshes, banners, inbox sheet and full-screen detail.
- `PhoneOutcomeBanner` and `PhoneWorkoutOutcomeScreen` call
  `didRenderCanonical` only after canonical content is in the view hierarchy and
  the render task is still current. Capture the scope/configuration identity with
  the accepted presentation and carry it back on render; reading the inbox's new
  current identity inside an old view callback is insufficient. Test two scopes
  that return the same event ID. Inbox rows, fetched payloads, envelopes and content
  queued behind another presentation never acknowledge themselves.
- Full-screen and inbox dismissal must allow the next queued banner to appear.
  Keep this transition inside inbox-owned presentation setters/methods and the
  outcome views; do not expand the root exception into a navigation refactor.
- Keep receipt-sync failure separate from read failure: a successful list read
  cannot erase a pending receipt/storage error. The inbox screen displays the
  receipt-sync status even when its canonical rows are nonempty.

The sole source for XP, levels, title/body, icon and destination is the validated
`WorkoutOutcomePayload` returned by `WorkoutOutcomeClient`. Its existing list and
exact-event validators enforce ordering, IDs and payload shape. No alert envelope
may be converted into canonical facts. The visible count is an inbox projection
of the latest authoritative list with locally rendered IDs removed only when
their membership in that list is known; do not subtract an unconfirmed pending
ID from the server's total a second time.

## Presentation and concurrency contract

Rows below map acceptance to the concrete implementation tests. The final
Skip/VoiceOver/manual-action row is explicitly unverified by the hosted harness.

| Done | Input / live state | Required observable result | Proof test |
|---|---|---|---|
| [x] | First successful list: 0 / 1 / 2–3 / 4+ unseen | None / open sole detail / waiting callout / open inbox. A failed initial read does not consume launch evaluation; evaluate after its successful retry. | `launchRulesSurviveInitialFailure` |
| [x] | After launch, a new canonical event from list refresh; no presentation active | One banner, same stored content as exact-event delivery; revision advances once. This is existing foreground refresh discovery, not a new timer. | `refreshDiscoversForegroundOutcome` |
| [x] | Two events arrive while the first banner is visible | Keep the first visible. Sort waiting canonical events by `(finalizedAt, id)` ascending; dismissing the first exposes the second. Neither queued content nor a list row is marked seen. | `twoArrivalsQueueWithoutOverwriting` |
| [x] | Push and poll discover the same event in either completion order | One logical queue entry and one revision change. A failed request does not permanently suppress a later successful request. | `pushAndPollShareEventIdentity` |
| [x] | Repeated foreground delivery while exact fetch is in flight | Coalesce event fetch/presentation work. A concurrent explicit notification response retains its intent to open detail after the fetch. | `responseIntentSurvivesInFlightForegroundFetch` |
| [x] | Detail or inbox is open when a different event arrives | Queue automatic banners; retain the current presentation. Explicit user selection may open another exact detail. Closing the presentation resumes the banner queue. | `arrivalsWaitBehindDetailAndInbox` |
| [x] | Explicit response for an already-seen canonical event | Open the requested historical result; no new automatic celebration and no receipt write. | `explicitAlreadySeenTap` |
| [x] | Exact fetch fails: missing client / transport / 404; malformed route | Existing bounded envelope fallback / unavailable detail / inbox route, respectively. No fabricated facts or seen write. A later retry can replace fallback with canonical content for the same event. | `fallbackRemainsNonAuthoritativeAndRetryable` |
| [x] | Two list reads overlap, or read overlaps receipt acknowledgement | Serialize/coalesce list passes; the later request owns loading/error state. A snapshot predating a local render/receipt cannot put that event back in the unseen UI. | `staleListCannotResurrectRenderedEvent` |
| [x] | Read endpoint or read key changes during list / exact fetch / seen retry | Invalidate old UI, queue, envelope/dedupe state and launch state. Retain the old scope's disk receipt IDs, but send none through the new scope. Late success, error and cleanup are discarded. | `scopeChangeRejectsLateListCompletion`, `scopeChangeRejectsLateExactCompletion`, `scopeChangeRejectsLateReceiptCompletion`; coordinator `savedConnectionResetsInboxSynchronously` |
| [x] | Old view reports render after scope switch; new scope uses the same event ID | Reject the captured old presentation identity; no current-scope receipt is created. | `testConstructedBannerCannotAcknowledgeAnotherScope`, `testConstructedDetailCannotAcknowledgeAnotherScope` |
| [x] | Notification-write key changes, same endpoint/read key | Keep pending receipt IDs, invalidate requests using the old configuration version, retry once through the new client on the next refresh. | `notificationKeyRotationPreservesPendingReceipts` |
| [x] | Async task cancelled before completion or before factual render callback | No new presentation, seen write or stale error. Removing an old in-flight marker cannot remove a newer request's marker. | `cancelledWorkCannotPublishOrAcknowledge`, `cancelledRenderCannotAcknowledge`, `cancelledFetchCannotConsumeNewRequest` |
| [x] | Notifications denied; canonical list read succeeds | Same launch/queue behavior. OS permission never gates reads or seen receipts. | `deniedPermissionStillDiscoversOutcomes` |
| [x] | Server has more than the existing 20-row page | Keep the existing API's page limit. After successful acknowledgements, request a coalesced refill when more rows remain. No automatic render/ack of the backlog and no recursive unbounded fetch loop. | `acknowledgementRefillsCappedBacklog` |
| [x] | All first-page rows locally rendered but receipt writes are failing | Preserve pending retries and truthful server-backlog/error status. Do not spin or claim the unavailable later page is empty. | `failedReceiptsDoNotSpinOnFullPage` |
| [x] | Ordinary XP / one skill crossing / several levels and skills / level 99 | Render the server's stored category, totals and transitions unchanged. No new milestone rules or locally authored congratulations. | `testCanonicalPresentationVariantsRenderStoredFacts`, `testReducedMotionRendersCanonicalFacts` |
| [x] | Open second detail; Reduce Motion | Reset reveal phase per event; Reduce Motion shows final phase immediately. | `testNextDetailResetsRevealBeforeItsReceiptCompletes`, `testReducedMotionRendersCanonicalFacts` |
| Manual proof pending | Skip, VoiceOver and stored-action touch | Skip still sets the final phase directly; existing accessibility grouping, labels and stored action are preserved. Hosted UIKit exposes neither SwiftUI's accessibility tree nor a tappable toolbar UIControl; no Skip/action tap or VoiceOver traversal proof is claimed. Existing UI smoke has no canonical outcome fixture. | Operator/QA on a configured phone; no new fixture route or package |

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

Introduce an injectable `PhoneOutcomeReceiptPersistence` boundary with load/save
operations for a set of valid event IDs under one read scope. Production uses an
atomic, versioned file under Application Support with
`completeFileProtectionUntilFirstUserAuthentication`; filenames use a digest of
the scope, not a credential. The document contains schema version and IDs only.
Absent file means empty. Decode/I/O failure is visible and must not overwrite an
unreadable document as if it were empty. Never expire or silently evict a pending
receipt. Test persistence uses a temporary directory or an in-memory fake.

| Trigger / exact state | Visible behavior and model action | Writes and stable keys | Guard / partial failure / batchability | Proof |
|---|---|---|---|---|
| Canonical banner/detail actually renders; `seenAt == nil`; ID not locally rendered | Show its stored result; `didRenderCanonical(id)` records render intent | Save pending ID under `(readScope, eventID)`, then `POST /outcomes/:eventID/seen` using notification-write key; server idempotency is user + event ID | Validate current scope/version and task before both stages. No XP allocation applies. At most one in-flight receipt per scope/ID. | `renderPersistsBeforeSeenRequest` |
| Render occurs with no client/key or disk save fails | Keep content visible; show receipt-sync error in the inbox; retain in-process intent | No POST before durable save succeeds; next refresh retries persistence/client acquisition | Missing client cannot poison a sent-ID set. Storage failure leaves server unseen and therefore recoverable; after a crash a repeat reveal is possible only when render intent could not be persisted. | `missingClientOrStorageRemainsRetryable` |
| Persisted pending ID; refresh/reconnect, with no mounted banner | Retry acknowledgement without replaying the celebration | Same idempotent POST, never a new event ID | One attempt per pending ID per refresh pass, no tight retry loop. Serialize per-ID; process IDs in stable order. Failures retain them across app restart. | `receiptRetriesWithoutRemountAndAcrossRestart` |
| POST succeeds, response is lost / local retirement save fails | Keep retry state; suppress repeated automatic celebration locally | Reuse same POST; remove pending ID only after successful response and durable save | Server idempotency handles response loss. A failed retirement save keeps the durable pending ID; no duplicate XP or second event is possible. | `lostResponseAndRetirementFailureRetryIdempotently` |
| POST returns 401 / 404 / transport / malformed response | Retain retry state and an honest sync error | No retirement on an error | A 404 is not a successful acknowledgement. Retry on a future requested pass; no background worker or infinite retry in this card. | `receiptErrorsNeverPretendAcknowledged` |
| Canonical payload already has `seenAt`; envelope; queued but unrendered event | Historical detail / fallback / waiting queue remains visible as appropriate | No local receipt insert and no POST | Rendering an envelope cannot satisfy canonical-render guards. | `oneForegroundBannerAndDeferredReceipt`, `explicitAlreadySeenTap`, `twoArrivalsQueueWithoutOverwriting`, `testMountedFallbackAcknowledgesOnlyAfterCanonicalUpgrade` |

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

- [x] Add continuation-controlled API fakes to the existing inbox tests. Write
  the scope-change, cancellation and notification-key-rotation tests from the
  matrix; demonstrate old list/fetch results currently leak or suppress retry.
- [x] Add the dynamic identity seam and main-actor request ownership. Snapshot
  scope/version before an await and validate on success, error and cleanup.
  Coalesce list passes and per-event fetches without losing an explicit tap.
- [x] Wire saved-configuration observation in
  `PhoneNotificationCoordinator.configure(settings:)`; cover that actual method
  in `PhoneNotificationCoordinatorTests`, including reconfiguration replacing
  rather than stacking subscriptions. Preserve the injectable configure overload.
- [x] Run the focused gate below; record actual failing/passing test counts.
  Commit identity/guard changes with tests and this task's checked boxes.

### Task 2 — persist and retry rendered receipts

- [x] Write persistence tests for absent/valid/corrupt files, two isolated scopes,
  atomic replacement and injected save failure; write all six seen-write matrix
  tests. The existing missing-client guard and failed-receipt path must fail.
- [x] Implement the receipt persistence boundary and inject the disk store at
  `PhoneNotificationCoordinator.shared`. Keep default test instances isolated.
- [x] Make render callbacks durably enqueue before POST. Refresh retries pending
  receipts without remount, reloads them after restart, and preserves them on key
  rotation/response loss. Tests assert request IDs, credential scope, disk state
  and no second automatic presentation, not private-set implementation details.
- [x] Run the focused gate and commit receipt persistence/retry with tests.

### Task 3 — one canonical presentation queue

- [x] Write push/poll completion-order, two-arrival, fallback-retry, launch-retry,
  stale-list and backlog tests from the matrix; demonstrate the old overwritten
  banner and non-retrying foreground failure.
- [x] Route successful list/exact fetches through one acceptance path. Keep the
  active presentation stable, deduplicate by ID, advance waiting banners on
  dismissal and preserve the existing launch thresholds. Separate successful
  acceptance from in-flight/failed fetch markers.
- [x] Retry/refill the existing capped list after receipts without acknowledging
  unrendered rows. Preserve page-derived counts under raced reads and receipts.
- [x] Publish `canonicalRevision` in this acceptance path. Verify one increment
  for one ID, two for two IDs, none for envelope/error/receipt/repeated reads.
- [x] Run the focused gate and commit queue/discovery changes with tests.

### Task 4 — factual render, current-root Stats refresh

- [x] Add hosted SwiftUI presentation tests with fake canonical API/persistence,
  exercising the real banner and detail views. Check rendered title, body,
  visible totals/actions, first/second presentation, and no seen request before
  mount. Attach rendered screenshots to the test result for the multi-skill and
  Reduce Motion cases. A payload-only equality assertion does not satisfy this.
  VoiceOver and Skip/stored-action taps are explicitly manual/unverified in the
  matrix above; the hosted harness exposes no supported interaction target.
- [x] Reset `revealPhase` for each detail identity. Check cancellation after
  `Task.yield()` and each delay; do not acknowledge a superseded detail task.
- [x] Add the small `PhoneRootScreen` revision observer with the normal default
  `await viewModel.refresh()`. Its hosted integration test supplies a counting
  async callback: two separately observed canonical arrivals trigger refresh,
  rediscovery triggers none, and `runsLiveRefreshes == false` performs none.
  SwiftUI may coalesce two revisions in one render pass into one refresh.
  Keep test settings and
  Energy persistence isolated; do not invoke real HealthKit or account services.
- [ ] Verify the normal root's banner/inbox/detail routing and action destinations
  remain reachable. Run focused app tests and the existing UI smoke suite.
  Commit the view/root integration with tests.

### Task 5 — integration, runbook and evidence

- [x] Integrator regenerates the project using the script below after W2's new
  files exist; do not hand-edit `project.pbxproj` or overwrite another agent's
  generated changes. Commit the generated files before the reproducibility check.
- [ ] **RUNBOOK DELTA:** update `docs/operations/push-notifications.md` in this PR:
  foreground/resume/inbox refresh can discover missed pushes; canonical content
  rendered while offline retains scoped seen retries through restart; notification
  key repair retries receipts; server/read-key switching isolates pending work;
  first-page blockage from failed receipts reports sync failure. W2 adds no timer,
  deployment step, key or entitlement. Repeat this delta in the PR completion
  summary; this repository has no configured separate runbook PR.
- [ ] Run all final gates verbatim, paste their exit status/counts and result-bundle
  location in `HANDOFF NOTES`. A filter that matches zero tests is failure.
- [x] Check each matrix row against implementation and its actual passing test.
  Review production defaults, not only injected fakes. Confirm the new revision
  has a current root caller and production receipt persistence is durable.
- [ ] Release the dedicated W2 roadmap node to `branch` only after required gates
  pass. Commit graph and generated roadmap pages with work; the integrator handles
  roadmap-to-master publishing/artifact availability under `AGENTS.md`.

## Gate commands

Run from this implementation checkout. The simulator names below were observed on
the authoring Mac on September 8; if unavailable, record the equivalent installed
iPhone/Watch destination and use it consistently. Normally signed Simulator tests
are required; `CODE_SIGNING_ALLOWED=NO` is only for the compile gates.

Focused TDD gate (new tests live under the listed existing suites, or add their
actual new suite names to `-only-testing` before calling this evidence):

```sh
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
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
  CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
  -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
  -destination 'platform=watchOS Simulator,name=Apple Watch Series 11 (46mm)' test
scripts/regenerate-project.sh --check
```

Record ordinary full-suite exclusions/skips honestly: the existing
`IronroadFightAcceptanceTests` needs a configured QA server and is not W2's outcome
proof. All new W2 tests must execute. No new Python/art test requirement is added
by this phone-only change; existing required repository gates still apply.

**OPERATOR TODO:** signed physical-phone/APNs proof remains a later slice card.
This PR is complete with its code, app integration and Simulator evidence; it
must not claim live delivery, a deployed server or the finished workout mini-app.
If implementation narrows any acceptance cell, update this plan, tests, completion
claim and runbook delta together before review.

## HANDOFF NOTES

- **Implementation status:** Tasks 1–3 and core Task 4 production changes have
  signed Simulator evidence. Expanded factual presentation proof is complete;
  integrator platform gates are recorded separately; no live-device/APNs claim.
- **Implementation branch / base SHA / PR:** `codex/workout-inbox-recovery`,
  base `031d3cb`; archive PR #54 merged as `93fa92b`. Implementation draft PR #56;
  no unmerged prerequisites.
- **Roadmap node / claim / release:** `nt-inbox-recovery`, claimed in `74680a1`;
  release belongs to the integrator after required gates.
- **Task checkpoints / commits:** Task 1 connection identity/request guards landed
  first (`9816a53`). Task 2/3 receipt persistence and canonical queue core now
  pass their signed matrix tests (`e958b87`). Independent review reproduced and
  fixed three queue intersections (`543d940`): cancelled foreground owner with a later tap,
  deferred launch evaluation behind a push, and canonical recovery of a queued
  fallback. Task 4 captures render identity, resets reveal independently of
  receipt network latency, displays sync/backlog truth and wires the current
  root to Skills refresh. Queue consumption also re-sorts canonical recovery.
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
- **Passing evidence / counts / result bundles / rendered screenshots:**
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
  Final focused `/tmp/ironroad-w2-focused-final.log`: **11 hosted XCTest +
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
  backlog wording. Skip/VoiceOver/manual-action validation remains unverified.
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
- **Open blocking decisions:** none. Review the matrix and concrete production
  wiring before marking this card dispatch-ready or complete.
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
  cancellation). Source review found no blocker in this delta; full platform
  integration remains with the integrator.
