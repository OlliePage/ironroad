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

Swift 6.0 or later, with Xcode installed.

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
HEVY_API_KEY=…  HEVY_WEBHOOK_SECRET='Bearer …'  swift run fitness-xp-server
```

Both variables are required and the server refuses to boot without them —
a receiver that starts without a Hevy key would answer 200 to every delivery
and score nothing. The shared secret must be at least 32 characters; set
`ALLOW_WEAK_WEBHOOK_SECRET=1` to override that locally.

| Variable | Default | Purpose |
|---|---|---|
| `HEVY_API_KEY` | *required* | Hevy Pro API key, from `hevy.com/settings?developer` |
| `HEVY_WEBHOOK_SECRET` | *required* | Exact authorization header value configured alongside the webhook URL in Hevy |
| `PORT` | `8080` | Fly.io sets this |
| `HOST` | `0.0.0.0` | Loopback would be unreachable from outside a container |
| `HEVY_WEBHOOK_PATH` | `/webhooks/hevy` | |
| `WEBHOOK_ARCHIVE_DIR` | `./webhook-archive` | Where unparseable deliveries are kept |
| `LOG_LEVEL` | `info` | |

`GET /health` reports liveness only, deliberately: a health check that also
pinged Hevy would take the receiver out of rotation during a Hevy outage,
which is the opposite of what should happen.

## Layout

| Target | Runs on | Holds |
|---|---|---|
| `HevyKit` | Server only | Hevy API models and client. Server-side because the server holds the API key, so it never reaches the device. |
| `FitnessXPCore` | Server and app | The shared maths: `Skill`, `LevelCurve`, `LiftingXP`. Decay, multiplier stacking and the earned/granted ledger still to come. |
| `FitnessXPServer` | Server only | Hummingbird webhook receiver: authentication, payload decoding, idempotency ledger, raw-body archive, configuration. |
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
2. **Canonical store** — CloudKit or a server-side database. The ingest
   idempotency ledger sits behind a protocol so this plugs in later.
3. **Lamp stacking** — each echo lamp carries the XP of the session that
   dropped it, so a stack of three is either three distinct lamps you choose
   between or one merged lamp.
4. **Endurance vs conditioning classification** — median HR misclassifies
   interval sessions.
5. **Onboarding**, and where fitness level and aerobic efficiency live in the UI.

6. **Unrecognised set types.** The API declares no enum on response set types,
   so Hevy can ship a new one at any time. `HevySetType.unknown` preserves the
   raw string; what the XP engine does with it is undecided. Scoring it as
   `normal` would be a silent assumption, and refusing to score it loses work.

## Decided while building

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
- **The skill grid needs fifteen tiles.** The design bundle draws fourteen.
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
- `superset_id` on write, `supersets_id` on read. Same concept, different keys.
- `muscle_group` / `other_muscles` on write, `primary_muscle_group` /
  `secondary_muscle_groups` on read.
- Almost nothing is marked required, so every model field is optional. A
  workout that fails to decode is silently lost training history, which is the
  one failure this app must not have.
- The widely mirrored community OpenAPI document omits webhooks entirely. They
  do exist — create, get and delete subscriptions, firing on workout completion
  with an ID-only payload. Do not treat that mirror as complete.
