# Ironroad

For internal beta releases, use the [CLI TestFlight release guide](docs/operations/testflight.md)
for prerequisites, upload and safe recovery.

<img src="design/branding/exports/iron-road-icon-256.png" alt="Iron Road app icon" width="128" height="128">

[Approved icon and brand assets](design/branding/index.html) · [Asset notes](design/branding/README.md)

[Watch design, visual master and completion tracker](design/concepts/watch/README.md)

An iPhone and Apple Watch game whose only input is the training you already do.
You finish a workout in your logging app; before you have left the gym your phone
tells you Chest is now level 61. Fifteen skills on a RuneScape level curve. A
character whose body is a pure function of those levels. A world generated from
what you actually trained, so a swimmer's Ironroad does not look like a lifter's.
And a game you play on rest days: loot, fights, pets, quests, a shop, a road to walk.

It never tells you what to train. It has no streaks. Workout import is automatic. Levels
fall if you stop, and come back faster when you return, because that is what
bodies do. The gym is the game controller, and the game is the receipt.

## What we are building

```
Hevy workout ──webhook──▶ server scores it ──▶ XP appended to 15 skills ──▶ push: "Chest 61"
                                    │
                                    ├─▶ Energy debited (recovery), restored by rest and sleep
                                    ├─▶ Move Points banked (1 per 1,000 base XP)
                                    ├─▶ loot rolled: lamps, potions, fragments, a pet, a clue scroll
                                    └─▶ the character's body, the world and the camp state re-derive

Rest day ──▶ walk the road ──▶ campfire, merchant, treasure, den ──▶ fight on a hand of cards
                                                                       └─▶ spoils to the bag, never XP
```

Seven commitments hold it together, each enforced by a test rather than a
sentence: training is the only way to earn; no screen ever names a training
action; rest is designed in, not punished; the formulas follow physiology;
nothing is ever taken from training that actually happened; nothing interlocks,
so hoarding and combining are yours; and delight is unannounced.

The full pitch, the systems and where each stands, every idea had and every idea
rejected, and the map of all of it onto the tech tree, is
[`docs/product/2026-09-06-ironroad-pitch.md`](docs/product/2026-09-06-ironroad-pitch.md).
The tree itself is `docs/roadmap/tech-tree.json`, published at the URL in its
`meta.pagesUrl`.

Today it serves one person. Friends are decided: everybody with an account sees
everybody else's total level and skill levels, and is ranked on the total
([the decision](docs/product/2026-12-28-friends-everybody.md)). Letting a second
person in still needs per-user Hevy keys and a published privacy policy.

`ironroad-app-spec.md` is the authority on mechanics, formulas and constants.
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
xcodegen generate
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
    -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
    -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

The checked-in project is generated from `project.yml` with XcodeGen 2.46.0.
Run `scripts/regenerate-project.sh` after changing app files, frameworks,
capabilities or build settings; do not hand-edit project structure. The script
wraps `xcodegen generate` and restores the package group's name, which
XcodeGen otherwise takes from the checkout's folder, so a worktree or a clone
not called `ironroad` produces the committed project byte for byte
(`--check` fails if it does not). Unsigned generic builds are
compile gates only. Use a normally signed iPhone build and a paired Apple Watch
to verify Keychain, HealthKit and WatchConnectivity behaviour.

`.github/workflows/ci.yml` pins the GitHub macOS 26/Xcode 26.6 and XcodeGen
toolchain and runs the same gates (Swift package, iPhone and Watch tests, both
Apple targets in Release, the release server, and testing/smoking the
production image on Linux), but **it runs only on manual dispatch**: hosted Actions minutes cost money
on a private repository and this is a hobby project that should cost nothing,
so its push/pull_request triggers are off by decision (Ollie, 2026-09-06) and
the file is reference material, not a gate. The gates are local and free.
`./scripts/test.sh` on the Dockerfile's pinned Swift 6.2.4 toolchain is the
Linux gate a contributor actually runs. Record the executed test counts and
revision in the current work order; the iPhone and Watch suites are separate
signed Simulator gates.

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
APP_WRITE_API_KEY=… \
NOTIFICATION_WRITE_API_KEY=… \
swift run ironroad-server
```

All six variables are required and the server refuses to boot without them — a
receiver that starts without a Hevy key would answer 200 to every delivery and
score nothing. The last three stop being required once `IRONROAD_SHARED_KEYS`
is `false`. The webhook secret and read key must be distinct, strong values of
at least 32 characters; the app write key must be equally strong and different
from both. The notification write key must be equally strong and different from
every other credential. Set `ALLOW_WEAK_WEBHOOK_SECRET=1` to override only the
webhook-secret check locally. No configured key may begin with `irk1_`, which
marks a player's own key, or `irw1_`, which marks a Watch's.

| Variable | Default | Purpose |
|---|---|---|
| `IRONROAD_HEVY` | `true` | Whether the owner has a Hevy to read. With `false` the next two are not needed or used: the exercises come from Ironroad's own list (`ExerciseLibrary`), workouts from those logged in Ironroad and from Apple Health, and the Hevy webhook lets nobody in. Players' own keys do not depend on it |
| `HEVY_API_KEY` | *required* | Hevy Pro API key, from `hevy.com/settings?developer` |
| `HEVY_WEBHOOK_SECRET` | *required* | Exact authorization header value configured alongside the webhook URL in Hevy |
| `BODY_MASS_KG` | *required* | Positive configured fallback when no dated reading precedes a workout. The shared dated provider resolves both bodyweight loads and relative strength. |
| `READ_API_KEY` | *required* | Separate credential sent by the app to authenticated read endpoints |
| `APP_WRITE_API_KEY` | *required* | iPhone-only credential for body-mass readings, Energy finalisation and existing app mutations |
| `NOTIFICATION_WRITE_API_KEY` | *required* | Scoped iPhone/Watch credential accepted only for push registration/disable, reading that registration back, the device's time zone, and seen receipts |
| `CONTENT_PUBLISH_API_KEY` | *unset* | Optional. Accepted only by `POST /content` (`tools/content/content.py publish`). Unset means publishing answers `503 content_publishing_unavailable`; the diary list still serves whatever was last published, or the built-in list. |
| `OPERATOR_API_KEY` | *unset* | Optional. Opens `GET /operator/summary`, `GET /health/report` and `GET /reconciliation`, and nothing else. At least 32 random characters, different from every other key. Unset means the summary answers `503 operator_unavailable`; the other two still open to `READ_API_KEY` until the shared keys are turned off. Setting it: section 4 of the [production runbook](docs/operations/production-runbook.md). |
| `HEVY_KEY_ENCRYPTION_KEY_BASE64` | *unset* | Optional. What each player's own Hevy key is sealed with in the database: exactly 32 random bytes, in base64. Unset means the server takes nobody's key and `/hevy/connection` answers `503 hevy_keys_unavailable`; the owner's Hevy is read with `HEVY_API_KEY` either way. The practice server ignores it. Setting or changing it: section 10 of the [production runbook](docs/operations/production-runbook.md). |
| `IRONROAD_SIGN_IN` | `off` | Whose own keys work, beside the shared ones: `off` nobody's, `owner` only the owner's, `friends` everyone's who has been let in, `closed` everyone's who already has one while nobody can sign in. Nothing hands out a key yet. Anything but `off` needs `IRONROAD_PUBLIC_URL`, and `friends` is refused while the shared keys are on. See section 4 of the [sign-in design](docs/superpowers/specs/2026-12-22-sign-in-design.md). |
| `IRONROAD_SHARED_KEYS` | `true` | `false` turns off `READ_API_KEY`, `APP_WRITE_API_KEY` and `NOTIFICATION_WRITE_API_KEY`: they are no longer required and open nothing. Refused while `IRONROAD_SIGN_IN` is `off`, because nobody could get in. `READ_API_KEY` is then only used to make the owner's account in a database that has none, and must still be strong and different from every other credential if it is set. |
| `WATCH_KEYS_ENABLED` | `true` | Whether a Watch may have a narrow key of its own, so that it can open loot, use a lamp, change gear, answer a question and send an outing without the iPhone. `true`, `1`, `false` or `0`; anything else refuses to boot. `false` stops every Watch key at once without ending any: no new ones are made, and the ones there are get "try later". See section 10 of the [production runbook](docs/operations/production-runbook.md) and [the design](docs/superpowers/specs/2026-12-26-watch-key-design.md). |
| `IRONROAD_PUBLIC_URL` | *unset* | This server's own address, exactly as the app has it, such as `https://ironroad.fly.dev`. Not a secret. Needed once sign-in is on. |
| `HEALTH_HEARTBEAT_URL` | *unset* | Optional, and a secret. An `https` address at an outside heartbeat service. The server calls it every five minutes unless its health report is critical, and the service emails when the calls stop. Unset or blank means no calls. A malformed value is logged without being repeated, and the server starts without it. Setting it up: section 9 of the [production runbook](docs/operations/production-runbook.md). |
| `DATABASE_PATH` | `./ironroad.sqlite` | SQLite database; set to `/data/ironroad.sqlite` on Fly |
| `FAILED_INGEST_RETRY_INTERVAL_SECONDS` | `300` | How often failed post-acknowledgement workout jobs are retried; accepted range 30–86,400 seconds |
| `ENERGY_XP_GRACE_PERIOD_SECONDS` | `86400` | Server-clock window for complete phone evidence before neutral `1.00x` finalisation; accepted range 60–604,800 seconds |
| `WORKOUT_XP_FINALIZATION_POLICY` | `energyEvidence` | Exact values `energyEvidence` or `immediateNeutral`. New workouts either await phone evidence/the existing deadline, or commit neutral 1× XP and their outcome immediately. Persisted policies and earlier pending deadlines never change on a mode switch. |
| `IRONROAD_IMPORT_INTERVAL_SECONDS` | `300` | Completed-workout discovery through the durable ingest queue; 30–86,400 seconds, or `0` to disable. QA defaults to manual discovery. |
| `IRONROAD_RECONCILE_INTERVAL_SECONDS` | `21600` | How often `WorkoutReconciliationService` pages `/v1/workouts/events` looking for edits and deletions the webhook missed; accepted range 300–604,800 seconds, or `0` to disable the service outright |
| `PORT` | `8080` | Fly.io sets this |
| `HOST` | `0.0.0.0` | Loopback would be unreachable from outside a container |
| `HEVY_WEBHOOK_PATH` | `/webhooks/hevy` | |
| `WEBHOOK_ARCHIVE_DIR` | `./webhook-archive` | Where unparseable deliveries are kept |
| `LOG_LEVEL` | `info` | |
| `PUSH_ENABLED` | `false` | Enables delivery-intent creation and the APNs worker; leave false through migration verification |
| `DECAY_DIGEST_ENABLED` | `false` | Enables durable 48-hour level-drop forecasts after nightly decay, at most one per account per rolling seven days. Push also requires `PUSH_ENABLED` and the decay-warning preference. On for the live server since 27 December 2026 (`fly.toml`); see [the release record](docs/operations/2026-12-27-decay-warnings-on.md). |
| `DIARIES_ENABLED` | `false` (the QA server defaults it `true`) | Switches on the OSRS-style achievement diaries: `GET /diaries`, `POST /diaries/outings`, `POST /diaries/seen` and `POST /diaries/{diary}/{tier}/claim`. The store is always built; while this is off, every route answers 503 `diaries_unavailable`. On in production (`fly.toml`). |
| `LIFTING_VISITORS_ENABLED` | `false` | Lets the Quarryman and the Ironbelly arrive after a scored Hevy workout and be judged from its sets, paying a lamp and sometimes a cosmetic into the bag; arrival pushes also require `PUSH_ENABLED` and the Bonus events preference. Stays off by Ollie's decision of 2026-09-23 ("keep random events off if it cant be shown") until `it-random-events-ui` ships and the phone can show these visitors: one visit may be live at a time, so a hidden one would also block the Roadwarden. A visitor failure is logged and skipped and never costs the workout its XP. Needs migration `v49-visitor-arrival-push`. See [the plan](docs/superpowers/plans/2026-09-23-it-random-events-server.md). |
| `HEALTH_VISITORS_ENABLED` | `false` | Lets the Floating Llama, the Stoker and the Willow arrive after a mindful sitting, a class or an outing, and be answered with one long enough sitting of their own skill. Each also needs the player's iPhone to have said it can judge them. The Roadwarden keeps his own `ROADWARDEN_ENABLED`. Stays off until their names and pictures are approved |
| `PUSH_BATCH_SIZE` | `20` | Maximum delivery claims per worker pass; accepted range 1–100 |
| `PUSH_POLL_INTERVAL_SECONDS` | `2` | Idle polling interval; accepted range 0.25–60 seconds |
| `PUSH_LEASE_TTL_SECONDS` | `30` | Recoverable delivery lease; accepted range 5–300 seconds |
| `PUSH_MAX_CONCURRENCY` | `4` | Concurrent APNs sends; accepted range 1–16 |
| `PUSH_MAX_ATTEMPTS` | `20` | Retry ceiling before a redacted dead letter; accepted range 1–100 |
| `PUSH_SHUTDOWN_TIMEOUT_SECONDS` | `10` | Worker drain allowance; accepted range 1–60 seconds |
| `APNS_TEAM_ID` | required only when push is enabled | Apple Developer Team ID used for token authentication |
| `APNS_KEY_ID` | required only when push is enabled | Apple APNs token-auth key ID |
| `APNS_PRIVATE_KEY_BASE64` | required only when push is enabled | Base64-encoded UTF-8 `.p8` signing key; never logged or returned |

`GET /health` reports liveness only, deliberately: a health check that also
pinged Hevy would take the receiver out of rotation during a Hevy outage,
which is the opposite of what should happen.

The workout-only phone experience has **Stats, Workouts and Settings**, with
one active refresh owner and scoped cached progress. The Fly config selects
`energyEvidence`, with cached Energy at ingest, and five-minute missed-workout
discovery. One recent workout may bootstrap a new connection; ordinary recovery
then follows the persisted connection boundary. `GET /sync` distinguishes source contact,
completed discovery and successful scoring from the phone's last refresh.

`GET /body-mass` reads the current dated average; app-write-authenticated
`POST /body-mass` saves a stable reading and its affected scoring projection in
one transaction. Retry the identical ID and body after an unknown response.
The preceding seven-day window falls back to the latest older reading, then
configured mass. Dates use RFC3339 milliseconds. Manual phone entry is the first
slice; HealthKit body-mass collection remains a later task.

Schema-2 receipts separate the workout's raw XP from actual current Stats
changes, including collateral skills. Only current level increases celebrate.
An edit, deletion, weigh-in or explicit rescore that changes levels adds a
neutral correction to the same inbox. Existing schema-1 receipt identity, copy
and seen state remain intact. See the [integration work order](docs/superpowers/plans/2026-09-09-workout-slice-integration.md)
for current build evidence and the [production runbook](docs/operations/production-runbook.md)
for snapshot, migration and named-rescore steps.

`GET /skills` returns all fifteen skills in fixed grid order, including
untrained skills at level 1. It exposes personal training history and therefore
requires the read key verbatim in the `Authorization` header:

```sh
curl -H "Authorization: $READ_API_KEY" http://127.0.0.1:8080/skills
```

`GET /skills/{skill}/ledger` returns one skill's newest XP history and its
current server-authoritative effects using the same read key. Its optional
`limit` counts awards rather than rendered exercise rows (50 by default, capped
at 100), so an included workout is never cut in half. New earned awards use the
immutable scoring trace and appear as exercise occurrences; granted XP and
awards created before trace persistence remain honest summary-only rows.
`activeEffects` remains empty unless an owned item with a matching effect is
equipped. The first live effect is the Ironbound Barbell's Chest/barbell boost.

```sh
curl -H "Authorization: $READ_API_KEY" \
  "http://127.0.0.1:8080/skills/biceps/ledger?limit=100"
```

`GET /workouts` returns the latest workouts in deterministic reverse-date
order. `GET /workouts/{id}` returns that workout's exercise occurrences, sets,
and exact per-skill XP attribution. Both use the same read-key authentication as
`/skills`; neither exposes the Hevy key or a raw provider response. Set XP is
captured from the original scoring pass and committed atomically with its
append-only award, so it reconciles with exercise and workout totals. Awards
created before workout trace persistence remain visible with
`detailsAvailable: false`; their historical set XP is not guessed or re-scored.
The iPhone skill ledger uses this route lazily when a detailed exercise is
tapped. It matches by the immutable workout/exercise indexes and displays the
selected skill's attribution for every recorded set—not the set's combined XP
across all skills.

**Superseded by decision 21.** The item table becomes a curated table of about
200 canonical movements with variant marks; what follows describes the
per-template log as built.

`GET /collection-log` returns the spec's collection log as a read-only
projection over two things the server already holds: the exercise template
cache, refreshed wholesale from Hevy's library during ingest, and the immutable
workout trace. It uses the same read key as `/skills`, writes nothing, and
answers 503 when the server was composed without the store. Every library
template is a slot, grouped under the lifting skill it maps to—one group per
skill in grid order, present even when empty, plus an `other` group only when
templates map to no skill (cardio, neck, abductors, adductors, full body,
other). An entry carries the template's `title` and Hevy's raw `muscleGroup`
(kept because several groups map to one skill: lats, upper back, traps and
lower back all land on Back), `sessions` (distinct workouts in which it was
logged; 0 is an empty slot), `bestEstimatedOneRepMaxKilograms` (Epley, using
the same repetition divisor as scoring; null when no set has both weight and
repetitions), `lifetimeVolumeKilograms`, `firstLoggedAt` and a `tier` that
climbs 1, 2, 3 as sessions reach 1, 10 and 100. Custom templates are not slots,
because the spec's item table is Hevy's library; their count is reported as
`customTemplatesExcluded` so the exclusion stays visible. Until the first
ingest has refreshed the cache, `total` is 0 and the route answers 200 with
empty groups rather than fetching Hevy itself, so a read never touches the Hevy
key. There is no "mark complete" affordance, by the spec's own rule.

```sh
curl -H "Authorization: $READ_API_KEY" http://127.0.0.1:8080/collection-log
```

`GET /strength-standards` reports the spec's five strength standards
(bodyweight bench, bodyweight overhead press, 1.5× squat, 2× deadlift, ten
strict pull-ups), each as a read-only projection over the same two things
`/collection-log` reads: the exercise template cache and the immutable
workout trace. It uses the same read key, writes nothing, and answers 503
when the server was composed without the store. A ratio standard is judged
against an estimated one-rep max (Epley, the same divisor scoring uses) from
a real working set—a single never qualifies, and neither does a warm-up or
any set whose type is not in `StrengthStandardsConstants.qualifyingSetTypes`
(default `normal`, `dropset`, `failure`)—and against the body mass on the
day of that set, never today's, so a later change to the configured mass
cannot re-judge history. Each standard reports whether it is `achieved`, when
(`achievedAt`), the set that qualified it (`qualifyingLift`), the best set
logged so far even when unachieved (`bestLift`), a `progress` ratio that may
exceed 1, and `matchedTemplateIDs` so the app can explain which library
exercises count. `verified` is false only when a standard is achieved against
a measured body mass reading older than
`StrengthStandardsConstants.bodyMassStaleAfterDays` (14 days by default) or
dated after the lift itself; the configured body mass has no measurement date
and is always current. `awarded` is `achieved && verified`—the spec's "still
shown, not awarded" for a standard hit against a stale or future-dated
measured mass—and `StrengthStandardsPayload.awarded` counts it the same way
`achieved` counts the wider set. Weigh-ins
do not exist yet, so `bodyMassSource` reads `"configured"` for every
achievement today.

```sh
curl -H "Authorization: $READ_API_KEY" http://127.0.0.1:8080/strength-standards
```

### QA rig

A second server, `ironroad-qa-server`, and a command-line tool,
`ironroad-qa`, let the owner replay real captured workouts through the real
webhook on a controllable clock, reaching any progression state in minutes
without a cheat route or touching production. `ironroad-qa-server` is
composed from the same libraries as `ironroad-server`; `ironroad-qa` itself
links neither `IronroadServer` nor `IronroadPersistence`, and talks to the
server only over its HTTPS API. The production binary links neither QA
target. See `docs/operations/qa-rig.md` for prerequisites, the full
walkthrough, the environment variables, and what the rig deliberately does
not do.

### Fights

The fight engine lives in `IronroadCore` (`FightHand`, `FightState`, `FightEngine`)
and is pure: a fight reads levels, gear and the prayer level, never a session,
a day or Energy. The hand is derived from the worn weapon, the unlocked prayers
and the bag; a turn is any number of cards, paid for in Stamina or, for a
prayer, in Chi, then End Turn. The server opens a fight with a seed
(`POST /fights`), the phone
plays, and the server replays the submitted plays through the same engine
(`POST /fights/:id/plays`) before paying out. Sending the same plays again after
a lost answer returns the first result and pays nothing twice. A fight is an encounter
(decision 10): while one is open a second `POST /fights` answers
`409 encounter_open`, `GET /fights/open` returns the same seed and board to
resume it, and it ends only by a win, a death or a Flee. A phone names the newest
fight rules it can play in `X-Ironroad-Fight-Rules`; one too old for the open
fight is answered `400 rules_unsupported` instead. A boss already
beaten in that region answers `410 boss_defeated` instead. The encounter card
reads `GET /fights/preview/:speciesID`, which carries no seed, so walking on
opens nothing and pressing Fight is what issues the seed. Fighting never
writes XP. The bag
(`GET /bag`, `PUT /bag/worn/:slot`), the death pile (`GET /pile`,
`POST /pile/recover`) and the compendium (`GET /fights/records`) sit beside it.
The only dev affordance is `POST /dev/fights/replay` on the QA server; there is
no kill or grant route. On the phone, `--ironroad-demo-fight` opens a local
fight that records nothing. See `docs/product/2026-09-03-fights-monsters-and-loot.md`
and `docs/art/visual-standard.md`; the approved fight image is `design/style/fight.png`.

### Coins and the shop

**Coins are retired (Ollie, 24 Sep 2026 — "just remove coins from the game
now ... we use kinetics here").** A win's drop table still rolls a coin
range and the fight's replay fingerprint still includes it — deliberately
unchanged, so an already-installed client's replay never breaks, see
`Sources/IronroadCore/DropRoll.swift` — but nothing past that roll ever
credits it to the bag, records it in `fight_drop`, or shows it to the
player. `POST /shop/sell` and `POST /shop/buy` both answer `409 shop_closed`
(reason `coins_retired`) to every request; `GET /shop` stays read-only, and
the `coins` balance it reports is now always `0`. A `v54-coins-retired`
migration deleted every existing coin balance from `bag_item` outright, and
from any still-open `pile_item` row, forward-only and without conversion —
no coins-to-Kinetics rate is documented anywhere [ASSUMPTION]. A pile that
was already recovered before the migration ran keeps its coin history, the
same as `shop_transaction` and `fight_drop`; emptying an open pile's coins
does mean `PileRot` sheds a real item sooner than it would have while coins
were still there to go first.

**Superseded by decision 22**, still open as `wd-move-point-economy`:
repricing the shop in Kinetics — fractional, fixed-point pricing by rarity,
junk selling for fractional points, buying at four times selling, the death
pile priced the same way. The routes and the daily rotation survive; only
the currency and the prices change. Until that lands the shop stays closed
outright rather than half-priced in a currency it cannot yet charge.

What follows is the coin economy's history, kept for whoever picks
`wd-move-point-economy` up: it describes what was built and shipped before
coins retired, not `/shop`'s current behaviour.

The merchant's three verbs, over `bag_item` and its own append-only audit
table: `GET /shop` read today's stock and the caller's coins; `POST
/shop/sell` and `POST /shop/buy` moved a bag item and a coin stack in one
SQLite transaction each. Stock was a pure function of the user and the day
(`ShopStock.stock(userSeed:day:rules:)` in `IronroadCore`): every non-ledger-side
`food` and `potion` was always stocked, plus `ShopRules.rotatingGearCount`
(default 3) distinct weapons and armour drawn without replacement for that
user and day. Selling paid `sellPrice × quantity`; buying cost `sellPrice ×
ShopRules.buyPriceMultiplier × quantity` (default multiplier 4). A catalogue
item could be sold unless it was coins, worn, or ledger-side (the Ironbound
Barbell, lamps, fragments and the ledger potions were never sellable). Both
routes took `{transactionID, itemID, quantity}`; `transactionID` matched
`ShopConstants.transactionIDPattern` (the derived-award id shape with a
`shop-` prefix), and a replay of the same id with the same body answered `200`
with `"duplicate": true` rather than a second transaction. Reforging is
**deferred** to `wd-reforge`: gear carries no modifiers to reroll yet. See
`docs/superpowers/plans/2026-09-06-coins-and-shop.md`,
`docs/superpowers/plans/2026-09-24-it-coins-removed.md` and
`docs/product/2026-09-02-world-map-and-journey-progression.md`, *Coins and
the shop*.

### Lamps

A lamp is rubbed from the phone bag (tap it, Rub, pick a skill and a count,
confirm once). `POST /bag/lamps/spend` (app-write key) takes `{requestID,
itemID, skill, quantity}`, removes the lamps and pays each one as its own
*granted* award in one SQLite transaction, with an audit row in `lamp_spend`
(migration `v48-lamp-spend`). Each lamp pays its grade's share of the skill's
next-level cost at its current level when it is rubbed, rounded up to whole
XP (`LampSpend` and `LampRules` in `IronroadCore`; 2/5/10/25 per cent), so a
batch that crosses a level pays the later lamps at the dearer level and lamps
never merge (decision 3). No lamp is priced from a session (Ollie,
2026-09-23), and a lamp that would land on a level-99 skill refuses the whole
batch rather than wasting it. With the decay forecast on, the price reads the
same live-decayed level `GET /skills` shows. The request id
(`lamp-` and a lowercase UUID) makes a retry a replay, exactly as the shop's
does. See `docs/superpowers/plans/2026-09-23-it-lamps.md`.

### Drinking

`POST /bag/drink` (app-write key, only while `IRONROAD_ITEM_MIXING` is on) takes
`{requestID, itemID}`. A Creatine Shake or Thick Creatine Shake leaves the bag and
leaves one boost waiting (migration `v84-drop-table-version-and-drinking`). The
next newly scored workout with any lifting XP spends it and earns 10% more
lifting XP. A second shake answers `409 boost_already_waiting`, and a drink with
no effect, such as a Whey Shake, answers `400 drink_has_no_effect`; both stay in
the bag. The request id makes a retry repeat the first answer. While a boost waits, `GET /bag` and
the bag in the answers to wearing, mixing and drinking carry `waitingDrinks` beside
`mixingAvailable`. The workout that used it carries `drinks` (`itemID`, `multiplier`) in
`GET /workouts` and `GET /workouts/{id}`, whether or not the switch is still on. See
`docs/superpowers/specs/2026-10-05-it-mixing.md`.

### Move Points and the journey

The world map's one derived number lives in `IronroadCore` (`Journey`) and is
pure: `movePoints(baseSessionXP:multiplier:constants:)` converts a session's
XP — before the level multiplier `P`, after the Energy multiplier — into Move
Points, and
`balance(awards:spends:)` folds the immutable award history and the
append-only spend log into a balance. `standing(in:spends:rests:knockOuts:)`
folds one region's walks, campfire rests and knock-outs into the leg the
traveller stands on and the campfire a knock-out would send them back to (the
world contract's 8.3).
A workout whose Energy outcome is still pending grants no Move Points; the
terminal figure appears exactly once. The server exposes the read model
(`GET /journey`) and the spend log (`POST /journey/spend`), which appends one row and answers 409 on an insufficient balance or a wrong
ordinal. The request may also carry `fromLeg`, the leg its card was priced
from: when the traveller no longer stands there, because of a knock-out the
phone has not heard of, the answer is 409 `wrong_ordinal` and nothing is
written. Both answers say whether the region's boss has been beaten
(`bossDefeated`). The phone
(`SkillsAPIClient`, the map's avatar leg) is not wired here — that is
Xcode-gated. See `docs/product/2026-09-02-world-map-and-journey-progression.md`.

**Node behaviours (`wd-nodes`).** A spend arrives at every leg it walks
through — `position+1 … toLeg`, in order — not only the leg it lands on
(**Assumption**: the avatar walks the road, so a multi-leg spend does not
tunnel past what is between). `Journey.Constants.regionNodeKinds` mirrors
`WorldMapRegion.lowlands`'s node kinds (`JourneyNodeKind`, pinned against it
by `WorldMapRegionTests.journeyMirrorsTheNodeKinds`), and each behaviour runs
inside `SQLiteJourneyStore.spend`'s existing write transaction, after the
`journey_spend` insert, so a failing behaviour rolls back the whole spend: a
campfire records a `rest` and becomes the respawn point (the leg of the
latest one, repeats on every pass); a treasure node credits one item from
`TreasureTable.default` (**Assumption**: `lamp_standard` 400, `lamp_greater`
150, `lamp_radiant` 50, `stew` 200, `pie` 200 per mille), once per `(user,
region, leg)`; an event node pays a lamp at `JourneyNodeRules
.eventLampPerMille` (**500**, **Assumption**) graded by `TreasureTable
.lampWeights`, or otherwise a clue scroll through an optional closure seam
(`grantClueScroll`, wired to `wd-nodes`' sibling clue-scroll plan; nil today)
— falling back to a lamp whenever that seam is absent or has nothing to
grant, so the node always pays — also once per `(user, region, leg)`; a
merchant node records a `visit` and the response says `shop: true`;
waypoints, dens and bosses record nothing. Every behaviour is append-only to
`journey_node_event` (migration `v20-journey-node-event`), and a partial
unique index on `(user_id, region_id, leg, kind) WHERE kind IN ('treasure',
'event')` makes the once-only rule a constraint, not only a check in code.
`JourneyStatePayload` gains `respawnLeg` (nil until a campfire has been
rested at) and `nodeKind`; `POST /journey/spend`'s success shape
(`JourneySpendResponsePayload`, every existing field kept) gains `arrivals:
[{leg, kind, outcome}]`, where a repeated treasure or event reports
`{alreadyClaimed: true}`. A knock-out puts the traveller back at
`respawnLeg`, or at the entrance before any rest. It costs no Move Points, and
the walk back is paid for again (`wd-region-lifecycle`, first piece).

**Gathering nodes (`fi-gathering`).** `WorldMapNode.Kind` and `JourneyNodeKind`
both gain `gather`; the lowlands' leg 4 (`crossing`) and leg 10 (`causeway`),
previously plain waypoints, each carry a `gatherTableID` (**Assumption**: two
of the three original waypoints, leaving the gate and the scarp as plain
road) — `crossing` rolls `orchard`, `causeway` rolls `spring`.
`GatherTables.all` in `IronroadCore` holds four tables (**Assumption**, every
weight and quantity; `herb_patch` and `warren` are authored for a future
region, not reachable in the lowlands today): `orchard` (bread, pie, stew),
`spring` (Stoneskin Draught, Hawkeye Tonic, stew), `herb_patch` (Strength
Draught, Hawkeye Tonic, bread) and `warren` (stew, pie, Tattered Cape). A
gather rolls `DropRoll`'s way — every entry independently at its own rate, no
coins — over a stream keyed to `(user, "gather:<region>:<leg>",
[spendOrdinal])`, so a later arrival at the same leg (leaving and coming
back) rolls again while the exact same spend can never be replayed into a
second roll: `journey_gather` (migration `v22-journey-gather`) is append-only
with `UNIQUE (user_id, region_id, leg, spend_ordinal)`. A roll that yields
nothing is still a recorded gather, with an empty item list. The gather runs
inside `SQLiteJourneyStore.spend`'s existing write transaction beside the
other node behaviours, credited to the bag with the same `bagAdjust` the
treasure and event nodes use; the arrival outcome is `{gather: {tableID,
items: [{itemID, quantity}]}}`. No gather table entry is ever ledger-side or
pays coins, pinned the same way species drop tables are
(`GatherTablesTests.disjointFromLedger`). `Apps/iOS/WorldMap
/WorldMapNodeMarker.swift`'s node-glyph switch gained `case .gather:
"leaf.fill"` by text edit only; it was not compiled on this Linux session,
the same as every other Xcode-gated change in this file.

### Equipment and the first workout drop

The Ironbound Barbell is the first server-authoritative item. Every newly
scored workout rolls for this unique common weapon using unmodified workout XP:

```text
chance = min(25%, baseWorkoutXP / 5,000)
```

The successful roll is audited and committed in the same SQLite transaction as
the award, immutable set trace, Energy challenge/debit and rolling bests. It is
hidden while the workout's Energy result is pending, becomes visible in the
28-slot iPhone Inventory once that result is terminal, and cannot be minted
again by a retry. `GET /equipment` uses `READ_API_KEY`; the bounded
`PUT /equipment/slots/weapon` route uses `APP_WRITE_API_KEY` to equip or
unequip an owned weapon.

While equipped, the weapon gives **+5% Chest XP** only to standard, non-custom
Hevy templates whose primary group is Chest, type is weighted repetitions and
title contains `barbell`. The modifier is applied to the immutable per-set
trace before the Energy multiplier, so set, exercise, workout and skill totals
continue to reconcile. The Chest skill detail reports the equipped item as an
active effect; no client invents ownership, rolls or XP.

### Skill pets

Every scored session rolls, for each skill it earned XP in, for that skill's
pet — one per skill, fifteen in total, `UNIQUE (user, skill)` so a pet, once
won, is never lost or re-rolled. Ownership follows a cumulative-probability
curve over the skill's **peak earned XP** (never granted XP, muscle memory or
decay), certain at the level-99 total:

```text
F(x) = min(1, x / xpForCertainty)
P(a → b) = (F(b) − F(a)) / (1 − F(a))
```

`a` and `b` are the skill's peak earned XP before and after this session, read
from the same append-only ledger `/skills` totals do, and the roll is drawn
from the same injected source the Ironbound Barbell uses, one per qualifying
skill, in fixed skill order, after the Barbell's own roll. A win is committed
in the same SQLite transaction as the award, immutable set trace and any
equipment drop. It follows the Barbell's own visibility rule exactly: hidden
while the workout's Energy result is pending, visible on `GET /pets` once that
result is terminal. Pets have no mechanical effect.

```sh
curl -H "Authorization: $READ_API_KEY" http://127.0.0.1:8080/pets
```

`GET /pets` reports all fifteen slots, `Skill.allCases` order, each with
`owned`, `acquiredAt`, `sourceWorkoutID` when owned, and
`cumulativeProbability` — `F` at the skill's current peak earned XP — reported
for unowned slots too, so a client can say "15 % by now".

### Session drops

Every scored session also rolls the spec's session loot table
(`it-drop-table`): cosmetic fragments, the Bonus XP potion and four lamp
grades. The Preservation potion no longer drops; its entry stays in the table
with no chance, so that every other entry keeps its own roll, and each workout
records the table it was rolled on (`session_drop_roll.table_version`). Each of
the seven entries rolls independently —
no pity, no smoothing — against the same unmodified `baseWorkoutXP` the
Barbell and every pet read, after the Barbell's and every pet's own roll:

```text
chance = min(entry.maximumChance, baseWorkoutXP / entry.baseXPPerUnitChance)
```

Every entry reaches its cap at 1,250 XP, the same session size at which the
Barbell reaches its own 25 % cap (**Assumption**: every rate in
`SessionDropTable.default` — the spec fixes the rarity words and the shape,
not the numbers). The fragment entry, on a win, draws a second unit roll over
`FragmentSets.all` (equal thirds) to pick which cosmetic set it counts toward;
`FragmentSets.fragmentsToUnlock` is **5** (**Assumption**). All nine items are
ledger-side: never a fight drop, never a hand card, `sellPrice` 0 for lamps
and potions, 1 for a fragment, and ordinary bag content otherwise — including
on death, where a lamp's zero sell price makes it the first thing lost.

The roll is written append-only, atomically with the award, in a new
`session_drop` row per winning entry, and stays unopened on the workout until
its Energy outcome is terminal — the Barbell and pet rule exactly. `GET
/drops` lists one bundle per workout that rolled at least one drop, newest
first, each `{workoutID, occurredAt, state, items}` where `state` is
`pending` (items **omitted**, not merely hidden), `unopened` or `opened`,
plus `fragmentSets: [{setID, name, collected, needed, unlocked}]` projected
over opened fragments in the bag. `POST /drops/{workoutID}/open` (app-write
key) credits every item in one bundle to the bag and stamps it opened, in one
transaction, using the same bag-adjust helper `SQLiteFightStore.submit` uses
for a fight's payout — no slot cap, because there is none there either. It
answers `409 drops_pending` while the outcome is pending, `404
unknown_workout` for an unknown or another user's workout, and a repeat call
answers `200` with `"duplicate": true` and the same items rather than
crediting twice; a workout that rolled nothing answers `200` with an empty
list. Nothing here spends a lamp or drinks a potion — that is `it-lamps`.

```sh
curl -H "Authorization: $READ_API_KEY" http://127.0.0.1:8080/drops
curl -X POST -H "Authorization: $APP_WRITE_API_KEY" \
  http://127.0.0.1:8080/drops/<workoutID>/open
```

### Clue scrolls

A scored session may also drop a clue scroll (`it-quests`): a generated
micro-challenge with no expiry (decision 20), drawn from one more unit roll after
the session table's own, against the same unmodified `baseWorkoutXP` every
other roll reads (uncommon: 10 % cap at 1,250 XP, **Assumption**). A win while
the user already holds `ClueScrollRules.maximumActiveScrolls` (**1**, decision 20)
uncompleted scrolls is skipped and logged, so
scrolls never pile up unread. One of four templates is drawn — `sets_on_skill`
("Log *n* scored sets for *Skill* in one sitting"), `untrained_skills` ("One
sitting touching *k* skills you have not trained in the last 30 days"),
`volume_on_skill` ("Move *v* kg for *Skill* in one sitting") and
`sessions_since_issue` ("Log *n* sittings") — each
judgeable from `workout_set`, `workout_set_xp` and `workout_log` alone; the
spec's hike example needs HealthKit and cardio XP, neither of which exists
yet, so it is out of scope. A template with no eligible parameters for the
user's last 90 days of lifting history is skipped; if none is eligible, no
scroll issues. Generation is deterministic
(`SeededStream(seed: FNV1a64.hash(user), name: "clue:<workoutID>")`), so a
retried ingest reproduces the identical scroll and `UNIQUE (user_id, source,
source_ref)` makes a second write a no-op regardless.

Under decision 20 one scroll is open at a time, no new scroll drops while one
is live, and scrolls live in their own container outside the bag. Migration
`v29-scroll-rules` preserves every existing scroll, including previously
expired ones and accounts already holding more than one. Those accounts finish
their saved scrolls before another can issue. The bag's intended 28-slot
capacity is not currently enforced by server grants, drops or purchases.

Every active scroll is judged against every later scored workout's trace, in
the same transaction as that workout's own award, after `session_drop` is
written. Workouts predating issuance and the workout that issued the scroll
cannot complete it. There is no upper time bound. Completion pays **2**
(**Assumption**) fragments of a
set chosen by the scroll's own stream, credited into `session_drop` for the
completing workout — the same bundle the user already opens from that
workout row, the spec's casket — summing into any fragment of the same set
that workout also rolled from the ordinary session table.

`GET /quests` (read key) returns `active` and `completed`, each
`{id, template, conditionText, skill?, skills?, target, progress, issuedAt,
completedAt?, completedWorkoutID?, reward}`. Active progress is computed from
the best session in `[issuedAt, now]`, or the session count for
`sessions_since_issue`; the issuing workout is excluded. Completed progress
stays at the earned target. `completed` is bounded at **50** entries, newest
first; `active` retains every incomplete legacy scroll. Nothing here pushes: a completed scroll
reaching the phone as a level-up-style notification needs a new version of
the versioned, immutable workout outcome content, not a change here.

```sh
curl -H "Authorization: $READ_API_KEY" http://127.0.0.1:8080/quests
```

### Reconciliation

An edit or a delete made to a workout after Ironroad has already scored it may
never re-fire the webhook, and a webhook delivery that never arrives at all is
the same blind spot from the other side. `WorkoutReconciliationService` runs a
pass immediately at startup and then every `IRONROAD_RECONCILE_INTERVAL_SECONDS`,
paging Hevy's `/v1/workouts/events` since its last cursor and comparing each
event against what the server already knows. It **detects drift; it never
corrects it** — no row in `xp_award`, `xp_event` or `workout_log` is written or
read any differently because this service exists, and the append-only figure
already on the books keeps standing. What to do about a genuine edit is a
product decision the spec leaves open; this service turns "we cannot know if
it matters" into a list an operator can read. A Hevy error, or an events page
that cannot be read in full, ends that pass without moving the cursor and is
logged rather than raised, so a Hevy outage never stops the server.

```sh
curl -H "Authorization: $READ_API_KEY" http://127.0.0.1:8080/reconciliation
```

`GET /reconciliation` takes `OPERATOR_API_KEY` or, for now, the read key. It
answers 503 when the server was composed without the store, otherwise
`lastPassAt`, `since`
and up to `ReconciliationConstants.maximumRevisionsListed` (200) revisions,
newest first: each carries the `workoutID`, its `kind` (`edited`, `deleted` or
`unscored`), Hevy's own timestamp, the moment Ironroad originally scored it
where one exists, and — joined in from the existing tables, never recomputed —
the workout's `title` and `standingXP`, the sum of its `earned` `xp_event`
rows, both `null`/`0` for `unscored`.

### Monitoring

`GET /health/report` (`OPERATOR_API_KEY` or, for now, the read key) judges eleven signals against named thresholds
(`Sources/IronroadServer/Monitoring.swift`'s `MonitoringThresholds`), a silent
Hevy feed first among them. It answers `200` for `ok` and `warn`, `503` for `critical`,
and is never cached (`Cache-Control: no-store`); a store error itself makes
the report `critical`, with the error's kind in every signal's `note`, never
a crash and never a bare `500`. The bare `/health` above is unchanged and
stays Fly's own liveness check.

The report starts with an empty write, so it is `critical` too while something
else holds the database locked. It does not see a disk that has stopped saving
(runbook §9). Nobody outside needs a key to learn that something is wrong. With `HEALTH_HEARTBEAT_URL` set, `HealthHeartbeatService` builds the same
report every five minutes and, unless it is `critical`, calls that address once.
The service behind it emails when the calls stop. The production runbook's §9
says how to set it up and what each signal means.

```sh
curl -H "Authorization: $READ_API_KEY" http://127.0.0.1:8080/health/report
```

The body is `{status, checkedAt, signals: [{id, status, value?, unit,
warnAt?, criticalAt?, note?}]}`; `status` is the worst of `signals`' own
statuses. The eleven signals: `webhookSilence` (days since a
workout last came in and was processed; ten quiet days stop at `warn` while
reconciliation shows that Hevy is answering and nothing was missed),
`failedIngests`, `staleInFlight`, `overdueEnergy` (a pending Energy XP outcome
stuck past its deadline), `energySnapshotStale` and `energyProvisionalScores`
(evidence missing behind recent Energy scores), `reconciliationStale` (hours
since `WorkoutReconciliationService`'s last pass, judged against multiples of
its own configured interval — `null`/`ok` when the service is not configured),
`unscoredWorkouts` (workouts `GET /reconciliation` lists as `unscored`, each
counted once, leaving out those from before the Hevy connection and saying how
many), `deadLetterPushes` (notifications that failed for good; those lost to one
refused registration of a device count once, every other failure singly),
`filesystemUse` and `archiveCount` (the runbook's own Capacity thresholds,
70%/85%). `deadLetterPushes` and the two disk signals
are deployment-wide, not scoped to one account — the outbox and the volume
both are, by their nature. Thresholds are code-configured
(`ServerSettings.monitoringThresholds`), not an environment variable — see
HANDOVER.

### Operator's summary

`GET /operator/summary` (`OPERATOR_API_KEY` only) answers the release checks in
section 5 of the [production runbook](docs/operations/production-runbook.md) in
one call. It is about `owner`, changes nothing and is never cached. It answers
`503 operator_unavailable` while no key is set.

```sh
curl -H "Authorization: $OPERATOR_API_KEY" http://127.0.0.1:8080/operator/summary
```

The body is `{skillCount, totalLevel, latestWorkout?: {id, totalXP}, equipment:
[{id, isEquipped}], energyFeeds: {workoutDebits, xpChallenges}, sync,
writeStoresReady}`. `sync` is everything `GET /sync` says, with the dates
written out. `writeStoresReady` says whether every store a write needs was wired
when the server started.

### Energy and sleep recovery

Energy is one app-derived `0...100` resource. A golden boot represents the
balance; a moon identifies sleep restoration. Sleep is not a skill, never earns
XP or a streak. Energy never blocks a workout, but the complete balance just
before workout start now finalises that workout's existing base XP:

- exactly `100`: **Fresh legs**, `1.10x`;
- `30...99`: **Normal Energy**, `1.00x`;
- `10...29`: **Low Energy**, `0.75x`;
- `0...9`: **Exhausted**, `0.25x`.

The cost is applied after this snapshot, so only the first workout on fully
restored legs gets the bonus unless Energy reaches 100 again.

Formula version 1 starts a local profile at 100 and uses:

- workout cost `clamp(8, 35, 8 + round(durationMinutes / 5))`, with halves
  rounded away from zero and a cost of 15 for missing or invalid duration;
- one passive-rest point for each complete three-hour interval;
- up to 24 sleep-duration points at eight hours, plus up to four continuity
  points when trustworthy awake intervals are present.

For example, a 60-minute workout costs 20 Energy. A night with 7h42 asleep and
18 minutes awake requests 27 points. The event ledger clamps every applied
change to `0...100`, so a request for +27 at 88 is displayed as +12 and ends at
100. Passive recovery remains active whether or not sleep recovery is enabled.

The server writes a versioned debit intent in the same transaction as a newly
scored workout. The authenticated insertion-ordered feed is:

```sh
curl -H "Authorization: $READ_API_KEY" \
  "http://127.0.0.1:8080/energy/workout-debits?after=0&limit=50"
```

`after` defaults to 0 and must be non-negative; `limit` defaults to 50 and must
be 1...100. The response includes `debits`, `nextCursor` and `hasMore`. Legacy
workouts are not backfilled. The iPhone owns the combined ledger because it
merges server-authored debits with local passive and sleep restoration. Apple
Watch receives only a validated, revisioned snapshot containing the balance,
state and at most 20 privacy-bounded history rows.

New workout XP stays out of progression totals until the iPhone has durably
drained the debit feed and submitted its derived pre-workout balance to
`PUT /energy/workouts/{id}/xp-finalisation` with `APP_WRITE_API_KEY`. The server
chooses the tier and stores one immutable terminal outcome. Missing or stale
evidence stays pending for the configured grace period, then becomes neutral
`1.00x`; it is never interpreted as zero or exhausted Energy.

Apple Health sleep recovery is optional and enabled explicitly in Settings.
For this the iPhone or iPad requests read access only to `sleepAnalysis`; it
requests no Health writes. The Watch reads finished workouts and cycling power, to send the
outings recorded on it, and never sleep or heart rate. Raw sleep intervals, stages,
source identifiers, sample UUIDs and the anchored-query cursor remain on that
device and are never sent to the server or Watch. When sleep recovery is
enabled, missing, denied, revoked, stale or late sleep data is never read as
tiredness: the workout waits for evidence and ultimately receives neutral
`1.00x`. When no real night has ended for about 36 hours, a standard one counts
for each missing morning, and a waiting workout is then scored with it counted.
When the user explicitly leaves sleep recovery off, the workout and
passive-rest ledger is complete on its own. Passive recovery always continues.
Disabling the connection removes the local sample index and query anchor while
retaining already-derived Energy history.

### Derived awards

`POST /awards/derived` with `APP_WRITE_API_KEY` lets the phone submit XP it
computed on-device from Health data, for the four HealthKit-fed skills only —
endurance, conditioning, flexibility, prayer. No raw Health sample ever
reaches the server, only the finished XP figure:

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

`source` must be one of `healthkit.workout.endurance`,
`healthkit.workout.conditioning`, `healthkit.mindful-minutes` or
`healthkit.flexibility`, each feeding exactly the one skill its name implies;
a lifting skill is accepted only from the four cardio sources under the
modality map (decision 17); lifting XP from lifting is server-side only.
`awardID` must match `\Aderived-<uuid>\z` (anchored to the whole string, not
merely `^…$`, so a trailing newline cannot slip a second id past validation
and mint the same session twice) so it can never collide with a Hevy workout
id, and the route is idempotent on it: a retried identical request answers
`200` again with `"duplicate": true`; the same id with a changed body, or the
same id already claimed by a different account, both answer
`409 derived_award_conflict` — never a retryable `503`. `xp` must be finite
and zero or greater, up to `100,000` per award; `occurredAt` may be
arbitrarily old (HealthKit catch-up after weeks away is the normal case) but
no more than five minutes in the future.

A mindful award may also say which sitting it is for, so that a player's
devices are paid for it once between them: `startedAt`, `creditedMinutes` (the
minutes of it that earned) and `localDay` (`"2026-09-05"`, the device's own day
at the end of the sitting), all three or none. The server then pays only for
minutes no other award covers, and runs the day's curve once for the player,
never above the `xp` asked. The receipt's `xp` is what was paid. A sitting
already paid for, or one past the day's limit, answers `200` with
`"duplicate": true` and `0`, and is not stored. The same id for the same
sitting keeps its first figure and answers with that. A request without the
three is treated as above.

A derived award is recorded exactly like a scored Hevy workout — an XP award
marker, a workout-history row titled from the source, and one earned XP
event — so it already moves `/skills` totals, appears in the Adventure Log
and resets Atrophy's grace, with no separate code path. It carries no set
trace, so it does not move Move Points, and it writes no Energy debit or
outcome, so no push follows it.

**Cardio from Apple Health (`pr-cardio`).** The phone is the first client of
this route. `HealthKitWorkoutClient` reads workouts recorded in Health
through an anchored query from the moment the connection is enabled (a
fortnight back, mirroring decision 7's window — assumption A5), and for each
one fetches its heart-rate samples with a predicate bounded strictly by that
workout's start and end. The bands' denominator (`pr-cardio-maximum-heart-rate`)
is the highest rate *held* for thirty seconds inside any workout recorded in
the trailing year, read the same bounded way and never a single spike from
anywhere in Health (the first live award read a band low for exactly that
reason); the age formula is the fallback, and a figure set by hand under
Settings › Every workout counts takes precedence. Since
`pr-cardio-heart-rate-reserve` (scoring version 4, decision 38) the bands are
measured on heart-rate reserve, the scale Fitness uses for its zones, from a
resting heart rate read as the fortnight median of the Watch's daily figure (a
hand-set figure first, an assumed 60 when Health has none). The page shows both
figures in use with their sources, and the last award's minutes, points, median
on the scale used and minutes per band, so a session can be checked against
what Fitness showed. Awards already
recorded stand: there is no correction route for a derived award yet.
`CardioWorkoutScoring` in
`IronroadCore` turns the samples into time-in-band (each reading stands for
the time until the next, capped at two minutes so a hole in the record is
never paid), scores effort points from the version's band table at its rate
(MyZone's 1-2-3-4-4 on percent of maximum under v1 to v3; 2-3-4-5-6 on
heart-rate reserve under v4, decision 38; 50 a point flat under v2 and v3,
decision 28; 35 a point under v4 with the level multiplier applied by the
server at the skill's own level, decision 39), splits endurance from
conditioning on the duration-weighted median (walks and hikes are always
endurance), and only when a workout has no heart-rate reading at all falls
back to kilocalories against the server's seven-day body mass (decision 16:
a fallback, never a second method, and such a session lands in endurance).
The award id is `derived-<the workout's own Health UUID>`, so a re-read or a
retry is a `duplicate`, never a second session; `occurredAt` is the
workout's end. `CardioAwardStore` keeps one protected document per server
scope with the exact request bytes in an outbox, submits them with the
app-write key, and treats a `409` as history winning. Raw samples are held
in memory only while a workout is scored. Strength workouts recorded on the
Watch are deliberately not scored here — Hevy already scores that session —
and yoga, mobility and cool-downs wait for `pr-flex-prayer`. The modality
map that also feeds muscle groups is `pr-cardio-attribution`, not yet
built.

### Completed workout outcomes and notifications

Completed Hevy workouts now produce a server-authoritative outcome only after
Recovery Energy becomes terminal. That transaction freezes effective XP,
level transitions, versioned presentation copy, the unseen receipt and—when
push is enabled—one durable delivery intent per active iPhone/Watch
registration. Pending Energy is deliberately invisible: it creates no public
outcome, badge, banner, receipt or push.

`GET /outcomes?state=unseen&limit=20` and `GET /outcomes/{eventID}` use
`READ_API_KEY`. `POST /outcomes/{eventID}/seen`, `GET`/`PUT`/`DELETE`
`/devices/{installationID}/push` and `PUT /devices/{installationID}/timezone`
use only `NOTIFICATION_WRITE_API_KEY`.
`GET /notification-preferences` uses the read key; its revision-checked `PUT`
uses the iPhone's app-write key or a Watch's own. Six independent preferences keep content
replaceable without moving authority into either client.

APNs delivery is an independent durable outbox. Network/provider failure never
rolls back a workout, XP, Energy, history or its readable outcome. The iPhone
suppresses a foreground system banner and queues one in-app stone banner; the
Adventure Log inbox and badges remain the recovery path. Tapping a system
notification fetches the exact event, renders the RuneScape-style summary and
level-up sequence, then writes one monotonic seen receipt. Watch owns its own
permission, token, topic and compact reveal. Neither client presents Phase 1
loot, and neither starts or tracks an active workout.

It is live on the server and in the TestFlight builds. Follow
[`docs/operations/push-notifications.md`](docs/operations/push-notifications.md)
for App ID provisioning, secret-safe setup, simulator fixtures, redacted
inspection, rollback and the remaining operator-only gates.

### Deploying to Fly

`fly.toml` runs one always-on machine in London with one persistent volume. It
gives graceful shutdown the platform's maximum drain window. A lifecycle-managed
worker retries failed post-acknowledgement jobs every five minutes without
restarting the machine; it atomically claims only `failed` rows and can never
steal active work. If a machine is forced down, startup recovery separately
reclaims failed and in-flight SQLite rows before the next process opens its HTTP
listener. Create the volume once, stage all required values through stdin, and
deploy only in an authorised window:

```sh
fly volumes create ironroad_data --size 1 --region lhr
# Build a mode-600 secrets file using the non-echoing procedure in the
# notification runbook. Never put secret values in command arguments.
fly secrets import --app ironroad --stage < '<mode-600-secrets-file>'
fly deploy
```

The current production deployment is `https://ironroad.fly.dev`: app
`ironroad` in `lhr`, configured for one always-on `shared-cpu-1x` 256 MB
machine, and an encrypted 1 GB `ironroad_data` volume mounted at `/data`. Its
health check is passing, unauthenticated skill reads return 401, the authenticated per-skill
ledger is live, and posting a real Hevy workout to the production webhook moved
`totalLevel` from 15 to 96.

The Energy, workout-result and notification routes are live there too. What each
release changed is in `docs/operations/`.

Before any authorised deployment, follow
`docs/operations/production-runbook.md`. It covers snapshot-backed migration
rehearsal, deployment order, authentication/data checks, rollback and restore.
The privacy manifests, everything the apps and server hold about a person, and
what the owner still has to do are in
`docs/product/2026-12-22-privacy-audit.md`. The draft policy is
`docs/product/2026-12-22-privacy-policy.md`.

Do not scale the app horizontally or allow it to scale to zero while SQLite is
the canonical store: a single database file has one writer, and a cold start
would consume Hevy's five-second webhook acknowledgement budget. Register the
deployed `https://ironroad.fly.dev/webhooks/hevy` URL and the exact
`HEVY_WEBHOOK_SECRET` from the ignored local `.env` manually in Hevy's developer
settings. The app never pulls workouts: Hevy calls this server webhook, the
server fetches the workout details, and the app reads the scored result from
`/skills`, `/skills/{skill}/ledger`, `/workouts` and—after Energy
terminalisation—the authenticated `/outcomes` path.

## Layout

| Target | Runs on | Holds |
|---|---|---|
| `HevyKit` | Server only | Hevy API models and client. Server-side because the server holds the API key, so it never reaches the device. |
| `IronroadCore` | Server and app | Shared maths plus skill, workout-history, skill-ledger and Recovery Energy contracts, deterministic ledger replay and sleep reconciliation. |
| `IronroadServer` | Server only | Hummingbird receiver, scoring processor, persistence protocols, authenticated skills, ledger, workout and Energy-debit read routes, and configuration. |
| `IronroadPersistence` | Server only | GRDB-backed SQLite ingest, rolling-best, exercise-template, append-only XP, immutable workout-history, per-skill ledger and atomic workout-Energy debit stores. |
| `ironroad-server` | Server only | The deployable executable. Deliberately thin — it reads the environment and starts the receiver. |
| `IronroadQA` | QA rig, dev machine only | The clock offset, the fixture stash, the `/dev` routes and the CLI's grammar — a library so it is unit-tested and so the server and the CLI share one set of request and response types. Never a dependency of `ironroad-server` or `IronroadServer`. |
| `ironroad-qa-server` | QA rig, dev machine only | The second server executable. Composed from the same `SQLiteStoreSet`/`ServerComposition` wiring as `ironroad-server`, with the QA overrides layered on top. |
| `ironroad-qa` | QA rig, dev machine only | The command-line tool: `capture`, `send`, `clock`, `reset`, `push`. |

## Settled

These were argued through. They are not open for relitigation.

- **XP is a projection of the raw workout stream.** Every workout carries the
  scoring version that scored it; a correction in Hevy replays the projection
  under the stamped versions, so a constant tuned today touches only later
  sessions. Levels may roll back after a correction, with a notification
  naming the cause. Nothing is ever taken from training that actually happened.
- **The earn rate is a five-year max.** Base 250, `P` to ten, cardio 50 a
  point flat, prayer 136 a minute with `P` and a steep decay (decisions 27 to
  30).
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
- **The speech rule.** No screen names a training action: no exercise, load,
  rep count, frequency or session. The world may state requirements about
  itself; the user draws the inference.
- **Energy is recovery, not progression.** Workouts spend the golden-boot
  balance; elapsed rest and optional sleep restore it. The moon is a restoration
  source, never a skill, XP source or second balance.

## Architecture decisions taken here

**Swift end to end, one artifact, hosted on Fly.io.** The dominant maintenance
risk is that XP is a projection replayed on the server and read on two
devices: two implementations of the level curve or the decay maths would
disagree the moment one changed. One language removes that risk — the shared
maths lives in `IronroadCore`, compiled into both the server and the app.

Cloudflare Workers was considered and rejected: it runs JavaScript, TypeScript,
Python and Rust, and Swift cannot run there (SwiftWasm exists, but Hummingbird
and Vapor need real sockets and full Foundation). Keeping Workers would have
meant either a second deploy artifact or a second implementation of the maths.

**Hummingbird 2 over Vapor** — smaller surface for what is fundamentally one
webhook endpoint.

## Open

Deliberately undecided. Flag them; do not pick one and move on.

Closed on 2026-09-06 by `docs/product/2026-09-06-grill-session-decisions.md`:
multiplier stacking (multiplicative, uncapped, weekends 1.5× and never above
2×), lamp stacking (never merge), endurance-versus-conditioning (unchanged),
onboarding (level 1, one backfilled session, a prologue; total level leads
Home and the widget, fitness level a headline on the character and fight
screens). The aerobic-efficiency card was removed from scope on 2026-09-28
(see `ironroad-app-spec.md#headline-numbers`). Still open: the
flexibility rate; the endurance level at which Flee unlocks; the exact
weekend figure under 2×; re-basing the drop cap; re-pricing tiered terrain
against the 10× Move Point span.

## Decided while building

**SQLite on a Fly volume is the MVP canonical store.** It supplies durable
webhook idempotency and the rolling e1RM state needed during ingest. Store
protocols remain in `IronroadServer` and GRDB stays isolated in
`IronroadPersistence`, keeping a later CloudKit move contained.

**Bodyweight loads use dated body mass.** Plain bodyweight movements use the
resolved historical mass, weighted variants add logged weight, and assisted
variants subtract assistance. Scoring v2 also applies the square root of
e1RM/body mass to lifting XP. The stamped formula and historical inputs drive
replay; non-positive loads, missing adaptation and unfamiliar exercise types
are reported rather than guessed.
The live Hevy strings are `bodyweight_weighted` and `bodyweight_assisted`;
the reversed spellings are deliberately not accepted.

**Unrecognised set types remain visible but score nothing.** They are excluded
from both XP and the rolling e1RM denominator rather than silently defaulting
to a normal working set.

**A fifteenth skill: forearms.** Hevy exposes twenty muscle groups. Four
(`lats`, `upper_back`, `traps`, `lower_back`)
collapse into `back`. Of the six with no home, `forearms` became a skill in its
own right; `abductors`, `adductors`, `neck`, `full_body` and `other` score
nothing rather than being folded somewhere on a hunch. `cardio` is deliberately
unmapped too — endurance and conditioning are HealthKit's alone, and a
cardio-tagged lift must not create lifting-sourced cardio XP. The converse is
now true by decision 17: a recorded cardio workout feeds the muscle groups its
modality names, and that XP arrives as a derived award.

Two consequences are now recorded in the canonical spec and pinned in tests:

- **Maximum total level is 1,485.** Asserted in `SkillTests` so it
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
  remain unscored. The live account also contains 13 custom templates. Up to
  scoring version 7 they are surfaced and skipped. Versions 8 and 9 score the
  seven that train a muscle, while the six stretches and
  warm-ups still score nothing. A custom with no row in the attribution table
  scores at most its weighted sets; `docs/operations/content.md` has the exact
  rule.
- `muscle_group` / `other_muscles` on write, `primary_muscle_group` /
  `secondary_muscle_groups` on read.
- Almost nothing is marked required, so every model field is optional. A
  workout that fails to decode is silently lost training history, which is the
  one failure this app must not have.
- Webhooks are registered manually at `hevy.com/settings?developer`; the public
  API exposes no webhook-management endpoints. A completion delivery contains
  `{"workoutId":"…"}` at top level.
