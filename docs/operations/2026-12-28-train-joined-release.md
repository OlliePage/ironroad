# Train, joined: release of 28 December 2026

**TestFlight builds 3638 and 3634 (version 0.2.0) reached the testing group on 28 December 2026.** They hold the same app code, master
`f5da28b69`. The M5 Mac mini sent 3638 and the M4 Mac mini sent 3634, side by side. Apple lists 3638 at 18:40 and
3634 at 18:43; 3634 was ready at 18:48. TestFlight offers the higher number, so **3638 is the one to install.**

The server did not change: it is v53, from `9caa1934e`, live since 16:19 that day.

This record also covers **build 3632** (lifts in Apple Health), from master `0856d4764`, with server v52 from `34d117c88`. It was not
recorded at the time.

## Authority and scope

- Ollie, 28 December 2026, moving the work to the M4: "First job: get the app onto TestFlight."
- Build 3632: a workout saved in Train is also written to Apple Health. Pull request 524.
- These builds: every finished part of Train, joined. The locked iPhone, records, which workouts count, the drawn bar, runs and ghosts,
  lifting and saving on the Watch, your own routines, swap and add. Pull requests 531, 533, 534, 535, 540 and 546.
  [The note to Ollie](2026-12-28-train-joined-note.md) says what to try.
- `IRONROAD_TRAIN_PARTS` is `lift,run,lockScreen,watch`, for the owner alone.
- Migrations `v98-workout-sources` and `v99-train-routine` came with server v53, rehearsed on a copy of the live data.

## The runs that stopped

Nothing was uploaded by any of them, and no player saw anything.

1. **27 December, 18:39, M4.** One second into its tests: the compiled apps would have gone to the 1 TB drive, where simulators hang.
   The app check now picks the Mac's own disk by itself.
2. **28 December, 17:16, M5.** Two checks. The Hevy switch was never missing: it is under the fold, and iOS reads the row as a switch
   where the test looked for a button. And a long exercise name jumped from one line to two as the list of exercises loaded, which was real
   and is mended. Pull request 540.
3. **28 December, 17:42, M4.** Five Watch tests, after everything on the iPhone had passed. Their practice result had an ID and an order of
   skills that the app refuses, and their clock moved before the page had begun its timer. The app was right. Pull request 546, from the M5.

## Checks

For build 3634, whose run is the one this record's writer saw:

- Every package and server test, 273 of the older iPhone tests and the newer suites beside them, two iPhone screen tests, and 503 Watch tests passed on that commit.
- The mended Hevy switch and the exercise name beside Swap were tried on an iPhone 17 Pro simulator before the merge.
- Without a key the live server answers `/workout-sources` with 401 and `/health` with 200.

For build 3638: Ollie passed on its session's words, "It passed every test and uploaded: build 3638 reached Apple at 18:24." App Store
Connect shows it valid and in testing. Its own receipt is on the M5. That it is the same commit is worked out, not read from a receipt: no app
code reached master between the 18:05 mend, which its tests needed, and its upload.

**Not checked:** a real run or walk; the Lock Screen's +15 s, -1 and +1 with the app closed; the Dynamic Island; a lift from a real Watch;
the finish of a run on an iPhone; and most of the new screens against their drawings, which is card `qa-train-compare`. The notice to
players' phones was not sent for 3634, because this Mac has not had its one-time push setup. Whether 3638's was is not known here.

## Times

| Stage of build 3634 | Time |
|---|---|
| Checks and packages | 22 s |
| Tests and archive | 27 min 24 s |
| Export and checks | 46 s |
| Upload | 4 min 20 s |
| Apple's processing | 8 min 15 s |

41 minutes from start to testing, twice the limit. For its first 12 minutes another branch was compiling on the same Mac, which has 16 GB.
The builders' line on this Mac now lets nobody start during a release, but a build that has begun is not stopped.

## Rollback

- **One part:** take its name out of `IRONROAD_TRAIN_PARTS` in `fly.toml` and deploy, as "Train: take the tab away with its switch" in the
  production runbook says.
- **The server, to v52:** proven in the rehearsal. The command is in `docs/handover/2026-12-28-train/README.md`.
- **The apps:** build 3632 works with v53, without the parts that are new here.

The receipt of 3634 is in `Scratch/ironroad/testflight/runs/20261228T180714Z-61e517a4/` on the M4.
