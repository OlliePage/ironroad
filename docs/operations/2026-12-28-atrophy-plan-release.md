# Atrophy joined to the plan: release of 28 December 2026

**Server v52 has been live since 13:46 on 28 December 2026, and TestFlight build 3629 (version 0.2.0) with the testing group since 14:06.**
Both are built from master `34d117c88` and went out from the M5 Mac mini. The server is the image that the rehearsal checked.

## Authority and scope

- Ollie, 28 December 2026, on the canvas page "Atrophy and your plan": "Build it". The decision is in
  `docs/superpowers/specs/2026-12-28-atrophy-plan-design.md`. Pull request 512.
- What a player notices: Home's Atrophy box holds only skills in atrophy. A suggested workout opens a page with what it levels up, saves and
  leaves, on any of the next seven days, and goes into the plan or starts in Train. "Fading" and "decay" are called atrophy everywhere.
- No migration. `GET /forecast/holding` now takes a day; older apps send none and get what they had.

## Checks

- Rehearsal `v52` on a copy of the live data passed, and going back to v51 was proven on it.
- After the deploy: "Post-deploy check passed". Without a key `/health` answers 200 and `/forecast/holding` answers 401.
- Every package, iPhone and Watch test passed in the resumed run.
- Played by hand on an iPhone 17 Pro and an iPad simulator against a practice server, and compared with the approved pictures.

Not checked: the live `/forecast/holding` with a key, a real iPhone or iPad, and the Watch and widget words on screen.

## What went wrong

- The first run of the app's half stopped after 14 minutes, on
  `PhoneWorkoutPresentationTests.testFullScreenOutcomeKeepsForegroundReadsActive`: the total level was still 16, not 17, 0.6 seconds after the
  notice. The Mac's load average was over 70. The same build passed it five times out of five alone, and again in the resumed run, so it is
  taken for a timing slip. The slip was not reproduced on purpose, and the test still has its fixed wait.
- Build 3629 heads this day's entry in What's new "Server v51". The label was put right after the build, so the next build has it.

## Times

Started 13:31, server live 13:46, in testing 14:06: 35 minutes, 15 over the limit. The first, failed run took 14 of them.
The resumed run took 18 min 40 s: tests and archive 12 min 26 s, export 33 s, upload 2 min 19 s, Apple 3 min 14 s.

## Rollback

- **The server, to v51:** `fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-7c918542e172 --only-machines 7811d23eb2e278 --ha=false --strategy immediate`.
  Build 3629 is written to work with v51, without level ups or planned cards; that pair has not been run together.
- **The apps:** an older build gets its old answer from v52.

The isolated Machine `8747091a0dd748`, its volume `vol_vzgkmg7p56d22gxr` and the folder `ironroad-rehearsals/v52` are kept until the drill is
signed off. The upload's receipt is in `MacOffload/Development/Scratch/ironroad/testflight/runs/20261228T133115Z-cc15f18f/`, on the Mac only.
