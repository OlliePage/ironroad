# Server v51 and the new forge: release of 28 December 2026

**Server v51 has been live since 11:34 on 28 December 2026.** It was built from master `7c918542e` on the M5 Mac mini.
The apps are **TestFlight build 3626** (version 0.2.0), from master `81d745dbd`, available from 11:56 that day.

## Authority and scope

- The forge: every muscle lands its own hammer blow. Ollie approved its design in its own session. Pull requests 497 and 505.
- When two apps record the same run, Ironroad asks before the second one counts. Pull request 494.
- Hidden until running is switched on: a run's distance kept every ten seconds with its pauses (494, 498), and older Apple Health workouts
  sent once, to race and with no XP (500).
- One migration, `v97-activity-track`: a new, empty table.

## Checks

- Rehearsal `v51` on a copy of the live data passed at the first attempt. The snapshot is `vs_VoNZln7GRjjoFz644j4oD`. Going back to
  v50 is proven on it.
- Pull request 500 stops outings from before a player's first workout ticking diary tasks. On the copy it leaves out none of the 16 that
  are stored, so nobody's diary changes.
- After the deploy: "Post-deploy check passed". Without a key `/health` answers 200, and `/skills`, `/equipment`, `/train`, `/workouts`,
  `/energy/reading`, `/diaries` and `/activities/history` answer 401.
- The app release ran every package, iPhone and Watch test before it uploaded, and all passed. That includes
  `testActualRootWorkoutXPTwoLinePlacementAndExpiry`, which had failed twice and now waits for its line to arrive.
- Its first run, build 3625, stopped at 11:33 on two scans of the forge's iPad page, before anything was uploaded. The headline's comma
  could have been too large for its letters. The other was a name the scan mistook for a figure. Pull request 505 mended both.

Not checked: a second copy of a real run on the live server, the forge on a real iPhone or iPad, and older workouts from a real Health history.

## Times

The server took 9 minutes from its snapshot to the last check. The app took 20 minutes from the start of its second run to TestFlight, and
22 with the notices. The run that stopped cost 8 more: the scans take about a minute and had not been run first. The runbook now says to.

## Rollback

- **The server, to v50:** with Docker quit, from a checkout at `7c918542e`:
  `fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-98c59999afb7 --only-machines 7811d23eb2e278 --ha=false --strategy immediate`.
- **The apps:** build 3624 works with v51 and has the older forge.

The isolated Machine `84ed540ad50008`, its volume `vol_4qoynx70el803q8r` and the folder `ironroad-rehearsals/v51` are kept until the drill is
signed off.
