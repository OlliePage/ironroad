# Ironroad — handover

Paste this, or point Claude at it: *"Read HANDOVER.md and ironroad-app-spec.md, then continue."*

You are continuing work on **Ironroad**: a personal iOS + watchOS app that turns
logged training into RuneScape-style skill levels. Single user, no accounts, no
sharing, not shipping to the App Store.

`ironroad-app-spec.md` in the repo root is the authority on mechanics, formulas
and constants. `design/` holds the Claude Design bundle and is the authority on
appearance. Where they disagree, the spec wins on behaviour and the design wins
on appearance. Read both before writing anything. They are current — do not go
looking for newer versions.

---

> **OUTSTANDING — read before deploying.** The repo was renamed to Ironroad on
> 2026-09-02. Production is still Fly app `fitness-xp` at `fitness-xp.fly.dev`
> serving `/data/fitnessxp.sqlite`; the repo says `ironroad` everywhere. A
> `fly deploy` before the migration in `docs/operations/production-runbook.md`
> section 0 will start against an empty database and serve level 1 in every
> skill, without failing loudly.

---

## Multi-user seams

Rows, stores and routes are scoped by a `UserID`. `SingleOwnerUserResolver` in
`Sources/IronroadServer/CurrentUser.swift` is the **only** place that decides
which account a request belongs to, and it ignores the request entirely - the
read key authenticates the deployment rather than a person. Migration
`v9-user-scoping` added `user_id` to every user-owned table.

Two mechanical checks keep the seam honest, and both currently pass:

```sh
# Exactly one hit: the v9 backfill, where historical ownership is decided.
grep -rn "\.owner\b" Sources/ --include="*.swift" | grep -v CurrentUser.swift | grep -v UserID.swift

# Exactly one file: the exercise template cache, shared by design.
grep -L "user_id" Sources/IronroadPersistence/SQLite*.swift
```

`WorkoutEnergyXPTimeoutStore` is deliberately unscoped - it is a background
sweep that must finalise every account's expired outcomes.

**Accounts themselves are an explicit non-goal.** Authentication, registration,
per-user Hevy keys and routing a webhook to a user all need a product design
document that does not exist. Adding a second user today would be a change to
the resolver, not to the persistence layer - which was the entire point.

---

## How to work

- **Ask before architectural decisions that aren't in the spec.** Propose options
  with tradeoffs rather than picking one and moving on.
- **The formulas are load-bearing** and calibrated against research (detraining
  rates, MyZone bands, the RuneScape XP curve). Implement them as written. If one
  produces obviously wrong output, say so rather than adjusting the constant.
  This has already happened once — see Prayer, below.
- **Every constant is a guess Ollie will want to tune.** Make them configurable,
  not inlined.
- **Small, reviewable commits.**
- **UK English** in user-facing copy.
- **Test heavily**, especially the XP engines.

---

## The MVP workstreams

Two original task-by-task implementation plans exist. Both workstreams are committed:
the server/scoring foundation is `b11cc38` and the live iPhone/Watch read path
and design surface is `e163c3d`. The server is deployed; keep the plans as the
acceptance trail and use the remaining setup notes below for external steps.

1. `docs/superpowers/plans/2026-09-01-mvp-server-ingest.md` — Hevy webhook
   through to persisted XP, plus the levels endpoint the app reads. Ten tasks.
2. `docs/superpowers/plans/2026-09-01-mvp-app-read-path.md` — the phone and
   watch grids showing real levels. Five tasks.

Task 0 was run against the real account. Its exact exercise-type counts and API
shape findings are recorded below and pinned in tests.

Everything outside those two plans — decay, the broader drop table, lamps,
pets, quests, diaries, the collection log, HealthKit-fed cardio, notifications
and widgets — is deliberately out of MVP scope and still described below. One
server-authoritative weapon/drop vertical slice is now present locally as the
foundation for that later game system.

Notifications have an approved product direction, but the original Phase 1
plan is no longer dispatch-ready after Energy became a two-stage XP workflow:

- `docs/superpowers/plans/2026-09-02-live-workout-outcomes-design.md`
- `docs/superpowers/plans/2026-09-02-live-workout-notifications.md`
- `docs/superpowers/plans/2026-09-02-live-workout-notifications-energy-rebase.md`

They are plans, not shipped notification code. The binding rebase amendment
requires both iPhone-attested and deadline-neutral Energy terminalisation to
freeze the final XP, level transitions, unseen receipt and delivery intents in
one transaction. The task-by-task plan must be rewritten against the eventual
committed Energy/equipment baseline before it is assigned. Every Phase 1
outcome remains `reward: null`; broader loot/pets stay later work despite the
local Ironbound Barbell vertical slice.

Energy and sleep recovery have a separate approved product/design trail and a
locally implemented plan:

- `docs/product/2026-09-02-energy-and-sleep-recovery.md`
- `docs/superpowers/plans/2026-09-02-energy-sleep-recovery-design.md`
- `docs/superpowers/plans/2026-09-02-energy-sleep-recovery.md`

This work is present in the working tree and has not been committed or deployed
to Fly. A signed isolated Simulator run proved real HealthKit `sleepAnalysis`
read/anchor/deletion reconciliation against an Apple Health sample, in addition
to the automated and generic build gates. Physical-iPhone background delivery
and paired-Watch convergence remain open; do not describe the feature as
production-live until those separate steps pass and deployment is authorised.

---

## Repo state

**479 tests passing across 68 suites**, plus one iPhone shell UI smoke test.
`swift test` from the root and both generic Apple simulator compile gates pass.

The canonical GitHub remote is the private repository
`git@github.com:OlliePage/ironroad.git`. The local primary branch is named
`master` (there is no separate `main`) and tracks `origin/master` after the
2026-09-02 consolidation.

| Target | Status |
|---|---|
| `IronroadCore` | `Skill` (15, fixed grid order), XP maths, shared wire payloads, and dependency-free Recovery Energy ledger/sleep reconciliation. Shared server + app, no dependencies. |
| `HevyKit` | Models, client, live exercise-type mapping, muscle attribution and the fail-closed workout adapter. Server only — the server holds the Hevy key. |
| `IronroadServer` | Authenticated webhook ingest, durable recovery, scoring processor, store protocols, read APIs, Energy debit/challenge reads, the iPhone-only XP-finalisation write, and the neutral-deadline service. |
| `IronroadPersistence` | GRDB-backed SQLite ingest ledger, atomic base-XP + rolling-best + workout-trace + Energy-debit/pending-outcome store, rational terminal projections, and expiring exercise-template cache. |
| `ironroad-server` | Thin deployable executable that wires the complete production path. |
| `Apps/` | Live iPhone + Watch skill/log surfaces plus locally implemented Energy home/detail/HUD/history, optional iPhone-only HealthKit sleep reconciliation, protected Energy persistence, settings, HTTPS client, Keychain and bounded WatchConnectivity transfer. |

Both generic app-target builds succeed for iOS and watchOS Simulator. Xcode may
emit a benign AppIntents metadata message because the targets do not use
AppIntents; do not report that as an application compile failure.

The current Energy rules start at 100. Workout formula v1 is
`clamp(8, 35, 8 + round(durationMinutes / 5))` with a 15-point invalid-duration
fallback; complete three-hour intervals request one passive point. Sleep can
request up to 24 duration points at eight hours plus four continuity points.
A 60-minute workout costs 20; 7h42 asleep plus 18m awake requests 27, and at
least 90 minutes of exact automatic Deep sleep adds a separate rounded +3 in
that fixture. All visible changes report the amount actually applied after the
`0...100` clamp.

Workout-XP formula v1 reads the complete balance immediately before valid
`startedAt`: exactly 100 is Fresh legs `1.10x`; 30–99 is normal `1.00x`; 10–29
is Low Energy `0.75x`; and 0–9 is Exhausted `0.25x`. The debit applies after
the snapshot, so the first workout from 100 naturally consumes the bonus.
Energy never blocks ingest. Incomplete evidence cannot produce a tiredness
penalty: it stays pending until the server-clock deadline, then freezes neutral
at `1.00x`.

The server is authoritative only for immutable workout debit intents, written
inside the scoring transaction and read by insertion cursor. The iPhone owns
the combined event-sourced balance and keeps raw/minimal HealthKit samples and
the anchored-query cursor locally. Apple Watch receives only a validated,
revisioned snapshot with at most 20 privacy-bounded history rows; sleep/Deep
durations stay on iPhone. Sleep is opt-in,
read-only, and never a skill, XP source, streak, requirement or second balance;
missing sleep data has no penalty and passive restoration remains active. An
explicit sleep opt-out makes the non-sleep ledger authoritative; when enabled,
sleep evidence older than 20 hours at workout start is incomplete and can only
receive the neutral server fallback.

The production server is live at `https://ironroad.fly.dev` as Fly app
`ironroad` in `lhr`. It is configured as one always-on `shared-cpu-1x` 256 MB
machine (`auto_stop_machines = "off"`, `min_machines_running = 1`) with an
encrypted 1 GB `fitness_xp_data` volume mounted at `/data`. A live check on
2026-09-02 returned `/health` 200, unauthenticated `/skills` and
`/skills/biceps/ledger` 401, and an authorised fifteen-skill payload at
`totalLevel: 96`. The authorised Biceps ledger returns the one real 784.22 XP
award with `activeEffects: []`; like `/workouts`, it correctly marks that
pre-history-migration workout summary-only. A real Hevy workout ID posted to the
production webhook returned 200 and moved `totalLevel` from 15 to **96**;
automatic delivery from Hevy's developer webhook is not proven until the
outstanding manual subscription step below is completed.

That production description predates the Energy migration. The local Energy
debit table/route and app integration have not been deployed, and no production
Energy endpoint or migrated database has been verified.

**`LevelCurve` is verified** against all ten rows of the spec's cumulative XP
table, exactly. Level 92 lands at 0.49999 of the way to 99, so the halfway
property holds. Treat it as trustworthy.

**`CardioXP` is verified** against the spec's four-row worked example — both
paths and the awarded figure for all four sessions, plus the derived claims
(hard 45-minute session in the 8–10k band; per hour it pays 3.4× a flat walk).

### The webhook receiver, in one paragraph

The app never pulls workouts from Hevy. Hevy sends a workout ID to the server's
webhook, the server fetches the workout details from Hevy, and the app reads only
the scored result from `/skills`, `/skills/{skill}/ledger` and the authenticated
`/workouts` read path.
`WebhookIngestService` authenticates first,
then parses, then claims, then acknowledges, then works. Each step is where it is
because append-only XP gives no second chance: authenticating first keeps an
unauthenticated caller away from the parser, ledger and archive; claiming
*before* the 200 closes the window where a Hevy retry arriving mid-work would
score twice. Measured acknowledgement latency is 0.8 ms against Hevy's 5 s
budget. Verified end to end against the real binary, including a genuine 401
from Hevy on a bad key.

### Still outside MVP

1. **Decay** — per-skill grace periods and half-lives, evaluated nightly. Fully
   specified; unblocked.
2. **Muscle memory, comeback/neglect bonuses, bonus weekends** — the last needs
   the multiplier-stacking answer.
3. **HealthKit reads for XP** — cardio, mindfulness and flexibility remain
   unimplemented. Sleep read/reconciliation now exists locally only for Energy;
   it never feeds XP and still needs signed physical-device validation.
4. Bag, collection log, pets, quests, diaries → widgets and complication last.
5. **Daily step XP.** Deliberately skipped: the spec marks it optional and gives
   no steps-to-energy conversion, so implementing it means inventing the one
   number that decides whether it stays inside its 2,000 XP/day cap.

---

## Settled — do not relitigate

- **XP is appended, never recomputed.** Calculated once at ingest and written.
  Changing a constant later affects only future sessions. Levels never move
  retroactively. *This constraint drives most other decisions — a mistake at
  ingest is permanent, because there is no recompute to fix it with.*
- **Lifting XP is computed server-side**, triggered by Hevy webhooks, so a
  level-up push arrives while Ollie is still in the gym with the app closed.
  **There is no sync button anywhere in the app.**
- **HealthKit XP is computed on-device**, because Health data can't leave the
  phone. Cardio, flexibility and prayer catch up when the app or a background
  task runs. This asymmetry is intended, not a bug.
- **Webhook ingest is idempotent on workout ID.** Hevy expects HTTP 200 within
  5 seconds and resends otherwise: acknowledge immediately, process async.
- **Fail loudly.** If Hevy is down or the key expired, surface it. Silent failure
  means levels quietly stop moving and it goes unnoticed for a fortnight.
- **Skills cap at 99.** Nothing beyond is in scope.
- **No coaching.** The app reports; it never says what to train.
- **Swift end to end, one artifact, Hummingbird 2, hosted on Fly.io.** Because XP
  is append-only, any drift between two implementations of the level curve or the
  decay maths is permanently baked into training history. One language removes
  that risk — the shared maths lives in `IronroadCore`, compiled into both.
  Cloudflare Workers was considered and rejected: Swift can't run there, so it
  would have meant a second artifact or a second implementation of the maths.

---

## Still open — flag these, don't pick

Ollie's to decide. If you hit one, stop and ask.

1. **Multiplier stacking** — additive or multiplicative. Bonus weekend 1.5× with
   an amplified lamp 2× is either 3× or 2.5×, which determines whether hoarding
   pays.
2. **Lamp stacking** — each echo lamp carries the XP of the session that dropped
   it, so a stack of three is either three distinct lamps or one merged lamp.
3. **Endurance vs conditioning classification.** The spec's median-HR rule is
   implemented as written, *including its known flaw*: forty minutes alternating
   zone 5 with walking recovery has a median in zone 2, so the hardest session of
   the week scores as endurance. There is a test asserting that misclassification
   as current behaviour, so replacing the median with time-above-zone-3 starts
   from a red test rather than a rewrite.
4. **Onboarding**, and where fitness level and aerobic efficiency live in the UI.
5. **Prayer calibration.** The spec says 10 mindful minutes a day is "about 220k
   XP a year — level 66 or so". The XP is right (219,000); the level is not — on
   the RuneScape curve that is **level 57**. Level 66 needs 496,254 XP, i.e.
   22.7 min/day at 60 XP/min. Implemented at 60 XP/min as written, with a test
   pinning 57 and explicitly asserting it is *not* 66. Either the constant or the
   sentence needs changing; that is a calibration call, not a bug fix.

---

## Decided while building

**Canonical store: SQLite on a Fly volume — for the MVP.** Chosen over CloudKit
because the server needs the per-exercise rolling e1RM *at ingest time, in the
gym*, before any device has synced, and because a durable ingest ledger is
needed regardless. It is scoped to the MVP rather than settled forever: every
store sits behind a protocol in `IronroadServer` with the GRDB implementation
isolated in `IronroadPersistence`, so moving to CloudKit later touches one
target. Revisit once the watch needs data the phone has not fetched.

**Bodyweight exercises are scored against a configured body mass.** Hevy sends
`weight_kg: null` for pull-ups and dips, so `I = weight / e1RM_best` has no
numerator. Body mass arrives as `BODY_MASS_KG`, not from HealthKit, which keeps
Health data off the server path. Weighted variants add the logged weight,
assisted variants subtract it, and assistance at or beyond body mass is
unscorable rather than zero — a zero load scores nothing while looking
successful, and a negative one raised to a fractional power is NaN. The cost is
that a stale body mass silently mis-scores; revisit if it needs to track a real
trend.

**A fifteenth skill: forearms.** Hevy exposes 20 muscle groups. Four (`lats`,
`upper_back`, `traps`, `lower_back`) collapse
into `back`. Of the six with no home, `forearms` became its own skill; the rest
score nothing rather than being folded somewhere on a hunch. `cardio` is
deliberately unmapped — endurance and conditioning are HealthKit's alone.

Consequences, both asserted in tests so they can't be forgotten:

- Maximum total level is **1,485**.
- `fitness` weights `min(lifting levels)`, so forearms can drag it. It accrues
  from secondary attribution on pulling work rather than sitting at level 1.

The UI now draws all fifteen tiles, so design and code agree. Unattributable
groups are surfaced per-ingest via `Attribution.unmapped` rather than dropped
silently, so the decision can be revisited on evidence.

The iPhone and Watch grids share the supplied artwork in
`Apps/Shared/SkillAssets.xcassets`; `Apps/Shared/SkillAssets.md` records the
one-to-one source mapping and `scripts/extract-skill-logos.swift` regenerates
the transparent, label-free assets. The screenshot composite at
`design/SKILL LOGOS/Screenshot 2026-09-01 at 22.39.30.png` is the cell-lattice
reference, not the authority for the three later revised concepts: Forearms is
the fist/forearm, Endurance the winged shoe and Conditioning the ECG heart.

The iPhone navigation is a game frame rather than a conventional bottom tab
bar. Skills, Quests, Inventory and Equipment form the upper rail; Home,
Adventure Log and Settings form the lower rail; continuous stone pillars bound
the active destination. Seven full-colour navigation illustrations derived
from `design/research/navigation_bar.png` are named `NavSkills`, `NavQuests`,
`NavInventory`, `NavEquipment`, `NavHome`, `NavLog` and `NavSettings` in the
shared asset catalogue. The larger native buttons keep text visible, use the
labels `EQUIPMENT` and `SETTINGS`, and put connection state in a small status
dot rather than replacing the Settings label.

The iPhone Home screen shows Total/Fitness level, recent skill progress and the
latest workout. The Skills footer is a live Adventurer card and links directly
to Worn Equipment. The neutral avatar is implemented as a permanent base plus
transparent equipment and future pet layers. The first server-backed exception
to the otherwise-empty Inventory and Worn Equipment is the unique common
Ironbound Barbell. Its XP-scaled roll is committed atomically with a workout
score, hidden until that workout's Energy result becomes terminal, and
surfaced by `GET /equipment`. The iPhone-only write key equips it in the weapon
socket; the remaining 27 bag slots and ten sockets stay empty rather than
inventing state.

The iPhone Skill Detail reads `GET /skills/{skill}/ledger` when it opens. Its
Active Boosts & Buffs panel renders only server-authoritative effects. An
equipped Ironbound Barbell appears on Chest and adds 5% only to immutable set
trace XP from standard weighted-repetition Chest templates containing
`barbell`; other skills report base XP. Lamps, bonus weekends and pet
attributes remain unimplemented.

The XP Ledger summary card opens a newest-first history for that skill. New
earned awards are itemised by their original exercise occurrence and show how
many sets contributed. The response is bounded by awards rather than rendered
rows, so one workout trace is never cut in half; `hasMore` makes it explicit
when older XP remains included in the balance. Each detailed earned exercise is
a second drill-down: the app lazily reads `GET /workouts/{workoutID}`, matches
the original exercise index, and shows every recorded set in source order with
its raw metrics, scored state/reason, and exact selected-skill XP. It never uses
the set's all-skill `totalXP` as though it belonged to one skill. The displayed
set XP is reconciled to the exercise ledger row before it is shown. The shared
resolver also verifies workout/exercise identity, attribution shape and the
invariant that unscored sets contain no XP. Changing server/key discards the
old Skills navigation stack, so an old ledger row cannot be resolved in a new
account. Legacy and granted entries never borrow or invent a set trace.

The Watch launcher uses one thumb-pannable 2–3–2 honeycomb rather than
horizontal paging: Inventory, Quests, Skills, Adventure Log, Equipment and
Settings surround the avatar-and-total-level centre. All seven cells use the
same 61-point (40 mm) or 78-point (46 mm) regular point-top hexagon. The grid
starts centred on Home inside a native two-axis `ScrollView`; the title and
status strip remain fixed while every outer cell can be panned to the viewport
centre. A named Home scroll anchor is reapplied whenever the launcher appears
and after its initial zero-size layout pass, so a prior inspection/pan cannot
be mistaken for the launch position. `HoneycombMould` fixes the regular
`sqrt(3):2` bounding ratio and places
neighbours one tile width apart on exact face normals. This creates twelve
complete shared seams—six centre-to-ring and six ring-to-ring—with no wedge
between mismatched edge lengths. Per-cell exterior shadows are deliberately
absent so drawing order cannot make coincident paths look separated. The shared
mould is covered by `HoneycombMouldTests`, including equal cell dimensions,
equal edges, both endpoints of all twelve joins, deliberate viewport overflow,
pan reachability, status-strip clearance and watchOS's transient zero-size
layout pass. Exact hexagonal hit regions remain at least 44 points across. The
centre is the Home target, includes an overall-level
completion rail across the defined level 1...99 range for all fifteen skills,
and opens a Watch-sized version of the iPhone Home projection: Total/Fitness
level, the latest workout's real per-skill gains (or strongest skills when there
is no attributable gain), and the latest workout summary. Launcher badges are
state previews, not invented notifications: locked systems show a lock, Skills
shows the loaded trained-skill count, Adventure Log shows the number of recent
rows returned after loading, and Settings shows connection state. The compact
status strip shows Fitness level, total XP, the iPhone-owned Energy projection
and connection state; unavailable skill values render as dashes rather than the
level-one seed. `design/research/watch-interface.png` is the visual reference
for the dark bronze treatment, but its combat-style figures remain concept art
rather than a claim that those systems are implemented. Both Adventure Logs
drill from workout to exercise to set to the exact skill XP captured during
ingest; the current production workout predates that trace and therefore
remains summary-only.

**Settings is intentionally escapable.** It edits a local draft, offers Cancel,
allows swipe dismissal, and applies Done only after HTTPS/key validation and a
successful secure save. An unchanged key is a successful no-op rather than a
new Keychain write. The earlier trapped sheet came from installing a
`CODE_SIGNING_ALLOWED=NO` verification build: iOS correctly denied that unsigned
artifact Keychain access. A normally signed Simulator build has been manually
proved through save, dismissal, process termination and live-data relaunch.
There is no app unit-test target for this behaviour yet; never use an unsigned
compile-gate artifact as the runnable Keychain demo.

**Secondary muscle groups pay 33% each, not 33% shared.** A bench press tagged
triceps + shoulders pays 100% + 33% + 33% = 166% of the set's XP. The exposure:
the rate depends on how many secondaries Hevy tags, which is outside our control.
Both shares are tunable via `MuscleGroupAttribution.Constants`.

**Workout drill-down is the immutable ingest trace, never a reconstruction.**
`LiftingXP.calculate` emits each set's per-skill result in the same pass as the
workout award, preserving the rolling-best denominator, warm-up cap and failure
multiplier exactly. SQLite migration `v2-workout-history` adds normalised
workout, exercise-occurrence, set and set-XP tables; production commits those
rows in the same transaction as `xp_event` and rolling bests. Repeated uses of
one template remain separate display occurrences while sharing the correct
template-keyed rolling best. The read-key-protected `GET /workouts` and
`GET /workouts/{id}` routes never return raw Hevy responses or credentials.

The migration is additive. Awards ingested before it have trustworthy workout
and per-skill totals but no trustworthy historical set split. They return
`detailsAvailable: false`, no invented exercises, and a clear summary-only
message. Exact drill-down begins with the next successfully scored webhook; do
not backfill it by re-scoring append-only history.
The same rule applies in the per-skill ledger: pre-trace earned awards remain
visible as `SUMMARY ONLY` rows, while granted XP remains an explicit aggregate
award; neither is given an invented exercise title or set split.

**Unrecognised set types become marked, unscored rows.** Hevy's response schema
declares no enum, so a new label can arrive at any time. It scores nothing, stays
in the workout, and carries its raw label and position so the UI can mark that
row and say *"Unrecognised set type 'cluster'. This set hasn't been scored."*
Scoring it as normal would write permanent XP on a guess; throwing would lose an
otherwise good session over one unfamiliar label. It is also excluded from the
rolling e1RM — a heavy unknown set setting the denominator would quietly depress
every other set in the session, which is the wider error.

**An unparseable webhook body is answered 200, not 4xx.** Hevy would otherwise
resend a shape the server has already proved it cannot read, forever. The raw
body is archived instead, so the session is recoverable by replay. An unreachable
ledger *is* answered 503, because there a retry is exactly what should happen.
This is a judgement call, not from the spec.

**The raw-body archive keeps an allowlist of headers, never a denylist.** It is
written to disk and the authorization header is the only thing protecting a
public endpoint; a denylist fails open the moment a header is renamed.

---

## Operational resilience and known gaps

**Acknowledged ingest retries without waiting for a restart.** Failed and
in-flight workout IDs live in SQLite. Every five minutes a Hummingbird-managed
service atomically moves only `failed` rows back to `inFlight` and schedules
them oldest-first. It never uses age to take an in-flight row from a live
worker. Before the HTTP listener opens, the separate startup path can safely
force-reclaim both failed and in-flight rows because the previous process is
known to be gone. If the XP transaction landed just before a crash, its
duplicate award marker repairs the ledger to completed instead of appending
again. The retry service stops before the background runner drains on graceful
shutdown, so no producer can enqueue work behind the drain.

**No reconciliation pass yet.** Workouts edited after completion may not re-fire
the webhook, leaving the original figure standing.

---

## Hevy API — hard-won details

These cost real time to establish. Don't rediscover them.

- Auth is an **`api-key` header**, not a bearer token. Requires Hevy Pro.
- **Weight is always kilograms.** There is no units field anywhere in the API.
- `reps`, `distance_meters`, `duration_seconds` are **integers in requests but
  numbers in responses**. Read models use `Double`.
- **`superset_id` is the real response key.** Confirmed against the live account.
  `HevyExercise` also accepts the older plural `supersets_id` spelling so saved
  fixtures and legacy payloads keep decoding, but new encoding uses the singular.
- **`muscle_group` / `other_muscles` on write**, `primary_muscle_group` /
  `secondary_muscle_groups` on read.
- `primary_muscle_group` is a bare **string**, `secondary_muscle_groups` a
  **string array**. Neither references the `MuscleGroup` enum, so don't decode
  them as a closed enum.
- Response `type` fields declare **no enum**. A closed Swift enum crashes the
  moment Hevy ships a new set type — hence the lenient `unknown(String)` cases.
- Exercise-template types were checked against the live account on 2026-09-01:
  `weight_reps` (292), `reps_only` (112), `duration` (24),
  `distance_duration` (14), `bodyweight_weighted` (10),
  `short_distance_weight` (5), `bodyweight_assisted` (5),
  `steps_duration` (1), and `floors_duration` (1). The tempting reversed names
  `weighted_bodyweight` and `assisted_bodyweight` are not real values and remain
  unrecognised rather than being guessed.
- The account has **13 custom templates**: eight `reps_only` and five
  `weight_reps`. The adapter reports and skips them because the scoring contract
  deliberately covers Hevy's standard library only.
- **Almost nothing is marked required by Hevy's schema.** Wire fields remain
  optional for forward-compatible decoding, but the scoring boundary rejects a
  missing/mismatched ID, absent exercises, or invalid timestamps before any
  append-only XP is committed.
- `exercise_templates` allows **pageSize 100**; every other list endpoint caps at
  10.
- **Webhook payload is `{"workoutId": "..."}`** at top level. Confirmed from the
  Hevy developer settings page, and fixtured in `ConfirmedPayloadTests`.
- **Hevy sends an authorization header you configure** alongside the webhook URL,
  verbatim on every delivery. It must be verified — the receiver is a public
  endpoint whose payload is a bare workout ID, and append-only XP means forged
  ingest is permanent.
- **There are no webhook endpoints in the public API.** The official docs list 22
  operations, none webhook-related. Subscribe manually at
  `hevy.com/settings?developer`. Community tools that do it programmatically are
  hitting an undocumented path — don't copy them.
- The widely mirrored community OpenAPI document omits webhooks entirely. Don't
  treat it as complete.

---

## Running it

```sh
swift build
swift test
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
  -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

Current baseline: 479 tests in 68 suites, one iPhone shell UI smoke test, and
both generic simulator builds.
`CODE_SIGNING_ALLOWED=NO` is a compile gate only. Install a normally signed
Simulator/device build whenever testing Keychain, WatchConnectivity or future
push entitlements.

Swift 6.1 or later, with Xcode installed. `./scripts/test.sh` is a fallback for
machines with only the Command Line Tools, where swift-testing ships incomplete
(`_Testing_Foundation.framework` has a binary but no `.swiftmodule`) and every
test file fails with `no such module '_Testing_Foundation'`. It detects that
case, works around it, and passes straight through when Xcode is present — so it
is safe anywhere, and worth using on CI.

The app targets need the iOS platform SDK, which Xcode does not install by
default: `xcodebuild -downloadPlatform iOS`.

Running the receiver:

```sh
HEVY_API_KEY=… \
HEVY_WEBHOOK_SECRET='Bearer …' \
BODY_MASS_KG=… \
READ_API_KEY=… \
APP_WRITE_API_KEY=… \
swift run ironroad-server
```

All five are required and the server refuses to boot without them. The webhook,
read, and app-write credentials must be distinct; both app keys are strong
values of at least 32 characters. `ALLOW_WEAK_WEBHOOK_SECRET=1` overrides only
the webhook check locally. `ENERGY_XP_GRACE_PERIOD_SECONDS` defaults to 86,400
and accepts 60...604,800. See README for the full variable table.

---

## Production and remaining setup

- **The supplied Hevy API key is intentionally stored in local `.env`.** The
  user explicitly chose to keep using it. `.env` is ignored, mode `600`, and
  the key is not present in tracked source. It is also installed as an encrypted
  Fly secret; do not copy it into source or app settings.
- **Real Hevy verification was run on 2026-09-01.** Its exercise-type,
  custom-template and `superset_id` findings are recorded in the API notes
  above and pinned in tests. Re-run `./scripts/verify-hevy.sh` after a material
  Hevy schema change; it reads `HEVY_API_KEY` from the environment and never
  prints it.
- **The pre-Energy production build is live.** Fly app `ironroad` is configured in London with one
  always-on 256 MB machine, the encrypted 1 GB `fitness_xp_data` volume, and
  `BODY_MASS_KG=109`. Its original four values are installed as Fly secrets;
  the new server binary will also require a distinct `APP_WRITE_API_KEY` before
  an authorised Energy deployment.
- **Register the Hevy webhook manually.** In Hevy developer settings, use
  `https://ironroad.fly.dev/webhooks/hevy` and the exact
  `HEVY_WEBHOOK_SECRET` value from the ignored local `.env`. The public API has
  no endpoint for creating this subscription.
- **Configure the phone if needed.** Set the server URL to
  `https://ironroad.fly.dev` and use `READ_API_KEY` from the ignored local
  `.env` in a normally signed build. The watch receives that configuration
  through WatchConnectivity.
- **WatchConnectivity still needs a paired physical-device check.** Immediate
  and durable transfer paths compile, but simulator builds cannot prove
  delivery between physical devices.
- **Push notifications are not implemented.** Their original Phase 1 plan must
  first be rewritten around the binding Energy terminalisation amendment; it
  then requires Apple App IDs/capabilities and an APNs token-auth key. Energy's
  distinct `APP_WRITE_API_KEY`, Fly deployment, physical-iPhone background
  delivery, and paired-Watch proof remain explicit operator steps.
