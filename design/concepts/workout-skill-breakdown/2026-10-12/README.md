# Workout skill-tile breakdown, 12 Oct 2026

Mock-ups shown to Ollie on 12 Oct 2026 for the TestFlight report "When I tap the
individual skill icons it should show me what exercises in this workout contributed
to that xp" (build 3584). Plan: `docs/superpowers/plans/2026-10-12-tf-skill-tile-breakdown.md`.

These are composites, not app renders. They were built from Ollie's own 12 Oct
screenshots, the house face (`Apps/Shared/Fonts/runescape_uf.ttf`) and the shipped
skill and exercise pictures, so the chrome, cards and type match the live app. The
Deadlift figures are real (its Back share was +15,232 of the workout's +24,887). The
Bent Over Row line and every figure on the Chest example are illustrative.

| File | Shows | Verdict |
|---|---|---|
| `skill-tile-breakdown-flow.png` | 1. Workout page with the Back tile pressed and the hint "TAP A SKILL"; 2. the new skill page: Back hero with total and "from 2 of 5 exercises", then "XP sources" largest first, each line with picture, sets and share; 3. tapping Deadlift opens its existing, unchanged screen. | Ollie chose to plan this design (12 Oct). Final approval is at the build review, side by side with this sheet. |
| `skill-tile-breakdown-bonus.png` | The same page when muscle memory boosted the skill: the bonus is its own line with the green muscle-memory edge and no arrow, so the list still adds up to the tile. | As above. |

The Bent Over Row (Barbell) picture used in frame 2 is the shipped asset, and Ollie
flagged it as wrong (12 Oct). It is being redrawn separately. The breakdown page should
show whatever picture that work approves.

## Build screenshots (12 Oct 2026)

`build/` holds simulator captures of the implemented screens on the app's demo
workout (iPhone 17 Pro, iOS 27.0): `a-` workout page with "TAP A SKILL", `b-` the Back
skill page, `c-` the Deadlift page opened from it, `e-` the Back page with a temporary
demo muscle-memory bonus of 20 XP (not in the shipped fixture), and
`side-by-side-flow.png` pairing each mock-up frame with its capture. The demo
exercises have no Hevy template IDs, so they show the generic dumbbell picture.
