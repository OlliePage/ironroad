# Fitness XP — handover

Paste this, or point Claude at it: *"Read HANDOVER.md and fitness-xp-app-spec.md, then continue."*

You are continuing work on **Fitness XP**: a personal iOS + watchOS app that turns
logged training into RuneScape-style skill levels. Single user, no accounts, no
sharing, not shipping to the App Store.

`fitness-xp-app-spec.md` in the repo root is the authority on mechanics, formulas
and constants. `design/` holds the Claude Design bundle and is the authority on
appearance. Where they disagree, the spec wins on behaviour and the design wins
on appearance. Read both before writing anything. They are current — do not go
looking for newer versions.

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

Two task-by-task implementation plans exist. Both workstreams are committed:
the server/scoring foundation is `b11cc38` and the live iPhone/Watch read path
and design surface is `e163c3d`. The server is deployed; keep the plans as the
acceptance trail and use the remaining setup notes below for external steps.

1. `docs/superpowers/plans/2026-09-01-mvp-server-ingest.md` — Hevy webhook
   through to persisted XP, plus the levels endpoint the app reads. Ten tasks.
2. `docs/superpowers/plans/2026-09-01-mvp-app-read-path.md` — the phone and
   watch grids showing real levels. Five tasks.

Task 0 was run against the real account. Its exact exercise-type counts and API
shape findings are recorded below and pinned in tests.

Everything outside those two plans — decay, drops, lamps, pets, quests,
diaries, the collection log, HealthKit-fed cardio, notifications, widgets —
is deliberately out of MVP scope and still described below.

Notifications now have an approved design and a dispatchable Phase 1 plan:

- `docs/superpowers/plans/2026-09-02-live-workout-outcomes-design.md`
- `docs/superpowers/plans/2026-09-02-live-workout-notifications.md`

They are plans, not shipped notification code. Phase 1 starts from `e163c3d`
and covers Hevy outcome → atomic SQLite outbox → APNs → native iPhone/Watch
XP and level-up presentation. Every Phase 1 outcome has `reward: null`; loot,
pets and equipment effects are Phase 2, and HealthKit observation/submission is
Phase 3. XcodeGen must be available before the plan changes project structure.

---

## Repo state

**317 tests passing across 48 suites.** `swift build && swift test` from the root.

The canonical GitHub remote is the private repository
`git@github.com:OlliePage/fitscape.git`. The local primary branch is named
`master` (there is no separate `main`) and tracks `origin/master` after the
2026-09-02 consolidation.

| Target | Status |
|---|---|
| `FitnessXPCore` | `Skill` (15, fixed grid order), `LevelCurve`, `LiftingXP`, `CardioXP`, and shared skill/workout wire payloads. Shared server + app, no dependencies. |
| `HevyKit` | Models, client, live exercise-type mapping, muscle attribution and the fail-closed workout adapter. Server only — the server holds the Hevy key. |
| `FitnessXPServer` | Authenticated webhook ingest, durable recovery, scoring processor, store protocols, `/skills`, `/workouts`, archive and validated configuration. |
| `FitnessXPPersistence` | GRDB-backed SQLite ingest ledger, atomic XP + rolling-best + workout-trace store, and expiring exercise-template cache. |
| `fitness-xp-server` | Thin deployable executable that wires the complete production path. |
| `Apps/` | Live iPhone + Watch skills/home/log surfaces, full workout drill-down, settings, HTTPS client, URL-scoped cache, device-only Keychain and WatchConnectivity transfer. |

Both generic app-target builds succeed for iOS and watchOS Simulator. Xcode may
emit a benign AppIntents metadata message because the targets do not use
AppIntents; do not report that as an application compile failure.

The production server is live at `https://fitness-xp.fly.dev` as Fly app
`fitness-xp` in `lhr`. It is configured as one always-on `shared-cpu-1x` 256 MB
machine (`auto_stop_machines = "off"`, `min_machines_running = 1`) with an
encrypted 1 GB `fitness_xp_data` volume mounted at `/data`. A live check on
2026-09-02 returned `/health` 200, unauthenticated `/skills` 401, and an
authorised fifteen-skill payload at `totalLevel: 96`. `/workouts` currently has
one pre-history-migration, honestly summary-only row. A real Hevy workout ID
posted to the production webhook returned 200 and moved `totalLevel` from 15 to
**96**; automatic delivery from Hevy's developer webhook is not proven until
the outstanding manual subscription step below is completed.

**`LevelCurve` is verified** against all ten rows of the spec's cumulative XP
table, exactly. Level 92 lands at 0.49999 of the way to 99, so the halfway
property holds. Treat it as trustworthy.

**`CardioXP` is verified** against the spec's four-row worked example — both
paths and the awarded figure for all four sessions, plus the derived claims
(hard 45-minute session in the 8–10k band; per hour it pays 3.4× a flat walk).

### The webhook receiver, in one paragraph

The app never pulls workouts from Hevy. Hevy sends a workout ID to the server's
webhook, the server fetches the workout details from Hevy, and the app reads only
the scored result from `/skills` and the authenticated `/workouts` read path.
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
3. **HealthKit reads** — cardio, mindfulness, flexibility. The maths is done and
   tested; this is the adapter that feeds it.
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
  that risk — the shared maths lives in `FitnessXPCore`, compiled into both.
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
store sits behind a protocol in `FitnessXPServer` with the GRDB implementation
isolated in `FitnessXPPersistence`, so moving to CloudKit later touches one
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

**A fifteenth skill: forearms.** Hevy exposes 20 muscle groups against the spec's
10 lifting skills. Four (`lats`, `upper_back`, `traps`, `lower_back`) collapse
into `back`. Of the six with no home, `forearms` became its own skill; the rest
score nothing rather than being folded somewhere on a hunch. `cardio` is
deliberately unmapped — endurance and conditioning are HealthKit's alone.

Consequences, both asserted in tests so they can't be forgotten:

- Maximum total level is **1,485**, not the spec's 1,386.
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
future transparent equipment and pet layers. Inventory's 28 slots and Worn
Equipment's 11 sockets are intentionally empty: no item, pet, XP-efficiency or
luck state should be invented client-side. When drops are built, their roll and
all scoring effects must be authoritative and idempotent on the server before
these views render them as active.

The Watch launcher uses one thumb-pannable 2–3–2 honeycomb rather than
horizontal paging: Inventory, Quests, Skills, Adventure Log, Equipment and
Settings surround the avatar-and-total-level Home cell. All seven cells use the
same 61-point (40 mm) or 78-point (46 mm) regular point-top hexagon. The title
and status strip remain fixed while every outer cell can be panned to the
viewport centre. A named Home scroll anchor is reapplied when the launcher
appears, becomes active or completes its initial zero-size layout pass.

`HoneycombMould` fixes the regular `sqrt(3):2` bounding ratio and places
neighbours one tile width apart on exact face normals. This creates twelve
complete shared seams—six centre-to-ring and six ring-to-ring—with no wedge
between mismatched edge lengths. Its tests cover equal cell dimensions, equal
edges, both endpoints of all twelve joins, deliberate viewport overflow, pan
reachability and the transient zero-size layout pass. Exact hexagonal hit
regions remain at least 44 points across.

The centre includes a real overall-level completion rail and opens a
Watch-sized version of the iPhone Home projection. Launcher badges remain
truthful previews: unavailable systems show a lock, Skills and Adventure Log
show loaded counts, and Settings shows connection state. The fixed status strip
shows Fitness level, total XP, the loaded recent-workout count and connection
state. `design/research/watch-interface.png` is the visual reference for the
dark bronze treatment, but its combat-style figures remain concept art rather
than claims that those systems exist. Both Adventure Logs drill from workout to
exercise to set to the exact skill XP captured during ingest; the current
production workout predates that trace and therefore remains summary-only.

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
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXP \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXPWatch \
  -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

Current baseline: 317 tests in 48 suites, plus both generic simulator builds.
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
swift run fitness-xp-server
```

All four are required and the server refuses to boot without them. The webhook
secret and read key must be distinct strong values of at least 32 characters;
`ALLOW_WEAK_WEBHOOK_SECRET=1` overrides only the webhook check locally. See
README for the full variable table.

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
- **Production is live.** Fly app `fitness-xp` is configured in London with one
  always-on 256 MB machine, the encrypted 1 GB `fitness_xp_data` volume, and
  `BODY_MASS_KG=109`. All four required values are installed as Fly secrets.
- **Register the Hevy webhook manually.** In Hevy developer settings, use
  `https://fitness-xp.fly.dev/webhooks/hevy` and the exact
  `HEVY_WEBHOOK_SECRET` value from the ignored local `.env`. The public API has
  no endpoint for creating this subscription.
- **Configure the phone if needed.** Set the server URL to
  `https://fitness-xp.fly.dev` and use `READ_API_KEY` from the ignored local
  `.env` in a normally signed build. The watch receives that configuration
  through WatchConnectivity.
- **WatchConnectivity still needs a paired physical-device check.** Immediate
  and durable transfer paths compile, but simulator builds cannot prove
  delivery between physical devices.
- **Push notifications are not implemented.** The Phase 1 plan additionally
  requires both Apple App IDs/capabilities, an APNs token-auth key, a new and
  distinct `APP_WRITE_API_KEY`, Fly secrets/deployment, and a real signed
  iPhone + paired Watch proof. Those remain explicit operator steps in the plan.
