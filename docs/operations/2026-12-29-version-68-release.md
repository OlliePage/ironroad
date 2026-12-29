# The Watch as a second screen: versions 67 and 68, 29 December 2026

**Version 68's server has been live since 21:26 on 29 December 2026.** It runs the image built and rehearsed from `e34aff4b2`.
**Its app is build 3669**, made from `2f1e06019`, which differs only in the roadmap. It has been on TestFlight since 21:46. The M4 Mac mini
sent both.

**Version 67 is a server alone.** It went live at 20:48 from `30b864c59`. Its app stopped on a test and was never uploaded.

## What is new

- **The Watch is a second screen in a row or a ride (806).** It shows the river, the ghost and the gap, with the heart over them, and the river by
  night with the wrist down. When Apple's shared workout session carries nothing, a second way between iPhone and Watch takes over.
- **Whether the Watch is there (806).** Setting up a workout says "Apple Watch connected". One that drops out is said for six seconds.
- **An iPad and a Watch with no iPhone (809).** The Watch joins the iPad over Bluetooth, once the iPhone has handed it the key.
- **Your own name on the Total level page, and a race heading's comma (805).**

No migration and no new setting.

## Authority

Ollie, 29 December 2026: "66 is out, merge", and then "Release 67". The number became 68 for the reason below.

## Checks

- **Rehearsals `v67` and `v68`** on a copy of the live data passed at the first attempt. The second is from snapshot `vs_mk24mzJBVjjkF93VyLaVR`.
- **After each deploy** the check passed. The server runs the rehearsed image,
  `sha256:4047cc06550446e10ea5624f06ceb97565bc9d4c581dabb503f3750af5b64d08`. `/health` answers 200, and `/skills` without a sign-in 401.
- **The app's tests** for a release and the package tests passed, all of them again for 68.

## Going back

The rehearsal proved that version 67 starts on this data and leaves it as it was. Quit Docker, then, from `e34aff4b2`:
`fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-30b864c59568 --config game/deploy/fly.toml --only-machines 7811d23eb2e278 --ha=false --strategy immediate`

## What went wrong

`PhoneKeepsPlayersApartTests` lists every place that may delete a key that a player's devices share. 809 had added one and not told it, and nobody
had run that test on the branch. Version 64.1 stopped on the same suite the same day. **Run `PhoneKeepsPlayersApartTests` and `BackupListTests` on
the branch whenever something a device stores is added, moved or deleted.** 811 made the test cover the new key.

Meanwhile 805 had changed a file that the server shares, so the app no longer matched server 67, and both halves went out again as 68.

**Not checked:**

- Anything of this on a real iPhone, iPad or Watch. Simulators have no Bluetooth, so the iPad's link has only run against a scripted radio.
- Why Apple's session carried no race to the Watch on 29 December.
- The reads with a key on the live server.
- The notice of a new version could not be sent: this Mac has no push set-up.
