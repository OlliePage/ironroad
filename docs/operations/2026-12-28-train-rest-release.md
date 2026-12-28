# Rest on the road: release of 28 December 2026

**TestFlight build 3624 (version 0.2.0) has been with the testing group since 11:21:05 on 28 December 2026.** It was built from
master `700db5778` on the M5 Mac mini. The server did not change: it is still v50, from `98c59999a`.

## Authority and scope

- Ollie, 27 December 2026: "Let's try and deliver a slice at a time so that the user can benefit from incremental test
  flight upgrades, so they can sort of see it and play test it and give feedback".
- What Ollie notices: two seconds after a set the road opens and grows lighter as the rest runs out, with what the next set needs lying
  on it, on iPhone and iPad. [The note to Ollie](2026-12-28-train-rest-note.md) says what to try. Pull request 493.
- Only the owner has it, as with the rest of TRAIN. No migration, and no change of the server's.

## Checks

- Every package, iPhone and Watch test in the upload run passed.
- A whole workout with its rests was played on an iPhone simulator against the practice server (`IronroadJourneyTests/testRestsOnTheRoad`), before
  the last four mends to the drawing. After them the seven tests of the road's screens passed.
- All 17 screens were compared with their boards. Somebody who had built none of them judged ten, and found a shadow drawn twice and a
  hairline across the upright iPad; both were mended. The lead alone judged the other seven.

Not checked: a real iPhone or iPad; the sets coming back by themselves after Ready on an iPad, which only a unit test covers; and the older
journeys that were changed to stay on the sets.

## Times

| Stage | Time |
|---|---|
| Start | 10:49:34 |
| Tests and archive | 17 min 39 s |
| Checks, packages, export | 2 min 51 s |
| Upload | 2 min 15 s |
| Apple's processing | 8 min 39 s |

32 minutes in all, 12 over the limit. Apple's processing took five minutes longer than the time before. Tests and archive took 18
minutes, not 13: another branch was compiled and tested on the same Mac for part of it.

## Rollback

- **Only the tab:** set `IRONROAD_TRAIN_PARTS` to nothing in `fly.toml` and deploy, as "Train: take the tab away with its switch" in the
  production runbook says.
- **The apps:** build 3623 works with v50, and shows the clock along the foot in place of the road.

The upload's receipt is in `MacOffload/Development/Scratch/ironroad/testflight/runs/20261228T104937Z-00e28098/`, on the Mac only.
