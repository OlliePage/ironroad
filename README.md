# Fitness XP

A personal iOS + watchOS app that turns logged training into RuneScape-style skill levels.
Single user, no accounts, no sharing, not shipping to the App Store.

`fitness-xp-app-spec.md` is the authority on mechanics, formulas and constants.
The Claude Design bundle is the authority on appearance. Where they disagree,
the spec wins on behaviour and the design wins on appearance.

## Running it

```sh
swift build
swift test
```

Swift 6.1 or later, with Xcode installed. GRDB 7.11 sets that minimum.

`./scripts/test.sh` is a fallback for machines with only the Command Line
Tools, where swift-testing ships incomplete (`_Testing_Foundation.framework`
has a binary but no `.swiftmodule`) and every test file fails to build with
`no such module '_Testing_Foundation'`. It detects that case and works around
it, and passes straight through to `swift test` when Xcode is present — so it
is safe to use anywhere, and worth reaching for on CI.

Building the iOS and watchOS targets additionally needs the iOS platform SDK,
which Xcode does not install by default:

```sh
xcodebuild -downloadPlatform iOS
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXP \
    -destination 'generic/platform=iOS Simulator' build
```

On a filesystem that disallows git lockfile operations (some network and
container mounts), pass `--scratch-path` somewhere local:

```sh
swift test --scratch-path /tmp/fx-build
```

### Running the webhook receiver

```sh
HEVY_API_KEY=… \
HEVY_WEBHOOK_SECRET='Bearer …' \
BODY_MASS_KG=… \
READ_API_KEY=… \
swift run fitness-xp-server
```

All four variables are required and the server refuses to boot without them —
a receiver that starts without a Hevy key would answer 200 to every delivery
and score nothing. The webhook secret and read key must be distinct, strong
values of at least 32 characters. Set `ALLOW_WEAK_WEBHOOK_SECRET=1` to override
the webhook-secret check locally; there is deliberately no production override
for an unsafe read key or body mass.

| Variable | Default | Purpose |
|---|---|---|
| `HEVY_API_KEY` | *required* | Hevy Pro API key, from `hevy.com/settings?developer` |
| `HEVY_WEBHOOK_SECRET` | *required* | Exact authorization header value configured alongside the webhook URL in Hevy |
| `BODY_MASS_KG` | *required* | Positive body mass in kilograms, used to resolve bodyweight exercise loads |
| `READ_API_KEY` | *required* | Separate credential sent by the app to authenticated read endpoints |
| `DATABASE_PATH` | `./fitnessxp.sqlite` | SQLite database; set to `/data/fitnessxp.sqlite` on Fly |
| `FAILED_INGEST_RETRY_INTERVAL_SECONDS` | `300` | How often failed post-acknowledgement workout jobs are retried; accepted range 30–86,400 seconds |
| `PORT` | `8080` | Fly.io sets this |
| `HOST` | `0.0.0.0` | Loopback would be unreachable from outside a container |
| `HEVY_WEBHOOK_PATH` | `/webhooks/hevy` | |
| `WEBHOOK_ARCHIVE_DIR` | `./webhook-archive` | Where unparseable deliveries are kept |
| `LOG_LEVEL` | `info` | |

`GET /health` reports liveness only, deliberately: a health check that also
pinged Hevy would take the receiver out of rotation during a Hevy outage,
which is the opposite of what should happen.

`GET /skills` returns all fifteen skills in fixed grid order, including
untrained skills at level 1. It exposes personal training history and therefore
requires the read key verbatim in the `Authorization` header:

```sh
curl -H "Authorization: $READ_API_KEY" http://127.0.0.1:8080/skills
```

`GET /workouts` returns the latest workouts in deterministic reverse-date
order. `GET /workouts/{id}` returns that workout's exercise occurrences, sets,
and exact per-skill XP attribution. Both use the same read-key authentication as
`/skills`; neither exposes the Hevy key or a raw provider response. Set XP is
captured from the original scoring pass and committed atomically with its
append-only award, so it reconciles with exercise and workout totals. Awards
created before workout trace persistence remain visible with
`detailsAvailable: false`; their historical set XP is not guessed or re-scored.

### Deploying to Fly

`fly.toml` runs one always-on machine in London with one persistent volume. It
gives graceful shutdown the platform's maximum drain window. A lifecycle-managed
worker retries failed post-acknowledgement jobs every five minutes without
restarting the machine; it atomically claims only `failed` rows and can never
steal active work. If a machine is forced down, startup recovery separately
reclaims failed and in-flight SQLite rows before the next process opens its HTTP
listener. Create the volume once, set the four required secrets, and deploy:

```sh
fly volumes create fitness_xp_data --size 1 --region lhr
fly secrets set HEVY_API_KEY=… HEVY_WEBHOOK_SECRET='Bearer …' \
  READ_API_KEY=… BODY_MASS_KG=…
fly deploy
```

The current production deployment is `https://fitness-xp.fly.dev`: app
`fitness-xp` in `lhr`, configured for one always-on `shared-cpu-1x` 256 MB
machine, and an encrypted 1 GB `fitness_xp_data` volume mounted at `/data`. Its health check is
passing, unauthenticated `/skills` returns 401, and posting a real Hevy workout
to the production webhook moved `totalLevel` from 15 to 96.

Do not scale the app horizontally or allow it to scale to zero while SQLite is
the canonical store: a single database file has one writer, and a cold start
would consume Hevy's five-second webhook acknowledgement budget. Register the
deployed `https://fitness-xp.fly.dev/webhooks/hevy` URL and the exact
`HEVY_WEBHOOK_SECRET` from the ignored local `.env` manually in Hevy's developer
settings. The app never pulls workouts: Hevy calls this server webhook, the
server fetches the workout details, and the app reads the scored result from
`/skills`.

## Layout

| Target | Runs on | Holds |
|---|---|---|
| `HevyKit` | Server only | Hevy API models and client. Server-side because the server holds the API key, so it never reaches the device. |
| `FitnessXPCore` | Server and app | Shared maths plus skill and workout-history wire payloads: `Skill`, `LevelCurve`, `LiftingXP`, headline numbers. |
| `FitnessXPServer` | Server only | Hummingbird receiver, scoring processor, persistence protocols, authenticated read routes and configuration. |
| `FitnessXPPersistence` | Server only | GRDB-backed SQLite ingest, rolling-best, exercise-template, append-only XP and immutable workout-history stores. |
| `fitness-xp-server` | Server only | The deployable executable. Deliberately thin — it reads the environment and starts the receiver. |

## Settled

These were argued through. They are not open for relitigation.

- **XP is appended, never recomputed.** Calculated once at ingest and written.
  Changing a constant later affects only future sessions. Levels never move
  retroactively.
- **Lifting XP is computed server-side**, triggered by Hevy webhooks, so a
  level-up push arrives while you are still in the gym with the app closed.
  There is no sync button anywhere in the app.
- **HealthKit XP is computed on-device**, because Health data cannot leave the
  phone. Cardio, flexibility and prayer catch up when the app or a background
  task runs. This asymmetry is intended.
- **Webhook ingest is idempotent on workout ID.** Hevy expects HTTP 200 within
  5 seconds and resends otherwise, so acknowledge immediately and process async.
- **Fail loudly.** If the Hevy API is down or the key has expired, surface an
  error. Silent failure means levels quietly stop moving.
- **Skills cap at 99.** Nothing beyond that is in scope.
- **No coaching.** The app reports; it never says what to train.

## Architecture decisions taken here

**Swift end to end, one artifact, hosted on Fly.io.** The dominant maintenance
risk is that XP is append-only: any drift between two implementations of the
level curve or the decay maths is permanently baked into training history and
cannot be corrected afterwards. One language removes that risk — the shared
maths lives in `FitnessXPCore`, compiled into both the server and the app.

Cloudflare Workers was considered and rejected: it runs JavaScript, TypeScript,
Python and Rust, and Swift cannot run there (SwiftWasm exists, but Hummingbird
and Vapor need real sockets and full Foundation). Keeping Workers would have
meant either a second deploy artifact or a second implementation of the maths.

**Hummingbird 2 over Vapor** — smaller surface for what is fundamentally one
webhook endpoint.

## Open

Deliberately undecided. Flag them; do not pick one and move on.

1. **Multiplier stacking** — additive or multiplicative. Bonus weekend at 1.5×
   with an amplified lamp at 2× is either 3× or 2.5×, which determines whether
   hoarding is worth doing.
2. **Lamp stacking** — each echo lamp carries the XP of the session that
   dropped it, so a stack of three is either three distinct lamps you choose
   between or one merged lamp.
3. **Endurance vs conditioning classification** — median HR misclassifies
   interval sessions.
4. **Onboarding**, and where fitness level and aerobic efficiency live in the UI.

## Decided while building

**SQLite on a Fly volume is the MVP canonical store.** It supplies durable
webhook idempotency and the rolling e1RM state needed during ingest. Store
protocols remain in `FitnessXPServer` and GRDB stays isolated in
`FitnessXPPersistence`, keeping a later CloudKit move contained.

**Bodyweight loads use configured body mass.** Plain bodyweight movements use
`BODY_MASS_KG`, weighted variants add logged weight, and assisted variants
subtract assistance. Non-positive results and unfamiliar exercise types are
reported but never guessed at, because a bad append is permanent.
The live Hevy strings are `bodyweight_weighted` and `bodyweight_assisted`;
the reversed spellings are deliberately not accepted.

**Unrecognised set types remain visible but score nothing.** They are excluded
from both XP and the rolling e1RM denominator rather than silently defaulting
to a normal working set.

**A fifteenth skill: forearms.** Hevy exposes twenty muscle groups against the
spec's ten lifting skills. Four (`lats`, `upper_back`, `traps`, `lower_back`)
collapse into `back`. Of the six with no home, `forearms` became a skill in its
own right; `abductors`, `adductors`, `neck`, `full_body` and `other` score
nothing rather than being folded somewhere on a hunch. `cardio` is deliberately
unmapped too — endurance and conditioning are HealthKit's alone, and a
cardio-tagged lift must not create lifting-sourced cardio XP.

Two consequences, recorded because they contradict the spec as written:

- **Maximum total level is 1,485, not 1,386.** Asserted in `SkillTests` so it
  cannot be quietly forgotten when the header is built.
- **The skill grid needs fifteen tiles.** The supplied artwork and both live
  grids now cover all fifteen, including forearms.
- `fitness` weights `min(lifting levels)`, so forearms is now a candidate to
  drag it. It accrues from secondary attribution on pulling work rather than
  sitting at level 1, but it is the term most likely to bind.

Unattributable groups are surfaced on every ingest via `Attribution.unmapped`
rather than dropped silently, so the decision can be revisited on evidence.

**Secondary muscle groups pay 33% each, not 33% shared.** A bench press tagged
triceps and shoulders pays 100% + 33% + 33% = 166% of the set's XP. Compounds
pay more across the board. The exposure is that the rate depends on how many
secondaries Hevy chose to tag, which is outside your control and can change.
Both shares are tunable via `MuscleGroupAttribution.Constants`.

## Notes on the Hevy API

- Auth is an `api-key` header, not a bearer token. Key from
  `hevy.com/settings?developer`; requires Hevy Pro.
- Weight is always kilograms. There is no units field anywhere.
- Requests and responses disagree on types: `reps`, `distance_meters` and
  `duration_seconds` are integers when written and numbers when read. Read
  models use `Double` throughout.
- Live responses use `superset_id`. The decoder also accepts legacy
  `supersets_id` payloads, while encoding emits the observed singular key.
- Observed template types are `weight_reps`, `reps_only`, `duration`,
  `distance_duration`, `bodyweight_weighted`, `short_distance_weight`,
  `bodyweight_assisted`, `steps_duration` and `floors_duration`. Unknown values
  remain unscored. The live account also contains 13 custom templates, which
  are surfaced and skipped because scoring covers the standard library only.
- `muscle_group` / `other_muscles` on write, `primary_muscle_group` /
  `secondary_muscle_groups` on read.
- Almost nothing is marked required, so every model field is optional. A
  workout that fails to decode is silently lost training history, which is the
  one failure this app must not have.
- Webhooks are registered manually at `hevy.com/settings?developer`; the public
  API exposes no webhook-management endpoints. A completion delivery contains
  `{"workoutId":"…"}` at top level.
