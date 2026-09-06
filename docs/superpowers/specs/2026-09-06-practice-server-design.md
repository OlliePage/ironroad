# The practice server — design

**Date:** 2026-09-06 · **Status:** proposed, for Ollie to approve
**Decided by Ollie in this session:** Hevy speaks to the real server only; the
real server passes a copy of each workout to a practice server; a separate
instance of the app talks to the practice server.

## The problem

There is one server and one database, and it holds the training history that
can never be recomputed. So there is nowhere to try anything. The QA rig
solves that on a desk — a second server on a movable clock, wipeable, driven
by a command-line tool — but it only runs while a Mac is running it, and it is
fed by workouts captured by hand in advance. Ollie wants to finish a session
in the gym and watch it arrive somewhere he is free to break.

## Why the obvious answer does not work

Hevy's delivery carries a workout id and nothing else; the server then calls
Hevy back for the workout itself. The practice server cannot make that call:
`ironroad-qa-server` holds no Hevy key by construction, and `scripts/test.sh`
fails the build if anything under `Sources/IronroadQA` or
`Sources/ironroad-qa-server` so much as names `api.hevyapp.com`. That gate is
the QA rig's central promise, and this design does not touch it.

Pointing Hevy at both servers was considered and rejected as a dependency on
something unverified: the webhook is registered by hand in Hevy's developer
settings, their public API exposes no webhook management, and whether a second
subscription is allowed at all is unknown. A design should not rest on that.

## The shape

```
  Hevy ──"workout 4821 is done"──▶ production
                                      │ fetches 4821 from Hevy, scores it,
                                      │ writes XP        (unchanged, authoritative)
                                      │
                                      └──a copy of the fetched workout──▶ practice
                                                                            │ scores it
  real app ──reads──▶ production        practice app ──reads──▶ practice ────┘
```

Production keeps the only Hevy key and the only webhook registration. It
forwards what it has already fetched, so the practice server needs no key, no
Hevy call, and no change to the isolation gate.

## What already exists

Most of the receiving half is built. `QADevRoutes` already mounts
`POST /dev/hevy/workouts`, which writes a workout body into the fixture stash,
and `GET /dev/ingest/:workoutID`, which drives that stashed workout through the
real webhook, the real scorer and the real ledger. A stashed workout reaches XP
by exactly the path a live delivery does. Forwarding is therefore two calls
against routes that already exist, not a new ingest path.

## What has to be built

1. **A forwarder in production.** Once a workout is fetched and its scoring
   transaction has committed, post the fetched body to the practice server's
   stash route, then call its ingest route.
2. **The practice server as a Fly app.** `ironroad-qa-server` binds a
   configured host and terminates TLS itself with a self-signed certificate for
   `localhost`. On Fly it needs the platform's certificate and `0.0.0.0`.
3. **Hardened `/dev` authentication.** These routes were written for loopback.
   On the public internet they need a credential of production strength and a
   refusal that does not distinguish a wrong key from a missing one.
4. **A second app instance** (Ollie's choice), so the practice app sits beside
   the real one on the phone rather than the real one being re-pointed: its own
   bundle id, its own Keychain, its own icon.

## The rules this must not break

- **Production must not notice.** The forward is fire-and-forget: it happens
  after the scoring transaction has committed, its failure is logged and never
  retried into the real ledger, and a slow or dead practice server can neither
  delay the acknowledgement Hevy waits five seconds for nor fail an ingest. If
  the forward can ever change production's outcome, the design is wrong.
- **The isolation gate stays exactly as written.** The practice server gains no
  Hevy key, and the grep that proves it stays empty.
- **The `/dev` routes stay out of the production binary.** `ironroad-server`
  does not link the target that defines them, and
  `ProductionRouterDevRoutesTests` pins that. Deploying a second app does not
  change it; that app is the other binary.
- **No state pokes.** The practice server reaches every state by replaying a
  real workout through the real scorer. This adds a new *source* of workouts,
  never a new way to invent one.

## What it costs

A second always-on Fly machine and its volume. A production code path that
talks to a non-essential external service, which is the part most likely to
cause a subtle problem and the whole reason for the fire-and-forget rule.
Developer routes reachable from the internet, mitigated but not removed by a
credential. And, if the second app instance is built, an app id and signing
setup to keep alongside the real one.

## What this does not decide

Whether the practice server later gets its own Hevy key so it can pull history
on demand. That is the backfill tool, and it carries a different cost: it would
end the isolation guarantee outright. The two decisions stay separate.

## Open, for Ollie

- **A second app, or re-point the one app?** This assumes a second app, which
  is what he asked for. Re-pointing is free and immediate; a second app costs an
  app id, a signing profile and an icon, and gives both worlds at once on one
  phone.
- **Wiping.** `reset` exists for the local rig. A hosted one needs the same,
  reachable from the phone, and that is a destructive route on the public
  internet.
