# Energy and Sleep Recovery — Technical Design

**Date:** 2026-09-02

**Status:** Approved and implemented locally. Energy, sleep, the Deep-sleep top-up, and Energy-aware workout XP are present in the working tree; production deployment and signed physical-device acceptance remain pending.

**Product authority:** `docs/product/2026-09-02-energy-and-sleep-recovery.md`

**Companion plan:** `docs/superpowers/plans/2026-09-02-energy-sleep-recovery.md`

## Outcome

Ironroad gains one descriptive game resource named **Energy**, represented by a golden pixel-art boot. Every supported completed workout spends Energy exactly once; elapsed time restores it; and, when the user explicitly enables Apple Health sleep access, a reconciled night's sleep adds an understandable restoration contribution plus a small same-night top-up when exact automatic Deep data reaches the settled threshold. A moon identifies sleep and restoration but never becomes a skill, balance, streak, or direct XP source.

The iPhone owns the combined `0...100` ledger because it is the only process that can combine server-authored workout debits with private, on-device sleep data. The server persists immutable base workout scoring and debit intents, exposes a cursor-complete feed, and uses a two-phase terminal outcome for Energy-aware workout XP. The iPhone may return only its derived pre-workout balance and non-HealthKit freshness/version envelope through an iPhone-only authenticated route. Apple Watch receives only a bounded, revisioned presentation snapshot and never receives the write credential.

## MVP boundary

This implementation includes:

- a versioned workout-cost formula and server-side debit intent;
- an authenticated insertion-cursor feed that cannot lose workouts after a long offline period;
- a protected, event-sourced iPhone ledger with deterministic replay and correction;
- passive recovery and optional Apple Health sleep restoration;
- a separate, rounded Deep-sleep top-up for a qualifying canonical night;
- concept-derived golden-boot and moon artwork shared through the asset catalogue;
- an Energy home card and detail/history screen on iPhone;
- an Energy HUD value and detail/history screen in the watch app;
- a sleep-recovery control and honest connection state in Settings;
- phone-to-Watch snapshot sync through the existing `WCSession` owner;
- immutable base-score persistence plus a pending finalisation record;
- a derived pre-workout Energy claim from the authoritative iPhone ledger;
- exact Fresh legs, Normal Energy, Low Energy, and Exhausted v1 multipliers;
- a neutral terminal fallback for unavailable evidence;
- stored workout-history XP context and an iPhone-only write credential.

This implementation does not include widgets, complications, morning notifications, a recent-balance chart, personalised sleep baselines, training advice, or a separate workout-reveal system. Those remain Phase 3 or companion workstreams. The durable morning restoration entry is visible in the home card and history even without a notification.

## Settled product invariants

1. There is exactly one Energy balance; its range is `0...100` and a new installation starts at `100`.
2. The golden boot means Energy. The moon means sleep or restoration and never carries a second balance.
3. Sleep is not a `Skill`, earns no XP, has no level or streak, and is absent from the skill grid.
4. Sleep, passive restoration, and the Deep-sleep top-up never award XP directly. A completed workout's immutable base XP is finalised by the v1 tier for its balance immediately before `startedAt`.
5. Workout-XP v1 is exact: `100 -> Fresh legs 1.10x`; `30...99 -> Normal Energy 1.00x`; `10...29 -> Low Energy 0.75x`; `0...9 -> Exhausted 0.25x`.
6. A workout at Energy `0` still records a debit and is accepted; complete evidence finalises it at `0.25x`, while the applied Energy change is simply `0`.
7. Missing, denied, limited, late, stale, incomplete, or revoked evidence is never interpreted as Low Energy or Exhausted. Passive restoration continues and XP uses the terminal neutral `1.00x` fallback.
8. One noon-UTC bucket is the canonical identity for a night. A qualifying Deep top-up is a separate visible event under that same identity, not a second night.
9. Raw sleep samples, exact stages, sources, identifiers, query anchors, and HealthKit metadata never leave the iPhone. The XP claim contains a derived balance only and no sleep or Deep duration; the existing bounded Watch presentation may retain a derived display summary.
10. HealthKit redelivery, phone retry, timeout race, or server webhook retry cannot apply the same logical event or XP outcome twice.
11. Corrections replace their prior base or Deep-top-up event and replay the ledger; callers never persist a trusted `balanceAfter`.
12. Colour and animation are never the sole carriers of state. Copy remains descriptive and non-clinical.

## Current-state evidence

| Area | Repository evidence | Design consequence |
|---|---|---|
| Atomic scoring | `SQLiteWorkoutScoreStore.commit` currently writes XP, workout history, bests, and the debit in one GRDB writer transaction | The XP phase must preserve one immutable base score while moving public award finalisation behind one terminal Energy outcome |
| Retry recovery | Webhook recovery treats duplicate XP append as already processed | A post-commit Energy write could be lost forever, so it is forbidden |
| Existing workout read | `GET /workouts` is capped at 50 | It cannot be the Energy sync primitive after a long offline period |
| App data boundary | Server credentials live in Keychain and HealthKit is absent | Sleep is introduced as an optional local read capability, not a server upload |
| Watch sync | `ConnectionSettings` is the sole `WCSession.default.delegate` and replaces the whole application context | Energy must be merged into that complete context; no second delegate is permitted |
| Xcode source of truth | `project.yml` generates explicit app source references in `Ironroad.xcodeproj` | Capability and file changes start in `project.yml`, then regenerate the project |
| Test baseline | The original dirty tree passed 330 Swift tests; the completed local Energy, Deep, and Energy-aware XP implementation passes 459 tests across 64 suites and both generic simulator builds | The automated regression gate is complete; unrelated work must stay intact, while signed physical-device and production gates remain separate |

## Architecture and authority

```text
Hevy workout
    -> authoritative base-score transaction
       -> immutable base XP trace/history/bests
       -> immutable workout Energy debit intent
       -> pending Energy-XP finalisation challenge + target debit sequence
    -> authenticated cursor feed
    -> iPhone actor-backed local document
       -> workout debits + passive intervals + derived sleep events
       -> deterministic replay, clamp, bounded snapshot
       -> balance immediately before workout startedAt
       -> derived-balance claim through iPhone-only write route
    -> server terminal finalisation transaction
       -> exact v1 multiplier or neutral unavailable-evidence fallback
       -> effective XP projections + stored workout-history label
    -> iPhone UI
       -> merged WatchConnectivity application context
    -> Watch persisted replica -> Watch UI

Apple Health sleepAnalysis
    -> observer wake-up signal
    -> anchored reconciliation of additions/deletions
    -> local minimal sample index
    -> one base event plus optional Deep top-up in one stable night bucket
    -> same iPhone replay
```

Authority is deliberately split:

- The server is authoritative for the existence, cost, and formula version of a workout debit.
- The server is authoritative for base workout scoring, the mapping from accepted balance to XP tier, and the single terminal XP outcome.
- The iPhone is authoritative for the combined balance, passive recovery, sleep contribution, and the pre-workout balance it derives from a complete server-scoped ledger.
- Apple Watch is a monotonic replica and never independently calculates or edits Energy.
- UI models render a validated snapshot; they do not mutate balances directly.

## Core model

### Constants and bands

Schema and formula constants live in one dependency-free `RecoveryEnergyRules` value:

| Constant | MVP value |
|---|---:|
| schema version | `1` |
| workout formula version | `1` |
| minimum / maximum | `0 / 100` |
| initial balance | `100` |
| fallback workout cost | `15` |
| workout minimum / maximum cost | `8 / 35` |
| passive interval | `3 hours` |
| passive points per interval | `1` |
| sleep duration target | `8 hours` |
| sleep duration maximum | `24` |
| continuity maximum | `4` |
| exact automatic Deep threshold | `90 minutes / 5,400 seconds` |
| Deep top-up ratio | `11 / 10` of base recovery, rounded to whole Energy |

Bands are inclusive: `80...100 Energized`, `60...79 Ready`, `30...59 Recovering`, and `0...29 Low`.

### Workout formula v1

The Energy cost is independent of base XP, muscle attribution, and Energy balance:

```text
valid duration = finite end > start
durationMinutes = (end - start) / 60
cost = clamp(8, 35, 8 + round(durationMinutes / 5))
invalid or missing duration -> 15
```

Rounding is to nearest with halves away from zero. Representative fixtures:

| Workout | Duration | Cost |
|---|---:|---:|
| Short session | 20 min | `12` |
| Typical session | 60 min | `20` |
| Long session | 90 min | `26` |
| Capped session | 180 min | `35` |
| Invalid timestamps | — | `15` |

The server writes both `cost` and `formulaVersion`; clients never recalculate an old debit under a later formula.

### Passive restoration

One point is requested for every complete three-hour interval after local activation. Each interval has a stable source ID derived from activation instant and zero-based interval number. Intervals are materialised up to the supplied `now`, never for a clock that moved backwards, and never twice. Eight intervals per 24 hours give at most eight requested passive points per day; clamping may apply fewer.

This is elapsed-time restoration, not a daily streak. A rest day is meaningful because it contains credits without a workout debit.

### Sleep formula v1

For the selected source within a night:

```text
durationPoints = round(24 * min(asleepSeconds / 28_800, 1))
efficiency = asleepSeconds / (asleepSeconds + awakeSeconds)
continuityPoints = round(clamp(0, 4, 4 * (efficiency - 0.75) / 0.20))
sleepRequested = clamp(1, 28, durationPoints + continuityPoints)
```

`continuityPoints` is zero when trustworthy awake intervals are absent. Unioned intervals, not summed samples, determine durations. A night with 7h42 asleep and 18m awake requests `+27` (`23 + 4`). At balance 88 its user-facing applied change is `+12`, ending at 100.

Passive restoration remains additive when sleep is present. Sleep improves fidelity; it does not replace the baseline mechanism.

### Deep-sleep top-up v1

The Deep calculation happens only after the canonical night bucket and one source have been selected. The adapter retains exact local `.core`, `.deep`, and `.rem` stage identity while keeping the legacy coarse asleep value decodable. For that selected source:

```text
deepSeconds = union(exact automatic Deep intervals)
              - overlap with exact automatic Core or REM intervals
eligible = source is not user-entered && deepSeconds >= 5_400
boosted = (baseSleepRequested * 11 + 5) / 10
deepTopUp = eligible ? boosted - baseSleepRequested : 0
```

The integer expression is round-to-nearest with positive halves away from zero. It applies to the already-rounded base sleep restoration; it does not reweight duration or continuity inputs. Thus base `27` creates a separate `+3` top-up and base `28` also creates `+3`. The base event remains `sleep:v1:<bucket>` and the optional top-up is `sleep:v1:<bucket>:deep-bonus`, at the same effective instant. Together they are one canonical night with two auditable ledger rows.

Deep duplicates and overlaps from the selected source are unioned. Exact automatic Deep time overlapping exact automatic Core or REM is ambiguous and subtracted. A second tracker cannot contribute Deep time to the selected source. User-entered stages are absent from both sides of the bonus calculation, so they neither manufacture a bonus nor subtract from automatic evidence. User-entered-only data, a missing exact stage, an unknown future stage, non-finite input, and `5,399` automatic seconds or less produce no top-up and no penalty. Corrections and explicit HealthKit deletions can replace or remove either stable event; reconciliation then refolds every later balance.

No trend, stage percentage, quality score, streak, or health judgement is derived. Raw intervals and exact stage facts remain only in the protected iPhone document. A bounded derived top-up row may be shown on iPhone and Watch.

### Workout-XP formula v1

The existing scorer produces immutable **base XP**. Once the iPhone supplies complete evidence, the server derives the tier from the Energy balance immediately before the workout's valid `startedAt`:

```text
balance == 100  -> Fresh legs   -> multiplier 110 / 100
30...99         -> Normal Energy -> multiplier 100 / 100
10...29         -> Low Energy    -> multiplier  75 / 100
0...9           -> Exhausted     -> multiplier  25 / 100
```

The boundaries are exhaustive and non-overlapping. The target workout's debit is excluded from its own pre-start snapshot and is applied later at its end time. Only recovery events and earlier workout debits with `effectiveAt < startedAt` participate; an event exactly equal to the start boundary is not “before” it. Deterministic `(effectiveAt,id)` ordering resolves ties among the included facts. A missing or invalid start cannot fall back to end time for XP and produces the neutral unavailable-evidence outcome.

The multiplier applies uniformly to every base skill/set attribution through one dependency-free function. Values remain finite `Double` source facts; storage and reconciliation do not independently round set, exercise, skill, and workout totals. UI formatting may round only for display. Energy does not modify exercise metrics or rolling-best state.

Because a cost is applied after the pre-workout snapshot, a fully recovered balance naturally gives Fresh legs only to the first workout. A later workout receives Fresh legs only if intervening restoration returns Energy to exactly `100`. Workouts are never blocked, including in the Exhausted range.

### Event and fold contract

Each durable event stores only source facts:

```swift
RecoveryEnergyEvent(
    id: String,                  // stable source key
    kind: .workout | .sleep | .passiveRest,
    effectiveAt: Date,
    requestedDelta: Int,        // negative workout, positive restoration
    title: String,
    detail: String?,             // bounded presentation summary
    sleepDurationSeconds: Int?   // derived total only
)
```

Replay sorts by `(effectiveAt, id)`, begins at `100`, applies every requested delta with `0...100` clamping, and derives `balanceBefore`, `appliedDelta`, and `balanceAfter`. Exact duplicate insertion is a no-op. The same ID with changed source facts is an explicit upsert only for correctable local sleep events; contradictory immutable workout or passive events fail validation. A spend at zero remains visible with applied delta `0`.

Changing a sleep contribution can revise later historical balances because the entire ledger is replayed. That is intentional: the present balance and audit trail remain mathematically consistent. The UI labels corrected Health data factually and does not notify twice.

Events older than local activation are ignored while the corresponding server cursor still advances. This establishes a non-retroactive cut-over for existing users.

## Server debit persistence and feed

Migration `v4-recovery-energy-workout-debits` creates:

```sql
CREATE TABLE recovery_energy_workout_debit (
    sequence INTEGER PRIMARY KEY AUTOINCREMENT,
    workout_id TEXT NOT NULL UNIQUE
        REFERENCES workout_log(workout_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    occurred_at DOUBLE NOT NULL,
    title TEXT NOT NULL,
    cost INTEGER NOT NULL CHECK (cost BETWEEN 0 AND 100),
    formula_version INTEGER NOT NULL CHECK (formula_version > 0)
);
```

`occurred_at` is the workout end time. `sequence` is insertion order and is the only feed cursor, because delayed Hevy ingest can contain an older workout time. The table is not backfilled; legacy workouts truthfully have no Energy debit.

`GET /energy/workout-debits?after=<sequence>&limit=<limit>`:

- requires the existing read key;
- accepts `after >= 0`, default `0`;
- accepts `limit 1...100`, default `50`;
- orders by `sequence ASC` and reads `limit + 1` to calculate `hasMore`;
- returns schema version 1, the page, `nextCursor`, and `hasMore`;
- keeps `nextCursor == after` for an empty page;
- rejects malformed/unknown query values and returns 503 if the store is unavailable.

The app keeps requesting while `hasMore` is true. It atomically persists the merged events and resulting cursor; advancing the cursor first is forbidden.

For the XP phase, the read contract gains the workout's valid `startedAt`, the pending finalisation challenge/version, and its target insertion sequence. The cursor feed's terminal page is also a server-issued debit high-water mark. Reaching only the target is insufficient when other already-persisted debits remain unread. A legacy debit without `startedAt` remains valid for Energy spending but cannot receive a non-neutral XP tier.

## Two-phase Energy-aware XP finalisation

### Persistence and projections

Migration `v5-energy-xp-finalisation` must preserve the current append-only score facts and add one state row per newly scored workout. The exact SQL may follow repository naming conventions, but the durable shape is binding:

```text
workout_energy_xp_outcome
    workout_id                 primary key / workout foreign key
    status                     pending | applied | neutralUnavailable
    challenge                  unique unguessable server value
    started_at                 authoritative Hevy start
    deadline_at                server finalisation deadline
    through_debit_sequence     nullable claimed server high-water mark
    pre_workout_balance        nullable 0...100
    tier                       nullable typed v1 tier
    multiplier_numerator       terminal rational value
    multiplier_denominator     terminal rational value
    rules_version              nullable until terminal
    phone_store_instance_id    nullable bounded identifier
    phone_ledger_revision      nullable non-negative revision
    evidence_version           nullable until terminal
    finalised_at               nullable until terminal
```

The base `xp_event` and `workout_set_xp` values remain the scorer's immutable, unmultiplied facts. New pending awards are excluded from skill totals until terminal finalisation, while workout history may truthfully show the base trace with `XP finalisation pending`. Applied reads multiply every base attribution by the stored rational through one shared projection. `neutralUnavailable` uses `1/1`. Legacy awards with no outcome row retain their existing XP at `1.00x` and do not gain a fabricated historical Energy label.

The initial webhook transaction writes the award marker, base XP trace, workout history, rolling bests, debit, and pending outcome together. `deadline_at` is the injected server commit time plus the configured grace period, never the possibly delayed Hevy `startedAt` or `endedAt`; a backdated webhook therefore receives the same fair window as a live one. A failure rolls all of them back. Rolling bests become available to later scoring immediately and are never multiplied. A duplicate Hevy webhook observes the existing award/outcome and cannot create a second challenge, deadline, debit, base score, or terminal result.

### Phone claim and write authentication

The iPhone uses a bounded endpoint such as:

```text
PUT /energy/workouts/:workoutID/xp-finalisation
Authorization: APP_WRITE_API_KEY

{
  challenge,
  evidenceVersion,
  energyRulesVersion,
  preWorkoutBalance,
  workoutCursor,
  storeInstanceID,
  ledgerRevision,
  computedAt
}
```

`APP_WRITE_API_KEY` is a new, independently generated server secret. It is a logically separate value from the read key; the validated origin, read key, write key, and connection generation are committed atomically in one iPhone-only Keychain record with this-device-only accessibility so a process interruption cannot pair new secrets with an old origin. The write value is never accepted by a read route, reused as `READ_API_KEY` or `HEVY_WEBHOOK_SECRET`, embedded in source, logged, returned by an API, or included in WatchConnectivity. The existing read key remains read-only and may continue to reach the Watch. The server rejects the read key on this `PUT` route.

The request never includes HealthKit UUIDs, stages, sources, intervals, Deep or total sleep duration, query anchors, or a client-selected multiplier/tier/XP amount. Apart from the derived balance, it contains only bounded non-HealthKit attestation facts needed to bind that balance to the challenge and prove freshness. In the same transaction that attempts the terminal transition, the server validates the challenge, bounds, rules/evidence versions, pending state, and that `workoutCursor` exactly equals the current server maximum debit sequence. A lower value is retryably stale; a value beyond the server maximum is invalid. In either case the row stays pending. The server then maps `preWorkoutBalance` to the exact v1 tier itself. The authenticated iPhone is the trusted authority for the derived balance; the server remains the authority for its XP interpretation.

### Complete evidence and neutral fallback

The phone may send a balance claim only when all of these hold:

- the protected document for the same normalised server origin is active and valid;
- `startedAt` is finite and is not earlier than local Energy activation;
- the workout-debit feed has been drained to a server-issued high-water mark, the durably stored cursor equals the claim's `workoutCursor`, and no failed page or persistence write is hidden behind that cursor;
- passive intervals have been materialised through `startedAt`;
- replay excludes the target workout and returns the balance immediately before its start;
- all evidence required for any non-neutral tier, including Fresh legs, is complete rather than missing, stale, unavailable, or operationally incomplete.

When sleep recovery is explicitly disabled, the workout/passive ledger is the
complete selected model. When it is enabled, completeness additionally requires
a canonical asleep night ending at or before `startedAt` and no more than 20
hours earlier. Awake-only data, older retained nights, failed/backfill-pending
reads, or a future-dated workout remain incomplete. The age bound is evidence
freshness, not a medical or sleep-quality judgement.

An uncertain phone never submits `0` as a sentinel and cannot prematurely close the opportunity for a valid claim. It may report a bounded unavailable-evidence status, but the outcome remains pending until the server's deadline. At `now >= deadline`, a server-clock-driven finaliser atomically transitions `pending -> neutralUnavailable` at rational `1/1`; an applied claim is accepted only while `now < deadline`. The grace duration is configuration, not part of the XP formula; tests inject a clock and exercise both sides of its exact boundary. Pending XP may be delayed, but a disconnected phone cannot be punished or erase a Fresh-legs opportunity before the grace window ends.

The server stores the accepted balance and tier as a historical workout fact. Later HealthKit corrections, a newly backdated Hevy workout, or a different current Energy balance do not rewrite terminal XP. This freeze is necessary because the server cannot prove that no future local or delayed event will alter a retrospective fold. History labels the result as the evidence accepted for that workout, not as the user's current state.

### Idempotency and race semantics

Finalisation is one compare-and-set transaction over the pending row:

- `pending -> applied` for the first valid phone claim;
- `pending -> neutralUnavailable` only for the server deadline finaliser, or a request that asks the server to run that same deadline check after it has elapsed;
- a terminal row is checked before pending-only freshness rules, so an exact retry matching its stored fingerprint returns success even when the server's debit high-water mark has since advanced;
- a contradictory phone retry returns conflict and cannot alter XP;
- a phone claim racing the deadline uses the first committed terminal transition; the loser reads and returns that result;
- a webhook retry before or after finalisation never resets the row.

Terminal rows are immutable. Any failure while validating or committing the outcome leaves the row pending and effective XP absent; it never half-applies a multiplier to only some skills or history rows.

### Migration and deployment order

- Existing persisted sleep descriptors decode without an exact stage and remain eligible for their base event only. The migration never infers historical Deep time from `hasSleepStage`; no retroactive top-up is fabricated. Newly delivered exact additions/deletions can safely create or remove the stable bonus event.
- Existing server awards and workouts are legacy-final at `1.00x`. They are not backfilled with a guessed Energy balance or history label.
- The server migration and read-compatible payloads deploy before an iPhone can submit a claim. During mixed versions, old clients ignore optional pending/outcome fields and the server eventually applies the neutral fallback.
- `APP_WRITE_API_KEY` is configured before the write route is enabled. Absence of that secret disables the route loudly; it must not fall back to `READ_API_KEY`.
- Rollback leaves terminal outcomes readable. A previous app ignores new optional fields; a previous server cannot receive claims, so the new phone retains its bounded outbox and reports finalisation unavailable rather than discarding it.

### Deterministic XP test matrix

| Fixture | Expected terminal result |
|---|---|
| balance `100` immediately before `startedAt` | Fresh legs, `110/100` |
| balances `99` and `30` | Normal Energy, `1/1` |
| balances `29` and `10` | Low Energy, `75/100` |
| balances `9` and `0` | Exhausted, `25/100`; workout still accepted |
| target debit plus recovery after start | neither changes that workout's pre-start tier |
| prior event exactly at start | excluded by the strict pre-start boundary |
| workout start before activation or absent | neutral unavailable, never end-time fallback |
| delayed/backdated webhook | deadline is based on server commit time, so the full grace window remains |
| cursor one short of the issued high-water mark / wrong origin / unreadable document | no balance claim; neutral fallback remains available |
| unavailable report before deadline | outcome stays pending so a later complete claim may still win |
| target debit is present but server maximum is above the claimed cursor | server returns retryable stale-sync conflict; outcome stays pending |
| claim cursor is beyond the server maximum | invalid claim; outcome stays pending |
| new debit races terminal finalisation | serial transaction order decides whether the claim retries or freezes before that later fact |
| exact applied retry arrives after a later debit | stored terminal fingerprint is returned before pending-only freshness checks |
| exact phone request repeated | one terminal row and unchanged effective XP |
| same challenge with different balance/revision | conflict; original terminal row unchanged |
| duplicate webhook before or after finalisation | one base trace, debit, challenge, and outcome |
| claim and deadline commit concurrently | first compare-and-set wins exactly once |
| finalisation write fails after validation | transaction rolls back to pending; no partial skill projection |
| legacy award without outcome | existing `1.00x`, no invented tier |
| encoded claim and Watch snapshot | neither contains HealthKit identifiers, stages, sources, intervals, duration, or anchor |
| read key on write route / write key on read route | rejected |

The projection matrix additionally proves that workout, exercise, set, skill-ledger, and headline totals reconcile for `1.10x`, `1.00x`, `0.75x`, and `0.25x`, including a zero-XP base workout. The base formula is unchanged in all four fixtures.

## Local persistence

`RecoveryEnergyStore` is `@MainActor` for presentation and delegates file operations and fold calculations to value types/actors. Its version-1 Codable document is scoped by the complete normalised server base URL plus a non-secret SHA-256 identity token derived from the saved read credential, and contains:

- schema version, unique store-instance ID, and monotonic snapshot revision;
- activation instant and last passive interval index;
- workout-feed cursor and all accepted Energy source events;
- sleep-recovery enabled preference;
- archived HealthKit query anchor and a minimal local sleep-sample index.

The document is written atomically under Application Support, excluded from backup, with complete-until-first-authentication data protection. A corrupt or unsupported document is quarantined and a new store starts at 100; it is never partially trusted. The player's last tap on Sleep recovery is also saved outside the document, for that scope only. A new store starts with sleep on only if that choice is on and iOS has already asked for sleep access on that phone; the choice is kept either way. So a new phone starts with Sleep recovery off, counting a standard night each morning, until the player switches it on once and is asked for access. A valid document's own setting always wins. Opening a document never saves a choice, with one exception: the first account to open after the update settles, once, the single value earlier builds kept for the whole phone. Nothing can tell a false "off" left by an earlier build from the player's own, so a player whose Sleep recovery is off after the October update must switch it on once more. UI reads remain available from the last valid in-memory snapshot during a failed refresh.

The document's base path and credential identity are both part of its scope, so switching deployments or saved identities never applies one server's workout cursor or pending mutation outbox to another. Sleep and passive state belong to the active local profile. Changing either value selects or creates its own document rather than merging identities; the credential itself never enters the document or filename.

The XP phase extends the local document with a bounded, durable finalisation outbox keyed by workout ID/challenge. The phone persists the drained feed cursor and a complete derived claim before attempting the `PUT`, retries the identical bytes after transport failure, and removes it only after a terminal server response. Cursor advancement through the claimed high-water mark, claim creation, and the accepted debits remain one local replacement so a crash cannot forget an unsubmitted claim. A retryable stale-sync response causes a fresh drain and a newly persisted claim; an ambiguous transport failure retries the previous bytes first so it cannot overwrite a terminal success. `APP_WRITE_API_KEY` is not part of this document; it lives only in the atomic iPhone-only Keychain credential record and is excluded from the Watch context.

## HealthKit reconciliation

### Capability and permission

The iPhone target links HealthKit, enables the HealthKit and background-delivery entitlements, and supplies `NSHealthShareUsageDescription`. It requests read access only to `HKObjectType.categoryType(forIdentifier: .sleepAnalysis)` after the user enables sleep recovery in Settings. There is no HealthKit write permission and no Watch HealthKit capability.

The app never says that read permission is definitely denied: HealthKit intentionally does not reveal that status. Honest UI states are `Not enabled`, `Unavailable`, `Enabled — no sleep data yet`, `Using Apple Health sleep`, and `Needs attention` after an operational error.

### Observer and anchored query

When enabled, a shared HealthKit client installs an observer during app launch, enables best-effort background delivery, and treats every callback only as a reconcile signal. Foreground activation also reconciles. An anchored query supplies additions plus `HKDeletedObject` UUIDs; sample index, new anchor, derived sleep-event replacements, and ledger snapshot are persisted as one logical update.

An empty result never erases known sleep data because read denial and “no new samples” are indistinguishable. Only explicit deleted UUIDs remove samples. Disabling the feature stops observation/background delivery and purges raw/minimal HealthKit sample records and the anchor; already-derived Energy history remains. Re-enabling performs an initial query and idempotently replaces the same night events.

### Sample interpretation

- Count `.asleep`, `.asleepUnspecified`, `.asleepCore`, `.asleepDeep`, and `.asleepREM` as asleep for base restoration.
- Count `.awake` only for continuity.
- Ignore `.inBed` and unknown future values.
- Clip invalid/non-positive intervals and union overlaps before measuring.
- Convert each sample immediately to a minimal local descriptor: UUID, start/end, coarse asleep/awake value, optional exact local Core/Deep/REM stage, source key, user-entered flag, and whether it contains staged detail. No metadata dictionary is retained.
- Only an exact automatic `.asleepDeep` descriptor can contribute to the Deep threshold. A legacy coarse asleep value or unknown future stage remains valid for base recovery but is neutral for the top-up.

### Stable night and source policy

A night bucket is the UTC day containing the sample end after subtracting 12 hours:

```text
bucket = floor((sampleEndUnixSeconds - 43_200) / 86_400)
eventID = "sleep:v1:<bucket>"
```

The noon boundary keeps ordinary overnight sleep stable across timezone changes. Split sleep and naps in the same bucket aggregate and cap at the eight-hour duration target; this is a documented MVP policy.

Within a bucket, the app selects one source rather than unioning competing trackers. Candidates rank deterministically by:

1. automatically recorded before user-entered;
2. staged sleep before unspecified-only sleep;
3. Apple Watch source name before other sources;
4. larger unioned asleep duration;
5. stable lexical source key.

A manual source remains eligible for ordinary base recovery when it is the only source, but never receives the Deep top-up. This avoids double-counting Apple Watch and third-party mirrors while keeping user-entered Health data useful without turning manually entered stages into a reward input.

There is exactly one selected source and one canonical bucket. Its base event and optional `:deep-bonus` event are reconciled together. Corrected/deleted stage samples can remove only the bonus while retaining base recovery, revise both, or remove the complete night when no valid asleep samples remain.

## Watch snapshot contract

The phone sends only:

- schema version, store-instance ID, and monotonically increasing revision;
- current balance and band;
- up to 20 recent privacy-bounded ledger rows; sleep rows retain only a generic
  moon-labelled cause and applied delta, never sleep or Deep duration;
- sleep connection presentation state, never raw samples or source identifiers.

The bounded MVP does not persist a separate seen/unseen acknowledgment or
one-shot reveal state. The latest sleep restoration remains visible as a durable
moon row on the phone and Watch; acknowledgment, animation and notification
semantics stay with the explicitly deferred morning-presentation workstream.

The existing `ConnectionSettings` remains the only `WCSessionDelegate`. Every call to `updateApplicationContext` sends one complete URL/read-key/Energy dictionary plus a monotonic connection generation; the write key is absent. A base-URL or read-credential scope change sends an empty bridge snapshot before the new local store loads, so old-profile Energy never travels beside new credentials. The Watch rejects older generations and incomplete/malformed dictionaries. Within one accepted generation, a new store instance replaces the replica; otherwise only a greater revision is accepted. The last accepted snapshot is persisted in `UserDefaults` so the HUD works offline. Interactive messages may reduce latency but are never required for correctness.

## UI and accessibility contract

The iPhone home card sits below headline progress and pushes an Energy detail screen. It contains the golden boot, `n/100`, the state word, and latest material change. The detail screen shows the balance, band, recent reverse-chronological ledger, “How Energy works”, and sleep connection state.

The Watch launcher's status strip shows the golden boot and whole balance without displacing a primary destination. Tapping it opens a compact detail/history view. Layout remains legible at 40, 41, and 46 mm sizes.

The moon appears beside sleep restoration, not as a balance. Example accessibility values:

- iPhone: `Energy, 88 of 100, Energized. 12 Energy restored from sleep last night.`
- Watch: `Energy 88, Energized.`

Workout history additionally renders the server-stored XP outcome. Examples are `Fresh legs, 100 Energy before workout, 1.10 times XP`, `Low Energy, 24 before workout, 0.75 times XP`, `Exhausted, 7 before workout, 0.25 times XP`, and `Neutral XP, 1.00 times, Energy evidence unavailable`. The fallback has no balance or Energy tier, and the UI never recalculates either from the current balance.

Every state has a number and label in addition to colour. Reduce Motion uses the same static before/after copy; the bounded MVP does not require animation.

## Durable action and write contract

| Action | Authoritative writes | Idempotency / stale guard | Failure behaviour | Required proof |
|---|---|---|---|---|
| Record a base score | base XP trace/history/bests + debit + pending XP outcome | unique `workout_id`; existing score key; unique challenge | any write failure rolls the complete base transaction back | injected rollback and duplicate tests |
| Read a debit page | none | insertion cursor and stable ordering | invalid query is 400; unavailable store is 503 | auth, cursor, backdated, empty-page tests |
| Merge a page on iPhone | debit events + cursor in one document replacement | stable workout ID and monotonic cursor | no cursor advancement on failed file write | reopen and injected-write tests |
| Materialise passive time | stable interval events and interval watermark | interval source ID | clock rollback produces no event | boundary/rollback tests |
| Reconcile sleep | minimal sample index + anchor + replaced base/top-up events | HealthKit UUID deletions; one bucket with stable base and bonus IDs | empty/failed query preserves known data and old anchor | redelivery, overlap, 90m boundary, manual neutrality, deletion, correction tests |
| Queue XP claim | derived balance envelope in local outbox | workout/challenge fingerprint and drained debit high-water mark | failed network never drops or changes queued bytes | reopen and retry tests |
| Finalise XP from phone | terminal outcome row and effective projection | pending compare-and-set; exact retry is a no-op | invalid/stale/contradictory claim changes nothing | auth, boundary, idempotency, rollback tests |
| Finalise neutral timeout | terminal `1.00x` unavailable outcome at `now >= deadline` | same pending compare-and-set and server clock | absence is never mapped to balance zero or finalised early | injected-clock and phone/timeout race tests |
| Publish Watch state | complete application context | connection generation, then `(storeInstanceID, revision)` | incomplete/older generation or old/equal revision is ignored | ordering and persistence tests |
| Disable sleep | preference plus purge of raw sample index/anchor | repeatable set operation | derived history and passive recovery remain | disable/re-enable test |

## Safety invariant matrix

| Context | Event | Required result | Forbidden result | Named proof |
|---|---|---|---|---|
| Pre-workout Energy is 100 | complete claim finalises | Fresh legs and exactly `1.10x` base XP | treating 99 as Fresh legs | `freshLegsRequiresExactlyOneHundred` |
| Pre-workout Energy is 30/29/10/9 | complete claims finalise | exact `1.00x/0.75x/0.75x/0.25x` boundaries | gaps or overlapping tiers | `energyXPTierBoundaries` |
| Energy is 0 | workout completes | workout/debit remain; Exhausted finalises at `0.25x` with complete evidence | blocking or discarding the workout | `zeroEnergyNeverBlocksWorkout` |
| Base-score transaction | debit or pending-row insert fails | base XP/history/bests/debit/outcome all absent | partial score commit | `baseScoreFailureRollsBackTransaction` |
| Server retry | same workout is processed | one debit, one base score and one existing outcome | a second spend, challenge, or XP award | `duplicateWorkoutHasOneBaseScore` |
| Phone evidence is missing/stale | deadline expires | terminal `1.00x` unavailable fallback with no Energy tier | fabricated balance or Low/Exhausted inference | `missingEvidenceFinalisesNeutral` |
| Target debit is present but server high-water mark is not reached | phone considers a claim | no applied tier; neutral fallback remains available | claiming from a partial server ledger | `targetAloneDoesNotProveCursorCompleteness` |
| Server high-water mark advances before terminal commit | phone claim arrives | retryable stale-sync conflict and pending outcome | accepting a balance that omitted a committed debit | `claimRevalidatesCurrentDebitHighWaterMark` |
| Phone claim races timeout | both attempt pending transition | exactly one terminal result wins | multiplier applied twice or terminal rewrite | `claimAndTimeoutRaceHasOneWinner` |
| Phone was offline >50 workouts | pages are fetched | every sequence is merged once | capped-history gap | `cursorPaginationHasNoGaps` |
| Sleep callback repeats | identical samples arrive | same ledger and balance | duplicate restoration | `sleepRedeliveryIsIdempotent` |
| Automatic Deep total is 5,400s | selected source reconciles | separate rounded top-up in the same night bucket | second night or combined trackers | `deepSleepThresholdIsExact` |
| Deep total is 5,399s/manual/unavailable | selected source reconciles | base recovery only | top-up or penalty | `ineligibleDeepDataIsNeutral` |
| Sleep sample changes | addition/deletion arrives | base/top-up IDs are replaced or removed and ledger refolds | additive double-credit | `sleepCorrectionRefoldsInterveningClamp` |
| Health access is absent | app refreshes | passive recovery and all workouts continue | penalty or repeated prompt | `missingSleepDataIsNeutral` |
| Two trackers overlap | same night is reconciled | one deterministic source is selected | summed tracker durations | `competingSourcesDoNotDoubleCount` |
| Watch gets stale context | revision is old/equal | persisted snapshot is unchanged | balance rollback | `watchRejectsStaleEnergySnapshot` |
| Timezone changes | same HealthKit intervals reconcile | same stable sleep event ID | second night credit | `nightIdentityIgnoresDeviceTimezone` |

## Operational and privacy requirements

- Never log either app key, a derived claim body, raw HealthKit sample, sample UUID, sleep source, stage interval, sleep duration, or archived query anchor.
- Existing server `READ_API_KEY` remains read-only and protects GET routes. Energy-aware XP requires a distinct `APP_WRITE_API_KEY` for the narrow iPhone finalisation route; it never reaches WatchConnectivity. `HEVY_WEBHOOK_SECRET` remains server-to-Hevy only.
- HealthKit is device-only and optional. Simulator fixtures exercise calculation and UI; a signed physical-device build is required to prove authorisation, observer background delivery, deletion reconciliation, and Watch sync.
- `project.yml` is edited before project generation. The generated Xcode project is checked for both generic simulator builds.
- README/HANDOVER document capability and real-device setup without claiming that unsigned CI proves HealthKit delivery.

## Acceptance examples

### Typical flow

Activation starts at 100. Immediately before a 60-minute workout begins, the complete phone ledger reports 100, so the server finalises that workout as Fresh legs at `1.10x` base XP. Its cost 20 is then applied and the iPhone shows 80. A second workout started without full restoration cannot receive Fresh legs. Nine hours later three passive points have been requested, reaching 83. A night with 7h42 asleep and 18m awake requests base `+27`; if the selected automatic source also has exactly 90 minutes of unambiguous Deep sleep, a separate rounded `+3` top-up follows in the same bucket. Clamping may apply fewer points, and history explains both rows.

### Missing phone evidence

The server records a workout while the phone is offline. It retains the base trace and pending outcome; it does not guess that Energy was zero. If no complete scoped claim wins before the bounded deadline, one compare-and-set transition stores `Neutral XP · 1.00x · Energy evidence unavailable` with no balance or Energy tier. A late claim reads that terminal result and cannot reduce it.

### Correction through a clamp

Start 90, sleep requests +20 (applies +10 -> 100), then workout -30 (->70). HealthKit corrects sleep to +10. Replaying yields 90 ->100 ->70: the present stays 70. If corrected to +5, replay yields 90 ->95 ->65. Applying only the raw difference to the present value would be wrong around the clamp, so full replay is mandatory.

### Long offline feed

The server has sequences 1...135, including a late-ingested workout whose `occurredAt` is older than sequence 40. The app fetches 50, 50, and 35 rows by sequence, atomically advancing to 135. Replay still places each debit by `(effectiveAt,id)`. No row is lost because cursor order and ledger order serve different purposes.
