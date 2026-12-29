# The row report's fixes: version 64.1, 29 December 2026

**Version 64.1 is build 3666, on TestFlight since 19:38 on 29 December 2026**, made from `6b5ab3e6a` on the M5 Mac mini.
**The server did not change:** it stays on version 64, from `4ad19f497`.

## What is new

- **Each skill has its own bar during a run, row or ride (797)**, and the progress bar shows the levels ahead at the present pace.
- **One result page:** who won, the levels before and after each skill, the XP and "Race it again" are together.
- **The ghost is in sight** on the progress bar, and a row no longer speaks of a road.
- **The forge's hammer** lands whole on the metal, and Settings has a Vibration switch.

## Authority

Ollie, 29 December 2026: "Merge and release", for pull request 797 and again for 803.

## Checks

- The release's own tests passed: the package tests, and the app tests for iPhone, a new iPhone and Watch.
- Apple finished with the build, and it accepted the notice to the iPhone.

## What went wrong

The first attempt, at 18:48, stopped at 19:07 with nothing uploaded. Two package tests keep a list of what a device stores, and 797 had
added the Vibration switch and removed a page without changing them. 803 corrected the lists. **Run `BackupListTests` and
`PhoneKeepsPlayersApartTests` on the branch whenever a setting is added or a file that reads one is removed.**

**Not checked:**

- Vibration on a real iPhone. Why his did not vibrate is not proven.
- A row on a real rowing machine with this build.
- `make -C tools app-check-full`.

**Known in this version:** a row stopped at 4,150 m can read "4.150 m" in the result page's heading. 805 corrects it and is not released.
