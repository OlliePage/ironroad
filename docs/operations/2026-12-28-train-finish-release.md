# The finish pays out: release of 28 December 2026

**TestFlight build 3623 (version 0.2.0) has been with the testing group since 10:18:35 on 28 December 2026.** It was built from
master `883bbbb71` on the M5 Mac mini. The server did not change: it is still v50, from `98c59999a`.

## Authority and scope

- Ollie, 27 December 2026: "Let's try and deliver a slice at a time so that the user can benefit from incremental test
  flight upgrades, so they can sort of see it and play test it and give feedback".
- What Ollie notices: after Save, a workout logged in Ironroad pours its XP into its skills on the page it was saved from, on
  iPhone and iPad. [The note to Ollie](2026-12-28-train-finish-note.md) says what to try. Pull requests 487 and 496.
- Only the owner has it, as with the rest of TRAIN. No migration, and no change of the server's.

## Checks

- Every package, iPhone and Watch test in the upload run passed.
- A whole lift was played on an iPad simulator against the practice server: 5,639 XP shown, 5,638.9 gained.
- All 12 screens were compared with their boards by somebody who had built none of them, and match.
- The app closed straight after Save: the result came once it was opened again, and poured once. This ran after the release, on the
  rest road's code, with `IronroadJourneyTests/testTheAppClosedBeforeTheResult` on an iPhone simulator.

Not checked, because it needs Ollie's keys or devices: a real workout on the live server, and anything on a real iPhone or iPad.

## Times

| Stage | First run | Second run |
|---|---|---|
| Start | 09:34:26 | 09:52:23 |
| Tests and archive | stopped at 09:43:46 | 19 min 16 s |
| Checks, export, waiting | | 1 min 5 s |
| Upload | | 2 min 41 s |
| Apple's processing | | 3 min 11 s |

26 minutes from the second start to TestFlight, six over the limit, and 44 from the first. Two causes:

- **The first run failed on three scans** that read the source and the audit register: undrawn commas on the new page, and a
  register that still named deleted screen tests. Nothing had been uploaded. The scans take a minute and nobody had run them on the
  branch. From now on `swift test --filter 'Scan|Register'` runs before a branch that touches the apps is merged.
- **Tests and archive took 19 minutes, not 13,** because another branch was built and tested on the same Mac meanwhile. Nothing
  else is built while a release runs.

## Rollback

- **Only the tab:** set `IRONROAD_TRAIN_PARTS` to nothing in `fly.toml` and deploy, as "Train: take the tab away with its switch" in the
  production runbook says.
- **The apps:** build 3621 works with v50, and shows the older result page after Save.

The upload's receipt is in `MacOffload/Development/Scratch/ironroad/testflight/runs/20261228T095223Z-119f17f3/`, on the Mac only.
