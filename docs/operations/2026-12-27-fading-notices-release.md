# Fading notices and results — release of 27 December 2026, night

**Server v47 has been live since 21:14 on 27 December 2026, and TestFlight build 3618 with the testing group since
21:29.** Both are built from master `26e05451c`, the server as the rehearsed image. Both went out from the M5 Mac mini.

## Authority and scope

- Ollie, 27 December 2026, on the mock-ups of the fading redesign: "Yes". The decision is in
  `docs/superpowers/specs/2026-12-27-fading-redesign-design.md`. This is the last of its four parts.
- What a player notices: a result shows what the workout saved from fading and what is still going. The notices name the
  day of a drop and the workout that would hold it. The widgets and the Watch show the same.
- No migration. The new route is `GET /outcomes/:eventID/saved`.

## Checks

- Rehearsal `fadenotice` on a copy of the live data passed, with its boot check. Going back to v46 was proven on it.
- After the deploy: "Post-deploy check passed". Without a key `/health` answers 200, and `/skills`, `/forecast/holding`
  and `/outcomes/:eventID/saved` answer 401.
- Every test in the upload run passed.

Not checked by the agent: the live routes with a key, and a notice that the live server sends to a real phone.

## Rollback

- **The server, to v46:** `fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-13dcb2124962 --only-machines 7811d23eb2e278 --ha=false --strategy immediate`.
- **The apps:** build 3617 works with v47.

The isolated Machine `87440d7b6e3ee8`, its volume `vol_v39025q90zowq1lv` and the folder `ironroad-rehearsals/fadenotice`
are kept until the drill is signed off.
