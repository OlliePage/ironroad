# The level and what comes next under a plank's ring: release of 28 December 2026

**TestFlight build 3631 (version 0.2.0) has been with the testing group since 15:12 on 28 December 2026.** It was built from
master `34ad1761d` on the M5 Mac mini. The server did not change: it is still v52, from `34d117c88`.

## Authority and scope

- Ollie, 28 December 2026: "If you can fit in all the other components and it looks nice, then fine", "Better to use a space than not
  use a space", and "Can you make sure that the avatars or sprites, or whatever you want to call them, remain sharp at the iPad
  resolution as much as the iPhone?"
- What Ollie notices: the level and what comes next under a hold's ring, sharp exercise pictures, and pages that slide out from behind
  the bar. [The note to Ollie](2026-12-28-train-hold-cards-note.md) says what to try. Pull requests 510, 514 (another session's) and 522.
- Only the owner has Train. The pictures and the sliding pages are everybody's. No migration, and no change of the server's.

## Checks

- Every package, iPhone and Watch test in the upload run passed.
- A real run of holds on an iPhone simulator against a practice server: a hold that logged itself, HOLD LONGER, a false start that logged
  nothing, Stop, and the app closed in the middle of a hold.
- The ten hold screens were compared with their drawings by an agent that had built none of them.
- Tabs pressed quickly on the joined build: always the right page.

Not checked: a real iPhone or iPad; the XP to go seen moving in the running app, because the practice exercise pays none (package tests
hold it); and the last step of `testAHoldLogsItself`, whose button's name was out of date and is corrected but not run again.

Known: Home pressed while another page is still sliding shut fades in instead of sliding up. A mend is being made.

## Times

Two runs. The first started at 14:18 and stopped at 14:32 with nothing uploaded: the sharper pictures had made each exercise row on iPad
two points too high, and `pairsAsHighAsDrawn` caught it. That suite had not been run before the merge, and should have been, because it
measures what was changed. The second started at 14:35 and was in testing at 15:12: 37 minutes, over the limit of 20 because Apple took
17 min 46 s instead of the usual three to six minutes.

| Stage | Time |
|---|---|
| Checks and packages | 24 s |
| Tests and archive | 16 min 17 s |
| Export and checks | 30 s |
| Upload | 2 min 13 s |
| Apple's processing | 17 min 46 s |

Ten branches were being written on the same Mac meanwhile, with one build at a time beside the release.

## Rollback

- **Only the tab:** set `IRONROAD_TRAIN_PARTS` to nothing in `fly.toml` and deploy, as "Train: take the tab away with its switch" in the
  production runbook says.
- **The apps:** build 3629 works with v52, and has the empty space under the ring.

The upload's receipt is in `MacOffload/Development/Scratch/ironroad/testflight/runs/20261228T143458Z-bc59f1ea/`, on the Mac only.
