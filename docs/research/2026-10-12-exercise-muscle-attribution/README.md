# Exercise muscle attribution research (12 October 2026)

This folder is the research record behind the exercise attribution tables in
`content/ironroad-content.sqlite` (`exercise_attribution`, `exercise_attribution_skill`, `citation`,
`exercise_attribution_citation`). The database is the source of truth from now on; edit it in
DataGrip as `docs/operations/content.md` describes. These notes explain where each split came from.

Ollie asked for this on 12 October 2026 after a TestFlight report that a barbell deadlift paid Back
+15,232 XP and Hamstrings +2,268. The cause was Hevy's tags: four back areas each paid a third of a
set's XP into one Back skill. He asked for every exercise to be audited and every split to be
evidence-based and sourced, ruled that past workouts are rescored too, and chose two share levels only
(main 100%, supporting 33%). Plan: `docs/superpowers/plans/2026-10-12-tf-exercise-xp-audit.md`.

How the table was made:

- `METHOD.md` is the brief every researcher followed: the skill mapping, the two levels, when a row may
  have up to three main muscles, the evidence order, and the citation rules.
- `batch-00-exercises-trained.md` covers the 21 movements in Ollie's own training history.
  `batches/batch-01.md` to `batch-16.md` cover the rest of Hevy's 437 strength templates, grouped by body
  area.
- Every batch was researched, then checked by a second pass that opened each cited paper, corrected
  authors, years, DOIs and misquoted figures, and recorded what each source does and does not support
  (the "Verification" text and the `CHECKER:` notes).
- `RULINGS.md` lists the decisions made where batches disagreed or the evidence needed a judgement
  (triceps on bench versus overhead pressing, hamstrings on squats, forearms on curls, chest on pull-ups,
  what scores nothing). `question-triceps-in-pressing.md` is the focused study behind the triceps ruling.

Each row's `basis` says how strong its evidence is: `direct` (a study measured this exercise or an
equipment variant), `analogy` (the evidence of the closest measured movement, named in the row) or
`anatomy` (joint actions only). Confidence is high, medium or low accordingly.
