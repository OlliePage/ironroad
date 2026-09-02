# [Size L] Live Workout Notifications — Phase 1 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: use the repository's plan-execution workflow and implement this plan task by task. Mark each checkbox only after its named proof passes. Keep production and test changes in the same commit.

**Status:** Ready for implementation on the committed MVP baseline. XcodeGen remains a declared tool prerequisite before Task 8.

**Date:** 2026-09-02

**Design authority:** `docs/superpowers/plans/2026-09-02-live-workout-outcomes-design.md`

**Prerequisites:** `Depends on: e163c3d` (`Build the live iPhone and Watch experience`), which includes server commit `b11cc38`.

**Goal:** A confirmed Hevy completion payload containing `{"workoutId":"…"}` creates one durable workout outcome in the same transaction as XP, then gives the user a reliable, game-styled XP/level-up notification and reveal on iPhone and Apple Watch without either app polling Hevy.

**Architecture:** Extend the existing authoritative SQLite score commit into a transactional outcome/outbox commit. A lifecycle-managed worker sends small APNs alerts after the transaction and retries independently of workout ingest. Both Apple targets register their own device tokens. A shared event feed remains the source of truth when APNs is late or absent, and clients fetch the exact immutable outcome before presenting or acknowledging it.

**Tech stack:** Swift 6, Hummingbird 2.26, GRDB 7.11, ServiceLifecycle, APNSwift 7.x, SwiftUI, UserNotifications, WatchConnectivity, swift-testing, XcodeGen, Fly.io.

## Baseline dependency and execution wave

**Wave 1 — dependency resolved.** Start from `e163c3d` or a primary branch containing it. That commit contains the live iPhone/watch read path and follows `b11cc38`, which contains the server-ingest, persistence, and workout scoring foundation. Baseline evidence is 317 passing tests across 48 suites plus successful generic iOS/watchOS simulator builds.

**Tool prerequisite:** XcodeGen is not installed in the authoring environment. Before the first project-generation task, the operator must make `xcodegen` available or document the repository-approved invocation. The builder must not hand-edit the generated project and claim it is synchronised with `project.yml`.

## Phase boundary

This plan implements notification transport and XP/level presentation for existing Hevy webhook scoring only.

It must ship all of the following:

- one immutable `WorkoutOutcomePayload` per newly scored Hevy workout;
- exact server-computed before/after levels for all awarded skills;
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

1. Finish a new workout in Hevy with Fitness XP closed. Hevy calls the existing Fly webhook; neither Apple app initiates a Hevy request.
2. XP, workout drill-down, rolling bests, the outcome, its unseen receipt, and any initial push intents either all commit or all roll back.
3. The webhook still acknowledges valid deliveries within its existing five-second contract; APNs is never called on that request path.
4. A notification states the workout's whole XP and the highest-priority enabled level-up fact. One workout never fans out into several visible skill alerts.
5. Tapping it opens the exact outcome. A malformed or unknown route opens a safe inbox and acknowledges nothing.
6. With Fitness XP foregrounded, the app shows one in-app stone banner and suppresses the duplicate system banner.
7. If APNs fails or notification permission is denied, progression remains committed and the unseen outcome appears on the next app foreground.
8. The iPhone and watch register distinct tokens/topics. A stale APNs rejection cannot disable a newer token revision.
9. The current bench fixture remains exact: Chest `1 -> 4`, Triceps `1 -> 2`, total level `15 -> 19`, notification `+452 XP`.
10. A real iPhone plus paired Apple Watch receives and opens a sandbox notification from the deployed Fly service before this phase is considered operationally complete.

## Global implementation constraints

- Read `HANDOVER.md`, both completed MVP plans, and the design authority before editing.
- Preserve append-only XP. Never update/delete `xp_event` or recompute an old award.
- Preserve webhook idempotency on `(workoutID, kind)`. A recovered duplicate must not create a second outcome or delivery.
- Persist push intent in the score transaction; perform APNs network I/O only after it commits.
- APNs is at-least-once transport. Event identity and receipts provide deduplication; do not promise exactly-once display.
- `READ_API_KEY` remains read-only. All PUT/POST/DELETE routes in this plan require a separately generated `APP_WRITE_API_KEY`.
- Never log an APNs token, read/write key, Hevy key, webhook secret, or APNs private key. Tests must inspect emitted log metadata.
- Both credentials remain Keychain-only on Apple devices and are copied to the paired watch using the existing latest-state WatchConnectivity configuration path.
- Use the canonical fifteen-skill `Skill.allCases` order, including Forearms.
- Use UK English in user-facing copy.
- Keep visible APNs JSON below 4,096 bytes before handing it to the provider.
- Do not add `remote-notification` background mode. Foreground fetch and visible-alert taps are sufficient for this phase.
- Use injected clock, jitter, UUID/event-ID generation, and provider clients in tests. Do not sleep or contact APNs in a test.
- New SQLite mutations need explicit transaction boundaries, uniqueness constraints, and restart proofs.
- Update `project.yml` first for Xcode target/capability changes, regenerate the `.xcodeproj`, and keep both files in the same commit.
- Keep the canonical gates green after every task:

```sh
swift test
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXP \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXPWatch \
  -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

## Binding write and failure rules

| Boundary | Must commit together | Must remain outside | Idempotency / stale guard | Required proof |
|---|---|---|---|---|
| Hevy score | XP marker/rows, workout history, rolling bests, outcome, skill awards, unseen receipt, eligible delivery intents | APNs requests | award key, event source key, delivery unique key | injected insert failure rolls every row back |
| Device token upload | current token, topic/environment, monotonic revision | OS permission request | expected revision and exact token revision | old callback/410 cannot overwrite or disable current token |
| Preference save | complete exact preference document and revision | OS authorisation state | compare-and-swap revision | stale/unknown-key write is rejected |
| Delivery claim | lease ID, expiry, attempt number | provider network call | lease compare-and-swap | expired lease reclaims after database reopen |
| Provider result | accepted/retry/dead-letter transition | workout/XP/ingest state | exact lease and registration revision | APNs outage cannot fail or rescore ingest |
| Outcome seen | null-to-timestamp receipt change | deletion or score mutation | event ID, monotonic update | retry returns the same outcome |

## Exact Phase 1 API and identifier contract

All new dates use one `FitnessXPCore.APIJSONCoding` codec: UTC RFC 3339 with exactly millisecond precision when encoding (`2026-09-02T08:00:00.000Z`), accepting that form and whole-second RFC 3339 when decoding. Existing endpoints must not silently change encoding; golden tests pin both old and new routes. New route error responses use `{"error":{"code":"stable_snake_case","message":"UK English text"}}` and contain no secrets.

Identifiers and bounds:

| Value | Grammar / bound |
|---|---|
| `eventID` | `evt_` plus 32 lowercase hexadecimal UUID digits; 36 characters total |
| `installationID` | canonical lowercase hyphenated UUID; 36 characters |
| `workoutID` | existing non-empty trimmed contract, maximum 256 UTF-8 bytes |
| APNs token | lowercase hexadecimal, even length, 2...512 characters; never assume a fixed Apple token size |
| app version | printable ASCII, 1...64 characters |
| list limit | integer 1...50, default 20 |

`GET /outcomes?state=unseen&limit=20` supports only `state=unseen` in schema v1. It sorts by `(occurredAt ASC, eventID ASC)` and returns:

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

The response is `{"schemaVersion":1,"installationID":"…","platform":"ios","environment":"sandbox","topic":"uk.co.ollie.fitnessxp","revision":1,"enabled":true,"appVersion":"0.1.0"}` and never echoes the token. `DELETE /devices/:installationID/push` requires exactly `{"schemaVersion":1,"platform":"ios","expectedRevision":1,"token":"<current lowercase hexadecimal>"}` and returns `204`; a token or revision mismatch is `409` and does not disable anything.

## Startup configuration truth table

`PUSH_ENABLED` defaults to `false`. `APP_WRITE_API_KEY` is required for this phase in both modes because seen/preferences/registration are real app writes. It must differ from every read/Hevy credential. APNs signing values are forbidden from logs in both modes.

| `PUSH_ENABLED` | APNs signing values | Startup | Score transaction | Worker |
|---:|---|---|---|---|
| `false` | absent or present | succeeds without parsing private-key material | outcome/receipt yes; delivery rows zero even when registrations exist | not constructed; pre-existing rows remain durable |
| `true` | all valid | succeeds | outcome/receipt plus eligible delivery rows | sandbox and production provider clients start |
| `true` | any missing/invalid | fails before binding HTTP | no write | not started |

Pin these defaults and accepted ranges: batch size 20 (`1...100`), poll interval 2 s (`0.25...60`), lease TTL 30 s (`5...300`), maximum concurrency 4 (`1...16`), maximum attempts 20 (`1...100`), shutdown timeout 10 s (`1...60`). The same token-auth key may back two APNs clients, but sandbox and production base URLs/connections remain distinct and delivery dispatch selects by the persisted environment.

## Task 1: Add the shared outcome, route, preference, and presentation contract

**Files:**

- Create: `Sources/FitnessXPCore/WorkoutOutcome.swift`
- Create: `Sources/FitnessXPCore/WorkoutOutcomePresentation.swift`
- Create: `Sources/FitnessXPCore/APIJSONCoding.swift`
- Test: `Tests/FitnessXPCoreTests/WorkoutOutcomeTests.swift`
- Test: `Tests/FitnessXPCoreTests/WorkoutOutcomePresentationTests.swift`
- Test: `Tests/FitnessXPCoreTests/APIJSONCodingTests.swift`

**Interfaces:**

```swift
public struct WorkoutOutcomePayload: Codable, Sendable, Equatable
public struct WorkoutOutcomeSkillAward: Codable, Sendable, Equatable
public enum WorkoutOutcomeSource: String, Codable, Sendable
public enum WorkoutOutcomeReward: Codable, Sendable, Equatable
public struct NotificationPreferenceSet: Codable, Sendable, Equatable
public struct NotificationPreferencesPayload: Codable, Sendable, Equatable
public enum WorkoutOutcomeRoute: Sendable, Equatable
public struct WorkoutOutcomePresentation: Sendable, Equatable
public func validateWorkoutOutcome(_ outcome: WorkoutOutcomePayload) throws
```

The exact JSON keys and presentation precedence are binding in the design authority. `WorkoutOutcomeReward` may reserve/decode a `.sealed(dropID:)` wire shape for future compatibility, but the Phase 1 production resolver rejects or never constructs it and every persisted production outcome is `reward: null`. Add a negative production-factory test. Do not add opened-item fields or emit the reward-ready category.

- [ ] **Step 1: Write failing wire-validation tests.**

Cover round-trip encoding, schema version 1, stable camel-case keys, unknown source/version, invalid IDs/timestamps, non-finite or negative XP, duplicate/out-of-order skills, total-XP reconciliation, inconsistent level/XP transitions, a decreasing total level, and the exact `reward: null` Phase 1 encoding. Prove every `Skill.allCases` value is accepted once and Forearms is in canonical order. Add golden codec tests for millisecond/whole-second RFC 3339 decode, canonical millisecond encode, Linux/Darwin equivalence, and rejection of numeric or locale-dependent dates.

Run:

```sh
swift test --filter WorkoutOutcomeTests
```

Expected failure: missing outcome types and validator.

- [ ] **Step 2: Implement immutable wire models and validation.**

Use the existing `LevelCurve` and `WorkoutHistoryConstants` tolerance rather than copying maths. Implement the exact `APIJSONCoding` contract above and use it explicitly in every new server route and app client; there is no pre-existing ISO-8601 codec to reuse. Level transitions store cumulative `totalXPBefore/After` and `levelBefore/After`; they do not infer a historical transition on-device.

- [ ] **Step 3: Write failing presentation, preference, and route tests.**

Pin:

- the bench fixture title `4 levels gained!` and body `Chest 1 → 4 · Triceps 1 → 2 · +452 XP.`;
- ordinary summary, single level, multiple skills, milestones 10/20/.../90/92/99, exact zero-XP diagnostics, and level-99 XP;
- preference precedence and no-push when every eligible category is disabled;
- whole-XP flooring and en-GB grouping;
- two-skill truncation with canonical tie-breaking;
- valid `fitnessxp://outcomes/<eventID>` parsing and safe fallback for malformed/unknown routes.

Run:

```sh
swift test --filter WorkoutOutcomePresentationTests
```

Expected failure: presentation and route functions do not exist.

- [ ] **Step 4: Implement the one canonical presenter.**

Only `WorkoutOutcomePresentation.make(outcome:preferences:)` may select category, title, body, or route. Server, iPhone, and watch consume its result. Add category/action constants here so the three consumers cannot drift.

- [ ] **Step 5: Run the focused and full core suites.**

```sh
swift test --filter WorkoutOutcome
swift test
```

- [ ] **Step 6: Commit.**

```sh
git add Sources/FitnessXPCore Tests/FitnessXPCoreTests
git commit -m "Add the canonical workout outcome contract"
```

## Task 2: Add the notification persistence migration and server protocols

**Files:**

- Modify: `Sources/FitnessXPPersistence/Database.swift`
- Modify: `Sources/FitnessXPServer/Stores.swift`
- Create: `Sources/FitnessXPServer/WorkoutOutcomes.swift`
- Create: `Sources/FitnessXPServer/PushNotifications.swift`
- Modify: `Tests/FitnessXPPersistenceTests/DatabaseTests.swift`
- Modify: `Tests/FitnessXPServerTests/StoresTests.swift`

**Migration:** `v3-workout-outcomes-and-push` creates the six Phase 1 tables from the design:

- `game_event`;
- `game_event_skill_award`;
- `event_receipt`;
- `notification_preference`;
- `device_push_registration`;
- `push_delivery`.

Do not create `loot_drop`, `loot_reveal`, inventory, pet, or HealthKit tables in this phase.

The migration is fully additive and uses these exact logical columns (SQLite naming is snake case; timestamps are finite Unix seconds internally):

| Table | Columns and constraints |
|---|---|
| `game_event` | `event_id` PK, `schema_version=1`, `source='hevy'`, `source_workout_id`, nullable `workout_id` FK to `workout_log`, `workout_title`, `occurred_at`, `total_xp>=0`, `total_level_before/after` in `15...1485`, `created_at`; unique `(source,source_workout_id,schema_version)` |
| `game_event_skill_award` | `event_id` FK restrict, `ordinal` in `0..<15`, checked `skill`, `xp_awarded>0`, `total_xp_before>=0`, `total_xp_after>=total_xp_before`, `level_before/after` in `1...99`; PK `(event_id,skill)`, unique `(event_id,ordinal)` |
| `event_receipt` | `event_id` PK/FK restrict, nullable `seen_at`, `created_at`; store API exposes only null -> first timestamp |
| `notification_preference` | singleton PK checked to 1, `schema_version=1`, six checked Boolean columns, `revision>=1`, `updated_at` |
| `device_push_registration` | `installation_id`, checked `platform`, checked `environment`, derived checked `topic`, token BLOB, `revision>=1`, `app_version`, `enabled` Boolean, `updated_at`; PK `(installation_id,platform)`, partial unique active `(environment,topic,token)` |
| `push_delivery` | `delivery_id` PK, `event_id` FK, registration composite FK plus `registration_revision`, selected `category/title/body/custom_payload_json`, stable UUID `apns_id`, <=64-byte `collapse_id`, checked state, `attempts>=0`, `due_at`, nullable `lease_id/lease_expires_at/accepted_at/failure_code`, `created_at`, `expires_at`; unique `(event_id,installation_id,platform)` |

Add due-work index `(state,due_at,expires_at)`, event-order index `(occurred_at,event_id)`, unseen index through `event_receipt(seen_at,event_id)`, and registration active index `(enabled,environment,platform)`. Migration tests inspect the actual SQL constraints and query plans rather than only checking table names.

**Required protocols and values:**

```swift
public struct ScoredWorkoutCommit: Sendable
public struct CommittedWorkoutOutcome: Sendable, Equatable
public protocol WorkoutOutcomeResolving: Sendable
public protocol WorkoutOutcomeStore: Sendable
public protocol NotificationPreferenceStore: Sendable
public protocol DevicePushRegistrationStore: Sendable
public protocol NotificationOutbox: Sendable
public protocol PushProvider: Sendable
public struct ClaimedPushDelivery: Sendable, Equatable
public enum PushDeliveryResult: Sendable, Equatable
```

- [ ] **Step 1: Write failing migration tests.**

Open a database at v2, migrate it, and assert all columns, foreign keys, checks, indexes, and unique constraints. Assert old XP/history rows remain byte-equivalent and have no synthetic events. Assert the singleton default preference document is version 1 with the six keys defined by the design.

Run:

```sh
swift test --filter DatabaseTests
```

Expected failure: migration/table lookup fails.

- [ ] **Step 2: Add the migration.**

Store immutable outcome fields relationally, with skill awards in canonical rows. Keep receipt state separate. `push_delivery` must store a stable APNs UUID, collapse ID, selected category/title/body, registration revision, attempts, due/lease timestamps, state, and redacted failure classification. Enforce legal state/platform/environment values with checks.

- [ ] **Step 3: Write failing protocol/in-memory-double tests.**

Exercise exact-key preference replacement, monotonic seen acknowledgement, token revision conflicts, delivery uniqueness, and lease compare-and-swap semantics through server-owned protocols. No test outside `FitnessXPPersistenceTests` may import GRDB.

- [ ] **Step 4: Add domain values, errors, and protocols.**

Keep Hummingbird, GRDB, APNSwift, UserNotifications, and platform APIs out of these interfaces. Errors must distinguish validation, not-found, conflict, transient storage, and permanent provider failure without carrying secrets.

- [ ] **Step 5: Verify and commit.**

```sh
swift test --filter DatabaseTests
swift test --filter StoresTests
swift test
git add Sources/FitnessXPServer Sources/FitnessXPPersistence Tests
git commit -m "Define workout outcome and push persistence boundaries"
```

## Task 3: Extend the score commit into one atomic outcome/outbox transaction

**Files:**

- Modify: `Sources/FitnessXPServer/ScoringWorkoutProcessor.swift`
- Modify: `Sources/FitnessXPPersistence/SQLiteStores.swift`
- Modify: `Tests/FitnessXPServerTests/ScoringWorkoutProcessorTests.swift`
- Modify: `Tests/FitnessXPPersistenceTests/SQLiteStoresTests.swift`
- Modify: `Tests/FitnessXPPersistenceTests/ScoringPersistenceIntegrationTests.swift`

**Production write owner:** `ScoringWorkoutProcessor.processSerially(workoutID:)` constructs one `ScoredWorkoutCommit`; the existing `SQLiteWorkoutScoreStore.commit(_:)` in `SQLiteStores.swift` remains the one and only production writer that crosses the award/outcome boundary. `SQLiteGameEventStore` from Task 4 is read/acknowledgement-only and must not create an outcome. Update `SplitWorkoutScoreStore`, all in-memory/test conformers, `ScoringWorkoutProcessorTests`, `SQLiteStoresTests`, and `ScoringPersistenceIntegrationTests` for the new signature in this same task.

- [ ] **Step 1: Pin the failing bench transition test.**

Start all fifteen skills at level 1, score the repository's existing `100 kg × 5` bench fixture, and expect:

```text
Chest       0 -> 340.09717950828417 XP, level 1 -> 4
Triceps     0 -> 112.23206923773378 XP, level 1 -> 2
Total level 15 -> 19
Outcome XP  452.32924874601795
Push XP     452
```

Expected failure: score commit returns no outcome and persists no event.

- [ ] **Step 2: Replace the multi-argument score write with `ScoredWorkoutCommit`.**

It carries workout display/history, awarded XP, occurrence time, kind, and rolling bests. Change `WorkoutScoreStore.commit` to return `CommittedWorkoutOutcome`; test-only split stores may return a deterministic in-memory outcome but must not be used in production.

- [ ] **Step 3: Implement the production transaction.**

Inside one `database.writer.write`:

1. claim `(workoutID, kind)`;
2. read all fifteen pre-award earned/granted totals;
3. validate and write XP rows;
4. write immutable workout drill-down and rolling bests;
5. calculate exact post-award totals/levels through the pure resolver;
6. insert one `game_event`, canonical skill rows, and unseen receipt;
7. read the current preference revision and active compatible registrations;
8. call the canonical presenter once;
9. insert at most one `push_delivery` per active installation/platform when presentation is enabled;
10. return the rehydrated committed outcome after the transaction succeeds.

Generate event/APNs identifiers through injected closures. Inject `deliveryCreationEnabled` from validated `PUSH_ENABLED` configuration into this writer: when false, active registrations still yield zero delivery rows while the event/receipt commits. A duplicate award throws the existing `DuplicateXPAppend`; it does not insert anything new. Existing pre-v3 awards remain legacy and are not synthesised.

- [ ] **Step 4: Add failpoint rollback tests.**

Add an internal test seam `SQLiteScoreCommitFailpoint` with named phases after award claim, XP rows, history, bests, event, skill rows, receipt, and delivery rows. For each injected failure, reopen the database and prove none of those rows committed. The default production value is `.none` and no environment variable exposes it. Also prove a crash/retry after a successful commit leaves exactly one award, outcome, receipt, and delivery.

Required named proofs:

- `testScoreCommitRollsBackXPOutcomeAndOutboxTogether`
- `testRecoveredDuplicateHasOneAwardEventAndDelivery`
- `testPairedDevicesShareOneEventAndPayload`
- `testNoRegisteredDeviceStillCreatesUnseenOutcome`
- `testDisabledPreferencesCreateNoDeliveryButKeepOutcome`
- `testPushDisabledCreatesOutcomeAndNoDeliveryForActiveDevice`
- `testPhaseOneResolverAlwaysPersistsRewardNull`

- [ ] **Step 5: Verify and commit.**

```sh
swift test --filter ScoringWorkoutProcessorTests
swift test --filter SQLiteStoresTests
swift test --filter ScoringPersistenceIntegrationTests
swift test
git add Sources Tests
git commit -m "Commit workout outcomes with scored XP"
```

## Task 4: Implement SQLite event, preference, registration, and outbox stores

**Files:**

- Create: `Sources/FitnessXPPersistence/SQLiteGameEventStore.swift`
- Create: `Sources/FitnessXPPersistence/SQLiteNotificationPreferenceStore.swift`
- Create: `Sources/FitnessXPPersistence/SQLiteDevicePushRegistrationStore.swift`
- Create: `Sources/FitnessXPPersistence/SQLiteNotificationOutbox.swift`
- Create: `Tests/FitnessXPPersistenceTests/SQLiteGameEventStoreTests.swift`
- Create: `Tests/FitnessXPPersistenceTests/SQLiteNotificationPreferenceStoreTests.swift`
- Create: `Tests/FitnessXPPersistenceTests/SQLiteDevicePushRegistrationStoreTests.swift`
- Create: `Tests/FitnessXPPersistenceTests/SQLiteNotificationOutboxTests.swift`

- [ ] **Step 1: Write failing event/receipt tests.**

Cover oldest-first unseen pagination with a hard maximum, exact ID lookup, unknown ID, relational rehydration in `Skill.allCases` order, idempotent/monotonic seen acknowledgement, database reopen, and corruption rejection.

- [ ] **Step 2: Implement `SQLiteGameEventStore`.**

Return immutable payloads. `markSeen` may only move `seen_at` from null to the first valid timestamp. It returns the stored event and never mutates score rows.

- [ ] **Step 3: Write failing preference and registration tests.**

Cover exact six-key decoding, default row, CAS conflict, token syntax/length, platform-to-topic enforcement, token rotation, unique token reassignment, soft disable, reinstall identity, database reopen, and stale revision behaviour.

- [ ] **Step 4: Implement preference/registration stores.**

The server, not a caller-supplied value, maps:

```text
ios     -> uk.co.ollie.fitnessxp
watchos -> uk.co.ollie.fitnessxp.watch
```

Never persist plaintext application keys. Token values are required for APNs but must be omitted from descriptions/errors and represented by a short hash in operator diagnostics.

- [ ] **Step 5: Write failing lease/state-machine tests.**

Cover due ordering, bounded batch size, atomic non-overlapping concurrent claims, lease expiry/reclaim after reopen, stale-worker CAS protection, accepted terminal state, transient retry scheduling, permanent dead letter, cancellation, notification expiry, and old-410/new-token revision safety.

- [ ] **Step 6: Implement `SQLiteNotificationOutbox`.**

Claim in one short SQLite transaction. Send outside it. Store attempts exactly once per lease and use an injected retry policy with equal-jitter backoff capped at 900 seconds. No outbox method may touch `ingest`, `xp_award`, `xp_event`, or workout history.

- [ ] **Step 7: Verify and commit.**

```sh
swift test --filter SQLiteGameEventStoreTests
swift test --filter SQLiteNotificationPreferenceStoreTests
swift test --filter SQLiteDevicePushRegistrationStoreTests
swift test --filter SQLiteNotificationOutboxTests
swift test
git add Sources/FitnessXPPersistence Tests/FitnessXPPersistenceTests
git commit -m "Persist events device registrations and push delivery"
```

## Task 5: Expose authenticated outcome, preference, and device routes

**Files:**

- Modify: `Sources/FitnessXPServer/ServerConfiguration.swift`
- Modify: `Sources/FitnessXPServer/WebhookRouter.swift`
- Create: `Sources/FitnessXPServer/AppAuthenticator.swift`
- Create: `Tests/FitnessXPServerTests/OutcomeRouteTests.swift`
- Create: `Tests/FitnessXPServerTests/NotificationPreferenceRouteTests.swift`
- Create: `Tests/FitnessXPServerTests/DevicePushRouteTests.swift`
- Modify: `Tests/FitnessXPServerTests/ServerConfigurationTests.swift`

**Routes:** use the exact API matrix in the design authority:

```text
GET    /outcomes?state=unseen&limit=20       READ_API_KEY
GET    /outcomes/:eventID                    READ_API_KEY
POST   /outcomes/:eventID/seen               APP_WRITE_API_KEY
GET    /notification-preferences             READ_API_KEY
PUT    /notification-preferences             APP_WRITE_API_KEY
PUT    /devices/:installationID/push          APP_WRITE_API_KEY
DELETE /devices/:installationID/push          APP_WRITE_API_KEY
```

- [ ] **Step 1: Write failing auth/configuration tests.**

`APP_WRITE_API_KEY` is mandatory for Phase 1, independently validated from `READ_API_KEY`, never equal to the Hevy key/webhook secret, and redacted from errors. Implement the complete startup truth table and numeric defaults/ranges above. `PUSH_ENABLED=false` records outcomes without delivery rows or APNs configuration.

- [ ] **Step 2: Add constant-time app authentication.**

Reuse the established bearer/API-key header grammar where sensible but give read and write routes explicit middleware. A read key must receive `401` on every write route. Bound IDs, JSON depth/size, token strings, app versions, and query limits before store calls.

- [ ] **Step 3: Write failing route matrices.**

For each route cover allowed method, the exact JSON/ID/query contract above, `401`, `404`, `409`, and `503`. Pin the request cap at 8 KiB. After the first server-timestamped acknowledgement, repeated seen requests return a value-equivalent outcome with the same stored `seenAt`; they cannot equal the pre-seen response. A stale preference or token revision returns conflict without mutation. Use `APIJSONCoding` explicitly and add golden HTTP bytes for one outcome and error.

- [ ] **Step 4: Implement handlers and DTO mapping.**

Keep Hummingbird request/response details in the router layer and pass validated values to protocols. Do not expose APNs tokens in a GET route. Do not add the future drop/HealthKit routes.

- [ ] **Step 5: Verify and commit.**

```sh
swift test --filter OutcomeRouteTests
swift test --filter NotificationPreferenceRouteTests
swift test --filter DevicePushRouteTests
swift test --filter ServerConfigurationTests
swift test
git add Sources/FitnessXPServer Tests/FitnessXPServerTests
git commit -m "Expose authenticated workout outcome APIs"
```

## Task 6: Add the APNs provider behind a narrow server-only adapter

**Files:**

- Modify: `Package.swift`
- Modify: `Package.resolved`
- Create: `Sources/APNsKit/APNsPushProvider.swift`
- Create: `Sources/APNsKit/APNsConfiguration.swift`
- Create: `Sources/APNsKit/APNsProviderPool.swift`
- Create: `Tests/APNsKitTests/APNsPushProviderTests.swift`
- Modify: `Sources/FitnessXPServer/ServerConfiguration.swift`
- Modify: `Tests/FitnessXPServerTests/ServerConfigurationTests.swift`

**Dependency:** add official `https://github.com/kylebrowning/APNSwift` at compatible major version 7, isolated to a new server-only `APNsKit` target. Neither `FitnessXPCore` nor either Apple app target may depend on it.

- [ ] **Step 1: Add the package/targets and write failing adapter tests.**

Use an injected transport/client seam so tests never contact Apple. Pin:

- `POST /3/device/<token>` request mapping;
- exact `apns-topic`, `alert` push type, normal alert priority, event+24h expiration;
- stored stable `apns-id` and <=64-byte collapse ID;
- canonical `aps.alert`, sound/category, and only `schema_version`, `event_id`, `route` custom keys;
- local rejection before send at >4,096 encoded bytes;
- sandbox/production environment selection through distinct clients/connections;
- response classification for success, transient/network, rate limit, provider-token expiry, unregistered token, token/topic mismatch, and permanent payload/configuration errors;
- token/key/error log redaction.

- [ ] **Step 2: Implement configuration parsing.**

Read `APNS_TEAM_ID`, `APNS_KEY_ID`, and base64 private-key material at boot. Decode the private key in memory and never write it to disk or SQLite. Error messages may name a missing variable but must never include a value.

- [ ] **Step 3: Implement `APNsPushProvider`.**

Translate only between repository-owned `ClaimedPushDelivery`/`PushDeliveryResult` and APNSwift. Build a two-client `APNsProviderPool` keyed by the persisted environment; never send a sandbox token to the production host or vice versa. Provider-auth expiry permits one immediate credential refresh/retry; all later retry policy belongs to `PushDeliveryService`.

- [ ] **Step 4: Verify dependency isolation and commit.**

```sh
swift test --filter APNsPushProviderTests
swift test
swift package show-dependencies
git add Package.swift Package.resolved Sources/APNsKit Tests/APNsKitTests Sources/FitnessXPServer Tests/FitnessXPServerTests
git commit -m "Add a redacted APNs provider adapter"
```

## Task 7: Run durable deliveries as a lifecycle-managed background service

**Files:**

- Create: `Sources/FitnessXPServer/PushDeliveryService.swift`
- Create: `Tests/FitnessXPServerTests/PushDeliveryServiceTests.swift`
- Modify: `Sources/fitness-xp-server/Entrypoint.swift`
- Modify: `Sources/FitnessXPServer/BackgroundRunner.swift`
- Modify: `fly.toml`

**Interfaces:**

```swift
public struct PushDeliveryConstants: Sendable, Equatable
public struct PushRetryPolicy: Sendable
public struct PushDeliveryService: Service
```

- [ ] **Step 1: Write failing service tests with a scripted provider.**

Prove success, transient backoff/jitter, rate limit, one auth refresh, permanent dead letter, conditional 410 disable, graceful cancellation, empty polling, bounded concurrency, expired-event cancellation, database reopen, and provider outage isolation.

Required named proofs:

- `testPendingDeliverySurvivesDatabaseReopen`
- `testTransientFailureUsesPinnedBackoffAndSurvivesRestart`
- `testStaleWorkerCannotMarkReclaimedDeliveryAccepted`
- `testOld410CannotDisableNewTokenRevision`
- `testAPNsOutageCannotFailCommittedIngest`

- [ ] **Step 2: Implement the claim/send/complete loop.**

The loop atomically claims a configured batch, sends with bounded concurrency outside SQLite, then records each result using its exact lease ID. Cancellation stops new claims and waits a bounded time for in-flight calls. Empty queues use an injected polling interval, never busy-loop.

- [ ] **Step 3: Wire service lifecycle in `Entrypoint`.**

Construct one provider pool (separate sandbox and production clients sharing only validated signing material) and one outbox service beside `FailedWorkoutRetryService`. `PUSH_ENABLED=false` injects `deliveryCreationEnabled=false`, omits provider/worker construction, and leaves event persistence/read APIs available. Server startup must fail before binding when enabled configuration is incomplete.

- [ ] **Step 4: Add Fly-safe defaults.**

Keep one always-on machine for timely delivery. Add only non-secret tuning values to `fly.toml`; APNs credentials and the app-write key are Fly secrets. Do not run a second unsynchronised timer in the HTTP route.

- [ ] **Step 5: Verify and commit.**

```sh
swift test --filter PushDeliveryServiceTests
swift test --filter WebhookIngestTests
swift test
git add Sources Tests fly.toml
git commit -m "Deliver workout notifications from a durable outbox"
```

## Task 8: Extend the shared app client and secure configuration

**Files:**

- Modify: `Apps/Shared/ConnectionSettings.swift`
- Modify: `Apps/Shared/SkillsAPIClient.swift`
- Create: `Apps/Shared/WorkoutOutcomeClient.swift`
- Create: `Apps/Shared/NotificationInstallation.swift`
- Modify: `Apps/iOS/SettingsScreen.swift`
- Modify: `project.yml`
- Modify: `FitnessXP.xcodeproj/project.pbxproj`
- Create: `AppsTests/Shared/WorkoutOutcomeClientTests.swift`
- Create: `AppsTests/Shared/NotificationInstallationTests.swift`

- [ ] **Step 1: Add `FitnessXPTests` through XcodeGen, add it to the `FitnessXP` scheme's testables, and write failing client tests.**

Use an injected `URLSession`/transport. Cover GET unseen/exact outcome with the read key and PUT/POST/DELETE calls with the app-write key, 15-second timeout, HTTPS-origin enforcement, body bounds, all response mappings, ISO dates, malformed contracts, and no credentials in errors.

- [ ] **Step 2: Add a stable installation identity and pending-token state.**

Generate a UUID once and store it in Keychain with `AfterFirstUnlockThisDeviceOnly`. Keep iPhone and watch identities distinct. Persist the latest APNs token and registration revision locally so a failed upload retries on launch/foreground. A token is encoded as lowercase hexadecimal only at the boundary.

- [ ] **Step 3: Extend Settings without weakening the existing fix.**

Add a separate masked App Write Key draft, validate it, save it to Keychain, and copy it to the watch with the server URL/read key. Preserve Cancel, swipe escape, validation-before-save, unchanged-value no-op, and status-specific Keychain errors. Never put either key in `UserDefaults` or preview fixtures.

- [ ] **Step 4: Implement clients and tests.**

Keep notification registration writes unavailable until a valid write key exists. Reads must continue working when only the read key is configured. Add redacted request descriptions for diagnosability.

- [ ] **Step 5: Regenerate/build and commit.**

```sh
xcodegen generate
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXP \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXP \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
git add Apps AppsTests project.yml FitnessXP.xcodeproj
git commit -m "Add secure workout outcome app clients"
```

## Task 9: Register iPhone notifications and route foreground/tap events

**Files:**

- Create: `Apps/iOS/FitnessXP.entitlements`
- Modify: `Apps/iOS/FitnessXPApp.swift`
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
- Regenerate: `FitnessXP.xcodeproj/project.pbxproj`
- Create: `AppsTests/iOS/PhoneNotificationCoordinatorTests.swift`
- Create: `AppsTests/iOS/PhoneOutcomeInboxTests.swift`

- [ ] **Step 1: Write failing pure coordinator/inbox tests.**

Abstract `UNUserNotificationCenter`, app lifecycle, and API calls. Cover all permission states, user-initiated prompt only, launch/foreground registration retry, token rotation, foreground suppression plus exactly one in-app banner, repeated event-ID deduplication, unseen ordering, one/2–3/4+ automatic presentation rules, malformed route fallback, fetch failure, already-seen explicit tap, and denied-permission progression. Also prove that `aps.alert` title/body from a foreground or tapped notification is captured in a bounded in-memory `CachedNotificationEnvelope` keyed by event ID and is never mistaken for canonical workout detail.

- [ ] **Step 2: Add capability and delegate plumbing.**

Configure `aps-environment` through Xcode signing for the iPhone target. Register all Phase 1 categories/actions at launch. Bridge `UIApplicationDelegate` token callbacks and `UNUserNotificationCenterDelegate` responses into a main-actor coordinator. Never request permission silently on cold launch.

- [ ] **Step 3: Build the in-app experience.**

Use repository style primitives and supplied pixel assets:

- foreground stone banner with canonical title/body and one factual action;
- durable outcome inbox/badge driven by server unseen count;
- exact-event navigation from push/action;
- short reveal of workout XP, per-skill XP, level transitions, then final facts;
- immediate Skip; final state remains readable;
- Reduce Motion shows final values without count-up, particles, flip, or parallax;
- no loot box when `reward` is null.

Acknowledgement occurs only after factual outcome content renders. A failed fetch shows title/body captured from the delivered `UNNotificationResponse` (including a cold-launch tap) plus `Connect to view the full result` and remains unseen. The envelope lives only for the current process, is capped at 20 entries, expires after 24 hours, and is discarded after a successful canonical fetch; it is not written to `UserDefaults` or treated as an event ledger.

- [ ] **Step 4: Add Settings permission/preferences UI.**

Show true OS status, an explanatory enable button for `.notDetermined`, `Open System Settings` for denied/quiet states, six server preference toggles, save conflict handling, and retry state for an unregistered token. Do not imply that in-app toggles override OS permission.

- [ ] **Step 5: Verify with simulator payload fixtures.**

Create checked-in `.apns` fixtures under `Apps/Fixtures/Notifications/` for summary, multi-level bench, zero XP, malformed metadata, and unknown event. Push each to the booted simulator and capture the system route plus foreground banner. Fixtures contain no real keys/tokens.

```sh
xcodegen generate
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXP \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXP \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

- [ ] **Step 6: Commit.**

```sh
git add Apps AppsTests project.yml FitnessXP.xcodeproj
git commit -m "Present workout outcomes on iPhone"
```

## Task 10: Register the independent Watch app and add the compact reveal

**Files:**

- Create: `Apps/watchOS/FitnessXPWatch.entitlements`
- Modify: `Apps/watchOS/FitnessXPWatchApp.swift`
- Create: `Apps/watchOS/WatchNotificationCoordinator.swift`
- Create: `Apps/watchOS/WatchWorkoutOutcomeScreen.swift`
- Modify: `Apps/watchOS/WatchSkillGridScreen.swift`
- Modify: `project.yml`
- Regenerate: `FitnessXP.xcodeproj/project.pbxproj`
- Create: `AppsTests/watchOS/WatchNotificationCoordinatorTests.swift`
- Create: `AppsTests/watchOS/WatchOutcomeReducerTests.swift`

- [ ] **Step 1: Add `FitnessXPWatchTests` through XcodeGen, add it to the `FitnessXPWatch` scheme's testables, and write failing watch coordinator/reducer tests.**

Cover independent installation identity/token registration, no iPhone-token reuse, missing configuration, foreground suppression, repeated event deduplication, route fallback, one-screen-per-beat paging, Skip, Reduce Motion, connection failure, seen acknowledgement, and haptic selection (none for zero XP, success for ordinary, level-up for transition).

- [ ] **Step 2: Add the watch capability and notification delegate.**

Register the watch target with APNs under `uk.co.ollie.fitnessxp.watch`. Upload the watch token with platform `watchos` and its own revision. WatchConnectivity remains configuration transfer only; do not send workout events or tokens through it.

- [ ] **Step 3: Add system long-look and opened-app reveal.**

The short look remains Apple-controlled. Use canonical copy/category in the notification and a native long-look/opened-app route. The reveal is glanceable: workout/whole XP, skill split, level transitions, final summary. It never miniaturises the full phone panel and never renders Phase 2 loot UI.

- [ ] **Step 4: Verify simulator and build gates.**

Send the bench and malformed `.apns` fixtures to the booted watch simulator. Confirm exact route/fallback, legible layout on the supported 46 mm watch, and no duplicate local banner when foregrounded.

```sh
xcodegen generate
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXPWatch \
  -destination 'platform=watchOS Simulator,name=Apple Watch Series 11 (46mm)' test
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXPWatch \
  -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXP \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
swift test
```

- [ ] **Step 5: Commit.**

```sh
git add Apps AppsTests project.yml FitnessXP.xcodeproj
git commit -m "Present workout outcomes on Apple Watch"
```

## Task 11: Deploy, prove the real workout path, and document operations

**Files:**

- Modify: `README.md`
- Modify: `Apps/README.md`
- Modify: `HANDOVER.md`
- Modify: `fly.toml` only if verified tuning differs
- Create: `docs/operations/push-notifications.md`
- Create: `scripts/verify-notifications.sh`

- [ ] **Step 1: Write the operator runbook before changing production.**

Document, without values:

- enabling Push Notifications for both App IDs;
- installing automatic development profiles on a real iPhone/watch pair;
- creating one Apple token-auth key and base64-encoding it without terminal echo/history leakage;
- generating and rotating a distinct `APP_WRITE_API_KEY`;
- exact Fly secret names: `APP_WRITE_API_KEY`, `APNS_TEAM_ID`, `APNS_KEY_ID`, `APNS_PRIVATE_KEY_BASE64`;
- sandbox versus production environment/topic checks;
- `PUSH_ENABLED` rollback behaviour;
- redacted delivery/dead-letter inspection;
- simulator fixture commands;
- token invalidation/re-registration and credential rotation;
- rollback that disables pushes without rolling back schema or XP.

- [ ] **Step 2: Add a secret-safe verification script.**

`scripts/verify-notifications.sh` accepts server URL/read key/write key through the environment, never prints them, and verifies health, auth separation, default preferences, registration validation, and unseen listing. Delivery state is inspected through the redacted server logs/runbook command, not an undocumented HTTP endpoint. The script must not call APNs with a fake production token.

- [ ] **Step 3: Run all automated gates.**

```sh
swift test
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXP \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXPWatch \
  -destination 'platform=watchOS Simulator,name=Apple Watch Series 11 (46mm)' test
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXP \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXPWatch \
  -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
docker build -t fitness-xp-server:local .
```

Record counts and outputs in `HANDOVER.md`; do not paste secrets, device tokens, or signing-key material.

- [ ] **Step 4 — OPERATOR TODO: Perform the Fly migration with push disabled.**

Deploy the additive schema and outcome routes with `PUSH_ENABLED=false`. Verify existing totals/history are unchanged, the server is healthy, unauthorised routes are `401`, and a controlled new webhook fixture atomically creates one outcome without a delivery.

- [ ] **Step 5 — OPERATOR TODO: Configure sandbox APNs and register real devices.**

Set secrets using Fly's secret mechanism, enable push, install a normally signed build on the physical iPhone and paired Watch, grant notifications after the in-app explanation, and verify two distinct active registrations/topics. Never use a `CODE_SIGNING_ALLOWED=NO` build for this gate because Keychain and push entitlements must be present.

- [ ] **Step 6 — OPERATOR TODO: Score one real Hevy workout end to end.**

With both apps closed:

1. finish the workout in Hevy;
2. observe one logical system alert at the device Apple chooses;
3. verify copy uses server XP/level facts and no loot claim;
4. tap it and confirm exact workout outcome/drill-down;
5. confirm it becomes seen once on both clients;
6. replay the Hevy webhook and prove no second XP, event, or delivery;
7. temporarily disable provider networking, complete a controlled fixture, restore it, and prove queued delivery resumes without rescoring.

- [ ] **Step 7: Final handoff and commit.**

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
git commit -m "Document live workout notification operations"
```

## Required final safety audit

Before declaring the workstream complete, a reviewer who did not implement the relevant code must answer every row with evidence:

| Scenario | Pass condition |
|---|---|
| XP commit fails anywhere | no outcome, receipt, or delivery exists |
| Outcome insertion fails | no XP/history/best change exists |
| Server crashes after commit/before APNs | pending delivery survives and XP is not rescored |
| APNs accepts then server crashes | a transport retry may occur, but clients display one event ID |
| APNs is unavailable | webhook/XP/log remain successful and outcome remains readable |
| Same Hevy webhook repeats | one award, event, receipt, and per-installation delivery |
| Both device tokens exist | distinct token/topic rows share one logical event/copy |
| Token rotates during a lease | old failure cannot disable the new revision |
| User denies permission | no repeat prompt; unseen outcomes and progression continue |
| App is foreground | system banner suppressed; one in-app banner queued |
| Push metadata is malformed | safe inbox fallback; no route injection or acknowledgement |
| Payload exceeds 4,096 bytes | rejected locally before network; redacted dead letter |
| Logs are inspected | no key, token, or private-key material appears |
| Reduce Motion is on | final facts appear immediately with restrained/no animation |
| Phase boundary is searched | no Hevy app polling, loot/drop/pet, HealthKit, or background-push production code exists |

## RUNBOOK DELTA

Disposition: required. Task 11 must add `docs/operations/push-notifications.md` and update both READMEs/HANDOVER before code-complete handoff. It must name secret variables only, include the exact redacted inspection and rollback procedures, and leave Apple portal, Fly secret mutation, deploy, and physical-device proof visibly marked `OPERATOR TODO` until separately authorised.

## Definition of done

### Code-complete handoff

- All eleven task commits exist and contain their production call site plus tests.
- All canonical gates pass from a clean checkout.
- Migration works both on an empty database and a copy of the deployed v2 database.
- The bench fixture produces the exact `15 -> 19`, `+452 XP` outcome.
- The server records and retries push intent without coupling delivery to ingest success.
- The app never polls Hevy and Phase 1 never fabricates loot.
- The runbook permits another operator to rotate credentials, inspect redacted failures, disable push safely, and repeat the proof.

### Operationally complete

- The baseline dependency and XcodeGen prerequisite are resolved.
- The separately authorised operator completes Task 11 Steps 4–6.
- A normally signed physical iPhone and paired Apple Watch complete the end-to-end proof.
- Fly release/event/delivery evidence and rollback state are recorded without secrets.

## HANDOFF NOTES

Phase 2 may add hidden `loot_drop` and idempotent open/reveal/ownership transactions, then populate `WorkoutOutcomePayload.reward` with a sealed reference. It must not change APNs identity, event receipt, or reroll on open.

Phase 3 may add HealthKit observers, anchored queries, a local derived-award queue, and `POST /health-outcomes`. It must exclude strength workouts that Hevy can mirror into Apple Health, upload no raw samples/routes/body mass, and reuse the same server outcome/outbox and client reveal path.

Neither later phase is authorised by this plan.
