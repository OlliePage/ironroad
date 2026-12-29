# The dev server

A second copy of Ironroad's server that you are free to break, deployed
2026-09-06. Same code as production, different binary: it runs
`ironroad-qa-server`, which holds no Hevy key and cannot get one — the build
fails if its code so much as names Hevy's address.

- **Address:** `https://ironroad-dev.fly.dev`
- **Fly app:** `ironroad-dev`, region `lhr`, one machine, always on
- **Volume:** `ironroad_dev_data`, 1 GB, mounted at `/data`
- **In the phone:** Settings, then paste a setup code (below)

The design and the reasoning behind it are in
`docs/superpowers/specs/2026-09-06-dev-server-design.md`.

## What is deployed

`game/deploy/Dockerfile.dev` and `game/deploy/fly.dev.toml`, alongside production's own
`game/deploy/Dockerfile` and `game/deploy/fly.toml`. Deploy with:

```
fly deploy --config game/deploy/fly.dev.toml -a ironroad-dev --remote-only
```

Two environment variables in the image turn on hosting, and both are off
everywhere else, so the desk rig keeps every guarantee it has:

| Variable | Effect |
| --- | --- |
| `QA_HOSTED_BIND=0.0.0.0` | Binds a public address. Plain `HOST` still cannot, at all. |
| `QA_TLS_TERMINATED_BY_PROXY=1` | Fly terminates TLS, so this serves plain HTTP on its own port instead of encrypting twice. |

`QA_DATA_DIR=/data` puts the database, the clock, the fixture stash and the
webhook archive on the volume. `DATABASE_PATH` and `WEBHOOK_ARCHIVE_DIR` are
derived beneath it and must not be set: setting them is ignored.

## Connecting a phone to it

Nothing to type. Both servers' keys live in `Secrets/worlds.json` on the Mac
that builds the app; `tools/connection/embed_world_credentials.sh` copies that
file into the app bundle at build time, and choosing Prod or Dev in Settings
fills in that server's address and all three of its keys. A first launch with
nothing configured connects to Prod on its own.

`Secrets/` is gitignored and must stay that way. This repository has a public
page mirror and is worked on by agents, so a key in a tracked file is a key in
public. The file looks like this:

```json
{"version": 1, "worlds": {
  "prod": {"urlString": "https://ironroad.fly.dev", "readKey": "...",
           "appWriteKey": "...", "notificationWriteKey": "..."},
  "dev":  {"urlString": "https://ironroad-dev.fly.dev", "readKey": "...",
           "appWriteKey": "...", "notificationWriteKey": "..."}}}
```

A build on a machine without it succeeds and simply carries no keys, and the
app then asks for them as it always did.

**Anyone holding the built app holds these keys.** That is the deliberate
trade for a personal app on a personal phone, and it is why the file is never
committed and never logged. Do not copy the pattern into anything with more
than one user.

### Moving keys to another phone

`tools/connection/setup_code.py` bundles one server's address and keys into a
single pasteable code, for a phone whose build carries none:

```
python3 tools/connection/setup_code.py --env <keys.env> --world dev --copy
```

`--copy` puts it on the clipboard rather than printing it. In Settings it goes
in the Setup code field at the top of Settings › Connection, and one paste
connects. The format is version 1 of
`Apps/Shared/SetupCode.swift`, and `SetupCodeTests` pins a golden vector from
that script, so the Mac and the phone cannot drift apart silently.

## Its credentials are its own

Five secrets, none shared with production, all generated fresh at deployment:
`HEVY_WEBHOOK_SECRET`, `READ_API_KEY`, `APP_WRITE_API_KEY`,
`NOTIFICATION_WRITE_API_KEY`, `BODY_MASS_KG`. Rotate one with
`fly secrets set NAME=value -a ironroad-dev`.

The webhook secret is also what the twelve `/dev` routes require, sent verbatim
in `Authorization`. A missing key and a wrong key are both a bare 401 —
`QADevRouteAuthParityTests` proves it for every route by reading the list
straight off the router (`Router.routes`) rather than a hand-typed copy, so a
route added later is covered automatically.

**The destructive `reset` is CLI-only and never reachable over HTTP.** It
runs from `ironroad-qa reset` (`Sources/ironroad-qa/ResetCommand.swift`)
straight against the local filesystem and a health probe; no route any
`/dev` router mounts calls it, or could — `QADevRouteAuthParityTests`'
`noResetRouteExists` proves the mounted route list contains nothing that
names it. Wiping a hosted deployment means running `reset` against its data
directory from a machine that can reach it, not a request to the server
itself.

## Driving it by hand

`ironroad-qa` is built for this; these are the same calls it makes, if you
want them in a terminal. `$K` is the dev `HEVY_WEBHOOK_SECRET`.

```
B=https://ironroad-dev.fly.dev
# The exercise library the scorer matches against. Once is enough.
curl -X PUT -H "Authorization: $K" -H 'Content-Type: application/json' \
     --data-binary @qa/fixtures/exercise-templates.json "$B/dev/hevy/exercise-templates"
# A workout, then the same webhook route Hevy fires on production.
curl -X POST -H "Authorization: $K" -H 'Content-Type: application/json' \
     --data-binary @qa/fixtures/full-body-a.json "$B/dev/hevy/workouts"
curl -X POST -H "Authorization: $K" -H 'Content-Type: application/json' \
     -d '{"workoutId":"<id>"}' "$B/webhooks/hevy"
# Did it land?
curl -H "Authorization: $K" "$B/dev/ingest/<id>"
```

## Playing as somebody made up

Sign-in is switched on here (`IRONROAD_SIGN_IN = "friends"` in `game/deploy/fly.dev.toml`)
and still off on the live server. The three shared keys go on working beside it.

A stand-in for Apple, in `Sources/IronroadQA/StandInApple.swift`, signs notes for
people whose identifier begins `test.`. Its key is made each time the server
starts and is never saved, so a note stops working when the server restarts. It
can never be part of the live server: `StandInAppleTests` fails if it ever is.
Apple's own keys are accepted beside it, so a real iPhone can sign in here too.

Save this as a file and run it with the server's address and the webhook secret
in the environment. It prints two words the first time. Let them in with
`python3 scripts/player_accounts.py`, choosing `test`, and run it again for the
player's own keys.

```python
import hashlib, json, os, urllib.request

server, secret = "https://ironroad-dev.fly.dev", os.environ["K"]

def post(path, body=None, **headers):
    request = urllib.request.Request(server + path, json.dumps(body).encode() if body else b"", headers, method="POST")
    return json.load(urllib.request.urlopen(request))

challenge = post("/auth/apple/challenge")
nonce = hashlib.sha256(f"{server}\n{challenge['nonce']}".encode()).hexdigest()
note = post("/dev/apple/note", {"subject": "test.sam", "nonce": nonce}, Authorization=secret)
print(post("/auth/apple/sign-in", {"schemaVersion": 1, "ticket": challenge["ticket"],
                                   "identityToken": note["identityToken"]}))
```

The account commands go by this server's own clock, so they still agree with it
after the clock has been moved on. The ten minutes a note lasts are real minutes.
Made-up people have no gym sessions of their own until each player has their own
Hevy key (`pl-hevy-per-user`).

`python3 tools/connection/reviewer_code.py` does the same for Apple's reviewer and
puts a setup code for that player on the clipboard
([A friend comes in](a-friend-comes-in.md#apples-review)).

**Deploy this version before using the commands here.** The server's program from
before 27 December 2026 does not know them and would try to start a second server.

## Why XP reads as zero at first

Earned XP is held at zero while its Energy outcome is pending, and the outcome
stays pending for 24 hours unless the phone finalises it. This is production
behaviour, not a fault: `readTotals` multiplies earned XP by a projection that
is `0.0` for a pending outcome.

The clock is the way through it. Advance past the grace period and the sweep
settles the outcome:

```
curl -X POST -H "Authorization: $K" -H 'Content-Type: application/json' \
     -d '{"seconds":90000}' "$B/dev/clock/advance"
```

Verified on the day it was deployed: a fixture workout scored 13,563.9 XP
across 9 skills, invisible until the clock moved 25 hours, then visible on
`/skills` within ten seconds.

## What it cannot do

- **Reach Hevy.** No key, and the build gate refuses one.
- **Touch production.** Different app, different volume, different
  credentials. Nothing on this machine can write to the real ledger.
- **Receive workouts on its own, unless production is told to copy them.** The
  copying is built and off. Until it is switched on, workouts arrive only by
  hand, through the `/dev` routes above.

## Copies of real workouts

With both of its settings on the live server, production sends each of the
owner's Hevy workouts here once it has scored it: first the workout, then the
same call Hevy makes. "Copy workouts to the dev server" in
`docs/operations/production-runbook.md` says how to switch it on and off.

- Only a workout that production scored is copied. One logged in Ironroad, one
  that finished while Hevy was switched off, another player's, and a later
  change to a workout are not.
- A copy that fails is not sent again. Production logs `Could not forward a
  workout to the dev server` and carries on. Send that one by hand.
- The exercise library is not copied. Give this server the exercises first (the
  first call under "Driving it by hand"), or a copy will not score as the
  original did.
