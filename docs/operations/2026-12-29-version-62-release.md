# A walk is walked: version 62, 29 December 2026

**Version 62's server has been live since 09:38:29 on 29 December 2026.** It runs the image built and rehearsed from `df9a30cef`.
**Its app is build 3659**, on TestFlight since 10:01:24.
Both halves are made from the same commit. The M4 Mac mini sent both.

## What is new

- **The walk (777).** On an outdoor walk the traveller walks, with twelve drawings of his own, and so does the ghost. Until now both ran slowly.
- **A steadier test (779).** The one that stopped version 61's app once.

No migration and no new setting.

## Authority

Ollie, 29 December 2026: "Yes" to a proper walk, and "I don't like waiting, so let's get started on it immediately".

## Checks

- **Rehearsal `v62`** on a copy of the live data passed, from snapshot `vs_LN67gkbz4llNfeLwYoM4`. 34 routines and 9 plans were compared; none moved. The two XP
  logs agreed for each account. It took four minutes, because Fly's larger builder had compiled the server beforehand with `fly deploy --build-only --depot=false`.
- **Going back to version 61 is proven** on the same copy:
  `fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-cbfab9e5c47c --only-machines 7811d23eb2e278 --ha=false --strategy immediate`
- **A fresh snapshot** was taken 24 seconds before the deploy began: `vs_6Pw7eYM2DxxPUOwR3wRb`. Both are kept for 14 days.
- **After the deploy** the check passed. The server runs the rehearsed image, `sha256:e672b59912afde41aa27b15e84eca29cc7cd1b3f03b296a6223755404ed7fc15`. `/health` answers 200,
  `/auth/apple/challenge` 200, and `/skills` without a sign-in 401.
- **Before the merge, on the M5:** iPhone, Watch and package compiled; 29 tests passed; one outdoor walk on a simulated iPhone was filmed from START to the finish.
- **The app's whole check** passed at the first try, on iPhone and Watch (617 Watch tests, the resend test among them), and so did the package tests. From
  the start of the app's run to TestFlight took 28 minutes, 10 of them upload and Apple.

**Not checked:**

- A walk on a real iPhone or Watch. The Watch's road and the iPad with the new walk were compiled and not looked at.
- `make app-check-full`.
- The notice of a new version could not be sent: this Mac has no push set-up.
