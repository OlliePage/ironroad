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

Swift 6.0 or later. On a filesystem that disallows git lockfile operations
(some network and container mounts), pass `--scratch-path` somewhere local:

```sh
swift test --scratch-path /tmp/fx-build
```

## Layout

| Target | Runs on | Holds |
|---|---|---|
| `HevyKit` | Server only | Hevy API models and client. Server-side because the server holds the API key, so it never reaches the device. |
| `FitnessXPCore` | Server and app | *Not yet written.* The shared maths: level curve, decay, multiplier stacking, earned/granted ledger. |
| `FitnessXPServer` | Server only | *Not yet written.* Hummingbird webhook receiver. |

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

### Found while building, still open

6. **Hevy muscle group → skill mapping.** Hevy exposes twenty muscle groups;
   the app has ten lifting skills. Four Hevy groups (`lats`, `upper_back`,
   `traps`, `lower_back`) collapse into `back`, and six (`forearms`,
   `abductors`, `adductors`, `neck`, `full_body`, `other`) have no home among
   the fourteen skills. A small mapping is unavoidable — this is a twenty-to-ten
   group mapping, not the per-exercise table the spec rules out.
7. **Secondary muscle group share.** `secondary_muscle_groups` is an array, and
   the spec's "secondary gets 33%" does not say whether that is 33% each or 33%
   split between them. An exercise with three secondaries either pays 199% of
   its set XP or 133%.
8. **Unrecognised set types.** The API declares no enum on response set types,
   so Hevy can ship a new one at any time. `HevySetType.unknown` preserves the
   raw string; what the XP engine does with it is undecided.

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
