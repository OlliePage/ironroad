# Server v51 and the new forge: release of 28 December 2026

**Server v51 has been live since 11:34 on 28 December 2026.** It was built from master `7c918542e` on the M5 Mac mini.
APP_LINE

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
APP_CHECKS

Not checked: a second copy of a real run on the live server, the forge on a real iPhone or iPad, and older workouts from a real Health history.

## Times

TIMES

## Rollback

- **The server, to v50:** with Docker quit, from a checkout at `7c918542e`:
  `fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-98c59999afb7 --only-machines 7811d23eb2e278 --ha=false --strategy immediate`.
- **The apps:** build 3624 works with v51 and has the older forge.

The isolated Machine `84ed540ad50008`, its volume `vol_4qoynx70el803q8r` and the folder `ironroad-rehearsals/v51` are kept until the drill is
signed off.
