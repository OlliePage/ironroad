# Rowing pays the muscles it uses: version 64, 29 December 2026

**Version 64's server has been live since 17:18:03 on 29 December 2026.** It runs the image built and rehearsed from `4ad19f497`.
**Its app is build 3664**, made from the same commit, on TestFlight since 17:28:02. The M4 Mac mini sent both.

## What is new

- **Rowing (798).** A new row shares the same muscle XP by weight: quads 30 per cent, back 25, glutes 20, hamstrings 10, and biceps, core and
  calves 5 each. The studies are in [the research note](../research/2026-12-29-rowing-muscles.md).
- **Scoring version 10.** Everything new is stamped with it. What was saved before keeps its stamp and its XP.

No migration and no new setting.

## Authority

Ollie, 29 December 2026: "yes" to releasing version 64, told that there is no easy way back once something new is saved.

## Checks

- **Rehearsal `v64`** on a copy of the live data passed, from snapshot `vs_0R0Dl53KJYYRUM8gmeDK`.
- **A fresh snapshot** was taken about two minutes before the deploy: `vs_P2NZjagm5662U4jvqmOw`. Both are kept for 14 days.
- **After the deploy** the check passed. The server runs the rehearsed image,
  `sha256:ef13402844fa84700f3a31d7da9cf90f30e051ca0b8275a249ea9572633aad1f`. `/health` answers 200, a POST to `/auth/apple/challenge` gives a
  challenge, and `/skills` without a sign-in 401.
- **The app's tests** for a release and the package tests passed.

## Going back

The rehearsal proved that version 63 starts on this data and leaves it as it was, **but only while nothing is stamped 10**. Version 63 does not
know scoring version 10 and cannot read what carries it. Once anything new is saved, mend forwards, or restore the fresh snapshot and lose what
came after it. Until then:
`fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-2155e07bce06 --config game/deploy/fly.toml --only-machines 7811d23eb2e278 --ha=false --strategy immediate`

## What went wrong

Both halves were started at 16:42 from a Claude session's connection to the Mac, which closed at 16:59 and stopped them. Nothing live had been
touched. They were resumed at 17:01 in a session of their own (`setsid`), which that connection cannot stop. Start them so from the first.

**Not checked:**

- A row on a real rowing machine, and how eight skills look on the result page.
- Version 64 on a real iPhone, iPad or Watch.
- `make -C tools app-check-full`.
- The notice of a new version could not be sent: this Mac has no push set-up.
