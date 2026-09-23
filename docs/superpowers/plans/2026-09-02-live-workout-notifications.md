# [Size L] Completed Workout Notifications — Phase 1 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: use the repository's plan-execution workflow and implement this plan task by task. Mark each checkbox only after its named proof passes. Keep production and test changes in the same commit.

**Status:** Dispatch-ready against immutable repository baseline
`4aa289cb38df059ad66b30160d32e831c3012b9b`. The baseline migration sequence
has been verified to end at `v8-equipment-drops`; this plan owns the next
additive migration, `v9-workout-outcomes-and-push`.

**Date:** 2026-09-02

**Design authority:** `docs/superpowers/plans/2026-09-02-live-workout-outcomes-design.md`

**Required baseline:** `4aa289cb38df059ad66b30160d32e831c3012b9b`. It
contains the committed Recovery Energy/equipment implementation through
`v8-equipment-drops`, the Ironroad rename, and subsequent documentation-only
plans. Notification implementation branches from this exact commit.

**Goal:** A confirmed Hevy completion payload containing
`{"workoutId":"…"}` creates one durable pending event identity beside the
base score. When Recovery Energy later terminalises, one atomic writer freezes
the effective XP, exact level transition, and versioned presentation, then
gives the user a reliable game-styled notification and reveal on iPhone and
Apple Watch without either app polling Hevy.

**Architecture:** Extend the initial authoritative SQLite score commit with a
pending `game_event` shell only. Extract one shared terminal outcome writer used
by both `SQLiteRecoveryEnergyXPStore.apply` and the neutral timeout path inside
their GRDB transactions. That writer reads serial effective totals, finalises
the event, invokes one injected/versioned content catalogue, freezes its
presentation, creates the unseen receipt, and creates eligible delivery
intents. A lifecycle-managed worker sends APNs after commit. Both Apple targets
register their own tokens; all surfaces consume the stored presentation.

**Tech stack:** Swift 6, Hummingbird 2.26, GRDB 7.11, ServiceLifecycle, APNSwift 7.x, SwiftUI, UserNotifications, WatchConnectivity, swift-testing, XcodeGen, Fly.io.

## Baseline and execution order

**Baseline resolved.** This branch starts from
`4aa289cb38df059ad66b30160d32e831c3012b9b`; do not reset it to the older
Energy commit because the later Ironroad rename changes project, target, source,
and test paths. `Sources/IronroadPersistence/Database.swift` ends at
`v8-equipment-drops`, so this plan's first migration is v9.

**No unmerged dependencies and no wave tag.** Execute Tasks 1–12 in order.
Tasks 1–4 establish the terminal truth; no APNs or UI task may start before
they pass. If another implementation changes the migration tail or named call
sites before this plan is claimed, rebase and re-audit rather than guessing.

**Known overlap, not a prerequisite:** the in-flight
`codex/world-map-shell-20260902` branch modifies `PhoneRootScreen.swift` but
provides no contract required by notifications. Tasks 1–9 can proceed without
it. If that branch lands first, rebase before Task 10 and preserve both its
`ShellDestination` navigation structure and this plan's exact-event outcome
route; the integration must be covered through `PhoneRootScreen`, not resolved
by dropping either path.

**Tool prerequisite:** XcodeGen is available at `/opt/homebrew/bin/xcodegen` in
the authoring environment. The builder must update `project.yml`, regenerate,
and prove the generated project has no residual diff; hand-editing the project
is forbidden.

### End-to-end production call-site map

| Task | Production call site / eventual consumer in this PR |
|---:|---|
| 1 | `WorkoutOutcomePresenter.make` is invoked only by Task 4's terminal finalizer; its payloads are decoded by Tasks 6, 9, 10, and 11 |
| 2 | `IronroadDatabase.migrator`; server protocols are concretely composed in `Sources/ironroad-server/Entrypoint.swift` by Tasks 4, 6, and 8 |
| 3 | Existing `SQLiteWorkoutScoreStore.commit(...recoveryEnergyDebit:equipmentDrop:)` initial score transaction |
| 4 | Existing `SQLiteRecoveryEnergyXPStore.apply` and `finalizeExpired` terminal Energy winners |
| 5 | Task 4 terminal writer, Task 6 route handlers, and Task 8 delivery worker consume the concrete stores |
| 6 | Existing `WebhookRouter.build` route composition |
| 7 | Task 8 `PushDeliveryService` calls the provider after a committed outbox lease |
| 8 | Existing executable `Entrypoint` service group beside `FailedWorkoutRetryService` |
| 9 | Task 10 phone coordinator and Task 11 Watch coordinator consume the shared client/configuration objects |
| 10 | Existing `IronroadApp`/`IronroadAppDelegate` lifecycle and `PhoneRootScreen` navigation tree |
| 11 | Existing `IronroadWatchApp` lifecycle and `WatchHomeScreen` navigation tree |
| 12 | Operator-facing runbook and verification entry point; no runtime call site |

## Phase boundary

This plan implements notification transport and XP/level presentation for existing Hevy webhook scoring only.

It does not promise an immediate closed-app alert. The iPhone currently submits
Recovery Energy evidence on launch/foreground or a relevant best-effort
HealthKit reconciliation; otherwise the server terminalises neutral at the
existing 86,400-second deadline. A content-available wake hint is a separate
follow-up because it adds background capability and remains non-guaranteed.

It must ship all of the following:

- one stable pending event shell per newly scored Hevy workout;
- one immutable public `WorkoutOutcomePayload` only after Energy terminality;
- exact server-computed effective XP and before/after levels in
  terminalisation order;
- one frozen `WorkoutOutcomePresentationPayload` created through an injected,
  versioned content catalogue and shared by every channel;
- one durable unseen-event receipt and zero or more per-installation delivery rows;
- APNs registration for the iPhone app and independent watch app;
- a retrying server outbox worker;
- authenticated outcome, preference, and registration routes;
- system notifications, a foreground banner, tap routing, an unseen inbox, and a short skippable XP/level reveal;
- operator instructions and a real-device/Fly proof.

It must not ship any of the following:

- an app-side Hevy client, Hevy polling, or the Hevy API key on a device;
- a loot roll, placeholder drop, fake chest, item, equipment modifier, XP lamp, or pet;
- a `POST /drops/:id/open` route;
- HealthKit permission, observers, background delivery, scoring, or upload code;
- a Live Activity, silent-push dependency, critical alert, or time-sensitive alert;
- retroactive outcome synthesis for workouts scored before the migration.

Every Phase 1 outcome has `reward: null`. The data model is reward-ready, but the UI must not imply that a drop occurred.

## Product acceptance criteria

1. Finish a new workout in Hevy with Ironroad closed. Hevy calls the existing
   Fly webhook; neither Apple app initiates a Hevy request. The event stays
   pending until phone evidence or the existing server deadline wins.
2. Base XP, workout drill-down, rolling bests, Energy pending state, optional
   hidden equipment drop, and the pending event shell either all commit or all
   roll back. No public outcome, receipt, copy, or delivery exists yet.
3. Complete phone evidence or neutral timeout atomically finalises Energy,
   effective XP, exact before/after levels, the frozen presentation, unseen
   receipt, and eligible delivery intents; any failure restores the entire
   workout to pending.
4. The webhook still acknowledges valid deliveries within its existing
   five-second contract; APNs is never called on that request path or inside an
   Energy transaction.
5. A notification states the terminal workout's whole effective XP and the
   highest-priority enabled level-up fact. One workout never fans out into
   several visible skill alerts.
6. Replacing the injected catalogue changes future outcome copy without edits
   to scoring, Energy, persistence, APNs, banner, inbox, or Watch code; existing
   outcomes retain their stored version and prose.
7. Tapping it opens the exact outcome. A malformed or unknown route opens a
   safe inbox and acknowledges nothing.
8. With Ironroad foregrounded, the app shows one in-app stone banner and
   suppresses the duplicate system banner.
9. If APNs fails or permission is denied, progression remains committed and the
   unseen outcome appears on next foreground.
10. iPhone and Watch register distinct tokens/topics through the scoped
    notification-write credential. The Watch profile contains no
    `APP_WRITE_API_KEY`, and a stale APNs rejection cannot disable a newer
    token revision.
11. The bench fixture is proven at all four Energy multipliers: whole
    notification XP `497`, `452`, `339`, and `113`; transitions derive from
    each effective total, never the base trace.
12. A real iPhone plus paired Apple Watch receives and opens a sandbox
    notification from deployed Fly before operational completion.

## Global implementation constraints

- Read `HANDOVER.md`, both completed MVP plans, and the design authority before editing.
- Preserve append-only XP. Never update/delete `xp_event` or recompute an old award.
- Preserve webhook idempotency on `(workoutID, kind)`. A recovered duplicate must not create a second outcome or delivery.
- Persist only the stable event shell in the initial score transaction. Persist
  the final outcome, frozen presentation, receipt, and push intent in the Energy
  terminal transaction. Perform APNs network I/O only after it commits.
- Pending Energy contributes zero progression and is invisible to outcome APIs,
  unseen badges, banners, Watch, and APNs.
- Before/after totals use terminalisation order and the existing persistence
  projection SQL. Never reconstruct the Energy multiplier or transition in a
  client or presenter.
- User-facing prose may exist only in a versioned
  `WorkoutOutcomeContentProviding` implementation. Store its output with the
  event; channel renderers are data-driven.
- APNs is at-least-once transport. Event identity and receipts provide deduplication; do not promise exactly-once display.
- `READ_API_KEY` remains read-only. The existing `APP_WRITE_API_KEY` remains
  iPhone-only and authorises preference replacement plus existing Energy and
  equipment writes. A distinct `NOTIFICATION_WRITE_API_KEY` authorises only
  device registration/disable and outcome-seen acknowledgement.
- Never log an APNs token, read/write key, Hevy key, webhook secret, or APNs private key. Tests must inspect emitted log metadata.
- The iPhone stores all three app credentials in one atomic device-only
  Keychain profile. Only the read key and least-privilege notification-write
  key enter the versioned WatchConnectivity profile; `APP_WRITE_API_KEY` must
  never be copied to Watch.
- Use the canonical fifteen-skill `Skill.allCases` order, including Forearms.
- Use UK English in user-facing copy.
- Keep visible APNs JSON below 4,096 bytes before handing it to the provider.
- Do not add `remote-notification` background mode. Foreground fetch and visible-alert taps are sufficient for this phase.
- Use injected clock, jitter, UUID/event-ID generation, and provider clients in tests. Do not sleep or contact APNs in a test.
- New SQLite mutations need explicit transaction boundaries, uniqueness constraints, and restart proofs.
- Update `project.yml` first for Xcode target/capability changes, regenerate the `.xcodeproj`, and keep both files in the same commit.
- In this plan, an “eligible delivery” means: the canonical presenter selected
  a category enabled by the transaction-snapshot preference document;
  `PUSH_ENABLED=true`; and a registration row has `enabled=true`, a supported
  `ios`/`watchos` platform, derived exact topic, `sandbox`/`production`
  environment, valid token, and current revision. Insert one intent for each
  such installation/platform/revision and no others.
- Keep the canonical gates green after every task:

```sh
swift test
xcodegen generate
git diff --exit-code -- Ironroad.xcodeproj
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
  -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
swift build -c release --product ironroad-server
git diff --check
```

## Binding write and failure rules

| Boundary | Must commit together | Must remain outside | Idempotency / stale guard | Required proof |
|---|---|---|---|---|
| Hevy initial score | base XP marker/rows, workout history, rolling bests, Energy debit/pending row, optional hidden equipment drop, pending event shell | effective totals, level transitions, presentation, receipt, delivery, APNs | award key and event source key | event-shell failpoint rolls every initial row back; exact retry succeeds once |
| Complete Energy evidence | terminal Energy facts, effective outcome/skill transitions, frozen presentation, unseen receipt, eligible delivery intents | APNs requests | Energy challenge/version/fingerprint CAS, stable event ID, delivery registration revision | failpoint after every terminal write restores Energy to pending and leaves no public event |
| Neutral Energy timeout/boundary | neutral Energy facts plus the identical terminal outcome write set | APNs requests | pending-to-neutral CAS, `serverNow >= deadline`, stable event ID | race has one winner; failure keeps pending state and is retryable |
| Device token upload | current token, topic/environment, monotonic revision | OS permission request | expected revision and exact token revision | old callback/410 cannot overwrite or disable current token |
| Preference save | complete exact preference document and revision | OS authorisation state | compare-and-swap revision | stale/unknown-key write is rejected |
| Delivery claim | lease ID, expiry, attempt number | provider network call | lease compare-and-swap | expired lease reclaims after database reopen |
| Provider result | accepted/retry/dead-letter transition | workout/XP/ingest state | exact lease and registration revision | APNs outage cannot fail or rescore ingest |
| Outcome seen | null-to-timestamp receipt change | deletion or score mutation | event ID, monotonic update | retry returns the same outcome |

## Exact Phase 1 API and identifier contract

All new dates use one `IronroadCore.APIJSONCoding` codec: UTC RFC 3339 with exactly millisecond precision when encoding (`2026-09-02T08:00:00.000Z`), accepting that form and whole-second RFC 3339 when decoding. Existing endpoints must not silently change encoding; golden tests pin both old and new routes. New route error responses use `{"error":{"code":"stable_snake_case","message":"UK English text"}}` and contain no secrets.

Identifiers and bounds:

| Value | Grammar / bound |
|---|---|
| `eventID` | `evt_` plus 32 lowercase hexadecimal UUID digits; 36 characters total |
| `installationID` | canonical lowercase hyphenated UUID; 36 characters |
| `workoutID` | existing non-empty trimmed contract, maximum 256 UTF-8 bytes |
| APNs token | lowercase hexadecimal, even length, 2...512 characters; never assume a fixed Apple token size |
| app version | printable ASCII, 1...64 characters |
| list limit | integer 1...50, default 20 |

`GET /outcomes?state=unseen&limit=20` supports only `state=unseen` in schema
v1. It excludes pending shells and sorts by
`(finalizedAt ASC, eventID ASC)` so delayed evidence cannot reorder an already
presented terminal stream. It returns:

```json
{
  "schemaVersion": 1,
  "outcomes": [],
  "unseenCount": 3,
  "hasMore": false
}
```

Each array element is a `WorkoutOutcomePayload`; the empty example keeps the envelope valid JSON without duplicating the full golden payload from the design authority.

`GET /outcomes/:eventID` returns one `WorkoutOutcomePayload` directly. `POST /outcomes/:eventID/seen` accepts exactly `{"schemaVersion":1}`; the server supplies `seenAt` from its injected clock. The first response differs from the pre-seen value, while every retry after that is value-equivalent with the same stored `seenAt`.

`GET /notification-preferences` returns and `PUT /notification-preferences` replaces this exact document:

```json
{
  "schemaVersion": 1,
  "revision": 1,
  "preferences": {
    "workoutSummaries": true,
    "levelUps": true,
    "lootReady": true,
    "zeroXPDiagnostics": true,
    "decayWarnings": true,
    "bonusEvents": true
  }
}
```

PUT adds `expectedRevision` beside `schemaVersion`, requires the exact six-key set, and returns the new document. The migration creates revision 1, so preference `expectedRevision` is always an integer >=1. A stale revision returns `409` plus the current document without applying the draft. Reserved preferences may be stored but `lootReady`, `decayWarnings`, and `bonusEvents` cannot select a Phase 1 delivery because no corresponding event exists.

`PUT /devices/:installationID/push` accepts:

```json
{
  "schemaVersion": 1,
  "platform": "ios",
  "environment": "sandbox",
  "token": "<lowercase hexadecimal>",
  "expectedRevision": null,
  "appVersion": "0.1.0"
}
```

`expectedRevision: null` means create-only and conflicts if the installation/platform row already exists; the `409` response returns the current redacted registration and revision so the authenticated client can retry explicitly. An integer requires that exact current revision. The server derives the topic from platform and never accepts a topic in request JSON. The app derives environment from its signed `aps-environment` entitlement (`development -> sandbox`, `production -> production`); previews/unsigned builds do not upload a token.

The response is `{"schemaVersion":1,"installationID":"…","platform":"ios","environment":"sandbox","topic":"uk.co.ollie.ironroad","revision":1,"enabled":true,"appVersion":"0.1.0"}` and never echoes the token. `DELETE /devices/:installationID/push` requires exactly `{"schemaVersion":1,"platform":"ios","expectedRevision":1,"token":"<current lowercase hexadecimal>"}` and returns `204`; a token or revision mismatch is `409` and does not disable anything.

## Startup configuration truth table

`PUSH_ENABLED` defaults to `false`. Existing `APP_WRITE_API_KEY` remains
required for Energy/equipment and preference writes.
`NOTIFICATION_WRITE_API_KEY` is also required in both modes because seen and
registration are real writes and Watch must not receive the broader app-write
key. Every key must be strong and pairwise distinct from the read key, Hevy API
key, and webhook secret. APNs signing values are forbidden from logs in both
modes.

| `PUSH_ENABLED` | APNs signing values | Startup | Score transaction | Worker |
|---:|---|---|---|---|
| `false` | absent or present | succeeds without parsing private-key material | initial shell always; terminal outcome/receipt yes; delivery rows zero even when registrations exist | not constructed; pre-existing rows remain durable |
| `true` | all valid | succeeds | initial shell always; terminal outcome/receipt plus eligible delivery rows | sandbox and production provider clients start |
| `true` | any missing/invalid | fails before binding HTTP | no write | not started |

Pin these defaults and accepted ranges: batch size 20 (`1...100`), poll interval 2 s (`0.25...60`), lease TTL 30 s (`5...300`), maximum concurrency 4 (`1...16`), maximum attempts 20 (`1...100`), shutdown timeout 10 s (`1...60`). The same token-auth key may back two APNs clients, but sandbox and production base URLs/connections remain distinct and delivery dispatch selects by the persisted environment.

## Task 1: Add the shared outcome, route, preference, and presentation contract

**Files:**

- Create: `Sources/IronroadCore/WorkoutOutcome.swift`
- Create: `Sources/IronroadCore/WorkoutOutcomePresentation.swift`
- Create: `Sources/IronroadCore/WorkoutOutcomeContent.swift`
- Create: `Sources/IronroadCore/APIJSONCoding.swift`
- Test: `Tests/IronroadCoreTests/WorkoutOutcomeTests.swift`
- Test: `Tests/IronroadCoreTests/WorkoutOutcomePresentationTests.swift`
- Test: `Tests/IronroadCoreTests/WorkoutOutcomeContentTests.swift`
- Test: `Tests/IronroadCoreTests/APIJSONCodingTests.swift`

**Interfaces:**

```swift
public struct WorkoutOutcomePayload: Codable, Sendable, Equatable
public struct WorkoutOutcomeSkillAward: Codable, Sendable, Equatable
public struct WorkoutOutcomeEnergyXP: Codable, Sendable, Equatable
public enum WorkoutOutcomeSource: String, Codable, Sendable
public enum WorkoutOutcomeReward: Codable, Sendable, Equatable
public struct NotificationPreferenceSet: Codable, Sendable, Equatable
public struct NotificationPreferencesPayload: Codable, Sendable, Equatable
public enum WorkoutOutcomeRoute: Sendable, Equatable
public struct WorkoutOutcomePresentationPayload: Codable, Sendable, Equatable
public enum WorkoutOutcomeContentKey: Sendable, Equatable
public struct WorkoutOutcomeContentArguments: Sendable, Equatable
public struct WorkoutOutcomeContent: Sendable, Equatable
public protocol WorkoutOutcomeContentProviding: Sendable
public enum WorkoutOutcomePresenter
public func validateWorkoutOutcome(_ outcome: WorkoutOutcomePayload) throws
```

The exact JSON keys, Energy reconciliation, and presentation precedence are
binding in the design authority. `WorkoutOutcomeReward` may reserve/decode a
`.sealed(dropID:)` wire shape for future compatibility, but the Phase 1
production resolver never constructs it and every production outcome is
`reward: null`. Do not add opened-item fields or emit the reward-ready category.

- [x] **Step 1: Write failing wire-validation tests.**

Cover round-trip encoding, schema version 1, stable camel-case keys, unknown
source/version, invalid IDs/timestamps, `finalizedAt < occurredAt`, pending
Energy in a public payload, invalid rational multipliers, non-finite/negative
XP, duplicate/out-of-order skills, effective-total reconciliation, inconsistent
level/XP transitions, decreasing total level, invalid presentation tokens or
plain-text bounds, and exact `reward: null`. Prove every `Skill.allCases` value
is accepted once and Forearms is canonical. Add golden codec tests for the
bound RFC 3339 forms and rejection of numeric/locale-dependent dates.

Run:

```sh
swift test --filter WorkoutOutcomeTests
```

Expected failure: missing outcome types and validator.

- [x] **Step 2: Implement immutable wire models and validation.**

Use existing `LevelCurve`, `RecoveryEnergyXPMultiplier`, and
`WorkoutHistoryConstants` rather than copying maths. Level transitions store
cumulative `totalXPBefore/After` and `levelBefore/After`; no client infers a
historical transition. `WorkoutOutcomePresentationPayload` accepts only closed
category/icon/action/route tokens and bounded plain text.

- [x] **Step 3: Write failing content-provider, presentation, preference, and route tests.**

Pin:

- all four Energy projections of the bench fixture, including v1 fresh copy
  `4 levels gained!` / `Chest 1 → 4 · Triceps 1 → 2 · +497 XP.`;
- ordinary summary, single level, multiple skills, milestones 10/20/.../90/92/99, exact zero-XP diagnostics, and level-99 XP;
- preference precedence and no-push when every eligible category is disabled;
- whole-XP flooring and en-GB grouping;
- two-skill truncation with canonical tie-breaking;
- valid `ironroad://outcomes/<eventID>` parsing and safe fallback for malformed/unknown routes;
- a fixture provider proving presenter logic has no hard-coded prose;
- content version `1`, typed arguments, plain-text/length validation, and
  rejection of catalogue attempts to supply unknown icon/action identifiers;
- existing stored v1 presentation remaining byte-equivalent when a v2 fixture
  provider is injected for a later outcome.

Run:

```sh
swift test --filter WorkoutOutcomePresentationTests
```

Expected failure: content provider, presentation, and route functions do not exist.

- [x] **Step 4: Implement the content boundary, v1 catalogue, and one canonical presenter.**

`WorkoutOutcomePresenter.make(facts:preferences:content:)` owns precedence and
passes one closed `WorkoutOutcomeContentKey` plus typed arguments into the
injected provider. `EnglishWorkoutOutcomeContentV1` is the only Phase 1 prose
source. The catalogue may select icon and action from closed core enums;
category and route remain canonical presenter decisions, and no identifier is
an arbitrary string. The result is a codable snapshot;
server, iPhone, and Watch consume that snapshot rather than rerunning the
catalogue.

- [x] **Step 5: Run the focused and full core suites.**

```sh
swift test --filter WorkoutOutcome
swift test --filter WorkoutOutcomeContent
swift test
```

- [x] **Step 6: Commit.**

```sh
git add Sources/IronroadCore Tests/IronroadCoreTests
git commit -m "Add terminal workout outcome and content contracts"
```

## Task 2: Add the notification persistence migration and server protocols

**Files:**

- Modify: `Sources/IronroadPersistence/Database.swift`
- Modify: `Sources/IronroadServer/Stores.swift`
- Create: `Sources/IronroadServer/WorkoutOutcomes.swift`
- Create: `Sources/IronroadServer/PushNotifications.swift`
- Modify: `Tests/IronroadPersistenceTests/DatabaseTests.swift`
- Modify: `Tests/IronroadServerTests/StoresTests.swift`

**Migration:** baseline
`4aa289cb38df059ad66b30160d32e831c3012b9b` ends at
`v8-equipment-drops`; `v9-workout-outcomes-and-push` creates seven Phase 1
tables:

- `game_event`;
- `game_event_skill_award`;
- `game_event_presentation`;
- `event_receipt`;
- `notification_preference`;
- `device_push_registration`;
- `push_delivery`.

It also adds nullable checked
`recovery_energy_xp_outcome.event_schema_version`. Existing rows migrate as
`NULL` and remain notification-ineligible; every new initial score writes `1`
in the same transaction as its schema-v1 event shell. This is the explicit
legacy fence—timestamps are not used to guess eligibility.

Do not create `loot_drop`, `loot_reveal`, inventory, pet, or HealthKit tables in this phase.

The migration is fully additive and uses these exact logical columns (SQLite naming is snake case; timestamps are finite Unix seconds internally):

| Table | Columns and constraints |
|---|---|
| `game_event` | `event_id` PK, `schema_version=1`, `source='hevy'`, unique source key, non-null `workout_id` FK and base metadata, checked `state` in `pending/terminal`, nullable terminal `finalized_at`, Energy status/tier/rational, `total_xp`, and total levels; one shape check requires every terminal column null while pending and a complete internally valid set while terminal |
| `game_event_skill_award` | `event_id` FK restrict, `ordinal` in `0..<15`, checked `skill`, `xp_awarded>0`, `total_xp_before>=0`, `total_xp_after>=total_xp_before`, `level_before/after` in `1...99`; PK `(event_id,skill)`, unique `(event_id,ordinal)` |
| `game_event_presentation` | `event_id` PK/FK restrict, `content_version>0`, checked closed `category`, `category_identifier`, `icon_token`, `action_identifier`, `route`, bounded non-empty plain-text `title`, `body`, and `action_title`; no HTML/Markdown or arbitrary JSON |
| `event_receipt` | `event_id` PK/FK restrict, nullable `seen_at`, `created_at`; store API exposes only null -> first timestamp |
| `notification_preference` | singleton PK checked to 1, `schema_version=1`, six checked Boolean columns, `revision>=1`, `updated_at` |
| `device_push_registration` | `installation_id`, checked `platform`, checked `environment`, derived checked `topic`, token BLOB, `revision>=1`, `app_version`, `enabled` Boolean, `updated_at`; PK `(installation_id,platform)`, partial unique active `(environment,topic,token)` |
| `push_delivery` | `delivery_id` PK, `event_id` FK, installation/platform plus pinned `registration_revision`, stable UUID `apns_id`, <=64-byte `collapse_id`, checked state, `attempts>=0`, due/lease/result timestamps, failure classification, and terminal-outcome-based expiry; unique `(event_id,installation_id,platform,registration_revision)`. Copy is joined from the one presentation row and is not duplicated here |

Presentation bounds are UTF-8 bytes after normal Swift JSON string decoding:
title `1...128`, body `1...512`, action title `1...64`; none may contain C0
control characters or line breaks. Phase 1 icon tokens are
`adventureLog` or `skill.<Skill.rawValue>`; actions are `viewWorkout` or
`viewLevels`; categories are `workoutSummary` or `levelUp`; route is exactly
`workoutOutcome`. Reserved reward/decay cases may exist in core enums but the
Phase 1 terminal factory rejects them.

Add due-work index `(state,due_at,expires_at)`, terminal event-order index
`(state,finalized_at,event_id)`, unseen index through
`event_receipt(seen_at,event_id)`, and registration active index
`(enabled,environment,platform)`. Migration tests inspect actual SQL constraints
and query plans rather than only checking table names.

**Required protocols and values:**

```swift
public struct WorkoutEventShell: Sendable, Equatable
public struct TerminalWorkoutOutcomeFacts: Sendable, Equatable
public struct CommittedWorkoutOutcome: Sendable, Equatable
public protocol WorkoutOutcomeStore: Sendable
public protocol NotificationPreferenceStore: Sendable
public protocol DevicePushRegistrationStore: Sendable
public protocol NotificationOutbox: Sendable
public protocol PushProvider: Sendable
public struct ClaimedPushDelivery: Sendable, Equatable
public enum PushDeliveryResult: Sendable, Equatable
```

- [x] **Step 1: Write failing migration tests.**

Open a database at the named Energy/equipment baseline with both pending and
terminal Energy rows, migrate it, and assert
all columns, foreign keys, pending/terminal shape checks, indexes, and unique
constraints. Assert old XP/history/Energy/equipment rows remain byte-equivalent
apart from the new null eligibility marker and have no synthetic events. Assert
a pending shell cannot gain a skill,
presentation, receipt, or delivery through any public store API. Pin singleton
preference defaults.

Run:

```sh
swift test --filter DatabaseTests
```

Expected failure: migration/table lookup fails.

- [x] **Step 2: Add the migration.**

Store the pending-to-terminal header relationally, with effective skill awards
and the frozen presentation in immutable child rows. Keep receipt state
separate. `push_delivery` stores identity/transport state and loads copy only by
joining the presentation row. Enforce legal event, Energy, content,
state/platform/environment values with checks. Migration must not backfill
event shells for pre-v9 awards.

- [x] **Step 3: Write failing protocol/in-memory-double tests.**

Exercise pending-shell creation, terminal-only public reads, exact-key
preference replacement, monotonic seen acknowledgement, token revision
conflicts, delivery uniqueness, presentation rehydration, and lease CAS through
server-owned protocols. No test outside `IronroadPersistenceTests` imports
GRDB.

- [x] **Step 4: Add domain values, errors, and protocols.**

Keep Hummingbird, GRDB, APNSwift, UserNotifications, and platform APIs out of these interfaces. Errors must distinguish validation, not-found, conflict, transient storage, and permanent provider failure without carrying secrets.

- [x] **Step 5: Verify and commit.**

```sh
swift test --filter DatabaseTests
swift test --filter StoresTests
swift test
git add Sources/IronroadServer Sources/IronroadPersistence Tests
git commit -m "Define workout outcome and push persistence boundaries"
```

## Task 3: Create only the stable event shell in the initial score transaction

**Files:**

- Modify: `Sources/IronroadPersistence/SQLiteStores.swift`
- Modify: `Tests/IronroadPersistenceTests/SQLiteStoresTests.swift`
- Modify: `Tests/IronroadPersistenceTests/ScoringPersistenceIntegrationTests.swift`

**Production write owner:** keep the existing full
`SQLiteWorkoutScoreStore.commit(...recoveryEnergyDebit:equipmentDrop:)` path as
the one initial writer. Do not replace or bypass the current Energy/equipment
atomic transaction. Inject a stable event-ID generator into this concrete
store; do not make `ScoringWorkoutProcessor` or test-only split stores pretend
they have a terminal outcome.

- [x] **Step 1: Write failing initial-shell shape tests.**

Score the repository bench fixture and prove the initial transaction contains:

```text
immutable base Chest XP       340.09717950828417
immutable base Triceps XP     112.23206923773378
Recovery Energy               pending
game_event                    pending, stable event ID/source/workout metadata
skill awards/presentation     none
event receipt/deliveries      none
public unseen outcome         none
```

Required proof:
`testInitialScoreCommitsPendingShellWithoutOutcomeReceiptOrDelivery`.

- [x] **Step 2: Add the pending shell to the existing transaction.**

After the parent workout/Energy rows exist, set that Energy row's
`event_schema_version=1` and insert one `game_event` using
`(hevy, workoutID, schemaVersion: 1)`. Populate only source/workout metadata,
`state=pending`, and creation time. Every effective XP, Energy terminal,
level-transition, presentation, receipt, and delivery column/row remains null
or absent. Generate IDs and time through injected dependencies. A successful
commit fixes the event ID forever; a fully rolled-back attempt may generate a
new candidate on retry.

- [x] **Step 3: Add a production-internal rollback failpoint.**

Add `SQLiteInitialScoreFailpoint.afterEventShell` as an initializer-only test
seam with production default `.none`; expose no environment switch. Inject a
failure after shell insertion, reopen the database, and prove the award, base
XP, history, bests, Energy debit/outcome, equipment drop, and event shell all
rolled back. An exact retry then creates one complete initial state.

Required proof: `testEventShellFailureRollsBackEntireInitialScore`.

- [x] **Step 4: Pin duplicate and legacy behaviour.**

A recovered duplicate after successful commit retains one award and one event
identity and does not mutate the Energy deadline. A workout awarded before the
v9 migration has no shell and is not synthesised, surfaced, or notified.

Required proofs:

- `testRecoveredDuplicateHasOneAwardAndOneEventIdentity`
- `testMigrationDoesNotBackfillLegacyAwards`

- [x] **Step 5: Verify and commit.**

```sh
swift test --filter SQLiteStoresTests
swift test --filter ScoringPersistenceIntegrationTests
swift test
git add Sources/IronroadPersistence Tests/IronroadPersistenceTests
git commit -m "Create pending event identities with base scores"
```

## Task 4: Finalise Energy and the public outcome through one atomic writer

**Files:**

- Create: `Sources/IronroadPersistence/SQLiteWorkoutOutcomeFinalizer.swift`
- Modify: `Sources/IronroadPersistence/SQLiteRecoveryEnergyXPStore.swift`
- Modify: `Sources/IronroadPersistence/SQLiteStores.swift`
- Create: `Tests/IronroadPersistenceTests/SQLiteWorkoutOutcomeFinalizerTests.swift`
- Modify: `Tests/IronroadPersistenceTests/SQLiteRecoveryEnergyXPStoreTests.swift`
- Modify: `Tests/IronroadPersistenceTests/ScoringPersistenceIntegrationTests.swift`

**One production boundary:**

```swift
func finalizeWorkoutOutcome(
    workoutID: String,
    terminalEnergy: RecoveryEnergyXPOutcomePayload,
    finalizedAt: Date,
    content: any WorkoutOutcomeContentProviding,
    deliveryCreationEnabled: Bool,
    in db: GRDB.Database
) throws -> WorkoutOutcomePayload?
```

The concrete spelling may move behind an internal type, but there must be one
implementation and both Energy winners must call it inside the same GRDB writer
transaction that changes `recovery_energy_xp_outcome.status`. It is not a
second `database.writer.write`, and no server/app layer may reproduce it.
It returns `nil` only when `event_schema_version` is null **and** no shell
exists. A marker of `1` without a shell, or a shell beside a null marker, is
corruption and throws, rolling Energy back.

- [x] **Step 1: Write failing terminalisation-order tests.**

Using two pending workouts that finish and receive evidence out of chronological
order, prove `before` is the current effective total of every terminal workout
except the target, while `after` adds only the target's stored rational award.
Pending workouts contribute zero. Assert all fifteen skill levels and total
levels. Pin the bench fixture at:

| Energy rational | Effective total | Whole alert XP |
|---|---:|---:|
| `11/10` | `497.5621736206198` | `497` |
| `1/1` | `452.3292487460179` | `452` |
| `3/4` | `339.2469365595134` | `339` |
| `1/4` | `113.08231218650448` | `113` |

Required proofs:

- `testTerminalisationOrderExcludesPendingWorkoutsFromBeforeTotals`
- `testBenchOutcomeUsesStoredEnergyRationalForAwardsLevelsAndCopy`

- [x] **Step 2: Implement the shared terminal writer.**

For a matching pending shell and already-selected terminal Energy facts, in one
transaction:

1. read effective earned and granted totals for all fifteen skills excluding
   the target workout, using the existing persistence projection SQL;
2. apply the target's stored rational exactly once to its immutable earned
   base rows and reject non-finite/reconciliation failure;
3. derive canonical skill awards and exact before/after levels;
4. create `TerminalWorkoutOutcomeFacts` with `reward: null`;
5. snapshot current preferences and call
   `WorkoutOutcomePresenter.make(...content:)` once;
6. change the shell from pending to terminal and insert skill/presentation rows;
7. insert one unseen receipt;
8. when delivery creation is enabled, snapshot active registrations and insert
   at most one intent per installation/platform/revision;
9. rehydrate and return the stored outcome.

No copy is chosen before step 5, no mutable totals are read after commit, and no
APNs call occurs here. The content provider, clock, ID generators, and
failpoint are injected when constructing the concrete Energy store/finalizer.

For `event_schema_version IS NULL` with no shell, perform none of steps 1–9 and
return nil; the enclosing Energy transaction still completes its existing
legacy terminal transition. Never infer legacy status from `occurredAt` or
server time. Any marker/shell mismatch is an error.

- [x] **Step 3: Route both Energy winners through it.**

In `apply`, call the writer after a valid complete claim updates Energy. At the
exact `now >= deadline` boundary, write neutral terminal Energy then call the
same writer. Refactor `finalizeExpired` to select a deterministic bounded list,
then terminalise each workout in its own writer transaction so one corrupt row
does not roll back successful siblings. `finalizeNeutralUnavailable` must never
be callable without the outcome writer.

- [x] **Step 4: Add failpoint and race proofs.**

Create internal `SQLiteTerminalOutcomeFailpoint` cases after Energy update,
event header, skill rows, presentation, receipt, and deliveries. For each,
reopen and prove Energy/shell remain pending with zero public child rows. Exact
retry succeeds once. Race complete evidence against timeout and prove one
terminal result, one frozen presentation, one receipt, and no duplicate
delivery.

Required proofs:

- `testCompleteEvidenceAtomicallyFinalizesEnergyOutcomePresentationReceiptAndDeliveries`
- `testClaimAtDeadlineUsesNeutralOutcomeAndSharedTerminalWriter`
- `testTimeoutFinalizesSameOutcomeShapeAndRestartsAfterFailure`
- `testTerminalWriterFailpointsRollBackEnergyAndOutcomeTogether`
- `testTerminalRetryAfterReopenPreservesFrozenPresentationAndSingleDelivery`
- `testRejectedEnergyClaimsCannotMutateEventShellOrTerminalOutcome`
- `testPhoneTimeoutRaceHasOneTerminalOutcome`
- `testLegacyPendingEnergyTerminalizesWithoutRetroactiveEvent`
- `testMarkedEnergyWithoutEventShellRollsBackAsCorruption`
- `testUnmarkedEnergyWithEventShellRollsBackAsCorruption`
- `testPhaseOneTerminalOutcomeAlwaysPersistsRewardNull`
- `testStoredPresentationDoesNotChangeWhenCatalogueChanges`

- [x] **Step 5: Verify and commit.**

```sh
swift test --filter SQLiteWorkoutOutcomeFinalizerTests
swift test --filter SQLiteRecoveryEnergyXPStoreTests
swift test --filter ScoringPersistenceIntegrationTests
swift test
git add Sources/IronroadPersistence Tests/IronroadPersistenceTests
git commit -m "Finalize Energy workout outcomes atomically"
```

## Task 5: Implement SQLite event, preference, registration, and outbox stores

**Files:**

- Create: `Sources/IronroadPersistence/SQLiteGameEventStore.swift`
- Create: `Sources/IronroadPersistence/SQLiteNotificationPreferenceStore.swift`
- Create: `Sources/IronroadPersistence/SQLiteDevicePushRegistrationStore.swift`
- Create: `Sources/IronroadPersistence/SQLiteNotificationOutbox.swift`
- Create: `Tests/IronroadPersistenceTests/SQLiteGameEventStoreTests.swift`
- Create: `Tests/IronroadPersistenceTests/SQLiteNotificationPreferenceStoreTests.swift`
- Create: `Tests/IronroadPersistenceTests/SQLiteDevicePushRegistrationStoreTests.swift`
- Create: `Tests/IronroadPersistenceTests/SQLiteNotificationOutboxTests.swift`

- [x] **Step 1: Write failing event/receipt tests.**

Cover oldest-terminalisation-first unseen pagination with a hard maximum, exact
terminal ID lookup, pending-shell exclusion, unknown ID, relational
rehydration in `Skill.allCases` order, exact stored presentation rehydration,
idempotent/monotonic seen acknowledgement, database reopen, and corruption
rejection.

- [x] **Step 2: Implement `SQLiteGameEventStore`.**

Return immutable terminal payloads with the stored content version and copy.
Pending shells are an internal persistence concern and must never appear in
list/get results. `markSeen` may move `seen_at` only from null to the first
valid timestamp. It returns the stored event and never mutates score, Energy,
or presentation rows.

- [x] **Step 3: Write failing preference and registration tests.**

Cover exact six-key decoding, default row, CAS conflict, token syntax/length, platform-to-topic enforcement, token rotation, unique token reassignment, soft disable, reinstall identity, database reopen, and stale revision behaviour.

- [x] **Step 4: Implement preference/registration stores.**

The server, not a caller-supplied value, maps:

```text
ios     -> uk.co.ollie.ironroad
watchos -> uk.co.ollie.ironroad.watch
```

Never persist plaintext application keys. Token values are required for APNs but must be omitted from descriptions/errors and represented by a short hash in operator diagnostics.

- [x] **Step 5: Write failing lease/state-machine tests.**

Cover due ordering, bounded batch size, atomic non-overlapping concurrent
claims, joining the exact frozen presentation without duplicating prose in
`push_delivery`, lease expiry/reclaim after reopen, stale-worker CAS protection,
accepted terminal state, transient retry scheduling, permanent dead letter,
cancellation, terminal-time notification expiry, and old-410/new-token
revision safety.

- [x] **Step 6: Implement `SQLiteNotificationOutbox`.**

Claim in one short SQLite transaction and join the immutable event presentation
into `ClaimedPushDelivery`. Send outside it. Store attempts exactly once per
lease and use an injected retry policy with equal-jitter backoff capped at 900
seconds. No outbox method may touch ingest, XP, Energy, workout history, or
presentation content.

- [x] **Step 7: Verify and commit.**

```sh
swift test --filter SQLiteGameEventStoreTests
swift test --filter SQLiteNotificationPreferenceStoreTests
swift test --filter SQLiteDevicePushRegistrationStoreTests
swift test --filter SQLiteNotificationOutboxTests
swift test
git add Sources/IronroadPersistence Tests/IronroadPersistenceTests
git commit -m "Persist events device registrations and push delivery"
```

## Task 6: Expose authenticated outcome, preference, and device routes

**Files:**

- Modify: `Sources/IronroadServer/ServerConfiguration.swift`
- Modify: `Sources/IronroadServer/WebhookRouter.swift`
- Create: `Sources/IronroadServer/AppAuthenticator.swift`
- Create: `Tests/IronroadServerTests/OutcomeRouteTests.swift`
- Create: `Tests/IronroadServerTests/NotificationPreferenceRouteTests.swift`
- Create: `Tests/IronroadServerTests/DevicePushRouteTests.swift`
- Modify: `Tests/IronroadServerTests/ServerConfigurationTests.swift`

**Routes:** use the exact API matrix in the design authority:

```text
GET    /outcomes?state=unseen&limit=20       READ_API_KEY
GET    /outcomes/:eventID                    READ_API_KEY
POST   /outcomes/:eventID/seen               NOTIFICATION_WRITE_API_KEY
GET    /notification-preferences             READ_API_KEY
PUT    /notification-preferences             APP_WRITE_API_KEY
PUT    /devices/:installationID/push          NOTIFICATION_WRITE_API_KEY
DELETE /devices/:installationID/push          NOTIFICATION_WRITE_API_KEY
```

- [x] **Step 1: Write failing auth/configuration tests.**

Keep `APP_WRITE_API_KEY` mandatory and iPhone-only. Add mandatory
`NOTIFICATION_WRITE_API_KEY`; validate that all credentials are strong and
pairwise distinct, and redact them from errors. Implement the complete startup
truth table and numeric defaults/ranges above. `PUSH_ENABLED=false` still
creates pending shells and terminal outcomes, but no delivery rows or APNs
configuration.

- [x] **Step 2: Add constant-time scoped app authentication.**

Reuse the established bearer/API-key header grammar where sensible but give
read, app-write, and notification-write routes explicit middleware. A read key
must receive `401` on every write route; the notification key must receive
`401` on preference, Energy, and equipment writes; the app-write key must not
be accepted as an undocumented substitute on notification routes. Bound IDs,
JSON depth/size, token strings, app versions, and query limits before store
calls.

- [x] **Step 3: Write failing route matrices.**

For each route cover allowed method, exact JSON/ID/query contract, `401`,
`404`, `409`, and `503`. A pending shell is absent from lists and direct GET
returns `404`. Pin the request cap at 8 KiB. After first server-timestamped
acknowledgement, repeated seen requests return a value-equivalent outcome with
the same stored `seenAt`. A stale preference/token revision returns conflict
without mutation. Use `APIJSONCoding` explicitly and add golden HTTP bytes for
one terminal outcome—including frozen presentation—and one error.

- [x] **Step 4: Implement handlers and DTO mapping.**

Keep Hummingbird request/response details in the router layer and pass validated values to protocols. Do not expose APNs tokens in a GET route. Do not add the future drop/HealthKit routes.

- [x] **Step 5: Verify and commit.**

```sh
swift test --filter OutcomeRouteTests
swift test --filter NotificationPreferenceRouteTests
swift test --filter DevicePushRouteTests
swift test --filter ServerConfigurationTests
swift test
git add Sources/IronroadServer Tests/IronroadServerTests
git commit -m "Expose authenticated workout outcome APIs"
```

## Task 7: Add the APNs provider behind a narrow server-only adapter

**Files:**

- Modify: `Package.swift`
- Modify: `Package.resolved`
- Create: `Sources/APNsKit/APNsPushProvider.swift`
- Create: `Sources/APNsKit/APNsConfiguration.swift`
- Create: `Sources/APNsKit/APNsProviderPool.swift`
- Create: `Tests/APNsKitTests/APNsPushProviderTests.swift`
- Modify: `Sources/IronroadServer/ServerConfiguration.swift`
- Modify: `Tests/IronroadServerTests/ServerConfigurationTests.swift`

**Dependency:** add official `https://github.com/kylebrowning/APNSwift` at compatible major version 7, isolated to a new server-only `APNsKit` target. Neither `IronroadCore` nor either Apple app target may depend on it.

- [x] **Step 1: Add the package/targets and write failing adapter tests.**

Use an injected transport/client seam so tests never contact Apple. Pin:

- `POST /3/device/<token>` request mapping;
- exact `apns-topic`, `alert` push type, normal alert priority, terminal outcome
  time + 24h expiration;
- stored stable `apns-id` and <=64-byte collapse ID;
- `aps.alert` title/body and category verbatim from the frozen presentation,
  plus only `schema_version`, `event_id`, `route` custom keys;
- local rejection before send at >4,096 encoded bytes;
- sandbox/production environment selection through distinct clients/connections;
- response classification for success, transient/network, rate limit, provider-token expiry, unregistered token, token/topic mismatch, and permanent payload/configuration errors;
- token/key/error log redaction.

- [x] **Step 2: Implement configuration parsing.**

Read `APNS_TEAM_ID`, `APNS_KEY_ID`, and base64 private-key material at boot. Decode the private key in memory and never write it to disk or SQLite. Error messages may name a missing variable but must never include a value.

- [x] **Step 3: Implement `APNsPushProvider`.**

Translate only between repository-owned
`ClaimedPushDelivery`/`PushDeliveryResult` and APNSwift. Do not invoke the
content catalogue or modify stored title/body/category. Build a two-client
`APNsProviderPool` keyed by persisted environment; never cross sandbox and
production. Provider-auth expiry permits one immediate credential
refresh/retry; later policy belongs to `PushDeliveryService`.

- [x] **Step 4: Verify dependency isolation and commit.**

```sh
swift test --filter APNsPushProviderTests
swift test
swift package show-dependencies
git add Package.swift Package.resolved Sources/APNsKit Tests/APNsKitTests Sources/IronroadServer Tests/IronroadServerTests
git commit -m "Add a redacted APNs provider adapter"
```

## Task 8: Run durable deliveries as a lifecycle-managed background service

**Files:**

- Create: `Sources/IronroadServer/PushDeliveryService.swift`
- Create: `Tests/IronroadServerTests/PushDeliveryServiceTests.swift`
- Modify: `Sources/ironroad-server/Entrypoint.swift`
- Modify: `Sources/IronroadServer/BackgroundRunner.swift`
- Modify: `fly.toml`

**Interfaces:**

```swift
public struct PushDeliveryConstants: Sendable, Equatable
public struct PushRetryPolicy: Sendable
public struct PushDeliveryService: Service
```

- [x] **Step 1: Write failing service tests with a scripted provider.**

Prove success, transient backoff/jitter, rate limit, one auth refresh, permanent dead letter, conditional 410 disable, graceful cancellation, empty polling, bounded concurrency, expired-event cancellation, database reopen, and provider outage isolation.

Required named proofs:

- `testPendingDeliverySurvivesDatabaseReopenWithFrozenPresentation`
- `testTransientFailureUsesPinnedBackoffAndSurvivesRestart`
- `testStaleWorkerCannotMarkReclaimedDeliveryAccepted`
- `testOld410CannotDisableNewTokenRevision`
- `testAPNsOutageCannotFailCommittedIngest`

- [x] **Step 2: Implement the claim/send/complete loop.**

The loop atomically claims a configured batch, sends with bounded concurrency outside SQLite, then records each result using its exact lease ID. Cancellation stops new claims and waits a bounded time for in-flight calls. Empty queues use an injected polling interval, never busy-loop.

- [x] **Step 3: Wire service lifecycle in `Entrypoint`.**

At composition, inject `EnglishWorkoutOutcomeContentV1` into the Energy outcome
finalizer; no other production object constructs it. Construct one provider
pool (separate sandbox and production clients sharing only validated signing
material) and one outbox service beside `FailedWorkoutRetryService`.
`PUSH_ENABLED=false` injects `deliveryCreationEnabled=false`, omits
provider/worker construction, and leaves shell/final outcome persistence and
read APIs available. Startup fails before binding when enabled configuration is
incomplete.

- [x] **Step 4: Add Fly-safe defaults.**

Keep one always-on machine for timely delivery. Add only non-secret tuning
values to `fly.toml`; APNs credentials plus both write keys are Fly secrets. Do
not run a second unsynchronised timer in the HTTP route.

- [x] **Step 5: Verify and commit.**

```sh
swift test --filter PushDeliveryServiceTests
swift test --filter WebhookIngestTests
swift test
git add Sources Tests fly.toml
git commit -m "Deliver workout notifications from a durable outbox"
```

## Task 9: Extend the shared app client and secure configuration

**Files:**

- Modify: `Apps/Shared/ConnectionSettings.swift`
- Modify: `Apps/Shared/SkillsAPIClient.swift`
- Create: `Apps/Shared/WorkoutOutcomeClient.swift`
- Create: `Apps/Shared/NotificationInstallation.swift`
- Modify: `Apps/iOS/SettingsScreen.swift`
- Modify: `project.yml`
- Modify: `Ironroad.xcodeproj/project.pbxproj`
- Create: `AppsTests/Shared/WorkoutOutcomeClientTests.swift`
- Create: `AppsTests/Shared/NotificationInstallationTests.swift`

- [x] **Step 1: Add `IronroadTests` through XcodeGen, add it to the `Ironroad` scheme's testables, and write failing client tests.**

Use an injected `URLSession`/transport. Cover GET unseen/exact terminal outcome
with the read key, including the frozen content version/title/body/tokens, and
registration/seen PUT/POST/DELETE with the notification-write key while
preference PUT uses the app-write key. Prove either wrong-scope key receives
`401`. Cover 15-second timeout, HTTPS-origin enforcement, body bounds, pending
direct-event `404`, all response mappings, RFC 3339 dates, malformed contracts,
and secret-free errors.

- [x] **Step 2: Add a stable installation identity and pending-token state.**

Generate a UUID once and store it in Keychain with `AfterFirstUnlockThisDeviceOnly`. Keep iPhone and watch identities distinct. Persist the latest APNs token and registration revision locally so a failed upload retries on launch/foreground. A token is encoded as lowercase hexadecimal only at the boundary.

- [x] **Step 3: Add the scoped notification key without weakening the existing app-write boundary.**

The baseline already has a masked `APP_WRITE_API_KEY` field and stores it only
on iPhone. Add a separate masked Notification Write Key draft, bump the atomic
connection-profile schema, validate it, and store it with the URL/read/app-write
values. Copy only server URL, read key, and notification-write key to Watch;
prove the encoded Watch profile and application context contain no app-write
key. Preserve Cancel, swipe escape, validation-before-save, unchanged-value
no-op, migration from the current profile, and status-specific Keychain errors.
Never put any key in `UserDefaults` or preview fixtures.

Required proof: `testWatchNotificationProfileExcludesAppWriteKeyAndTokens`.

- [x] **Step 4: Implement clients and tests.**

Use `NOTIFICATION_WRITE_API_KEY` only for device registration/disable and seen
acknowledgement. Use the existing iPhone-only `APP_WRITE_API_KEY` for preference
replacement. Reads must continue working when only the read key is configured;
missing scoped keys disable only their documented mutations. Add redacted
request descriptions for diagnosability.

- [x] **Step 5: Regenerate/build and commit.**

```sh
xcodegen generate
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
git add Apps AppsTests project.yml Ironroad.xcodeproj
git commit -m "Add secure workout outcome app clients"
```

## Task 10: Register iPhone notifications and route foreground/tap events

**Files:**

- Modify: `Apps/iOS/Ironroad.entitlements` (preserve all existing HealthKit keys)
- Modify: `Apps/iOS/IronroadApp.swift`
- Modify: `Apps/iOS/HealthKitSleepClient.swift` (move the existing app delegate without changing its HealthKit launch behaviour)
- Create: `Apps/iOS/IronroadAppDelegate.swift`
- Create: `Apps/iOS/PhoneNotificationCoordinator.swift`
- Create: `Apps/iOS/PhoneOutcomeInbox.swift`
- Create: `Apps/iOS/PhoneWorkoutOutcomeScreen.swift`
- Create: `Apps/iOS/PhoneOutcomeBanner.swift`
- Create: `Apps/iOS/CachedNotificationEnvelope.swift`
- Modify: `Apps/iOS/PhoneRootScreen.swift`
- Modify: `Apps/iOS/PhoneHomeScreen.swift`
- Modify: `Apps/iOS/PhoneAdventureLogScreen.swift`
- Modify: `Apps/iOS/SettingsScreen.swift`
- Modify: `project.yml`
- Regenerate: `Ironroad.xcodeproj/project.pbxproj`
- Create: `AppsTests/iOS/PhoneNotificationCoordinatorTests.swift`
- Create: `AppsTests/iOS/PhoneOutcomeInboxTests.swift`

- [x] **Step 1: Write failing pure coordinator/inbox tests.**

Abstract `UNUserNotificationCenter`, app lifecycle, and API calls. Cover all
permission states, user-initiated prompt only, registration retry/token
rotation, foreground suppression plus one banner, repeated event-ID
deduplication, unseen ordering, one/2–3/4+ presentation rules, malformed route
fallback, fetch failure, already-seen explicit tap, and denied-permission
progression. Prove the banner/inbox/reveal render arbitrary valid stored
presentation fixtures without selecting or rewriting copy. Also prove
`aps.alert` title/body from a foreground or tapped notification is captured in
a bounded in-memory `CachedNotificationEnvelope` and never treated as outcome
authority.

- [x] **Step 2: Add capability and delegate plumbing.**

Add Push Notifications while preserving the baseline HealthKit entitlements.
Move the existing `IronroadAppDelegate` out of
`HealthKitSleepClient.swift` into its own file, retain the exact
`resumeBackgroundObservationIfEnabled()` launch call, then bridge
`UIApplicationDelegate` token callbacks and
`UNUserNotificationCenterDelegate` responses into a main-actor coordinator.
Register all Phase 1 categories/actions at launch. Never create a second app
delegate or request permission silently on cold launch.

- [x] **Step 3: Build the in-app experience.**

Use repository style primitives and supplied pixel assets:

- foreground stone banner with the stored title/body/icon/action tokens;
- durable outcome inbox/badge driven by server unseen count;
- exact-event navigation from push/action;
- short reveal of workout XP, per-skill XP, level transitions, then final facts;
- immediate Skip; final state remains readable;
- Reduce Motion shows final values without count-up, particles, flip, or parallax;
- no loot box when `reward` is null.

Acknowledgement occurs only after factual outcome content renders. A failed fetch shows title/body captured from the delivered `UNNotificationResponse` (including a cold-launch tap) plus `Connect to view the full result` and remains unseen. The envelope lives only for the current process, is capped at 20 entries, expires after 24 hours, and is discarded after a successful canonical fetch; it is not written to `UserDefaults` or treated as an event ledger.

- [x] **Step 4: Add Settings permission/preferences UI.**

Show true OS status, an explanatory enable button for `.notDetermined`, `Open System Settings` for denied/quiet states, six server preference toggles, save conflict handling, and retry state for an unregistered token. Do not imply that in-app toggles override OS permission.

- [x] **Step 5: Verify with simulator payload fixtures.**

Create checked-in `.apns` fixtures under `Apps/Fixtures/Notifications/` for summary, multi-level bench, zero XP, malformed metadata, and unknown event. Push each to the booted simulator and capture the system route plus foreground banner. Fixtures contain no real keys/tokens.

```sh
xcodegen generate
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

- [x] **Step 6: Commit.**

```sh
git add Apps AppsTests project.yml Ironroad.xcodeproj
git commit -m "Present workout outcomes on iPhone"
```

## Task 11: Register the independent Watch app and add the compact reveal

**Files:**

- Create: `Apps/watchOS/IronroadWatch.entitlements`
- Entry-point rename completed: `Apps/watchOS/IronroadWatchApp.swift` preserves the existing `IronroadWatchApp` entry-point type; the prior filename is retained only in Git history.
- Create: `Apps/watchOS/IronroadWatchAppDelegate.swift`
- Create: `Apps/watchOS/WatchNotificationCoordinator.swift`
- Create: `Apps/watchOS/WatchWorkoutOutcomeScreen.swift`
- Modify: `Apps/watchOS/WatchSkillGridScreen.swift`
- Modify: `project.yml`
- Regenerate: `Ironroad.xcodeproj/project.pbxproj`
- Create: `AppsTests/watchOS/WatchNotificationCoordinatorTests.swift`
- Create: `AppsTests/watchOS/WatchOutcomeReducerTests.swift`

- [x] **Step 1: Add `IronroadWatchTests` through XcodeGen, add it to the `IronroadWatch` scheme's testables, and write failing watch coordinator/reducer tests.**

Cover the Watch's own `notDetermined`/authorised/provisional/ephemeral/denied
permission states, user-initiated prompt only, independent installation
identity/token registration, no iPhone-token reuse, missing configuration,
foreground suppression, repeated event deduplication, route fallback,
one-screen-per-beat paging, Skip, Reduce Motion, connection failure, seen
acknowledgement, and haptic selection (none for zero XP, success for ordinary,
level-up for transition). A phone authorisation fixture must not silently mark
the Watch authorised.

- [x] **Step 2: Add the watch capability and notification delegate.**

Register the watch target with APNs under `uk.co.ollie.ironroad.watch` using
the watch app's own delegate/token callbacks. Upload the watch token with
platform `watchos`, its own installation identity/revision, and the scoped
notification-write key. WatchConnectivity remains bounded configuration
transfer only: it may carry the read and notification-write keys, but it must
not carry the app-write key, workout events, or APNs tokens.

The Watch queries its own notification settings and exposes its own compact
explanation/enable action in the existing Watch Settings surface. Do not prompt
at cold launch, infer permission from iPhone state, or re-prompt after denial.

- [x] **Step 3: Add system long-look and opened-app reveal.**

The short look remains Apple-controlled. Use the stored copy/category in the
notification and a data-driven native long-look/opened-app route. The Watch
contains no content catalogue and no copy-selection branches. The reveal is
glanceable: workout/whole XP, skill split, level transitions, final summary. It
never miniaturises the full phone panel or renders Phase 2 loot UI.

- [x] **Step 4: Verify simulator and build gates.**

Send the bench and malformed `.apns` fixtures to the booted watch simulator. Confirm exact route/fallback, legible layout on the supported 46 mm watch, and no duplicate local banner when foregrounded.

```sh
xcodegen generate
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
  -destination 'platform=watchOS Simulator,name=Apple Watch Series 11 (46mm)' test
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
  -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
swift test
```

- [x] **Step 5: Commit.**

```sh
git add Apps AppsTests project.yml Ironroad.xcodeproj
git commit -m "Present workout outcomes on Apple Watch"
```

## Task 12: Deploy, prove the real workout path, and document operations

**Files:**

- Modify: `README.md`
- Modify: `Apps/README.md`
- Modify: `HANDOVER.md`
- Modify: `.github/workflows/ci.yml`
- Modify: `docs/operations/production-runbook.md`
- Modify: `fly.toml` only if verified tuning differs
- Create: `docs/operations/push-notifications.md`
- Create: `scripts/verify-notifications.sh`

- [x] **Step 1: Write the operator runbook before changing production.**

Document, without values:

- enabling Push Notifications for both App IDs;
- installing automatic development profiles on a real iPhone/watch pair;
- creating one Apple token-auth key and base64-encoding it without terminal echo/history leakage;
- generating and rotating a distinct `APP_WRITE_API_KEY`;
- generating and independently rotating a distinct
  `NOTIFICATION_WRITE_API_KEY`, including the rule that only this scoped write
  key may be copied to Watch;
- exact Fly secret names: `APP_WRITE_API_KEY`, `NOTIFICATION_WRITE_API_KEY`,
  `APNS_TEAM_ID`, `APNS_KEY_ID`, `APNS_PRIVATE_KEY_BASE64`;
- sandbox versus production environment/topic checks;
- `PUSH_ENABLED` rollback behaviour;
- redacted delivery/dead-letter inspection;
- simulator fixture commands;
- token invalidation/re-registration and credential rotation;
- rollback that disables pushes without rolling back schema or XP.

- [x] **Step 2: Add a secret-safe verification script.**

`scripts/verify-notifications.sh` accepts server URL, read key, app-write key,
and notification-write key through the environment, never prints them, and
verifies health, the three-way auth matrix, default preferences, registration
validation, and unseen listing. Delivery state is inspected through the
redacted server logs/runbook command, not an undocumented HTTP endpoint. The
script must not call APNs with a fake production token.

- [x] **Step 3: Run all automated gates.**

```sh
swift test
xcodegen generate
git diff --exit-code -- Ironroad.xcodeproj
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
  -destination 'platform=watchOS Simulator,name=Apple Watch Series 11 (46mm)' test
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
  -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
swift build -c release --product ironroad-server
docker build -t ironroad-server:local .
git diff --check
```

Record counts and outputs in `HANDOVER.md`; do not paste secrets, device tokens, or signing-key material.

Local result on 2026-09-03: every available gate passed. The Docker command
was attempted but could not run because neither Docker nor an alternate local
container runtime is installed; CI retains the Linux image build and smoke
gate. The exact counts and output tails are recorded in `HANDOVER.md`.

- [ ] **Step 4 — OPERATOR TODO: Perform the Fly migration with push disabled.**

Deploy the additive schema and outcome routes with `PUSH_ENABLED=false`.
Verify existing totals/history/Energy/equipment are unchanged, the server is
healthy, unauthorised routes are `401`, and a controlled new webhook atomically
creates only a pending shell. Submit matching Energy evidence (or use a bounded
test deadline) and verify one terminal outcome/receipt with zero delivery rows.

- [ ] **Step 5 — OPERATOR TODO: Configure sandbox APNs and register real devices.**

Set secrets using Fly's secret mechanism, enable push, install a normally
signed build on the physical iPhone and paired Watch, grant notifications after
the in-app explanation, and verify two distinct active registrations/topics.
Inspect the transferred Watch profile and prove it contains the read and
notification-write keys but no `APP_WRITE_API_KEY`. Never use a
`CODE_SIGNING_ALLOWED=NO` build for this gate because Keychain and push
entitlements must be present.

- [ ] **Step 6 — OPERATOR TODO: Score one real Hevy workout end to end.**

With both apps closed:

1. finish the workout in Hevy;
2. prove no alert exists while Recovery Energy is pending;
3. allow phone evidence or deadline fallback to terminalise it;
4. observe one logical system alert at the device Apple chooses;
5. verify copy uses terminal effective XP/levels, stored content version, and no
   loot claim;
6. tap it and confirm exact workout outcome/drill-down;
7. confirm it becomes seen once on both clients;
8. replay the Hevy webhook and Energy submission and prove no second XP, event,
   presentation, receipt, or delivery;
9. temporarily disable provider networking, complete and terminalise a
   controlled fixture, restore it, and prove queued delivery resumes without
   rescoring or regenerating copy.

- [x] **Step 7: Final handoff and commit.**

Record:

- deployed Fly release and migration;
- automated gate counts;
- physical device/OS versions;
- event ID and redacted delivery states for the real proof;
- before/after total level;
- screenshots of system notification, iPhone reveal, and Watch reveal;
- rollback command and any operator-only TODO.

The implementation worker records Steps 4–6 as pending `OPERATOR TODO` unless the user separately authorises production/Apple-account mutation and provides the required physical devices. Those external steps do not block code review or merge; they do block claiming the feature is operational in production.

```sh
git add README.md Apps/README.md HANDOVER.md docs/operations scripts/verify-notifications.sh fly.toml
git commit -m "Document completed workout notification operations"
```

## Required final safety audit

Before declaring the workstream complete, a reviewer who did not implement the relevant code must answer every row with evidence:

| Scenario | Pass condition |
|---|---|
| Initial score fails at event shell | no award/base XP/history/best/Energy/equipment/event state exists |
| Initial score succeeds | one pending shell; no public outcome/presentation/receipt/delivery exists |
| Terminal write fails after Energy update | Energy and shell remain pending; no partial public rows exist |
| Complete evidence and timeout race | one terminal Energy winner, outcome, presentation, and receipt |
| Server crashes after terminal commit/before APNs | pending delivery survives; XP is not rescored and copy is not regenerated |
| APNs accepts then server crashes | a transport retry may occur, but clients display one event ID |
| APNs is unavailable | webhook/XP/log remain successful and outcome remains readable |
| Same Hevy webhook/Energy submission repeats | one award, event identity, terminal outcome, presentation, receipt, and per-registration delivery |
| Content catalogue is replaced | old outcomes/push retries retain stored copy; new outcomes use new version |
| Both device tokens exist | distinct token/topic rows share one logical event/copy |
| Watch configuration is encoded/transferred | it contains server URL, read key, and notification-write key; it contains no app-write key or APNs token |
| Token rotates during a lease | old failure cannot disable the new revision |
| User denies permission | no repeat prompt; unseen outcomes and progression continue |
| App is foreground | system banner suppressed; one in-app banner queued |
| Push metadata is malformed | safe inbox fallback; no route injection or acknowledgement |
| Payload exceeds 4,096 bytes | rejected locally before network; redacted dead letter |
| Logs are inspected | no key, token, or private-key material appears |
| Reduce Motion is on | final facts appear immediately with restrained/no animation |
| Phase boundary is searched | no active-workout Live Activity, Hevy app polling, reward reveal, HealthKit ingestion, or background-push production code exists |

## RUNBOOK DELTA

Disposition: required. Task 12 must add `docs/operations/push-notifications.md` and update both READMEs/HANDOVER before code-complete handoff. It must name secret variables only, include the exact redacted inspection and rollback procedures, and leave Apple portal, Fly secret mutation, deploy, and physical-device proof visibly marked `OPERATOR TODO` until separately authorised.

## Definition of done

### Code-complete handoff

- All twelve task commits exist and contain their production call site plus tests.
- All canonical gates pass from a clean checkout.
- Migration works both on an empty database and a copy of the named
  Energy/equipment baseline database.
- The bench fixture produces effective whole alert XP `497`, `452`, `339`, and
  `113` at the four stored Energy rationals, with exact level transitions for
  each case.
- Pending Energy exposes no outcome, receipt, copy, badge, banner, or delivery.
- A replacement test catalogue changes future copy only; existing outcomes and
  retries retain their frozen presentation.
- The server records and retries push intent without coupling delivery to ingest success.
- The app never polls Hevy and Phase 1 never fabricates loot.
- The runbook permits another operator to rotate credentials, inspect redacted failures, disable push safely, and repeat the proof.

### Operationally complete

- Implementation is based on
  `4aa289cb38df059ad66b30160d32e831c3012b9b`, v9 remains the next migration at
  claim time, and XcodeGen remains available.
- The separately authorised operator completes Task 12 Steps 4–6.
- A normally signed physical iPhone and paired Apple Watch complete the end-to-end proof.
- Fly release/event/delivery evidence and rollback state are recorded without secrets.

## Self-Review

- **Spec coverage:** pending-shell and terminal Energy truth are Tasks 2–4;
  durable feed/registration/outbox are Tasks 5–8; secure client configuration,
  push routing, banners, inbox, and reveals are Tasks 9–11; operations are Task
  12. Reward, HealthKit ingestion, silent wake, and Live Activity remain
  explicitly deferred.
- **Safety invariants:** the Binding write and failure rules plus Required final
  safety audit bind every initial-score, terminalisation, registration,
  preference, receipt, lease, provider, credential-transfer, and retry state to
  named tests.
- **Tests are load-bearing:** each behaviour task starts with the missing-type,
  missing-table, missing-route, missing-capability, or missing-render test and
  names the expected old-code failure before implementation.
- **Wired end to end:** the production call-site map above names every producer
  and consumer; Tasks 1, 2, 5, 7, and 9 may not be marked complete in the final
  PR unless their later named call sites are present and tested.
- **Gates:** run the exact full commands in Task 12 Step 3 and paste their real
  output tails/counts into `HANDOVER.md`.
- **Docs/runbook:** operator-facing changes require the repo-local RUNBOOK DELTA
  in Task 12. No external Foundry runbook PR is configured for this repository.
- **Dependencies:** no unmerged code dependency, no wave tag, and no blocking
  product question. The world-map shell is a named merge-overlap only and has
  a Task 10 rebase/integration rule above. Apple portal/Fly mutation and
  physical-device proofs remain explicit `OPERATOR TODO` items and do not
  authorise production changes.

## HANDOFF NOTES

- **Current phase:** Tasks 1–12 are code-complete and independently audited;
  the feature is not operationally deployed.
- **Next concrete step:** a separately authorised operator completes Task 12
  Steps 4–6 using `docs/operations/push-notifications.md`.
- **Decisions taken:** completed-workout only; terminal Energy owns public
  outcomes; one frozen swappable content snapshot; `APP_WRITE_API_KEY` remains
  iPhone-only; scoped `NOTIFICATION_WRITE_API_KEY` goes to phone and Watch.
- **Verification:** 562 Swift tests across 82 suites, 35 iPhone unit tests plus
  one UI smoke test, 12 Watch unit tests, both generic compile gates, generated
  project checks, and the release server build pass. The Docker gate was
  attempted but no local container runtime is installed; CI owns that gate.
- **Known failing tests:** none.
- **Dependencies/operator TODOs:** Task 12 Steps 4–6—Apple App ID/profile work,
  Fly migration/secrets/deploy, and physical iPhone/Watch proof—require
  separate operator authority and remain unchecked.

Phase 2 may map the baseline's already-decided hidden `equipment_drop` into an
idempotent sealed open/reveal contract, then populate
`WorkoutOutcomePayload.reward`. It must not change Energy finality, APNs
identity, event receipt, frozen historical copy, or reroll on open.

Phase 3 may add HealthKit observers, anchored queries, a local derived-award queue, and `POST /health-outcomes`. It must exclude strength workouts that Hevy can mirror into Apple Health, upload no raw samples/routes/body mass, and reuse the same server outcome/outbox and client reveal path.

Neither later phase is authorised by this plan.
