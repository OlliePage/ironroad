# Planks that time themselves: release of 28 December 2026

**TestFlight build 3627 (version 0.2.0) has been with the testing group since 12:52 on 28 December 2026.** It was built from
master `8f5b3690a` on the M5 Mac mini. The server did not change: it is still v51, from `7c918542e`.

## Authority and scope

- Ollie, 27 December 2026: "Let's try and deliver a slice at a time so that the user can benefit from incremental test
  flight upgrades, so they can sort of see it and play test it and give feedback".
- What Ollie notices: in Train a plank, side plank or stretch has a ring that fills and logs itself, on iPhone and iPad, and a rest with no
  note can show a checked fact. [The note to Ollie](2026-12-28-train-holds-note.md) says what to try. Pull requests 501 and 502.
- Only the owner has it, as with the rest of TRAIN. No migration, and no change of the server's.

## Checks

- Every package, iPhone and Watch test in the upload run passed.
- Played by hand on an iPhone and an iPad simulator: START and the five-second count, a hold that logged itself, HOLD LONGER, Stop, "Type it",
  and on the iPad a hold that ended while the app was away.
- That found what the tests had not: HOLD LONGER never appeared in a real hold, and two facts would have closed the app at launch.
  Both were mended before the release.
- The hold screens and the older `Stretch` board were compared with their drawings by somebody who had built none of them.

Not checked: a real iPhone or iPad; the XP rising second by second against a server; a fact photographed on iPad; and
the screen test `testAHoldLogsItself`, not run since HOLD LONGER was mended.

## Times

Started 12:30:09, in testing 12:52:00: 22 minutes, two over the limit.

| Stage | Time |
|---|---|
| Checks and packages | 24 s |
| Tests and archive | 15 min 16 s |
| Export and checks | 30 s |
| Upload | 2 min 11 s |
| Apple's processing | 3 min 28 s |

Another branch was built and tested on the same Mac for part of the run, and the load was high.

## Rollback

- **Only the tab:** set `IRONROAD_TRAIN_PARTS` to nothing in `fly.toml` and deploy, as "Train: take the tab away with its switch" in the
  production runbook says.
- **The apps:** build 3626 works with v51, and has the older row of seconds for a hold.

The upload's receipt is in `MacOffload/Development/Scratch/ironroad/testflight/runs/20261228T123009Z-34107cc4/`, on the Mac only.
