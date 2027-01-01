# QA rig operations

The QA rig is a second server, `ironroad-qa-server`, and a command-line tool,
`ironroad-qa`, that together let the owner place Ironroad in any real
progression state in minutes and watch one workout travel the whole
pipeline — without a cheat route, a second app target, or touching
production. Full design: `docs/superpowers/plans/2026-09-02-qa-rig-design.md`.
Implementation plan: `docs/superpowers/plans/2026-09-03-qa-rig.md`.

## What it overrides

`ironroad-qa-server` is composed from the same libraries as
`ironroad-server` — the same store graph (`SQLiteStoreSet`) and the same
router, ingest service and background services (`ServerComposition`) — so
the two entrypoints cannot drift apart. It overrides exactly three things:

1. **The clock.** `QAClock` replaces the wall clock with a persisted,
   monotone offset. Every store, service and route that already reads time
   through an injected `now:` closure reads this one instead, so there is no
   separate "QA time" code path — the rig is one server on a shifted clock,
   not a special-cased one.
2. **The two Hevy calls.** A fixture stash on disk (`FixtureStash`) stands in
   for `HevyClient`'s workout-fetch and exercise-template-refresh closures.
   The QA server holds no Hevy API key at all — `HEVY_API_KEY` is
   overwritten with a placeholder before configuration validation runs, and
   nothing in `game/sources/IronroadQA` or `game/sources/ironroad-qa-server`
   constructs a `HevyClient` or names `api.hevyapp.com`
   (`grep -rnE "HevyClient\(|api\.hevyapp\.com" game/sources/IronroadQA game/sources/ironroad-qa-server`
   is checked to stay empty).
3. **Twelve authenticated `/dev/*` routes** (`QADevRoutes`), mounted on top of
   the same router production builds, driving the clock and the fixture
   stash. `ProductionRouterDevRoutesTests` pins that these routes do not
   exist in the production binary at all, because `ironroad-server` never
   links the target that defines them.

`ironroad-qa` is the CLI that drives it: `capture` pulls real workouts and
the exercise-template library from the owner's own Hevy account onto disk;
`send` replays a captured fixture through the real webhook and can advance
the clock between replays; `clock` reads or moves the QA instant directly;
`reset` returns the rig to a freshly-installed state; `push` delivers a
hand-written notification payload into the Simulator.

## Prerequisites

- **Xcode**, for the iOS/watchOS Simulator and `xcrun` (`SimulatorTool`
  looks for it at `/usr/bin/xcrun`; `reset` and `push` both report a clear
  skip or failure when it is absent, rather than needing it to build or run
  the rig's own tests).
- **`openssl` and `security` on `PATH`** — both ship with macOS — for
  `tools/scripts/make-qa-certificate.sh`, which generates the self-signed
  `localhost` certificate the QA server terminates TLS with. The script
  deliberately does not use mkcert, and nothing in the rig has a Homebrew
  dependency.

## Walkthrough

This is the same sequence as Task 27 of the implementation plan, run once by
the owner after Tasks 1–26 land. Every command below is exactly what the CLI
accepts today (`swift run ironroad-qa help` prints the full grammar); output
shown for the server and CLI steps is what those commands actually printed
when checked while writing this document. The app-Simulator steps (6, 7, 10,
11) cannot be checked from a terminal and are described as designed rather
than as observed.

**1. Build everything and confirm the baseline held**

```sh
./tools/scripts/test.sh
swift build --package-path game --product ironroad-server
swift build --package-path game --product ironroad-qa-server
swift build --package-path game --product ironroad-qa
```

All four must pass. The whole-package test count is not repeated here
because every task that adds a test moves it — a pass is what this step
proves, not a specific number.

Among those gates is the vocabulary scan — `DisplayCopyPolicy` (the
app-wide speech rule) and `DisplayCopyRegistry` (the registry proving
every string table is enumerated and clean) — which can be run on its own:
`./tools/scripts/test.sh --filter "DisplayCopyPolicyTests|DisplayCopyRegistryTests"`.
The registry only checks what registers with it: a shipped display string
table must call `DisplayCopyRegistry.register(context:strings:)` and be
added to `DisplayCopyRegistryTests`'s required-contexts list, or it ships
unchecked — nothing currently forces that to happen.

**2. Generate the certificate**

```sh
./tools/scripts/make-qa-certificate.sh
```

Writes `tools/qa/certs/localhost.crt` (mode 644) and `tools/qa/certs/localhost.key`
(mode 600), printing both paths and a reminder to re-trust the certificate
on any Simulator that already trusted a previous one. `tools/qa/certs/` is
gitignored; `git status --porcelain` shows nothing under it afterwards.

**3. Boot the simulators and trust the certificate**

```sh
xcrun simctl list pairs
```

Run this first: the phone this walkthrough uses is whichever one the Apple
Watch is actually paired with, because step 11 is meaningless without a
pair. `list pairs` prints that phone alongside its paired watch and both
UDIDs. Substitute the paired phone's UDID for `<phone-udid>` throughout,
including in step 6's `xcodebuild` destination.

```sh
xcrun simctl boot <phone-udid>
xcrun simctl keychain <phone-udid> add-root-cert tools/qa/certs/localhost.crt
```

Keep exactly one device booted while running `reset` or `push`: `simctl`'s
`booted` alias is ambiguous once a phone and a watch are both up. Boot the
watch only for step 11, then shut it down again before touching `reset` or
`push`:

```sh
xcrun simctl boot <watch-udid>
xcrun simctl keychain <watch-udid> add-root-cert tools/qa/certs/localhost.crt
```

```sh
xcrun simctl shutdown <watch-udid>
```

**4. Create the QA credentials**

```sh
BODY_MASS_KG=<your body mass in kg> swift run ironroad-qa reset
cat tools/qa/data/qa.env
```

`reset` prints `Wrote tools/qa/data/qa.env. Its READ_API_KEY and APP_WRITE_API_KEY
are what you type into the app's Settings; its NOTIFICATION_WRITE_API_KEY is
the credential the QA server requires to boot at all.`, then a line about the
Simulator's Energy documents (see "Reset" below), and exits `0`. The file it
writes holds exactly six keys: `APP_WRITE_API_KEY`, `BODY_MASS_KG`,
`CONTENT_PUBLISH_API_KEY`, `HEVY_WEBHOOK_SECRET`,
`NOTIFICATION_WRITE_API_KEY`, `READ_API_KEY`.

That is everything the server needs to start; there is no credential to
provision by hand. `NOTIFICATION_WRITE_API_KEY` is required unconditionally
by production's own `ServerConfiguration.fromEnvironment`, reached by
delegation, so a `qa.env` without it produces a server that refuses to boot.

`reset` generates it but never *rotates* it, which are different things:
`reset` writes `qa.env` only when none exists. In one that does, it only adds
a missing `CONTENT_PUBLISH_API_KEY`. So it never overwrites a credential the
app or Watch already holds. And if
you would rather own this credential yourself, export
`NOTIFICATION_WRITE_API_KEY` as a real environment variable: `qa.env` is
merged *beneath* the real environment, so your value wins over the generated
one.

**5. Start the QA server** (second terminal)

```sh
swift run ironroad-qa-server
```

Logs a structured line ending `[ironroad_qa_server] Listening`, carrying
`url=https://localhost:8443`, the current `qaInstant`, `offsetSeconds=0.0`
and the resolved `dataDirectory`.

```sh
curl --cacert tools/qa/certs/localhost.crt https://localhost:8443/health -o /dev/null -w '%{http_code}\n'
swift run ironroad-qa clock
```

Expected: `200`; `QA instant: <now>  (offset +0s; wall clock <now>)`.

**6. Install the app in the simulator**

```sh
xcodebuild -project app/Ironroad.xcodeproj -scheme Ironroad -configuration Debug \
    -destination 'platform=iOS Simulator,id=<phone-udid>' \
    -derivedDataPath .build/DerivedData-qa build
xcrun simctl install booted .build/DerivedData-qa/Build/Products/Debug-iphonesimulator/Ironroad.app
xcrun simctl launch booted uk.co.ollie.ironroad
```

Do not regenerate the project first — the checked-in project is used as it
is. If you must (a new file), use `tools/scripts/regenerate-project.sh`, which keeps
the result byte-identical whatever the checkout's folder is called.

**7. Point the app at the QA server**

In the app: Settings → Server `https://localhost:8443` → Access key =
`READ_API_KEY` from `qa.env` → App write key = `APP_WRITE_API_KEY` → Save.
The Home screen should show total level 15 (all fifteen skills at level 1 —
`GET /skills` on a freshly reset rig confirms this from the server side).

**Whether the phone is actually talking to the server** is shown on the Home
screen itself: the badge reads `LIVE` when the figures came from the server
and `CACHED` when they did not. `CACHED` beside a plausible-looking total
level 15 is the trap — 15 is also what a phone that has never reached the
server shows, so the number alone tells you nothing.

The app names the two failures differently, and the distinction is the whole
diagnosis:

- **"Couldn't reach the server."** — the connection never completed. The
  usual cause is the certificate not being trusted on this device. Trust is
  *not* lost by shutting the Simulator down and booting it again (measured on
  2026-09-04); it is lost by regenerating the certificate, which
  `make-qa-certificate.sh` warns about on the way out. So repeat step 3 if the
  certificate has been regenerated since it was last trusted, and look
  elsewhere if it has not.
- **"The server rejected the access key. Check it in Settings."** — the
  connection succeeded and the credential is wrong. Re-copy `READ_API_KEY`
  from `qa.env`; a `reset` that wrote a fresh `qa.env` invalidates whatever the
  phone is holding.

Also check the server is still up (`curl --cacert tools/qa/certs/localhost.crt
https://localhost:8443/health`), which is quicker than re-examining the phone.

**8. Capture the first fixture from the owner's real Hevy history**

```sh
read -rs HEVY_API_KEY && export HEVY_API_KEY
swift run ironroad-qa capture templates
swift run ironroad-qa capture <hevy-workout-id> --as full-body-a
unset HEVY_API_KEY
./tools/scripts/test.sh --filter CommittedFixturesTests
git add tools/qa/fixtures
git commit -m "Capture the first QA fixtures"
```

The key is read from the environment by `capture` alone — nowhere else in
this rig reads, logs or writes it — and travels no further than the
`HevyClient` it authenticates. `capture` refuses before ever calling Hevy if
`<name>` is not a bare identifier (`^[A-Za-z0-9._-]+$`) or already exists
without `--force`; it refuses after the fetch, before writing, if the
returned workout's id does not match what was requested or its duration
cannot be replayed. `CommittedFixturesTests` decodes every fixture on every
future `swift test`, so a fixture that stops decoding fails the build rather
than the next QA session.

**9. Replay months of training**

```sh
swift run ironroad-qa send full-body-a --repeat 60 --every 2d
```

Prints `Total level before: N`, one `[i/60] full-body-a → <uuid> completed at
<ISO>` line per replay with a clock advance between each, `Total level
after: M`, and a note that the last replay is still pending its Energy
outcome. Then:

```sh
swift run ironroad-qa clock advance 1d
swift run ironroad-qa clock
```

finalises that last outcome as neutral, and the QA instant is now well ahead
of the Mac's own calendar.

**10. See it in the app**

Pull to refresh on the Home screen. The total level should match the CLI's
`after` figure; the Adventure Log should list every replayed session with
dates ahead of today's — that is the offset clock, not a bug — and the
newest session's outcome should read as neutral (`1.00×`), because the phone
treated it as future-dated and made no claim of its own. That is the
neutral-fallback path the speedrun rides on purpose (see "The phone's clock
is not offset" below).

**11. Apple Watch**

Launch the Watch app on the paired simulator; the skill grid should show the
same levels once the read-only profile arrives over WatchConnectivity. If it
does not arrive, relaunch the Watch app — a known property of the
simulator's `WCSession`, not of the rig.

**12. Push a notification**

```sh
swift run ironroad-qa push tools/qa/push/workout-scored-example.apns
```

With a device booted and Ironroad installed, the "Workout scored" banner
should appear and tapping it should open the app. Without either, `simctl`
reports the failure on stderr and the command exits `70` — a real,
observed result of running this on a machine with no simulator booted, not
a fault in the command.

**13. Reset and confirm the phone recovers**

Stop the server — Ctrl-C in its terminal, or `tools/scripts/qa-teardown.sh
--keep-docker` from anywhere, which finds it by its pidfile. `reset` refuses
while it is still running, which is the gate working rather than a problem.
Then:

```sh
swift run ironroad-qa reset
swift run ironroad-qa-server
```

`reset` removes `qa.sqlite`, its `-wal`/`-shm` siblings, `clock.json`,
`stash/`, `webhook-archive/` and `server.pid`; leaves `qa.env` (and therefore
`NOTIFICATION_WRITE_API_KEY`) untouched; reports the Simulator Energy
documents it found (or did not); and exits `0`. The server then starts at
offset `+0s`. Pull to refresh in the app: total level 15, Energy back at 100
with a fresh activation.

**14. Leave the tree clean**

```sh
git status --porcelain
git diff --check
```

Nothing under `tools/qa/data/` or `tools/qa/certs/`; nothing else uncommitted;
`app/Ironroad.xcodeproj/project.pbxproj` unmodified.

**15. Stop what is still running**

```sh
tools/scripts/qa-teardown.sh
```

The QA server holds port 8443 until told otherwise, and a Linux container VM
started to reproduce CI keeps running too. This stops both and deletes
nothing — see "Stopping" below. Safe to run whether or not anything was
started.

## Environment variables

| Variable | Default | Read by | Purpose |
|---|---|---|---|
| `QA_DATA_DIR` | `tools/qa/data` | server, CLI | Root directory for the database, the clock's state file, the fixture stash, the webhook archive, `qa.env` and the server's pidfile. `reset` deletes named children of this directory only, never the directory itself. |
| `QA_TLS_CERTIFICATE` | `tools/qa/certs/localhost.crt` | server, CLI | Server: the certificate it terminates TLS with. CLI: the root its HTTPS client trusts — never `certificateVerification = .none`. |
| `QA_TLS_PRIVATE_KEY` | `tools/qa/certs/localhost.key` | server | The certificate's private key. |
| `QA_SERVER_URL` | `https://localhost:8443` | CLI | Where every CLI command that talks to the server points. |
| `QA_FIXTURES_DIR` | `tools/qa/fixtures` | CLI | Where `capture` writes, and `send` reads, fixture files. |
| `PORT` | `8443` | server, CLI (`reset`) | The port the QA server binds on `127.0.0.1`. Also read by `reset`'s own health probe (`Entrypoint.resetProbeSettings`) when `QA_SERVER_URL` is unset, to guess the address a running server would answer on. |
| `HOST` | fixed at `127.0.0.1` | server | Not configurable — `QAServerConfiguration` overwrites whatever is set. A QA server holding a parallel game ledger has no business answering on a LAN interface. |
| `DATABASE_PATH` | `<QA_DATA_DIR>/qa.sqlite` | server | Not configurable — overwritten unconditionally, exactly like `HOST`. Setting it is a silent no-op; the database always lives under `QA_DATA_DIR` instead. |
| `WEBHOOK_ARCHIVE_DIR` | `<QA_DATA_DIR>/webhook-archive` | server | Not configurable — overwritten unconditionally, exactly like `HOST`. Setting it is a silent no-op; the archive always lives under `QA_DATA_DIR` instead. |
| `QA_CERTIFICATE_DAYS` | `825` | `tools/scripts/make-qa-certificate.sh` | Not read by the server or CLI at all — only by the certificate-generation script, before either ever runs. Validity period in days for the self-signed certificate; values above Apple's 825-day limit on leaf-certificate validity are refused. |
| `HEVY_WEBHOOK_SECRET` | *required* | server, CLI | The same production credential. The CLI sends it as every `/dev` route's bearer `Authorization`, and to fire the real webhook. |
| `READ_API_KEY` | *required* | server, CLI | The same production credential. `send` reads it to authenticate `GET /skills`, for its before/after total-level report; the ingest-status poll authenticates with `HEVY_WEBHOOK_SECRET` instead. `clock` requires this credential too (it shares `makeServerClient` with `send`) but never actually sends it over the wire. |
| `APP_WRITE_API_KEY` | *required* | server, CLI (`weigh-in`) | Generated by `reset` for app writes and the QA manual body-mass command. |
| `NOTIFICATION_WRITE_API_KEY` | *required* | server | Required unconditionally by production's own configuration check, reached by delegation. Generated by `reset` into a fresh `qa.env`; a real environment variable of the same name overrides it. No command in `ironroad-qa` itself reads it. |
| `CONTENT_PUBLISH_API_KEY` | unset | server | Optional, as in production. Accepted only by `POST /content`, which `tools/content/content.py publish` calls. Generated by `reset`, which also adds it to a `qa.env` that has none. |
| `OPERATOR_API_KEY` | unset | server | Optional, as in production. Opens `GET /operator/summary`, `GET /health/report` and `GET /reconciliation`, and nothing else. Without it the summary answers `503 operator_unavailable`, and the read key still opens the other two. `reset` does not generate one: add it to `qa.env` by hand, at least 32 random characters and different from every other key, then restart the server. Later resets keep it. |
| `IRONROAD_SIGN_IN` | `off` | server | The same production setting: whose own keys work, one of `off`, `owner`, `friends` or `closed`. Leave it off unless signing in is itself being tested. Unlike production, `friends` may be on beside the shared keys, because the players here are made up and the tools use those keys. |
| `IRONROAD_SHARED_KEYS` | `true` | server | The same production switch: `true`, `1`, `false` or `0`. `false` turns off `READ_API_KEY`, `APP_WRITE_API_KEY` and `NOTIFICATION_WRITE_API_KEY`, which the CLI needs. Refused while sign-in is off. |
| `WATCH_KEYS_ENABLED` | `true` | server | The same production switch: whether a Watch may have a key of its own. `true`, `1`, `false` or `0`. |
| `IRONROAD_PUBLIC_URL` | unset | server | The same production setting: this server's address, exactly as the app has it. Needed once sign-in is on. |
| `BODY_MASS_KG` | *required* | server, CLI (`reset`) | The same production setting — not a credential at all. `reset` asks for it once, to seed a fresh `qa.env`, and refuses rather than guess one. |
| `HEVY_API_KEY` | *required by `capture` only* | CLI | The only place this rig reads it. The server always sees a fixed placeholder it can never use to reach Hevy. |
| `ALLOW_WEAK_WEBHOOK_SECRET` | unset | server | The same production override. `reset`'s generated secret already clears the strength check, so this is never needed in ordinary use. |
| `FAILED_INGEST_RETRY_INTERVAL_SECONDS` | `300` | server | The same production default and accepted range (30–86,400 seconds). |
| `IRONROAD_IMPORT_INTERVAL_SECONDS` | `0` | server | QA disables periodic source discovery by default; `0` or 30–86,400 seconds is valid. `/dev/sync` remains available for deterministic fixture recovery. Production defaults to `300`. |
| `ENERGY_XP_GRACE_PERIOD_SECONDS` | `86400` | server | The same production default and accepted range (60–604,800 seconds). |
| `WORKOUT_XP_FINALIZATION_POLICY` | `energyEvidence` | server | The production parser accepts exactly `energyEvidence` or `immediateNeutral`; the QA composition passes it to the same score store. Immediate mode commits new workout progression and outcomes without phone evidence or clock advancement. Existing rows retain their original policy/deadline. |
| `IRONROAD_REGION_TIERS` | `false` | server | The same production switch for the regions that beating a boss opens: `true`, `1`, `false` or `0`. The phone draws only the Lowlands so far, so with it on read the new region at `GET /journey` and walk it with `POST /journey/spend`. |
| `IRONROAD_COMEBACK_BONUS` | `false` | server | The same production switch for the comeback bonus: `true`, `1`, `false` or `0`. To see it pay, start the server with it on, `send` a fixture, `clock advance 8d`, then `send` another: the second earns double. Only sessions that end after the server first started with it on can be doubled. |
| `IRONROAD_WHETSTONE` | `false` | server | The same production switch for Whetstones: `true`, `1`, `false` or `0`. One is found about once in 13 million XP, so put one in the bag with the server's own `grant-item` command (item `whetstone`), as for the shakes below. |
| `IRONROAD_GEAR_WEAR` | `false` | server | The same production switch for gear wearing out and its repairs: `true`, `1` or `on`, and anything else is off. Set it to `true` to see a piece wear, break and be repaired. |
| `IRONROAD_ITEM_MIXING` | `false` | server | The same production switch for ingredient drops, mixing and drinking together: `true`, `1`, `false` or `0`. To try a shake without waiting for the drops, put the ingredients in the bag with the server's own `grant-item` command (production runbook, "Granting test items"), with `DATABASE_PATH` set to this rig's database. |
| `IRONROAD_SHOP_OPEN` | `false` | server | The same production switch for the shop: `true`, `1`, `false` or `0`. Off, `GET /shop` still shows the day's stock and every trade is refused. |
| `IRONROAD_TRAIN_PARTS` | `lift,run,watch,watchRun` | server | The same production switch for the parts of Train: names with commas between, or empty for none. Empty shows the app as it is without the TRAIN tab. |
| `IRONROAD_GEAR_ENGINE` | `true` | server | The same production switch for the lifting outfits: `true`, `1`, `false` or `0`. While it is on, new workouts and activities are scored under version 9, whatever `IRONROAD_SCORING_VERSION` says. |
| `IRONROAD_SCORING_VERSION` | `7` | server | The same production switch for the rules new workouts are scored under when `IRONROAD_GEAR_ENGINE` is `false`: `7` or `8`, and anything else refuses to boot. `8` adds the neglect bonus, scores exercises made in Hevy and limits how many repetitions one set counts as; version 9 has all three too. A workout already scored keeps the version stamped on it, so `reset` first to see a fixture scored again under the other one. |
| `HEVY_WEBHOOK_PATH` | `/webhooks/hevy` | server, CLI | The same production default; `send` fires the webhook at this path. |
| `PUSH_ENABLED` | `false` | server (accepted, unused) | Validated by delegation, and that delegation is not toothless: `ServerConfiguration.fromEnvironment` still demands `APNS_TEAM_ID`, `APNS_KEY_ID` and `APNS_PRIVATE_KEY_BASE64` whenever this is true, and refuses to boot without them — the QA server just has no reason to ever set it true, since it builds no push-delivery worker regardless of its value. |
| `LOG_LEVEL` | `info` | server | Read directly by the QA server's own entrypoint. |

`QAEnvironmentFile.knownVariableNames` — the set `qa.env`'s own parser
checks a malformed line's key against, purely to suggest a correction — is
narrower than the table above: `HEVY_WEBHOOK_SECRET`, `READ_API_KEY`,
`APP_WRITE_API_KEY`, `NOTIFICATION_WRITE_API_KEY`,
`CONTENT_PUBLISH_API_KEY`, `OPERATOR_API_KEY`, `BODY_MASS_KG`,
`QA_DATA_DIR`, `QA_TLS_CERTIFICATE`, `QA_TLS_PRIVATE_KEY`, `PORT` and
`ALLOW_WEAK_WEBHOOK_SECRET`. `HEVY_API_KEY` is deliberately absent from that
list: it is never meant to sit in a file at all, gitignored or not, and
`qa.env`'s own diagnostic should never look like it is inviting one.

### Workout-only XP verification

To exercise W1 locally, start the QA server with
`WORKOUT_XP_FINALIZATION_POLICY=immediateNeutral`, then send a captured workout
through the existing `send` command. Once ingest completes, `/skills` and
`/outcomes` expose the award and `/energy/xp-challenges` has no challenge for
that workout. Re-send the same workout ID and verify no additional award or
receipt. Return to `energyEvidence` when running the Energy-tier recipes below;
their default remains unchanged. Switching the variable affects new scores
only, and old evidence rows still use the timeout worker.

Migration v33 adds the persisted policy without rewriting history; v23–v32
remain reserved for the grill workstreams, and F1 starts at v34. This QA option
does not release the workout-only mini-app: reviewed S1/S2 and the remaining
first-slice release checks are still required.

### Workout discovery with a withheld webhook

The QA composition supplies `FixtureStash.workouts(page:pageSize:)` as its
source list. It creates no production Hevy client. Fixture pagination is by ID,
so discovery must compare end dates rather than relying on list order.

`IRONROAD_IMPORT_INTERVAL_SECONDS` defaults to `0` in QA, keeping fixture
staging deterministic. Set it explicitly to a production-valid positive value
to exercise the periodic service. `POST /dev/sync`, authenticated with the
existing webhook secret, remains available when the interval is zero; it awaits
one coalesced discovery pass and returns 200 or 503. The route is absent from
the production executable. The read key cannot invoke it.

To prove missed delivery, start a fresh disposable QA context with
`WORKOUT_XP_FINALIZATION_POLICY=immediateNeutral`, stage the exercise library
and a recent completed workout through the existing fixture routes, withhold
the webhook, then invoke `/dev/sync`. The first manual pass anchors connection
time when no import-enabled boot has already done so. A recent pre-connection
fixture must be within fourteen days; ongoing fixtures must end at or after
the connection. Allow the shared ingest runner to finish, then inspect `/sync`,
`/skills`, `/workouts` and `/outcomes`. One canonical award and outcome
must agree with Stats. Send the same webhook and run discovery again: the award,
outcome identity and totals must stay unchanged. Large sources may need several
passes for two stable bootstrap scans; queue handoff is bounded independently.

`QAWorkoutImportTests.withheldWebhook` executes this composed router/SQLite
path with a real scored fixture and checks exact award/outcome counts. Its
result is backend evidence; the programme's W7 still owes integrated scoring
corrections and the corresponding rendered phone flow.

## Exit codes

Every exit status `ironroad-qa` can return, from its own `QAExitCode`
(`game/sources/ironroad-qa/Entrypoint.swift`), named so a script driving this CLI
can branch on the number rather than parsing prose. Most borrow the closest
`sysexits(3)` equivalent; `ok`, `refused`, `partialEffectDoNotRepeat` and
`noEffectSafeToRetry` are this tool's own.

| Code | Name | Meaning |
|---|---|---|
| `0` | `ok` | Succeeded. |
| `1` | `refused` | The QA server refused the request outright — for example, a `clock set` that would move the clock backwards. |
| `64` | `usage` | Bad command-line usage. |
| `65` | `dataError` | Bad input data — for example, `send`'s named fixture does not exist. |
| `69` | `unavailable` | The QA server could not be reached, `xcrun` is absent (`push`), or Hevy itself did not answer usably (`capture`, the only command that reaches an external dependency). The printed message always names the actual subsystem. |
| `70` | `software` | The command ran, but the operation itself failed — for example, a `send` replay the server rejected after accepting the request. |
| `71` | `partialEffectDoNotRepeat` | A request had a side effect that did not fully complete; repeating the same request would compound it rather than fix it. `clock advance`/`clock set`'s `502` is this: the clock moved, but the expiry sweep at the new instant failed. Never retry the same command on this code — see the printed message for the safe next step. |
| `72` | `noEffectSafeToRetry` | A request had no effect at all, so retrying is safe. `clock advance`/`clock set`'s `503` is this: the move itself failed before the expiry sweep could even run. |
| `74` | `ioError` | A local file operation failed — writing `qa.env`, removing a reset target, and so on. |
| `75` | `serverStillRunning` | `reset` refused because the QA server appears to still be running (see "`reset`" below for the three ways this can be reached). |
| `78` | `configuration` | A configuration problem — a missing required credential, a missing `QA_TLS_CERTIFICATE`, a misresolved `QA_DATA_DIR`, or `reset` unable to confirm `qa.sqlite` is safe to delete. |

`71` and `72` exist precisely so a driving script need not parse prose to
tell "do not repeat" apart from "safe to retry" — see `QAExitCode`'s own
documentation for why they deliberately do not reuse `sysexits`' actual
meanings for those two numbers.

## The `/dev` routes

Every route below requires `Authorization: <HEVY_WEBHOOK_SECRET>` verbatim —
the same header the real Hevy webhook checks — and answers `401` before
reading the body if it is missing or wrong. Bodies are JSON with ISO 8601
dates and sorted keys.

| Route | Request body | Success | Notable failures |
|---|---|---|---|
| `GET /dev/clock` | — | `200 {"now":"<ISO8601>","offsetSeconds":<number>}` | `401` |
| `POST /dev/clock/advance` | `{"seconds":<number>}` | `200`, same shape as above | `409` (same shape; would move backwards), `502` (moved, but the Energy-XP timeout sweep at the new instant failed — never repeat this request, retry only with `clock advance 0s`), `503` (no body; the move itself failed, safe to retry), `400` (bad body), `413` (over 1,024 bytes), `401` |
| `POST /dev/clock/set` | `{"now":"<ISO8601>"}` | `200`, same shape as `/clock` | Same failure family as `/clock/advance` |
| `POST /dev/hevy/workouts` | A `HevyWorkout` document (the shape `capture` writes to a fixture file) | `200 {"workoutID":"<id>"}` | `400` (undecodable, or no `id`), `401`, `413` (over 1 MiB), `503` (the stash write itself failed, an unexpected I/O fault) |
| `PUT /dev/hevy/exercise-templates` | A JSON array of `HevyExerciseTemplate` | `200 {"count":<n>}` | `400`, `401`, `413` (over 16 MiB), `503` (the stash write itself failed) |
| `PUT /dev/hevy/routines` | `{"routines":[<HevyRoutine>],"routine_folders":[<HevyRoutineFolder>]}`, the keys of Hevy's own pages | `200 {"count":<n>}` | `400` (undecodable, or no routines), `401`, `413` (over 4 MiB), `503` (the stash write itself failed) |
| `GET /dev/ingest/:workoutID` | — | `200 {"since":"<ISO8601>","state":"inFlight"\|"completed"\|"failed","workoutID":"<id>"}` — plus `"error":"<string>"`, sorted first, only when `state` is `"failed"` (the key is omitted, never `null`, otherwise) | `400` (defensive only — the route pattern cannot actually produce a missing `workoutID`), `404` (no such ingest record), `401`, `503` (the ledger read itself failed) |
| `POST /dev/fights/replay` | `QAFightReplayRequest`: `{"input":<FightInput>,"plays":[<FightPlay>]}` | `200 {"log":<FightLog>,"fingerprint":"<16 hex>"}` (`QAFightReplayPayload`) | `400` (an unfinished play list, a play after the fight ended, or a body that does not decode), `401`, `413` (over 64 KiB), `500` (an unexpected engine failure, logged server-side) |
| `POST /dev/apple/note` | `{"subject":"test.<name>","nonce":"<string>"}` | `200 {"identityToken":"<note>"}`, signed for a made-up person | `400` (bad body or subject), `401`, `413` (over 1,024 bytes), `503` (sign-in is not set up) |
| `POST /dev/sync` | — | `200`, one fixture-backed coalesced discovery pass completed | `401` (wrong webhook secret), `503` (source scan or durable handoff failed; retry safely) |
| `POST /dev/projection/replay` | `{"reason":"dev_replay","fromWorkoutID":"<optional existing ID>"}` | `200`, schema-1 projection audit: `runID`, `workoutsReplayed`, `levelsChanged` keyed by skill | `400` (invalid reason/anchor), `401`, `413` (over 2 KiB), `503` (unavailable or failed replay) |
| `POST /dev/projection/revision` | `{"workoutID":"<original ID>","revisionID":"<stable ID>","kind":"updated"\|"deleted"}` | `200 {"applied":true,"run":<audit>}`; repeated/absent work gives `false` and `null` | `400` (invalid input), `401`, `409` (revision ID reused for another workout), `413` (over 2 KiB), `503` |

`PUT /dev/hevy/exercise-templates` always fully replaces the stashed
library, never merges it — the QA server's own template cache is built with
a zero time-to-live for exactly this reason, so a re-`PUT` takes effect on
the very next scored workout rather than up to a simulated day later.
`PUT /dev/hevy/routines` replaces the whole routine library in the same way; the
forecast reads it at its next `POST /forecast/routines/refresh`.

## Replaying history and recording a weigh-in

These commands use the running QA server's real scoring stores and clock:

```sh
swift run ironroad-qa replay
swift run ironroad-qa replay --from workout-id
swift run ironroad-qa revise revision-fixture --revision bench-edit-1
swift run ironroad-qa revise revision-fixture --revision bench-delete-1 --delete
swift run ironroad-qa weigh-in 80
```

Replace the example workout ID with one already present in QA history. A
revision fixture must carry that original ID and its intended dates: revision
does not rebase it. `send` normally mints a new ID, so the original captured
fixture is not automatically the fixture for the just-sent session. Stage the
exact ingested fixture as the revision input. Updates stash its full body before
calling the composed processor; deletion calls its real deletion path. An absent
or already-deleted workout is a reported no-op. Repeating a stable revision ID
does not replay it again; choose a new ID for a genuinely new change.

`weigh-in` additionally requires raw `APP_WRITE_API_KEY`. It calls the production
`POST /body-mass` route, whose dates use `APIJSONCoding` UTC RFC3339 strings. The
command preserves explicit millisecond dates, canonicalises default clock
precision to the same wire format, and prints the resolved
`--at` and `--id` before submission, then prints the receipt and current average.
If the response is lost, reuse that exact printed command. Retrying just
`weigh-in 80` would intentionally create a new reading. `--at` accepts ISO8601;
omitting it uses the QA clock. `--id` accepts `mass-` followed by a lowercase
UUID; omitting it mints one once for that submission. The server rejects values
outside 40–250 kg and measurements more than five minutes ahead of its clock.
An explicit date that cannot round-trip at millisecond wire precision is refused.

Neither replay nor revision supplies an XP amount. Recalculation uses recorded
source input, historical mass, stored scoring versions and existing projection
rules. Unknown legacy scoring context is a refusal, never a guessed replacement.
The production router has none of the `/dev/projection/*` routes.

## What the clock does and does not govern

The QA clock is one shifted `now: @Sendable () -> Date`, read by every store
and service that already accepted an injected clock in production — the
ingest ledger's stamps and reclaim window, the score commit time and
therefore every pending Energy outcome's deadline, whether a phone claim
lands before or after that deadline, the timeout sweep that finalises an
expired outcome as neutral, the exercise-template cache's time-to-live, and
the raw-body archive's and equipment-slot update's stamps. `advance` and
`set` both run the Energy-XP timeout sweep to completion, synchronously,
before answering — so "advance the clock" means "advance the clock and
finalise everything that was waiting on it", not merely move a number.

Two things it does not govern. A fixture's `start_time`/`end_time` come from
the fixture itself, rewritten by `send` to end at the current QA instant
while preserving the captured duration — not from the clock directly — and
the server scores whatever it is given, exactly as production does. And
nothing about this rig touches when a database migration is recorded as
having run; that stays on the wall clock, because it is an event in the life
of the SQLite file on this machine, not an event in game time.

The offset is persisted to `tools/qa/data/clock.json` after every change and read
at boot, so a restart never rewinds an advanced clock underneath rows
already written ahead of it. It is shifted, not frozen — between commands it
advances at the wall clock's own rate — and it can never move backwards
through `/dev/clock/advance` or `/dev/clock/set`; only `reset` goes back, by
deleting the state entirely.

## The phone's clock is not offset

The Simulator uses the Mac's own clock and offers no way to shift it, so
once the QA clock has advanced, the server's idea of "now" runs ahead of the
phone's. For progression QA that is not a problem: a workout scored at a
server instant ahead of the phone's clock reads, from the phone's own side,
as future-dated, so the phone submits no claim, the deadline passes on the
server's clock, the sweep finalises the outcome as neutral (`1.00×`), and
the XP still lands in the running total. That is the path `send`'s speedrun
rides deliberately, and it needs the phone for nothing.

Seeing a real terminal Energy tier — Fresh legs, Low Energy, Exhausted — on
the phone needs the opposite: the workout must be inside the phone's own
Energy rules (not before activation, not in the phone's future), so it must
be sent with the clock left at wall-clock time. See the Energy-tier recipe
below.

## Reaching a level, or a particular skill

There is no `set-level`. The levers are which fixture you replay, how many
times, and where the clock is — and that is the whole interface. What follows
is measured from the acceptance run on 2026-09-04, not estimated.

**The mechanism.** Each replay is scored by the real scorer, so a fixture's
own exercises decide which skills move. A full-body session raises most of
them; a session whose exercises are all pulls raises `back`, `biceps` and
`forearms` and leaves `quads` where it was. Nothing else steers the
distribution — if you want a lopsided character, `capture` a lopsided
workout.

**The magnitude.** Levels come from cumulative XP through `LevelCurve`, whose
per-level cost is `n + 300 * 2^(n/7)` — the cost roughly doubles every seven
levels, and reaching 99 in one skill takes 13,034,431 XP. So the early levels
arrive within a handful of replays and the late ones do not, and doubling the
repeat count does not double the level. From a fresh `reset` at total level 15:

```sh
swift run ironroad-qa send full-body-a --repeat 60 --every 2d
swift run ironroad-qa clock advance 1d
```

| after | total level | back | hamstrings | quads |
|---|---|---|---|---|
| `reset` | 15 | 1 | 1 | 1 |
| 60 replays | 416 | — | — | — |
| `clock advance 1d` | 418 | 60 | 52 | 51 |

Total level is the sum across all 15 skills, which is why it moves in
hundreds while any single skill is still in the tens. The final `advance`
matters: the last replay's Energy outcome is still pending when `send`
returns, and finalising it added the last two levels.

**Aiming at a number.** Replay in batches and read the total back rather than
computing it — `send` prints `Total level before:` and `Total level after:`,
and `GET /skills` returns `totalLevel` plus every skill, so you can walk up to
a target:

```sh
swift run ironroad-qa send full-body-a --repeat 20 --every 2d
printf 'Authorization: %s\n' "$READ_API_KEY" \
  | curl -sS --cacert tools/qa/certs/localhost.crt --header @- \
      https://localhost:8443/skills \
  | jq '{totalLevel, top: (.skills | sort_by(-.level)[:5])}'
```

Overshooting is not recoverable — the ledger is append-only and the clock
refuses to move backwards, which is the point. To come down, `reset` and
replay fewer. That is cheap: the whole 60-replay run above takes a couple of
minutes, because `--every 2d` advances the *QA* clock rather than waiting.

**The one case where wall-clock time is the constraint** is Energy, because
the phone owns that ledger and lives on the Mac's clock. See the next
section.

## Proving a fight

The fight's only dev affordance is replay — an input and a play list run
through the real engine (`FightEngine.run`), never a kill, grant or drop
override. There is no `set-outcome` and no route that touches a fight's HP,
Stamina or Chi directly.

```sh
swift run ironroad-qa fight replay game/tests/IronroadQATests/Fixtures/fights/moor-bandit-win.json
```

The fixture is a committed JSON document — `{"input": <FightInput>, "plays":
[<FightPlay>], "expectedFingerprint": "<16 hex>"}` — living under
`game/tests/IronroadQATests/Fixtures/fights/`, never under `tools/qa/fixtures/` (that
directory is reserved for the owner's own captured Hevy sessions and is not
copied into the Linux CI image). `fight replay` reads the fixture, posts its
`input` and `plays` to `POST /dev/fights/replay`, and compares the server's
returned fingerprint against the fixture's `expectedFingerprint`.

A match means the command exits `0` having printed both fingerprints and the
outcome: the engine on the QA server, given this exact input and play list,
reproduces the exact log recorded when the fixture was made. A mismatch means
some number the fight reads — a `CombatRules` constant, a `SpeciesRegistry`
entry, an `ItemCatalog` or `PrayerRegistry` entry — moved since the fixture
was recorded; the commit that moved it must say so, and the fixture is
re-recorded deliberately, the same discipline `FightEngineTests.golden`
already follows for the engine's own in-process golden.

`FightFixtureGoldenTests` (`game/tests/IronroadQATests`) pins the same fixture
in-process, without a server, as this rig's own regression guard; `fight
replay` is the same proof run against a live QA server instead.

### On the phone

`IronroadFightAcceptanceTests` plays it, and `check_train.py journeys` runs it ("Play a whole
workout" below) with a server and a player of its own: a beginner is knocked out, a strong one
wins, and one that has been out running flees.

```sh
python3 tools/qa/check_train.py journeys IronroadFightAcceptanceTests
```

The test points the app's Settings at the server, launches with the avatar on the moor den's
leg, taps the den and plays attack-or-breathe until the ending. Every ending on screen has
passed the server's replay (a fingerprint mismatch is refused at submit), so the ending is the
fingerprint proof. The strong player has done `full-body-a` sixty times. Running away unlocks at
Endurance 50, which neither captured session trains: four Apple Health runs of 20 km in 100
minutes, sent to `POST /activities/health` for days in the past, gave a fresh ledger 59 on
25 December 2026, and that is the runner. The server opens a fight only with what the latest
walk met, and the app's own journey is a local one here, so `practice_world.py` writes a walk to
the den down for each of the three (since 29 December 2026; not run yet).

## Letting a level fall

Atrophy has no `/dev` route either, and needs none: `SkillDecayService`
reads the same composition clock everything else does, so `clock advance` is
the affordance — a long layoff is just a large advance. It evaluates once
immediately at process start and once a day after that (`03:00 UTC` by
default), never on demand mid-process, so **restart the QA server** after
advancing the clock rather than waiting for the next real-time tick:

```sh
swift run ironroad-qa send full-body-a --repeat 20 --every 2d
# note the level and total the send above reports, then:
swift run ironroad-qa clock advance 22d
# stop the running ironroad-qa-server (Ctrl-C or its documented SIGTERM),
# then start it again — the restart's first evaluation catches the skill up
# in one pass, day by day, from whenever it was last fed.
swift run ironroad-qa-server
```

Twenty-two days clears lifting's 21-day grace by one day, so `GET /skills`
now reports `decayed > 0` and `level < peakLevel` for whichever skills the
fixture trained — `peakLevel` is what the earned history alone would show,
unmoved by any of this. Nothing below `peak − 12` (lifting's floor) is
reachable regardless of how long the advance is; see *Atrophy* in
`ironroad-app-spec.md` for the other three skill groups' own grace,
half-life and floor.

A mismatch here — `decayed` staying `0` well past grace, or a level lower
than the spec's own worked numbers predict — means a `SkillDecay.Rules` field
or `LevelCurve` itself moved; the commit that moved it must say so.

## Regaining it

Muscle memory has no `/dev` route either, and needs none: the bonus is
computed and written inside the same transaction as a workout's earned XP,
so the affordance is the one the rig already has — `send` a workout at a
skill that sits below a level it once held, and read `/skills` before and
after. Nothing here is a poke; the bonus rows come out of the real scorer's
commit, the same path production takes.

Start from the previous section's fallen skill. Read `/skills` and, for one
lifting skill the fixture trains (`back`, say), note `level`, `peakLevel`,
`earnedXP`, `totalXP` and `xpToNextLevel`. `level < peakLevel` is the
precondition: `totalXP` is below the XP the curve needs for `peakLevel`, and
that threshold is what the bonus pays towards. When `level` is
`peakLevel − 1`, the gap is simply `xpToNextLevel`; otherwise it is
`LevelCurve`'s cumulative XP for `peakLevel` less `totalXP`. Then feed the
skill once and let the outcome finalise:

```sh
swift run ironroad-qa send full-body-a
swift run ironroad-qa clock advance 1d
```

The `advance` matters for the same reason it did in *Reaching a level*: the
workout's Energy outcome is still pending when `send` returns, and a pending
outcome contributes nothing to `totalXP`. With no phone attached the sweep
finalises it as neutral, so base XP and awarded XP coincide and the
arithmetic below is exact; with a phone attached, both the earned XP and the
bonus carry the same Energy multiplier, because the bonus rows are summed
under the same projection, joined by `workout_id`. Do **not** restart the
server between the two reads: the decay evaluation runs only at process
start and at its daily tick, and a restart would fold another day of decay
into the numbers you are comparing.

Read `/skills` again. The rise in `earnedXP` is the workout's base XP for
that skill — `GET /skills/back/ledger` lists the same figure as `earned`
entries under the new `workoutID`, if you want it itemised. While the total
is still below the threshold after the workout, `totalXP` rises by exactly
twice that figure. If the workout crosses the threshold, every unit of base
XP counts double only until the total reaches it, so the bonus is
`min(base XP, gap / 2)` where `gap` is the threshold less `totalXP` before,
and `totalXP` lands at `threshold + (base XP − gap / 2)`; never more. A
second `send` once the total is at or above the threshold pays base XP only.
`peakLevel` is unchanged unless
`earnedXP + grantedXP` alone reached the next level, which `LevelCurve`
decides — the bonus contributes nothing to it either way, which is what
stops it ratcheting its own threshold upwards. `decayed` is unchanged too.

A mismatch here — `totalXP` rising by only the base XP while still below the
threshold, by more than twice it, or by a bonus that continues past the
threshold — means `MuscleMemory.Rules.multiplier` (the spec's 2; exactly 1
switches the mechanic off) or the threshold itself moved; the commit that
moved `MuscleMemory.Rules` must say so, and a threshold that moved is a
`LevelCurve` change the previous section would already have caught.

## Reaching an Energy tier

No route seeds the Energy ledger — it is owned entirely by the iPhone, by
design, so raw sleep data never leaves the phone, and there is no server-side
route with anywhere to write an Energy balance to. Any tier is still
reachable by replay, in real time: point the app at the QA server so its
Energy store activates, then `send` short fixtures back to back with the
clock left at `+0s`. Each workout debits Energy after its own pre-start
snapshot, so a run of non-overlapping sessions walks the balance down in the
same order a real week of training would; every one of those sessions is in
the phone's own past and after its activation, so the phone claims each with
a real pre-start balance and the server stores a genuine terminal tier — not
a simulated approximation of one. The constraint is wall-clock time itself:
`--every` must be at least as long as the fixture, so working through
several tiers with short fixtures still takes roughly as long in real
minutes as the fixtures' own total duration.

## Cached Energy receipt within 30 seconds

The cached policy uses a real phone upload. Use a disposable QA data directory,
new loopback certificate and dedicated simulator; save its complete setup code
through ordinary Settings with normal ad-hoc signing. Keep sleep recovery off
and the simulator's Health store empty. Run the QA server with
`WORKOUT_XP_FINALIZATION_POLICY=energyEvidence`, background discovery and push
delivery off. Do not change production `game/deploy/fly.toml` for this rehearsal.

Wait for `recovery_energy_snapshot` to contain the phone's actual upload for
`owner`, and for the test's log to say `CACHED_ENERGY_READY`: the app starts a second
time once it has connected, and a workout that arrives meanwhile opens its result by
itself and spoils the measured time. Retain the snapshot's `id`, `as_of`, balance and
cursor. A cached estimate requires `as_of < started_at`. The normal `ironroad-qa send`
rewrites a captured fixture to end at current QA time, preserving its duration.
Therefore advance only the QA clock by that duration plus a small rounding margin
before sending. This
makes the replay start after the uploaded snapshot without changing the
snapshot, scoring inputs or phone's wall clock. This proof exercises the
cached estimate; the future-dated replay cannot qualify a phone confirmation.

The screen test that timed this was deleted on 28 December 2026 with the other slow
ones. To measure it again, note the wall time just before `ironroad-qa send`, open the
workout in the Log when its row appears, and look for “FRESH LEGS · 1.10× XP” with the
estimate's explanation. The workout's detail must say `cachedSnapshot`, `applied` and
`freshLegs`. Require less than 30 real seconds and zero pending rows. QA-clock
timestamps are evidence of eligibility, never the timer.

Measured 5 October 2026 on source `a6c9863f` plus the Task 9 changes: **20.674244
wall seconds**, one passing signed iPhone UI test, zero pending rows. Normal
send began at `2026-10-05T19:35:17.308756Z`; the visible receipt attachment says
`2026-10-05T19:35:37.983Z`. Owner `owner`, workout
`6089d01f-522c-43a8-b22e-585034c3ffb1`, cached snapshot row `1`, balance `100`,
`as_of=1791228915.746 < started_at=1791228922`, tier `freshLegs`, multiplier
`11/10`. The actual captured fixture duration was 4,483 seconds; the supported
QA clock advance was 4,488 seconds. The app showed “Started at about 100/100
Energy · 36,778 → 40,455 XP. Checked next time you open Ironroad.”

All outputs and reusable run drivers are under
`/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/en-multiplier-on/task9/`:

- `python3 /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/en-multiplier-on/task9/qa-run.py setup` generated fresh disposable credentials and a uniquely titled copy of `tools/qa/fixtures/full-body-a.json`.
- `python3 /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/en-multiplier-on/task9/run-xcode.py build` built normally signed simulator targets with explicit external paths, four jobs and compilation caching off.
- `python3 /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/en-multiplier-on/task9/qa-run.py run` started isolated HTTPS port 18449, observed the app upload, invoked `spm/arm64-apple-macosx/debug/ironroad-qa clock advance 4488s` and `ironroad-qa send task9-cached`, and ran the focused UI acceptance test.
- `qa-receipt.json`, `logs/qa-{clock,send}-command.json`, `logs/qa-server.log`, `qa.xcresult` and `screens/manifest.json` preserve the measured linkage, commands and actual screen. `run-xcode.py` and `logs/qa-command.json` record the complete Xcode command; the credentials are disposable and private.

The task-owned simulator was removed after preserving those outputs; shared
QA/devices were untouched. QA replays do not count towards the later five real
production workouts / four recent snapshots shadow gate. Cached/provisional
and neutral shadow logs carry `user_id` and `workout_id` for that attribution.

The phone's own upload has a test of its own, inside the app, which skips itself in every other run:
`python3 tools/qa/check_train.py journeys realPhoneStoreUploadsToQAServer`.

## Sleep, by hand

There is no scripted route for sleep restoration. HealthKit exists in the
Simulator and starts empty; the Health app there accepts a manually entered
sleep sample, which exercises the real on-device HealthKit sleep client end
to end. Enter a night in the Health app, foreground Ironroad, and watch the
moon row appear on the Recovery Energy surface. Adding a scripted helper
with HealthKit write access would be a second app target by another name,
which this rig does not build.

## `reset`

`reset` returns the rig to a freshly-installed state. In order:

1. Refuses (exit `78`) if `QA_DATA_DIR` does not look like a QA data
   directory at all — it contains something this rig did not put there, or
   only generic recognised names with nothing that actually proves it is a
   QA data directory, or it exists but could not be read — before touching
   anything else. This is the guard against a misresolved `QA_DATA_DIR` in
   the only destructive command; the exact message names what was found and
   always ends "Refusing to touch it. Check QA_DATA_DIR." (or "...
   permissions and QA_DATA_DIR." when the directory itself is unreadable).
2. Refuses with `The QA server is still running; stop it first.` (exit `75`)
   if a health probe reaches the server.
3. Refuses with `The QA server is still running; stop it first. (pid N, port
   P)` (exit `75`) if `server.pid` directly names a process that is still
   alive — a cheap, read-only check, not the authoritative one. A stale,
   absent or unreadable `server.pid` is never read as confirmed-safe: step 4
   below still runs regardless of what this step finds.
4. Refuses if the exclusive-access check on `qa.sqlite` cannot confirm it is
   safe to delete (`QADatabaseLock`, `ResetCommand.probeSharedMemoryLock`):
   - Ordinarily this is an exclusive POSIX lock attempt against
     `qa.sqlite-shm` itself (never `qa.sqlite`) — held means busy, free
     means safe, and an attempt that could not even open `qa.sqlite-shm` at
     all (a permissions fault, most often) is indeterminate rather than
     busy, since no amount of retrying `reset` fixes that on its own.
   - When `qa.sqlite-shm` does not exist at all — the ordinary
     clean-shutdown case — the fallback is evidence-based first (no
     `qa.sqlite` and no surviving `-wal` sibling is safe outright; an
     existing but unwritable `qa.sqlite` is safe outright) and, only when
     evidence alone cannot decide, a genuine attempt to open `qa.sqlite`
     itself and run `PRAGMA journal_mode=DELETE` against it — which
     checkpoints the WAL into the main file and is deliberately never
     switched back, since this file is about to be deleted regardless.
   - Busy (exit `75`): `The QA server is still running; stop it first. (pid
     N, port P)` when a live `server.pid` corroborates it, otherwise `The QA
     server is still running (<reason>); stop it first.`
   - Indeterminate (exit `78`): `Could not confirm qa.sqlite is safe to
     delete (<reason>); refusing to guess. Investigate, then retry.`
5. Removes `qa.sqlite`, `qa.sqlite-wal`, `qa.sqlite-shm`, `clock.json`,
   `stash/`, `webhook-archive/` and `server.pid` under the data directory —
   named entries only, never the directory itself, and never `qa.env`,
   `tools/qa/certs/` or `tools/qa/fixtures/`.
6. Writes a fresh `qa.env` only if none exists, generating
   `HEVY_WEBHOOK_SECRET`, `READ_API_KEY`, `APP_WRITE_API_KEY`,
   `NOTIFICATION_WRITE_API_KEY` and `CONTENT_PUBLISH_API_KEY` and taking
   `BODY_MASS_KG` from the caller's environment — refusing rather than
   guessing a body mass, because a guessed value mis-scores every bodyweight
   fixture while looking successful. An existing `qa.env` keeps every value
   it holds and only gains a `CONTENT_PUBLISH_API_KEY` if it has none, so no
   credential is ever rotated by a reset.
7. If `xcrun` is available, looks for Ironroad's data container on the
   booted Simulator and, if it holds an Energy-documents directory, removes
   it whole — printing what it found either way. Removed whole, rather than
   by scope, because after a server reset the phone's own debit cursor would
   otherwise point past the end of an empty feed, which is a silent failure
   rather than a loud one. Neither "no Xcode here" nor "nothing
   installed or booted" is treated as an error.

## Stopping: `tools/scripts/qa-teardown.sh`

`reset` wipes state and leaves the server running. This is the opposite: it
stops what is running and touches no state at all.

```sh
tools/scripts/qa-teardown.sh                # the QA server, and the Linux VM if idle
tools/scripts/qa-teardown.sh --keep-docker  # the server alone
```

Two things a QA session leaves behind. The QA server holds port 8443 until it
is told to stop; and if the Linux container VM was started to reproduce CI
locally (`colima start`, then `docker run ... swift test`), it keeps running
afterwards. Both are easy to forget, and a forgotten server is the reason the
next `ironroad-qa reset` refuses with `The QA server is still running; stop it
first.`

What it will not do:

- **Delete anything.** No database, clock, fixtures, `qa.env` or certificate.
  Wiping state is `reset`, above, which is a separate and deliberate act with
  its own safety gate. Conflating the two would make tidying up capable of
  destroying a speedrun.
- **Signal a process on the pidfile's word alone.** `tools/qa/data/server.pid` can
  outlive the process that wrote it, and process ids are reused, so `ps` must
  confirm the id really belongs to an `ironroad-qa-server` first. A pidfile
  naming something else is reported and left alone.
- **Stop the VM while anything else is using it.** Other containers running
  means the VM stays up with a message, since stopping it would take that work
  down too.

It sends `SIGTERM`, not `SIGKILL`, so the server drains in-flight ingest and
removes its own pidfile on the way out. Both steps are idempotent: nothing
running is reported, not an error, so it is safe to run at the end of any
session whether or not anything was started.

A server whose pidfile was removed by hand is still found by name, so "nothing
is left running" is a promise rather than a likelihood.

## The standing rule

Each new mechanic ships with whatever QA affordance it needs decided when
the mechanic is designed, not retrofitted afterwards. A shop's design says
how its stock rotation is reached in this rig; a mechanic that arrives
without that paragraph is not finished. This rig is the baseline those
paragraphs build on — it is expected to grow one small, justified addition
at a time, never a general-purpose cheat menu.

## Repeatable workout-only phone acceptance

`python3 tools/qa/check_train.py journeys testRealWorkoutSkipAndStoredLevelActionReachStats` does all of this section for you.

`tools/qa/check_workout_phone.py` runs the normal signed app against a fresh HTTPS
QA server. It replays the owner's captured `full-body-a` workout under a fresh ID
and shifted dates, preserving all exercises, sets and timestamp intervals. It does
not connect to Hevy or Fly. Give it an available iPhone Simulator as the model and runtime reference.
The runner trusts the localhost certificate on a new device and leaves the reference
untouched. Build without `Secrets/worlds.json` or bundled world credentials.

```sh
swift build --package-path game --product ironroad-qa-server --jobs 1
xcodebuild -project app/Ironroad.xcodeproj -scheme Ironroad \
  -configuration Debug -destination 'id=<dedicated-QA-phone-UUID>' \
  -derivedDataPath /tmp/ironroad-phone-acceptance-build \
  -parallel-testing-enabled NO -jobs 2 build-for-testing
python3 tools/qa/check_workout_phone.py \
  --server .build/debug/ironroad-qa-server \
  --certificate tools/qa/certs/localhost.crt --key tools/qa/certs/localhost.key \
  --simulator '<dedicated-QA-phone-UUID>' \
  --derived-data /tmp/ironroad-phone-acceptance-build \
  --output-prefix /tmp/ironroad-phone-acceptance-unique-run
```

Use a new output prefix for each run. It took four to five minutes on 25 December 2026,
and over twelve on a hot Mac the day before; the runner stops it after thirty. The
runner creates private mode-0600 Xcode and server logs, an `.xcresult` bundle and, only
after full verification, a redacted JSON receipt.
Xcode activity can contain the disposable setup code: keep logs/bundles local and
share only inspected, credential-free captures. The temporary server/database are
removed on success, rejection and timeout.

The selected UI case connects through real Settings, delivers the ordinary webhook,
opens the canonical banner, forges the workout's Kinetics, and goes on to current
Stats in the existing nine-tab Ironroad shell: by the stored View levels action, or
by the Stats tab when the workout won something, because its result then leads to
the chest, which the case opens. The picture of Stats says which way a run took. The
workout finishes diary tasks, so their celebration covers the app once the result is
closed; the case closes it. There is no experience selector or alternate app root.
The captured fixture must reach total
level 84 from 15 (scoring version 9 with nothing worn; 176 with
`IRONROAD_GEAR_ENGINE=false`): `CapturedFixtureTotalLevelTests` pins both figures,
which move with the scoring. It opens stored workout history and its known canonical
result, closes back to the retained workout detail, records manual 82.4 kg through
Settings and checks the real server readback. It then deletes the fixture through the
authenticated QA revision path, proves repeated deletion is a no-op, consumes the
neutral correction and checks total level 15 and no unseen rows.

Success requires exactly that one named case to pass, with zero skips, failures or
expected failures in the actual result bundle. A zero-test filter, missing/wrong
bundle, failed profile removal or incorrect final server state fails the command.
`python3 -m unittest discover -s tools/qa -p 'test_check_workout_phone.py'` runs the
runner's negative controls; these do not replace the actual UI/server run. See W7
for source-specific evidence. This proof does not establish APNs delivery.

## Play a whole workout

`tools/qa/check_train.py` starts a practice server of its own on this Mac, with fresh
keys and an empty database, fills it with the made-up routines of `tools/qa/practice/` and
eight weeks of training sent through the real webhook, and removes everything on every
way out. It never contacts Hevy.

### The journeys, in one command

```sh
python3 tools/qa/check_train.py journeys                      # those whose code this branch changed
python3 tools/qa/check_train.py journeys testAHoldLogsItself  # one, or as many as are named
```

It runs the tests that need such a server, which skip themselves in every other run, and says of each in one line
whether it passed, in how many minutes, or what failed in which file and line. `--list` only says which it would run,
`--since <commit>` compares with something other than `origin/master`, and `--all` takes every one: that is for once a day,
in the background, and never in front of a release.

- It compiles nothing. It uses the app built in `~/Library/Caches/ironroad-<card>` and the server in the card's Scratch folder
  or in `.build`; the card is the branch's name, or `--node`. `--build` compiles both first, signed: an unsigned app cannot
  keep the key to a server.
- Each lane creates a fresh Simulator and keeps its locked receipt beside the results. A second run of the same
  card gets a different device and output folder. Each child must inherit the lock and match the parent process,
  UUID and device directory before clearing the app and keychain. The notification test gets a fresh permission prompt.
- A lane stops and deletes its own Simulator at the end, including on failure. If the identity changes or another
  caller is using it, check the reason in `simulator-<run>.json` before trying to recover it.
- A change to a registered test under `app/tests/iOS` or `app/tests/iOSUITests` selects its own journey.
- macOS kills a practice server that was built unsigned, so it signs a copy and uses that.
- Two run at a time, or one on a very busy Mac. Those that go by a clock, by GPS or on the Lock Screen run one by one.
- Each has five minutes, with its server and its player; the strong player has eight, and the workout's one ten.
  `IRONROAD_SLOW_MAC=2` doubles that. A journey that hangs is stopped, and the next one runs.
- The logs hold the practice keys, so they stay on this Mac.
- `testAnUpdateInTheMiddle` begins on the app of the release before, so it runs only with `--before <that Ironroad.app>`,
  built signed for the Simulator. `--all` leaves it out without one.

A new screen test that calls `PracticeServer()` gets a row in `JOURNEYS` in `tools/qa/journeys.py`: which code it goes through,
and what `phone` below must be given for it. The command names any test without one.

The older tests bring players of their own, in `seed_player` of `tools/qa/practice_world.py`: a beginner, a strong one, a runner,
and one whose Prayer is about to fade.

### On the server alone

`play` and `phone` need the certificate from `./tools/scripts/make-qa-certificate.sh`.

```sh
swift build --package-path game --product ironroad-qa-server
python3 tools/qa/check_train.py play --server .build/debug/ironroad-qa-server \
  --certificate tools/qa/certs/localhost.crt --key tools/qa/certs/localhost.key
```

`play` does one workout on the server alone, in under a minute. `--routine <ID>` picks
another routine; the default is the first with a weight on every set. It prints a line
for each step:

| Step | What it proves |
|---|---|
| 1 | All 32 past workouts were scored and earned XP, and the planner lists all 8 routines |
| 2 | The forecast knows every set of the routine and promises XP |
| 3, 4 | A workout built from that forecast's own sets is paid, comes back set for set, and pays the skills the forecast named |
| 5 | What was paid is within 1 per cent of what was promised |
| 6 | Skills and workout are the same after the server is stopped and started |
| 7 | The same webhook again changes nothing: one workout, one payment |
| 8 | A workout still scores when Hevy's exercise list cannot be read |
| 9 | A plan with two changed sets is saved and read back |
| 10 | A lift logged in Ironroad is paid once, though it is sent twice and Hevy's copy comes after it; another in the same hour is asked about, and paid when both are kept; the health report says `ok` |

Steps 8, 9 and 10 are each tried even when another fails. For step 10 and for `phone` the
server pays by Energy, as the live one does, after a made-up reading of how much there is.

### Every kind of workout, on every page

`swift test --package-path game --filter WorkoutToRewardTests` sends a lift, a run, a ride, a gym bike, a row, a swim and, once they are paid, a
stretch to a real server in its memory, with the iPhone's key and with a Watch's own. After each it reads what the pages read: the
Log, the workout's own page, its result, Skills, the chests, the bag and the pets must all say the same, the same workout sent
again by either device must change nothing, and a chest is opened once. It needs no practice server and no Simulator.
A new kind of workout belongs in its `Kind`.

### One journey, by hand

```sh
python3 tools/qa/check_train.py phone --routine r-legs-a \
  --test IronroadJourneyTests/testALiftFromStartToPaid \
  --simulator '<UDID>' --derived-data <build folder> --output-prefix <new path> \
  --server .build/debug/ironroad-qa-server \
  --certificate tools/qa/certs/localhost.crt --key tools/qa/certs/localhost.key
```

`phone` fills the same server and runs one named screen test of the built app, which
connects through the real Settings (`app/tests/iOSUITests/PracticeServer.swift`). Build it
first with `build-for-testing`, without `Secrets/worlds.json`. `--simulator` supplies the model and runtime only.
The runner creates a fresh device, trusts the practice certificate there and removes the device after the test.
The eight weeks' results and celebrations are marked as read, or they would cover the
first screen. Through a second listener on this Mac, with a key of its own, the test can stop
and start the server, have Hevy send its own copy of the
routine (`/hevy/copy`), and ask that the server is right (`/check`): how many workouts have
come into the Log from Ironroad and from Hevy, and how many outings, that the health report says `ok`, that
the skills gained the XP the app showed, to 1 XP, and that they stand at the total level it shows.

`--routines tools/qa/practice/short-rests.json` sends that file's routines in place of the eight, whose rests last a
minute or more. `IronroadJourneyTests/testRestsOnTheRoad` needs it, and `testAHoldLogsItself` needs `tools/qa/practice/holds.json`.

`--panel` switches on the part of Train that shows a workout on the Lock Screen. `--routine r-legs-a --panel --test
IronroadTrainPanelTests/testLogSetWithTheAppClosed` closes the app in the middle of a workout and logs a set from there.

`IronroadTrainOwnExerciseTests/testAnExerciseOfYourOwnFromItsNameToItsXP` makes an exercise in no list with the server stopped
and started, does it in a new routine, and sees it paid, there after the app is closed, removed and brought back.

Run the iPhone's with `--routine r-legs-a`. It connects in Settings, logs every set of
the routine, saves, and closes the result. Hevy's own copy is then
sent and must change nothing, and deleting the workout from the Log must take its XP back.

A real run has `TrainRunTests/testARealRunIsKeptAndPaid`, with `--walking`: the Simulator then walks near 0,0, on nobody's road.
It answers Apple's questions, holds and resumes the run, closes the app on the way, saves with the server stopped, and is
paid once it is back.

The run, the row and the ride go on from their XP to the forge, to the chest if it won one, to Home, the Log and Skills: each must
be there once, with the XP that was poured.

A row on a machine has two, `TrainRunTests/testARowOnAMachineIsKeptAndPaid` and `…/testTheLastPersonsMetresAreNotMine`. No
machine and no Bluetooth are needed: `--ironroad-machine=drop30` or `=leftover` plays one that rows itself. The other scripts, to
look at the list by hand, are `good`, `noDistance`, `off`, `refused`, `nothing` and `ski`. A treadmill has one test,
`TrainRunTests/testATreadmillRunIsKeptAndPaid`, and the scripts `treadmill`, `lfTreadmill` (known by its name alone) and `lfSilent` (shares nothing).
`TrainRunTests/testARideOnAGymsBikeIsKeptAndPaid` rides for a minute on a bike that says nothing, and types its watts.
A bike's are `bike`, `wattsBike` (no distance) and `concept2Bike`. Each answers only in the list of its own sort of exercise.

Success means exactly that one test ran and passed. Xcode records the setup code as it is typed, so its log is
private: keep the log and the result bundle on this Mac.

The iPad has a journey of its own, `IronroadPadTests/testAWholeLift`, run the same way on an
iPad Simulator: most of Legs A with the app turned, closed and opened on the way, the result,
Hevy's copy and the Log.

History older than the database earns XP but no Kinetics, because a new database pays
those only from the day it was made.

No gate runs the tests in `tools/qa`. Run these by hand after changing the programs, in a few seconds:
`python3 -m unittest discover -s tools/qa -p 'test_[cj]*.py'`.

## Deliberately absent

None of the following exist, and each was rejected for a stated reason —
not simply not yet built:

- **Any state poke.** No `set-level`, `grant-currency`, `unlock-location`,
  `force-achievement`, or generic `POST /dev/state` that writes a row
  directly. Every route in this rig writes only through the webhook, the
  scorer, the ledger and the timeout sweep — the game's own paths.
- **A second app target or a debug drawer.** No `#if DEBUG` branch in
  `ConnectionSettings` or `RecoveryEnergyPersistence`.
- **A plaintext listener, a public tunnel, or a LAN bind.** The QA server
  only ever binds `127.0.0.1` over TLS.
- **A Fly QA app.** The Simulator shares the Mac's own network stack, so
  `localhost` is enough.
- **Any path from the QA server to Hevy.** No `HEVY_API_KEY` field on the
  server, and the mechanical check above keeps it that way.
- **Seeding of the Energy ledger or of HealthKit.** The Energy ledger is the
  phone's own; see "Reaching an Energy tier" above.
- **An expected-score oracle beside each fixture.** Considered and rejected
  in the design (leaning against a second, independently-maintained answer
  key).
- **Fixture data invented by an implementer.** Every file under
  `tools/qa/fixtures/` other than `README.md` comes from a real `capture` run
  against the owner's own Hevy account. The routines in `tools/qa/practice/` are
  made up, and say so; nothing scores against them as an expected answer.
- **Rendering the server's own outcome payload into real APNs JSON.**
  Production's push-notification delivery (`PushDeliveryService`,
  `APNsPushProvider`) has since landed, which is why
  `NOTIFICATION_WRITE_API_KEY` above is a required credential — but the QA
  server constructs no push-delivery worker of its own, and `ironroad-qa
  push` still only wraps `xcrun simctl push` with the hand-written payload
  at `tools/qa/push/workout-scored-example.apns`. That is enough to iterate the
  banner, the title-and-body grammar and tap routing; it is not evidence
  that production's own delivery path fires.
- **Changes to `game/deploy/Dockerfile`, CI, `app/project.yml`, `app/sources/`, or any existing
  migration.**


## Scroll-rule regression checks

`./tools/scripts/test.sh --filter SQLiteClueScrollTests` exercises the real SQLite
score/quest paths with deterministic fixtures: a scroll remains open after a
year, recovered workouts cannot complete a scroll issued later, session-count
scrolls exclude their issuing workout, repeat grants are idempotent, and v22
and v33 databases migrate without losing legacy scrolls or completed rewards.
The latter includes accounts above the new one-scroll issuance cap and a
separate account. `QuestRouteTests` covers the authenticated response contract.

On a populated rig, `GET /quests` returns active and completed scrolls with
countable progress, without expiry fields. Scrolls live outside the bag.
Completion still uses the completing workout's ordinary drop bundle; this
change adds neither a state-writing QA route nor a scroll push notification.

## Activity correction rehearsal

Stage 5's `ironroad-server activity-correction preview`/`apply` (the one 19
September backpay) is a database-administration command, not a rig route —
it runs directly against a **private copy** of the production database file,
never against the rig's own in-simulator store, and never against the
canonical production file itself outside the operator's own deploy step in
`docs/operations/production-runbook.md`.

To rehearse it before the owner runs it for real:

```bash
cp /path/to/downloaded/production-snapshot.sqlite /tmp/activity-correction-rehearsal.sqlite
DATABASE_PATH=/tmp/activity-correction-rehearsal.sqlite \
  swift run ironroad-server --print-migrations   # confirm the copy is at head
DATABASE_PATH=/tmp/activity-correction-rehearsal.sqlite \
  swift run ironroad-server activity-correction preview --workout <real-workout-id> --exercise 4
```

Review fix (finding 1(b)/4/13, PR #228, 28 Sep 2026): preview now runs the
same replay `apply` would, inside a transaction it always rolls back, so its
printed `creditedXPBySkill` is the correction's real, historical figure
(what `apply` will actually credit, not an approximation read from today's
levels) and its `knockOnXPBySkill` discloses every other workout's own
level-multiplier drift the backpay causes — real and expected under
replay-based backpay (crediting Back on 19 September raises the level
multiplier for every later session that also trains Back), not a bug.
Preview therefore does briefly hold the writer lock now, unlike before; it
still touches nothing durably; running it against the copy repeatedly
remains safe, and against the rehearsal copy specifically, a lock held for a
few milliseconds by a single operator's own command has nothing else to
contend with. Check the printed `baseXPBySkill` and `secondaryEffects`
("none: settled waived…") match what the runbook's own rollout section
expects, and read `knockOnXPBySkill` yourself rather than diffing
`xp_event` by hand — it already is that diff, computed the same way apply's
own dry run computes it — before the owner runs `apply` for real. Rehearsing
`apply` itself against the copy is also safe — it is the copy, not the
canonical file — and is the only way to see its printed receipt shape before
the one real production run; delete the rehearsal copy afterwards rather
than reusing it, so a second rehearsal always starts from a fresh snapshot
rather than one that already carries a prior rehearsal's correction.
