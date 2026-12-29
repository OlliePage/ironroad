# Five folders, and every Train screen as drawn: version 63, 29 December 2026

**Version 63's server has been live since 11:23:19 on 29 December 2026.** It runs the image built and rehearsed from `2155e07bc`.
**Its app is build 3661**, on TestFlight since 11:41:41, made from `69e0effd0`. The two commits differ only in tests, records and two generated
reports: nothing that the server is built from. The M4 Mac mini sent both.

## What is new

- **The repository is in five folders (784):** `app`, `game`, `design`, `docs` and `tools`. Players see nothing of it.
- **A run paused or stopped early shows all five skills (783).** The fifth stood half under the next Kinetic's card.
- **Every Train screen is signed off against its drawing (783):** 2,078 lines match and 39 are agreed.

No migration and no new setting.

## Authority

Ollie, 29 December 2026: "Finish the screens", then "version 63 and everything else can be released and be on a restructured repository
that's been tidied up. Let's make sure it goes through".

## Checks

- **Rehearsal `v63`** on a copy of the live data passed, from snapshot `vs_kZYeQwVj4qqZU72VgQgDK`. No routine's estimate moved and nothing differed. It took 28
  minutes: the move changed the path of every file, so the server was compiled from nothing on Fly, and this time not beforehand.
- **Going back to version 62 is proven** on the same copy:
  `fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-df9a30cefce8 --only-machines 7811d23eb2e278 --ha=false --strategy immediate`
- **A fresh snapshot** was taken 42 seconds before the deploy began: `vs_70QmG5PBpKK0U9jD1lj73`. Both are kept for 14 days.
- **After the deploy** the check passed. The server runs the rehearsed image, `sha256:55a650745d7e5aaabfb49420339b335d31b7477a32a5628a55c2fa77287e529c`. `/health` answers 200,
  `/auth/apple/challenge` 200, and `/skills` without a sign-in 401.
- **The app's first run stopped at 11:11** on 17 package checks with three causes, all left by the move (786). The app had been archived, and every
  iPhone and Watch test had passed. The second run followed the first and
  passed: all the package tests (12 runs, none failed), and on iPhone and Watch everything but the 160 suites and journeys that had passed 20 minutes before.
  It took 28 minutes, 10 of them upload and Apple.

**Not checked:**

- A whole check of the app in one run. The two runs together make one.
- Version 63 on a real iPhone, iPad or Watch.
- `make app-check-full`.
- The notice of a new version could not be sent: this Mac has no push set-up.

## After the release

The two generated calibration reports named their note one folder too high. The code that writes them is among the files the server is built from,
so it was mended after the release, with this record.
