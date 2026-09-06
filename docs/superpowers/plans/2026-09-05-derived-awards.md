# Derived Awards — Implementation Plan

> **For agentic workers:** one implementer builds this on the current branch, proved by
> `./scripts/test.sh` inside the running Swift 6.2.4 container
> (`docker exec ironroad-swift ./scripts/test.sh -j 3`; see HANDOVER.md, *Running it*, "The
> Linux gate with no toolchain on the host"). A second, independent reviewer reads the result
> adversarially before it is committed. Steps use checkbox syntax; tick them in the commit that
> completes them. Nothing here touches `Apps/`.

**Date:** 2026-09-05
**Roadmap node:** `pr-derived-awards` (claimed on `claude/fight-screen-xcode-gates-b45tnt`).
**Spec:** `ironroad-app-spec.md`, *Architecture*: "HealthKit XP is computed on-device … then
written up to the shared store" and "Any future HealthKit-sourced XP follows the same pattern:
compute on-device, retain raw Health data on-device, and submit an idempotent derived award to
the server." Depends on `in-ledger` (live). Unblocks `pr-cardio` and `pr-flex-prayer`.
**Architect:** this document is the design. The tree recorded this node as "a known gap with no
design"; the decisions below close that gap and are marked **Decision**, with the ones Ollie
may want to overturn also marked **Assumption** and repeated in the commit message.

## Goal

`POST /awards/derived` lets the phone submit XP it computed from Health data for the four
HealthKit skills (endurance, conditioning, flexibility, prayer) so that XP joins the append-only
ledger, moves the skill grid, resets Atrophy's grace and pays muscle memory exactly as a Hevy
workout does — while no raw Health sample ever reaches the server. The route is idempotent on
the client's award id, so a retry after a lost response never mints XP twice.

## Decisions

1. **A derived award is a session.** It is recorded the way a scored workout is: an `xp_award`
   marker, a `workout_log` row (title from the source, `started_at` = `ended_at` =
   `occurredAt`, no exercises), and one `xp_event` row of kind `earned`. This is what makes
   every existing projection right without new code: `/skills` totals include it, the Adventure
   Log (`GET /workouts`) lists it as a session with its title and XP, Atrophy's "last session"
   query (`MAX(occurred_at) FROM xp_event`) resets grace for the skill, and muscle memory pays
   on it through `writeAward`. Move Points read `workout_set_xp`, which a derived award has
   none of, so the map does not move — consistent with HANDOVER's "cardio sessions until cardio
   XP exists". No outcome shell is written, so no push is sent (the spec: "Those skills won't
   push instantly").
2. **The award id is the client's, namespaced.** `awardID` must match
   `DerivedAwardConstants.awardIDPattern`,
   `\Aderived-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z`
   (a lowercase UUID with the `derived-` prefix), and is used verbatim as `workout_id`. The
   prefix keeps it out of Hevy's id space, which is also UUIDs, so a Hevy workout and a derived
   award can never collide on the `(workout_id, kind)` marker. **Corrected during review:** the
   pattern originally used `^…$`, but under Foundation's ICU regex engine `$` matches immediately
   before a trailing line terminator (`\n`, `\r\n`, U+2028, U+0085), so `"derived-<uuid>\n"` would
   have passed validation while being stored as a different string from the clean id — a retry
   with a trailing newline could mint the same session twice. `\A`/`\z` anchor to the true start
   and end of the string with no such exception; the validation guard also requires the regex
   match to span the entire string as a second, redundant check.
3. **Idempotent, and honest about it.** A second `POST` with the same `awardID` and the same
   body answers `200` with the same payload and `"duplicate": true`; the same `awardID` with a
   different body answers `409 derived_award_conflict`, because silently accepting a changed
   award would be the double-mint the pattern exists to prevent. Equality is on `source`,
   `skill`, `xp` (exactly), `occurredAt` and `formulaVersion`.
4. **Sources are a registry, not free text.** `DerivedAwardSources` maps a source id to the
   skills it may feed and a session title:

   | Source id | Skills | Title |
   |---|---|---|
   | `healthkit.workout.endurance` | endurance | "Steady-state effort" |
   | `healthkit.workout.conditioning` | conditioning | "Interval effort" |
   | `healthkit.mindful-minutes` | prayer | "Mindful minutes" |
   | `healthkit.flexibility` | flexibility | "Mobility work" |

   **Corrected during review:** the first draft of this table named the endurance,
   conditioning and flexibility titles "Endurance session", "Conditioning session" and
   "Flexibility session" — each names its own skill, which the fight's banned-vocabulary scan
   (`FightCopyPolicy.bannedWords`) forbids, so the shipped code always used the titles above
   instead; this table now matches the code.

   An unknown source or a skill the source may not feed is `400 derived_award_invalid`. A
   lifting skill is never accepted: lifting XP is computed server-side and only server-side
   (HANDOVER, *Settled*). Titles are UK English and never name a skill in a way the
   banned-vocabulary scan (`FightCopyPolicyTests`) would reject; check that suite's word list.
5. **Bounds are named constants.** `DerivedAwardConstants`: `maximumXPPerAward` (**Decision:**
   default **100,000**; a full day of mindful minutes at 60 XP/min is 86,400, so this admits any
   honest day and refuses a runaway client), `maximumFutureSkewSeconds` (default **300**), and
   `maximumBodyBytes` (default **4,096**). `xp` must be finite and `>= 0`; zero is accepted and
   recorded (a session that earned nothing still resets grace — **Assumption**). `occurredAt`
   may be arbitrarily old (HealthKit catch-up after weeks away is the normal case).
6. **Authentication is the app-write key**, the same scope `PUT /equipment/slots/:slot` uses,
   checked *after* the unconfigured-key 503 guard (`UnconfiguredWriteRouteTests` pattern) and
   before the body is read. Body over `maximumBodyBytes` is `413`; undecodable JSON is `400`.
7. **Recovery Energy is not debited.** A derived award writes no
   `recovery_energy_workout_debit` and no outcome, so the totals projection treats it at 1.0×
   (no outcome row is not "pending"). **Assumption:** Energy's cost of an on-device session is
   the phone's own ledger's business (it already debits itself for HealthKit workouts, HANDOVER
   *Energy*), not the server's.

## Wire format

Request (`POST /awards/derived`, `Authorization: <APP_WRITE_API_KEY>`):

```json
{
  "awardID": "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2",
  "source": "healthkit.workout.endurance",
  "skill": "endurance",
  "xp": 1250.5,
  "occurredAt": "2026-09-05T06:40:00Z",
  "formulaVersion": 1
}
```

Dates use the project's existing wire convention (look at how `RecoveryEnergyPayloads` and the
Energy routes decode `Date`; use the same decoder configuration, not a new one).

Response `200`:

```json
{
  "awardID": "…", "source": "…", "skill": "endurance", "xp": 1250.5,
  "occurredAt": "…", "formulaVersion": 1, "duplicate": false,
  "skillAfter": { …SkillPayload for that skill, as /skills would return it… }
}
```

Errors use the `apiError(...)` helper the fight routes use: `400 derived_award_invalid` (with a
`reason` field naming the failing field), `409 derived_award_conflict`, `413`, `401`, `503`
(unconfigured write key or store absent).

## Design

### IronroadCore (`Sources/IronroadCore/DerivedAwards.swift`, Foundation only)

```swift
public struct DerivedAwardConstants: Sendable, Equatable {
    public var maximumXPPerAward: Double        // 100_000
    public var maximumFutureSkewSeconds: Double // 300
    public var maximumBodyBytes: Int            // 4_096
    public var awardIDPattern: String           // the regex above
    public static let `default`
}
public struct DerivedAwardSource: Sendable, Equatable, Identifiable {
    public let id: String; public let title: String; public let skills: Set<Skill>
}
public enum DerivedAwardSources { public static let all: [DerivedAwardSource]; public static func source(id:) -> DerivedAwardSource? }
public struct DerivedAwardRequest: Codable, Sendable, Equatable { awardID, source, skill: Skill, xp: Double, occurredAt: Date, formulaVersion: Int }
public enum DerivedAwardValidationError: Error, Equatable { case malformedAwardID, unknownSource, skillNotFedBySource, liftingSkill, invalidXP, xpAboveMaximum, occurredInTheFuture, invalidFormulaVersion }
public enum DerivedAwards {
    /// Pure: every rule in Decisions 2, 4, 5 except the future-skew check's clock, which is passed in.
    public static func validate(_ request: DerivedAwardRequest, now: Date, constants: DerivedAwardConstants = .default) throws(DerivedAwardValidationError) -> DerivedAwardSource
    public static func sessionTitle(for source: DerivedAwardSource) -> String
}
public struct DerivedAwardReceiptPayload: Codable, Sendable, Equatable { … as the response above … }
```

### IronroadServer

`Stores.swift`:

```swift
public enum DerivedAwardRecordResult: Sendable, Equatable {
    case recorded(SkillTotals)          // the skill's totals after the append
    case duplicate(SkillTotals)         // same id, same body
    case conflict                       // same id, different body
}
public protocol DerivedAwardStore: Sendable {
    func record(_ request: DerivedAwardRequest, source: DerivedAwardSource, receivedAt: Date, for user: UserID) async throws -> DerivedAwardRecordResult
}
```

Route in `WebhookRouter.build`: new parameter `derivedAwards: (any DerivedAwardStore)? = nil`
(after `strengthStandards` if that lands first, else after `collectionLog`); guard order: store
and write key present (503) → app-write authentication (401) → body size (413) → decode (400)
→ `DerivedAwards.validate` (400 with reason) → `record` → 200 / 409. Build `skillAfter` with
the existing `SkillPayload(totals:)`. `ServerStores` and `ServerComposition` gain the store.
Add the route to the parameterised `UnconfiguredWriteRouteTests` table (it enumerates every
write route; read it).

### IronroadPersistence

Migration **`v15-derived-awards`** after `v14-muscle-memory`:

```sql
CREATE TABLE derived_award (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT NOT NULL,
    award_id TEXT NOT NULL,
    source TEXT NOT NULL,
    skill TEXT NOT NULL CHECK (skill IN (…Skill raw values…)),
    xp DOUBLE NOT NULL CHECK (xp >= 0),
    occurred_at DOUBLE NOT NULL,
    formula_version INTEGER NOT NULL CHECK (formula_version > 0),
    received_at DOUBLE NOT NULL,
    UNIQUE (user_id, award_id)
);
CREATE INDEX idx_derived_award_user_occurred ON derived_award (user_id, occurred_at DESC);
```

Add it to `MigrationLedgerTests`, `DatabaseTests` (table pin), the runbook's ledger list
("through v15"; v15 is additive), and `MigrationLedgerTests`' order.

`SQLiteDerivedAwardStore: DerivedAwardStore`, init `(database:, muscleMemoryRules: .default)`.
`record` runs one write transaction:

1. `SELECT … FROM derived_award WHERE user_id = ? AND award_id = ?`. If a row exists: equal on
   the five fields → return `.duplicate(totals)`; else `.conflict`. Nothing is written.
2. `claimAward(workoutID: awardID, kind: .earned, …)` (the existing helper; a `DuplicateXPAppend`
   here means a Hevy workout somehow holds this id — impossible under the prefix rule, so let it
   throw).
3. Insert `workout_log` (title = source title, `started_at` = `ended_at` = `occurredAt`).
4. `writeAward(xpBySkill: [skill: xp], workoutID: awardID, kind: .earned, occurredAt:,
   muscleMemoryRules:, to: db, for: user)` — the same helper the score commit uses, so muscle
   memory and the finite-totals guard apply.
5. Insert the `derived_award` row with `received_at`.
6. `readTotals(in: db, for: user)` and return `.recorded(totals for the skill)`.

`SQLiteStoreSet` gains `derivedAwards`; `ServerStores` mapping too.

## Tests

- `Tests/IronroadCoreTests/DerivedAwardsTests.swift`: registry (four sources, their skills,
  titles pass the banned-vocabulary word list); validate accepts the example; rejects each rule
  with its own error (bad prefix, uppercase UUID, unknown source, endurance under the
  mindful-minutes source, `chest`, `.nan`, negative, above maximum, six minutes in the future,
  formulaVersion 0); four minutes in the future is accepted; a very old date is accepted; zero
  XP is accepted; request/receipt round-trip.
- `Tests/IronroadPersistenceTests/SQLiteDerivedAwardStoreTests.swift`: recorded award appears
  in `SQLiteSkillXPStore.totals` as earned; `GET /workouts`' store
  (`SQLiteWorkoutHistoryStore.recentWorkouts`) lists it with the source title and zero
  exercises; the same request twice → `.duplicate` with one `xp_event` row; changed xp →
  `.conflict` and nothing written; a decayed endurance skill regains under muscle memory
  (reuse `SQLiteMuscleMemoryTests`' shape with `.endurance`); Atrophy's grace resets (append a
  derived award after decay, evaluate the decay store the next day, no new decay row); second
  account cannot see the first's award; `received_at` is the injected clock.
- `Tests/IronroadServerTests/DerivedAwardRouteTests.swift`: 200 and `skillAfter` reflects the
  append (in-memory store double); duplicate → 200 with `duplicate: true`; conflict → 409;
  each 400 reason; 413; 401 with the read key (wrong scope) and with none; 503 without the
  write key (also add the row to `UnconfiguredWriteRouteTests`) and without the store; the
  store is called with the resolved user.
- Full suite green; record the count.

## Steps

- [x] **Step 1** Core: constants, sources, request, validation, receipt payload, tests.
- [x] **Step 2** Migration v15, ledger and schema pins, runbook ledger list.
- [x] **Step 3** Persistence store and its tests.
- [x] **Step 4** Server: protocol, result, route, `ServerStores`, composition,
  `UnconfiguredWriteRouteTests` row, route tests. Full suite; record the count.
- [x] **Step 5** Docs: README route paragraph (after the Energy finalisation route, which is
  the other app-write route); HANDOVER paragraph "**Derived awards.**" in the progression
  material, with the assumptions (zero XP accepted; Energy not debited server-side; 100,000
  cap) and the deliberately-absent list (the phone's HealthKit computation — `pr-cardio`,
  `pr-flex-prayer`; Move Points from derived sessions; outcomes and push for them).

## Rejected designs

A separate `derived_award` table read by the totals projection *instead of* `xp_event`: Atrophy's
grace, muscle memory and the Adventure Log would each need a second query, and each would be a
place to forget. A `kind` of `derived` on `xp_event`: the CHECK admits two kinds and lifting's
`earned` figure is what the neglect bonus and the pet curve read — but an on-device session *is*
earned XP, so `earned` is the honest kind and no new kind is needed. Accepting free-text sources:
the registry is what lets the server refuse a lifting skill and name the session.
