# Fading speeds and rust — release of 27 December 2026, evening

**Server v45 has been live since 19:10 on 27 December 2026, and TestFlight build 3615 with the testing group since
19:43.** The server is the rehearsed image built from master `e4f72091d`. The app is built from master `dd3f5f017`. Both
went out from the M5 Mac mini.

## Authority and scope

- Ollie, 27 December 2026, on the mock-ups of the fading redesign: "Yes", which I read as build it, with Normal (one
  week) as the starting speed. The decision is in `docs/superpowers/specs/2026-12-27-fading-redesign-design.md`.
- What a player notices: three speeds of fading in Settings, and rust on the stone of every skill that is fading.
- One migration ran, `v96`, which adds the dated table of speeds. An account without a speed is given Normal at start.

## Checks

- Rehearsal `fadespeed` on a copy of the live data passed, with its boot check. Going back to v44 was proven on it.
- On a private copy of the live data, all 15 levels were the same under the old and the new rules: total 581.
- After the deploy: "Post-deploy check passed". Without a key `/health` answers 200, and `/skills`, `/decay/speed`,
  `/decay/pause` and `/energy/reading` answer 401. The log shows no error.
- Every test in the upload run passed.

Not checked by the agent, because it needs Ollie's keys: the live `/skills` with a key.

## Rollback

- **The server, to v44:** `fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-6c753009274f --only-machines 7811d23eb2e278 --ha=false --strategy immediate`.
- **The apps:** build 3614 works with v45.

The isolated Machine `811120db5d4598`, its volume `vol_rnmw3pj3ke3g26p4` and the folder `ironroad-rehearsals/fadespeed`
are kept until the drill is signed off.
