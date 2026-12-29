# Delete for good, stretches and visitors: Server v59 and build 3655, 29 December 2026

**Server v59 has been live since 06:37:50 on 29 December 2026.** It runs the image built and rehearsed from `eca47893b`.
**TestFlight build 3655 (version 0.2.0) has been with the testing group since 06:46:58 that day.** It was built from master `abbc37b32`.
Between the two only tests, a check script and cards changed. The M4 Mac mini, the one with the 1 TB drive, sent both. What Ollie can try is in
[the note](2026-12-29-night-2-note.md).

## Authority and scope

- Ollie, 28 December 2026: "you can decide and ship", keep Delete, and whatever is merged goes out switched on.
- One release in place of two: batch 5, and pull request 739, which switches on stretches and five visitors.
- Two migrations, `v119` and `v120-journey-fork`.
- The world, its fights and its shop are in it and stay closed until the 3D world is finished. Nobody but the owner can sign in.

## The try that stopped

The first try, from 05:44, found two package tests out of date: one lists who may write worn gear, the other the words of a notice's title. Pull request
756 mended both. The second try, from 06:13, followed the first and left out only the app suites that had passed there. The live server was not touched
until the second.

## Checks

- **Rehearsal `v59`** on a copy of the live data passed, from snapshot `vs_LN67gkbz4llNf9wv4oNaz`. 34 routines and 9 plans were compared; none moved.
- **Going back to v58 is proven** on the same copy.
- **The new Delete, on a throw-away copy.** Four workouts were deleted. What the page said would go is what went, within 1 XP, and levels, purse and
  bests agreed. 51 tables that a deletion must not touch had not changed.
- **v58 reads a copy that v59 has upgraded:** it shows the Log and deletes nothing.
- **A fresh snapshot** was taken 47 seconds before the deploy began: `vs_vYL9jRyoOQQYCM459g74`. Both are kept for 14 days.
- **After the deploy** the check passed. The server runs the rehearsed image, `sha256:d1cc882b9eed9e351d1a38a26a0b8d9deb91e0eb580d9ee65625efb165688a5f`.
- **App Store Connect** took the build and shows it as ready for the testers.

**A false alarm, and its cause.** On the practice copy the phone's XP stood 84,314 above the stored records. The practice settings held a made-up body
weight, which prices workouts older than the first weigh-in. With the weight on record the two are 3 XP apart and all five levels compared agree. The live
server was not asked itself; its stored fading rows match the recorded weight. The rehearsal now takes the weight from the copy (Server v60).

**Not checked:**

- Anything on a real iPhone, iPad or Watch.
- The live reads that need a key.
- `make app-check-full`.

**The notice to players' phones was not sent.** This Mac has not had its one-time push setup ([app updates](app-updates.md)).

**Known:** a deleted workout gets nine random loot numbers back when XP is worked out again. Nobody sees them and they give nothing. Mended in v60.

## The way back

Only until the first workout is deleted in build 3655, because v58 does not know that kind of deletion. After that, mend forward. Until then, with
v58's own settings:

`fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-0d200529f017 --config .git/ironroad-rehearsals/v59/v58.toml --only-machines 7811d23eb2e278 --ha=false --strategy immediate`

## Times

The second try took 33 minutes from its start to TestFlight; the limit is 20. The tests took 20 of them. The upload took four and a half minutes and
Apple's side as long again.
