# it-random-events-guard: visitor failures never cost workout XP

**Node:** `it-random-events-guard` (size S), a follow-up to
`it-random-events-server` (PR #148, merged). **Branch:** `claude/it-random-events-guard`.

## Goal

A lifting visitor is a bonus on top of a workout, never a condition of it. In
PR #148 the visitor step ran inside the Hevy score transaction with nothing
around it, so any error there rolled back the workout itself: its XP, history
and drops. The likeliest error is a `random_event` row this build cannot
decode, for example one written by a later build with a new visitor, template
or lamp grade and then left behind by a rollback of that build. With the flag
on, every later Hevy workout would then fail to score.

## Change

- The visitor step (judge and draw) runs in its own savepoint inside the score
  transaction. On any error the savepoint rolls back only the visitor work
  (a completion and grant already made in the same step included), the error
  is logged without its contents (the workout id and the error's type, never
  the stored payload), and the workout scores as usual.
- `IronroadPersistence` gains the `Logging` dependency the server targets
  already use; the score store takes a `visitorLogger`.
- Ollie's decision is recorded in the design document, the README's flag row
  and HANDOVER: "keep random events off if it cant be shown" (2026-09-23).
  `LIFTING_VISITORS_ENABLED` stays off until `it-random-events-ui` ships.
- The stale migration comment in `Database.swift` is corrected: the diaries
  branch registers `v43-diaries`, not v44.
- Roadmap: this node feeds `it-random-events-ui`, so the release path runs
  through it.

## Test (fails without the savepoint)

`SQLiteLiftingVisitorTests` "A visit this build cannot read is skipped and
logged, and the workout still scores": a live Quarryman plus a row naming an
unknown visitor; with the flag on, a workout that would complete the Quarryman
is scored. Its XP, award marker and sets are written; the Quarryman is still
live, the bag is empty and no reward row exists (the judge's completion was
rolled back with the rest); exactly one error is logged, naming the workout and
not the unknown visitor.

## Steps

- [x] Claim the node; make `it-random-events-ui` depend on it.
- [x] Failing test, with the logger plumbing.
- [x] Savepoint and redacted log (test red without it, green with it; a catch without the savepoint also fails it).
- [x] Documents and the migration comment.
- [x] Targeted suites (84 tests in 7 suites) and the full Swift suite (2587 tests in 306 suites) pass after merging master; PR ready with the claim active.
