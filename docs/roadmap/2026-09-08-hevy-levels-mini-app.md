# Hevy → XP → levels: an independent IronRoad mini-app

**Date:** 2026-09-08 · **Scope:** assessment and proposed delivery plan, not implementation.
**Roadmap:** `qa-hevy-loop-plan` · **Branch:** `codex/hevy-loop-plan`.
**Code inspected:** `origin/master` at `bcc7bb7`; the starting checkout has identical application/server source.

**Follow-on:** Ollie accepted the proposed direction and requested an archived plan
and implementation. The [accepted contract](../product/2026-09-08-workout-only-first-slice.md)
and [programme](../superpowers/plans/2026-09-08-workout-only-first-slice.md) now govern
the work. The proposals/readiness notes below are preserved as the pre-acceptance audit.

## The release to aim for

Finish a workout in Hevy. IronRoad's Fly server fetches and scores it even when the
phone is closed. Opening IronRoad shows the updated Stats grid and an OSRS-style
congratulations message for the skills that levelled up. A workout that does not
cross a level still has an XP receipt. The same progress becomes the full game's
progress later.

Make this a small root screen in the existing iPhone app, using the existing server,
database, skill icons, typography and outcome components. Its destinations are
**Stats, Workout history and Settings**. Launch into Stats. The root must not need
to construct the world, character renderer, equipment coordinator or fight session.
Simply opening the existing Skills overlay still constructs those dependencies.

The first milestone works with notification permission denied. A second, small
operational milestone adds the native lock-screen alert while IronRoad is closed.
Apple's push setup and a Watch installation need not delay using the phone's grid.

```mermaid
flowchart LR
    H[Finish workout in Hevy] --> W[Authenticated webhook on Fly]
    H --> R[Server catch-up for missed deliveries]
    W --> I[One durable ingest path]
    R --> I
    I --> F[Fetch workout and templates from Hevy]
    F --> X[Versioned scoring and persisted XP]
    X --> O[Canonical workout outcome]
    X --> S[Skills API]
    S --> A[IronRoad Stats]
    O --> C[Congratulations and history]
    O -. optional APNs .-> N[Lock-screen notification]
```

The phone reads scored results from Fly. It does not poll Hevy or calculate lifting
XP itself. XP must be committed independently of whether a notification is delivered.

## What is actually there

These live checks were read-only, using the existing local credentials without
printing them. No workout was submitted, no XP changed, and nothing was deployed.

| Check on 8 September | Observed result | Meaning |
|---|---|---|
| Fly `ironroad` | One started machine in `lhr`, `ironroad_data` volume, release 6 | The server infrastructure exists. |
| Image/release history | Release 6 dated 7 September uses the same image tag as release 4 on 3 September: `deployment-01M1MBRFZXR89MYXMVE8T760E9` | A recent release number is not evidence of current source being deployed; the source SHA is not exposed by this image. |
| `GET /health` | HTTP 200 | The process answers. |
| Authenticated `GET /skills` | All 15 skills at level 1, zero XP, total level 15 | There is no visible production progress. |
| Authenticated `GET /workouts?limit=3` | Empty list | Production has no imported workout history. |
| `GET /outcomes?state=unseen&limit=20` | HTTP 200, zero unseen outcomes | Outcome routes exist in the deployed image; the handover's older deployment descriptions are not a full live inventory. |
| `/health/report` and `/reconciliation` | HTTP 404 | These newer master routes are absent from the deployed image. |
| Fly configuration | `PUSH_ENABLED=false` | Lock-screen delivery is disabled. |
| Hevy read API | Authenticated successfully; latest workout ended 4 September at 13:34:20 UTC | A real workout exists upstream after cutover but is absent from IronRoad. The webhook's current configured URL and delivery history were not independently observed. |
| Templates used by the latest five Hevy workouts | No custom templates; includes timed movements | Custom-template mapping does not appear to block the current routine. Timed movements still need an honest zero-XP explanation. |

The empty server alone does not identify the original failure: registration,
delivery, credentials, validation or processing could explain a missing workout.
Check the Hevy developer setting and ingest records before assigning a root cause.

| Component | Existing source | Work needed for this slice |
|---|---|---|
| Hevy fetch, authenticated webhook, duplicate protection and retry | [HevyKit](../../game/sources/HevyKit), [WebhookIngestService](../../game/sources/IronroadServer/WebhookIngestService.swift), [FailedWorkoutRetryService](../../game/sources/IronroadServer/FailedWorkoutRetryService.swift) | Prove the actual webhook and share this ingest path with catch-up. Retry already handles acknowledged failures; it cannot recover a delivery that never arrived. |
| Missed/edited/deleted workout detection | [WorkoutReconciliation](../../game/sources/IronroadServer/WorkoutReconciliation.swift) | Currently records differences, on a six-hour default cadence. It does not import missing workouts or correct XP. |
| XP maths and persistence | [LiftingXP](../../game/sources/IronroadCore/LiftingXP.swift), [ScoringWorkoutProcessor](../../game/sources/IronroadServer/ScoringWorkoutProcessor.swift), [SQLiteStores](../../game/sources/IronroadPersistence/SQLiteStores.swift) | Master still has base 100 and no level multiplier or absolute-strength term. The approved formula is base 250 with both terms. |
| Versioning and replay | [S1 plan](../superpowers/plans/2026-09-07-scoring-version-and-projection.md), [wave-two handover](../superpowers/2026-09-08-wave-two-handover.md) | `s1-projection` is at task 4 of 10, unmerged; task 4 still needs review. Do not mistake the partial projection helper for an operational correction path. |
| Energy terminalisation | [progression projection](../../game/sources/IronroadPersistence/SQLiteRecoveryEnergyXPStore.swift), [timeout service](../../game/sources/IronroadServer/RecoveryEnergyXPTimeoutService.swift) | Pending workout XP contributes **zero** to levels until iPhone evidence or the default 86,400-second deadline. This is a direct obstacle to prompt, independent rewards. |
| Stats, XP detail and cached reads | [SkillGridViewModel](../../app/sources/Shared/SkillGridViewModel.swift), [PhoneSkillGridScreen](../../app/sources/iOS/PhoneSkillGridScreen.swift) | Reuse; add a visible last-successful-update state and the lightweight root. Fifteen tiles stay; only the eleven lifting skills are earned through this slice. |
| Level-up banner, reveal and unread inbox | [PhoneOutcomeInbox](../../app/sources/iOS/PhoneOutcomeInbox.swift), [banner](../../app/sources/iOS/PhoneOutcomeBanner.swift), [outcome screen](../../app/sources/iOS/PhoneWorkoutOutcomeScreen.swift) | Reuse the stone/gold treatment. Foreground polling and a reliable presentation queue are still needed. |
| Level-up arithmetic | [SQLiteWorkoutOutcomeFinalizer](../../game/sources/IronroadPersistence/SQLiteWorkoutOutcomeFinalizer.swift) | Its `readEffectiveSkillTotals` sums `xp_event`; the grid also includes decay and muscle memory. Announcements can disagree with Stats. Use one authoritative progression calculation. |
| Phone refresh | [PhoneRootScreen](../../app/sources/iOS/PhoneRootScreen.swift) | Refreshes on launch/configuration and foreground; no ongoing workout refresh loop. Resume calls inbox refresh without evaluating the launch presentation rule. A workout arriving while the app stays open can be missed until another refresh. |
| APNs outbox and clients | [push operations](../operations/push-notifications.md) | Code exists. Inspect current Apple setup and secret names, register the signed phone, enable delivery, and capture real device proof. A simulated push does not prove APNs. |

## Recommended scope decisions

This section is a proposal. It does not silently amend the approved Energy design
or the September 6 ship order.

1. **Immediate workout XP at neutral Energy (1×).** For the initial workout-only
   release, no HealthKit access, sleep reconstruction or phone attestation is needed
   to finalise a new workout. Persist that policy with the workout so enabling
   Energy later cannot change earlier rewards. Finalise through the existing
   atomic outcome writer. Do not fake phone evidence or lower the deadline and
   describe it as instant. Existing pending/terminal rows need an explicit upgrade
   policy, even though today's production workout list is empty.
2. **Retain the scoring foundation.** Complete and review S1's lifting versioning,
   chronological replay and correction path, then the S2 strength/body-mass work.
   This protects real training from future tuning and mistyped Hevy weights.
   Reuse the approved base 250, `P = 1 + 9(L/99)^2`, and strength term; do not invent
   a separate mini-app economy. Finish the intended formula before deploying its
   version, or assign a new version when changing it. Existing version IDs must
   never acquire different meanings after real workouts use them.
3. **Narrow the release dependency, not the saved progress.** The earlier ship order
   waits for S1–S5. This release needs the lifting parts and immediate terminalisation;
   HealthKit cardio, prayer, the prologue, Watch proof and world features can follow.
   Any S1 split must preserve its existing game-state invariants and record the
   precise deferred deliverables. Its unresolved Move Point calculation is not
   permission to ship a broken shared projection or mark the whole S1 card done.
4. **Start at level 1 and import one recent workout.** Preserve decision 7: the
   newest workout within fourteen days, at most once. At today's observed state
   that would be the September 4 workout. Subsequent catch-up imports all missing
   workouts from the connection boundary forward; it must not accidentally turn
   the fourteen-day onboarding rule into a recurring import of older history.
5. **Use existing art and one logical receipt per workout.** A single skill can say
   “Congratulations! Your Chest level is now 12.” Multiple skills share one summary
   with their before/after levels. New wording belongs in the versioned content
   catalogue, shared by push, banner and reveal. No level crossed means an ordinary
   XP receipt; unsupported movements remain visible with a reason. Timed planks
   currently earn no lifting XP; this plan does not invent a duration formula.

The Energy preference has been asked in this session. Until answered, immediate
neutral XP is a recommendation, not authorisation to change production mechanics.
The revised deploy sequence must be recorded as a scoped amendment before building
against it. Keeping the present Energy dependency instead means the first release
cannot promise prompt closed-phone results.

## Ordered work packages

> For implementers: this is the scope map. Expand each package into its own reviewed
> work order before dispatch. Use failing behavioural tests, verify the production
> call site, and commit each completed package. No application changes were made by
> this assessment.

| Order / size | Concrete work and call sites | Proof of completion | Roadmap mapping |
|---|---|---|---|
| 1 / largest, already part-built | Finish/review S1 and S2 for lifting; `ScoringWorkoutProcessor.processSerially`, projection persistence, version registry and weigh-in input. Add the explicit immediate-neutral policy to server composition and the score/outcome transaction. Make the finaliser consume the same effective progression as `/skills`. | A real captured fixture earns the approved version's XP without a phone; duplicate delivery is a no-op; edits/deletes and late arrivals replay in time order; a decay/muscle-memory fixture gives the same levels in Stats and the receipt. Historical policy/version remains unchanged after an upgrade. | `in-scoring-version`, `in-projection`, `pr-level-multiplier`, `in-strength-term`, `pr-weigh-ins`, `nt-rollback`; new immediate-outcome work needs its own node. |
| 2 / medium | Extend `WorkoutReconciliationService` and `ServerComposition` to enqueue missing IDs through the existing durable ingest service, plus one-time backfill. Persist connection boundary, bootstrap completion and catch-up cursor. Keep corrections separate from ordinary duplicate delivery. | Withhold a webhook, run catch-up, observe one award; restart during catch-up and retry; cap/pagination or an upstream failure cannot advance past work not durably queued. Recover an older workout after a newer one without `outOfOrderObservation` or duplicate XP. Backfill runs once. | `in-backfill`, `in-reconcile`; add a missed-delivery recovery node instead of treating detection as recovery. |
| 3 / medium | Introduce a lightweight root at `IronroadApp` with the existing Stats/history views and connection settings. One phone refresh coordinator calls skills, history and outcomes on launch, resume, connection change and while active. A proposed 15-second foreground interval and five-minute server catch-up interval are named tunables, with cancellation/backoff. | A workout arrives while Stats remains open: levels and its receipt appear within one successful refresh interval. Resume also discovers it without APNs. Airplane mode preserves cached levels and shows last update/error. No map, bake, fight or equipment request is required to enter Stats. | `sh-iphone`, `sh-connection`, `sh-skill-panel`; create `sh-workout-mini-app` for the new root and refresh behaviour. |
| 4 / small–medium | Extend `PhoneOutcomeInbox` to queue unseen events discovered by polling as well as push; refresh Stats after an event arrives. Reuse `PhoneOutcomeBanner`, `PhoneWorkoutOutcomeScreen` and `WorkoutOutcomeContent`. Keep account/configuration generation guards and acknowledge only rendered canonical content. | Same event discovered by push and polling appears once; two arrivals queue instead of overwriting a banner; denied permission still works; relaunch after a successful seen receipt does not celebrate again; failed acknowledgement remains retryable. Multi-level and multi-skill reveals work with VoiceOver and Reduce Motion. | `nt-iphone`, `nt-outcomes`; new refresh/queue work must not reopen a completed node as if its old implementation never existed. |
| 5 / operator + verification | Run migration/image gates, then deploy the reviewed server under the runbook. Verify the exact Hevy webhook URL/auth value, install the signed phone build and test the first real workout. Add APNs as the follow-on operational milestone. | Save redacted source/image/schema/version evidence and one actual Hevy workout ID joining the server award, outcome and phone screenshots. Repeat the same delivery and confirm totals unchanged. | `pl-deploy-energy-push`, `pl-physical-devices`, `nt-apple-setup`, `nt-closed-app-proof`; the phone-only milestone is distinct from the existing phone-and-Watch gate. |

The size labels compare review scope; they are not elapsed-time estimates. The
scoring work and the physical-device/deployment proof dominate uncertainty. The
existing UI and notification components considerably reduce new implementation.

## State and write contracts the work orders must preserve

Proposed tests below are acceptance requirements, not claims of existing coverage.

| State / trigger | Required observable result | Verification |
|---|---|---|
| Fresh connection; no eligible recent workout | Fifteen level-1 tiles, total 15, truthful empty history | Backfill boundary tests and a rendered empty-state UI test |
| New supported workout; phone closed; no Energy evidence | One committed XP award and terminal outcome at 1× Energy; readable without opening the phone | Real router → SQLite integration with no attestation call |
| Duplicate webhook + simultaneous catch-up | One award/outcome; no additional XP or second presentation | Integration test racing both ingress paths |
| Hevy error after webhook acknowledgement | Durable retry; no partial award; connection status does not falsely claim successful processing | Failure/restart integration and visible status test |
| Missed, late or edited/deleted workout | New arrivals and corrections take the chronological projection path; corrections have their own deduplicated explanation | Replay/correction integration using two captured workouts |
| A set or whole workout cannot be scored | History retains it with a diagnostic; no fabricated XP or level-up | Adapter fixture plus rendered history/receipt assertions |
| No level / one level / several levels / several skills / level 99 | Ordinary receipt / truthful congratulations / all transitions represented / one combined event / XP retained but level capped | Exact payload and rendered reveal tests |
| Decay or muscle memory exists | The outcome's before/after levels use the same rules as the grid at that transaction; historical receipts stay historical after later workouts | Finaliser integration comparing pre/post `/skills` and canonical outcome |
| App open / resumed / offline / notifications denied | Discovery without APNs; queued reveal; cached values with stale state; no repeated permission prompt | UI tests with controlled server responses and foreground clock |
| Push and polling race; seen write fails; relaunch | Event-ID deduplication; failed acknowledgement retried; server receipt is durable authority. Do not promise exactly-once visual display across a crash before acknowledgement. | Inbox tests, including two events and a failed `markSeen` |
| Connection changes while requests are in flight | Old response/banner cannot populate the new connection | Configuration-generation tests for grid, history and inbox |

| Durable action | Identity and live guard | Failure and secondary effects |
|---|---|---|
| Webhook/backfill/catch-up import | Owner + source workout ID; use the existing ingest claim and award uniqueness, rechecked in the transaction. No XP amount cap is added by this slice. | Claim before acknowledgement; retry failed work. Award, raw trace, version/policy, outcome and receipt must either commit consistently or roll back. Paginated catch-up may batch discovery; scoring remains serialised. |
| Hevy correction | Owner + workout ID + persisted source revision/fingerprint; an unchanged revision is a no-op. | Raw revision, replay audit and corrected projection must agree; correction notification has a stable identity for that revision. Never replay visited world state. |
| Display acknowledgement | Existing `POST /outcomes/{eventID}/seen`, notification-write credential; only after canonical facts enter the view. | Repeated mark-seen is harmless; failure does not discard the pending acknowledgement. No XP write. |
| APNs delivery | Existing event/delivery identity, registration revision and lease ownership. | Recoverable outbox; reuse IDs on retry. Token invalidation must not disable a newer registration. APNs failure never rolls back XP. |

There is no “claim XP” action. Completing the real workout is the earning trigger;
the UI only reads results and records which result has been seen. Setup must explain
the one-workout backfill before connection completes. Nothing writes to Hevy.

Use `Skill.allCases` and `LevelCurve` as the canonical skill order and thresholds.
Server projection results own XP and levels; the content catalogue owns wording.
The existing outcome and skill payload decoders should validate their contracts,
with new tests for missing/duplicate skills, invalid totals and inconsistent
transitions wherever the new coordinator accepts a combined result.

## A fixture-grounded arithmetic check

The checked-in [full-body-a](../../tools/qa/fixtures/full-body-a.json) has a 68 kg × 5
normal dumbbell-bench set. Its [template](../../tools/qa/fixtures/exercise-templates.json)
attributes to Chest at 100%, Triceps and Shoulders at 33% each. For the isolated
set with no earlier best, no equipment effect and neutral Energy under the current
**v1** formula:

```text
e1RM = 68 × (1 + 5/30) = 79.3333333333 kg
I = 68 / 79.3333333333 = 6/7
Chest XP = 5 × 100 × (6/7)^2.5 = 340.09717950828417
Triceps XP = Shoulders XP = Chest XP × 0.33 = 112.23206923773378
Total across these three skills = 564.5613179837517
From zero: Chest 1 → 4; Triceps 1 → 2; Shoulders 1 → 2.
Total level: 15 → 20. This is one set, not the entire workout.
```

This is a baseline preservation vector, not a promise to ship v1. The new-version
acceptance fixture must also pin pre-workout skill levels and the dated body-mass
input, then compute the approved `250 × P × S` result. Do not reuse the existing
two-skill synthetic bench outcome test as if it covered this three-skill Hevy
template, and do not estimate a skill's gain from whole-workout XP.

## Verification and operational handoff

The assessment re-ran existing package tests against the inspected application
source. These characterise the components being reused; they do not prove the
proposed mini-app, the iPhone UI or a production workout loop:

| Command | Observed result |
|---|---|
| `./scripts/test.sh --filter 'WebhookIngestTests\|ScoringPersistenceIntegrationTests\|SQLiteWorkoutOutcomeFinalizerTests\|WorkoutReconciliationTests\|LevelCurveTests'` | 81 tests in 7 suites passed. |
| `./scripts/test.sh --filter 'WebhookIngestServiceTests\|WebhookRouteTests\|WebhookAuthenticatorTests\|WebhookPayloadTests\|IngestLedgerTests\|WorkoutReconciliationServiceTests\|ReconciliationPassClassifyTests'` | 97 tests in 8 suites passed. These runs are reported separately, not summed as unique coverage. |

Before release, run from the final integrated worktree and retain actual output:

```sh
./scripts/test.sh
scripts/regenerate-project.sh --check
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch -destination 'platform=watchOS Simulator,name=Apple Watch Series 11 (46mm)' test
swift build -c release --product ironroad-server
docker build -t ironroad-server:local .
```

Run migration rehearsal on Linux with a copy of the current production schema/data
under [the production runbook](../operations/production-runbook.md). An unavailable
Docker daemon is an unrun gate, not a pass. Hosted GitHub Actions stays off. The
Watch build/tests protect shared contracts; new physical Watch acceptance is a
later milestone. No character/art changes are proposed here.

Use the existing isolated QA rig and real captured fixtures. First capture server
payloads before/after `ironroad-qa send`, then exercise the phone against that server;
do not award fake XP through a new production dev endpoint. Test the missing-webhook
path by withholding delivery in the rig and providing the captured workout to its
catch-up fixture seam. New QA support must remain isolated from the real Hevy client.

**OPERATOR TODO, when the implementation is ready:** verify the subscription in
Hevy's developer settings at `https://ironroad.fly.dev/webhooks/hevy`; verify all
required credential names and the signed phone's connection; snapshot/rehearse and
deploy; capture a real workout with the phone closed; confirm stored progress, then
open Stats and inspect the congratulations. For lock-screen delivery, verify App ID
capabilities, APNs signing key/topics/environment and the registered phone token,
enable push and repeat the real-device proof. Opening IronRoad must remain sufficient
to recover an unseen outcome if APNs is delayed or unavailable.

- [ ] **RUNBOOK DELTA:** amend `docs/operations/production-runbook.md` and
  `docs/operations/push-notifications.md` for the workout-only finalisation policy,
  backfill/catch-up boundary and cadence, retained progress, actual migration list,
  phone-first release evidence and delivery-only rollback. Amend the September 6
  ship-order record explicitly. Update the configured runbook PR if one is used;
  no such PR is identified by this repository's local contract.
- [ ] Give the thin slice its own acceptance milestone. Do not mark the full-game,
  all-XP-sources or phone-and-Watch gates complete from this phone proof.

Apple does not guarantee background notification delivery, so silent background
wakes cannot be the condition for earning XP. See [Apple's background notification
documentation](https://developer.apple.com/documentation/usernotifications/pushing-background-updates-to-your-app).
Hevy's official API provides the workout detail and events feed used by this design:
[Hevy Public API Docs](https://api.hevyapp.com/docs/). Subscription configuration still
needs the developer settings verification described above.

## Readiness and handoff notes

**Assessment complete; not yet a dispatch-ready implementation PR.** The immediate
Energy policy and the specific amendment to the old deploy sequence are proposals;
S1's reviewed scope split, remaining dependency PRs and the new configuration/payload
contracts must be fixed in the package work orders before calling them ready.
Implementation can be scheduled independently of character and world art.

**Current phase:** read-only code/live audit and scoped plan. Application code and
production configuration are unchanged. The roadmap claim tracks this planning
deliverable, not a working mini-app.

**Next step:** settle the two scoped policy amendments, review the existing S1 task-4
commit `2472c9b`, and author the first bounded scoring/outcome work order. Do not
start a second competing projection implementation or disturb its active worktree.

**Roadmap publication:** the claim was committed and published to master/Pages via
the repository script. The Claude Artifact tool is not available in this session,
so the separate Claude artifact preview cannot be refreshed here.
