# Folders by hand, and gym machines at START: version 61, 29 December 2026

**Version 61's server has been live since 08:42:31 on 29 December 2026.** It runs the image built and rehearsed from `cbfab9e5c`.
**Its app is build 3658**, made from master `f73dfedb6`, on TestFlight since 09:31:08.
Between the two commits nothing changed that the server is built from. The M4 Mac mini sent both.

## What is new

- Everything in [version 60](2026-12-29-version-60-release.md), which had no app of its own.
- **Folders (771).** Hold a routine and drag it into a folder, or onto New folder. "Move to a folder" stays on a routine's page. Keep one of Push, Pull and
  Legs and the other two stay until they are deleted. The first row of a stretch says "each side" before START.
- **Gym machines (760).** With a treadmill, bike or rower near, START asks whether to join it first.
- **Runs by steps (765).** A treadmill run with the iPhone carried is measured by its steps. Such a track says "steps", which an older server does not know,
  so the server went first.

No migration and no new setting.

## Authority

Ollie, 29 December 2026: the drag and the ready-made routines that stay ("yes"), and "Yes, they may" to our own sessions merging finished, tested work
without a review.

## Checks

- **Rehearsal `v61`** on a copy of the live data passed, from snapshot `vs_YnvZoeYVgjjncLQD3qkX`. 34 routines and 9 plans were compared; none moved. The two XP
  logs agreed for each account. The image took 15 minutes on Fly's larger builder.
- **Going back to version 60 is proven** on the same copy:
  `fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-400714e3a67e --only-machines 7811d23eb2e278 --ha=false --strategy immediate`
- **A fresh snapshot** was taken 57 seconds before the deploy began: `vs_bX5ZMx3Ye11XtPzXwOpq`. Both are kept for 14 days.
- **After the deploy** the check passed. The server runs the rehearsed image, `sha256:0d41b24ffc0cef9e467e9354a60e2c47c1bfc00cb4f68e4c6dc5fef72b92406b`. `/health` answers 200,
  `/auth/apple/challenge` 200, and `/skills` without a sign-in 401.
- **Before the merge, on the M5:** the three pieces compiled together; the drag was tried by hand on a simulated iPhone and by a journey on iPhone and iPad.

- **The app's check** ran from 08:44 to 09:07: 1,827 iPhone tests passed, and 616 of 617 on the Watch. The one that failed, `savedWithoutSignal`, was at fault itself:
  on a busy Mac it moved its practice clock before the Watch had begun to wait. The same run was resumed at 09:08 on the same commit. It left out what had
  passed there, ran the failed suite whole, and passed. Pull request 779 mends the test; the M5 forced the fault, and the old test failed where the new one passes.

**Not checked:**

- Anything on a real iPhone, iPad or Watch. No real treadmill, bike or rower, and no real steps.
- The drag with no signal, while planning a day, or with more folders than fit.
- `make app-check-full`.
- The notice of a new version could not be sent: this Mac has no push set-up.
