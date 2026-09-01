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

## The MVP plan

Two task-by-task implementation plans exist and should be followed in order.
Both are written for an executor with no prior context: exact files, exact
code, test-first steps, and a commit per task.

1. `docs/superpowers/plans/2026-09-01-mvp-server-ingest.md` — Hevy webhook
   through to persisted XP, plus the levels endpoint the app reads. Ten tasks,
   ending in a Fly deployment scored against a real workout.
2. `docs/superpowers/plans/2026-09-01-mvp-app-read-path.md` — the phone and
   watch grids showing real levels. Five tasks. Depends on the first being
   deployed.

Use `superpowers:subagent-driven-development` or `superpowers:executing-plans`
to work through them.

**Start with Task 0 of the server plan.** It runs a script against the real
Hevy account to establish the exercise `type` strings the bodyweight mapping
depends on. Those strings have never been checked against real data, and
guessing them wrongly would mis-score every pull-up — permanently, since XP is
append-only.

Everything outside those two plans — decay, drops, lamps, pets, quests,
diaries, the collection log, HealthKit-fed cardio, notifications, widgets —
is deliberately out of MVP scope and still described below.

---

## Repo state

**177 tests passing.** `swift build && swift test` from the root.

| Target | Status |
|---|---|
| `FitnessXPCore` | `Skill` (15, fixed grid order), `LevelCurve`, `LiftingXP`, `CardioXP`. Shared server + app, no dependencies. |
| `HevyKit` | Models, `HevyError`, `HevyClient`, `MuscleGroupAttribution`, `SetKindMapping`. Server only — the server holds the API key so it never reaches the device. |
| `FitnessXPServer` | Full webhook receiver: `WebhookPayload`, `IngestLedger`, `WebhookAuthenticator`, `WebhookIngestService`, `WebhookRouter`, `RawBodyArchive`, `BackgroundRunner`, `ServerConfiguration`. |
| `fitness-xp-server` | The deployable executable. Thin: reads the environment, starts the receiver. |
| `Apps/` | iPhone + watch skill grid, design applied, `PixelIcon` glyphs for all 15 skills. Previews only — no real data yet. |

Both app targets build clean (0 errors, 0 warnings) for iOS and watchOS Simulator.

**`LevelCurve` is verified** against all ten rows of the spec's cumulative XP
table, exactly. Level 92 lands at 0.49999 of the way to 99, so the halfway
property holds. Treat it as trustworthy.

**`CardioXP` is verified** against the spec's four-row worked example — both
paths and the awarded figure for all four sessions, plus the derived claims
(hard 45-minute session in the 8–10k band; per hour it pays 3.4× a flat walk).

### The webhook receiver, in one paragraph

`WebhookIngestService` authenticates first, then parses, then claims, then
acknowledges, then works. Each step is where it is because append-only XP gives
no second chance: authenticating first keeps an unauthenticated caller away from
the parser, ledger and archive; claiming *before* the 200 closes the window
where a Hevy retry arriving mid-work would score twice. Measured acknowledgement
latency is 0.8 ms against Hevy's 5 s budget. Verified end to end against the
real binary, including a genuine 401 from Hevy on a bad key.

### Not yet built

1. **The Hevy → `LiftingXP` adapter.** `WorkoutProcessor` is a protocol with the
   seam already in place; the production conformance currently fetches the
   workout and logs it. Turning a `HevyWorkout` into `[LiftingXP.Exercise]`
   needs exercise-template attribution and per-exercise rolling e1RM state.
   **No longer blocked** — the store and bodyweight decisions are settled below,
   and this is Tasks 1–2 and 8 of the server plan.
2. **Decay** — per-skill grace periods and half-lives, evaluated nightly. Fully
   specified; unblocked.
3. **Muscle memory, comeback/neglect bonuses, bonus weekends** — the last needs
   the multiplier-stacking answer.
4. **HealthKit reads** — cardio, mindfulness, flexibility. The maths is done and
   tested; this is the adapter that feeds it.
5. **Persistence and real data in the app.** The grid is previews only.
6. Bag, collection log, pets, quests, diaries → widgets and complication last.
7. **Daily step XP.** Deliberately skipped: the spec marks it optional and gives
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

**Secondary muscle groups pay 33% each, not 33% shared.** A bench press tagged
triceps + shoulders pays 100% + 33% + 33% = 166% of the set's XP. The exposure:
the rate depends on how many secondaries Hevy tags, which is outside our control.
Both shares are tunable via `MuscleGroupAttribution.Constants`.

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

## Known gaps

**In-flight ingest does not survive a crash.** The receiver acknowledges, then
works. Shutdown is handled — `DetachedBackgroundRunner.drain()` means a deploy
waits for in-flight work — but a hard crash loses it, and the ledger's
stale-claim recovery cannot help because Hevy has already had its 200 and will
not re-deliver. Closing this properly needs a durable queue, which is the same
decision as the canonical store. The `/v1/workout-events` reconciliation pass the
spec mentions would also cover it.

**No reconciliation pass yet.** Workouts edited after completion may not re-fire
the webhook, leaving the original figure standing.

---

## Hevy API — hard-won details

These cost real time to establish. Don't rediscover them.

- Auth is an **`api-key` header**, not a bearer token. Requires Hevy Pro.
- **Weight is always kilograms.** There is no units field anywhere in the API.
- `reps`, `distance_meters`, `duration_seconds` are **integers in requests but
  numbers in responses**. Read models use `Double`.
- **`superset_id` on write, `supersets_id` on read.** Same concept, different key.
- **`muscle_group` / `other_muscles` on write**, `primary_muscle_group` /
  `secondary_muscle_groups` on read.
- `primary_muscle_group` is a bare **string**, `secondary_muscle_groups` a
  **string array**. Neither references the `MuscleGroup` enum, so don't decode
  them as a closed enum.
- Response `type` fields declare **no enum**. A closed Swift enum crashes the
  moment Hevy ships a new set type — hence the lenient `unknown(String)` cases.
- **Almost nothing is marked required.** Every model field is optional. A workout
  that fails to decode is silently lost training history.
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
```

Swift 6.0 or later, with Xcode installed. `./scripts/test.sh` is a fallback for
machines with only the Command Line Tools, where swift-testing ships incomplete
(`_Testing_Foundation.framework` has a binary but no `.swiftmodule`) and every
test file fails with `no such module '_Testing_Foundation'`. It detects that
case, works around it, and passes straight through when Xcode is present — so it
is safe anywhere, and worth using on CI.

The app targets need the iOS platform SDK, which Xcode does not install by
default: `xcodebuild -downloadPlatform iOS`.

Running the receiver:

```sh
HEVY_API_KEY=…  HEVY_WEBHOOK_SECRET='Bearer …'  swift run fitness-xp-server
```

Both are required and it refuses to boot without them. The shared secret must be
at least 32 characters; `ALLOW_WEAK_WEBHOOK_SECRET=1` overrides that locally. See
README for the full variable table.

---

## Outstanding, on Ollie's side

- **Revoke the exposed API key.** It was pasted into a previous chat and into a
  screenshot. Generate a fresh one; it belongs in an env var and a Fly secret,
  never the repo. `.gitignore` already blocks `.env` and `*.p8`.
- **Run `./scripts/verify-hevy.sh`** (needs `HEVY_API_KEY` exported, and `jq`).
  It checks the models' assumptions against real data without printing the key.
  Four things in the output would change code: which muscle groups actually get
  hit, how many secondaries a typical exercise carries, whether any custom
  exercises exist, and whether reps are ever fractional. Task 0 of the server
  plan covers the exercise-type half of this and must be run before any scoring
  code is written.
- **Set `BODY_MASS_KG`** when deploying. Bodyweight exercises are scored against
  it, and a wrong value mis-scores every pull-up permanently.
- **Nothing else blocks the MVP.** The remaining open questions above all sit
  outside its scope.
