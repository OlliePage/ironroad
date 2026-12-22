# Decisions Claude made for Ollie, from 22 December 2026

**Status:** made by Claude, not by Ollie. On 22 December Ollie wrote: "use your initiative. I'm the
end-customer. you need to take ownership and deliver". These are the choices made under that instruction.
Ollie can overrule any of them by number. What Ollie decided in person is in
[Ollie's answers of 22 December](2026-12-22-owner-answers.md).

| # | Choice | Why | To undo it |
|---|---|---|---|
| D1 | The eight lift pictures held back for small drawing faults go into the app. | Ollie approved their look on 19 October, and said on 28 September "lets get this onto the app and we can improve later". | Remove the eight image sets (`docs/art/decision-log.md`, AD-047). |
| D2 | Hitpoints is one of the Watch face stats. A new Stats slot still starts on Total level. | Every other skill was there, and a placed slot must not change under anyone. | `docs/superpowers/specs/2026-10-05-nt-watch-stat-complications.md` |
| D3 | Eight older drafts are closed and their branches kept. | Each was replaced by later work or by a later decision of Ollie's. | Reopen the pull request. |
| D4 | An indoor bike's own distance earns no XP. The ride scores from power, then heart rate, then time. Rides already recorded keep their XP. | A tester's gym-bike ride paid 38,000 XP. Ollie's pricing was already 25 km/h outdoors or 150 W indoors. | `ActivityScoring.scoredDistance` |
| D5 | At Prayer 60, aura sight adds a creature's resistances only. | Its strength is already on every card (question 26). | `AuraSight` |
