# The Home fading panel — release of 27 December 2026, night

**Server v46 has been live since 20:11 on 27 December 2026, and TestFlight build 3617 with the testing group since
20:42.** The server is the rehearsed image built from master `13dcb2124`. The app is built from master `1ebe76be5`. Both
went out from the M5 Mac mini.

## Authority and scope

- Ollie, 27 December 2026, on the mock-ups of the fading redesign: "Yes". The decision is in
  `docs/superpowers/specs/2026-12-27-fading-redesign-design.md`.
- What a player notices: Home shows what is fading and which of their own workouts would hold it, and a fading skill's
  page shows the day each level would go.
- No migration of its own. The new route is `GET /forecast/holding`.

## Checks

- Rehearsal `fadinghome` on a copy of the live data passed: snapshot, restore, migrations and boot check. Going back to
  v45 was proven on it.
- After the deploy: "Post-deploy check passed". Without a key `/health` answers 200 and `/forecast/holding` answers 401.
- Every test in the upload run passed.
- The first upload stopped before it built: the Xcode project had been made with plain `xcodegen`, which writes the
  folder's name into it. Pull request 476 put it right. Make the project only with `scripts/regenerate-project.sh`.

Not checked by the agent, because it needs Ollie's keys: the live `/skills` with a key.

## Rollback

- **The server, to v45:** `fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-e4f72091d53b --only-machines 7811d23eb2e278 --ha=false --strategy immediate`.
- **The apps:** build 3615 works with v46.

The isolated Machine `839950c71d1398`, its volume `vol_vx7k33y5z7dm5784` and the folder `ironroad-rehearsals/fadinghome`
are kept until the drill is signed off.
