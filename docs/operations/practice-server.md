# The practice server

A second copy of Ironroad's server that you are free to break, deployed
2026-09-06. Same code as production, different binary: it runs
`ironroad-qa-server`, which holds no Hevy key and cannot get one — the build
fails if its code so much as names Hevy's address.

- **Address:** `https://ironroad-practice.fly.dev`
- **Fly app:** `ironroad-practice`, region `lhr`, one machine, always on
- **Volume:** `ironroad_practice_data`, 1 GB, mounted at `/data`
- **In the phone:** Settings, then the World picker, then Practice

The design and the reasoning behind it are in
`docs/superpowers/specs/2026-09-06-practice-server-design.md`.

## What is deployed

`Dockerfile.practice` and `fly.practice.toml`, alongside production's own
`Dockerfile` and `fly.toml`. Deploy with:

```
fly deploy --config fly.practice.toml -a ironroad-practice --remote-only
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

## Its credentials are its own

Five secrets, none shared with production, all generated fresh at deployment:
`HEVY_WEBHOOK_SECRET`, `READ_API_KEY`, `APP_WRITE_API_KEY`,
`NOTIFICATION_WRITE_API_KEY`, `BODY_MASS_KG`. Rotate one with
`fly secrets set NAME=value -a ironroad-practice`.

The webhook secret is also what the seven `/dev` routes require, sent verbatim
in `Authorization`. A missing key and a wrong key are both a bare 401.

## Driving it by hand

`ironroad-qa` is built for this; these are the same calls it makes, if you
want them in a terminal. `$K` is the practice `HEVY_WEBHOOK_SECRET`.

```
B=https://ironroad-practice.fly.dev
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
- **Receive workouts on its own.** Until the forwarder lands
  (`pl-practice-forwarder`), workouts arrive only by hand, through the
  `/dev` routes above.
