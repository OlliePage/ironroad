# The same result whatever app recorded it — design

**Date:** 22 September 2026. **Owner:** Ollie. **Roadmap:** `nt-source-neutral-outcomes`.
**Status:** decisions A and B taken by Ollie on 22 September 2026; stage 1 is implemented on
branch `claude/source-neutral-outcomes`, pending review and deployment.

## What Ollie asked for

On 22 September a three-minute mindful session on the Apple Watch earned 408 Prayer
XP and five levels, and no notification arrived. Ollie's direction, in his words:
Hevy should be "just a plugin that we can swap in for other things", because he may
change workout app, and "the user is none the wiser about whether what they just did
went through Hevy or went through Apple Health and, in future, different" apps. At the
very least, Apple Health should have the same functionality as Hevy now.

## How it works today

Two separate roads lead into the game.

**Hevy.** The webhook scores a workout on the server (`ScoringWorkoutProcessor`), and
one transaction (`SQLiteStores.swift`, `commitScore`) writes the XP, the workout history,
the Energy debit, session drops, equipment drop, skill pets and clue scrolls, then opens
a pending *result* (a `game_event` row). The result is finished once the phone reports
the Energy evidence, or immediately under the `immediateNeutral` policy
(`SQLiteWorkoutOutcomeFinalizer.swift`). Finishing it writes the per-skill progression,
forges Kinetics, stores the presentation, creates one congratulations per raised skill
(`insertWorkoutLevelUpNotices`) and queues the pushes. The phone and Watch read results
through `/outcomes` and show them in the inbox.

**Apple Health.** The phone scores the session itself and posts it to
`POST /awards/derived`. `SQLiteDerivedAwardStore.record` writes the XP, a history row,
replays the projection and forges Kinetics, and then stops. No result is opened, so no
level-up notice, no push, no inbox card on phone or Watch, no drops, pets or clue
scrolls.

Almost everything after scoring already runs on generic facts: which skills gained how
much XP, when, and the levels before and after. What ties it to Hevy is small and
specific:

| Hevy coupling | Where | Effect |
|---|---|---|
| `game_event.source` may only be `'hevy'` | `WorkoutOutcomeSnapshotMigration.swift:28` | a Health result cannot be stored |
| The finaliser looks results up `WHERE source = 'hevy'` | `SQLiteWorkoutOutcomeFinalizer.swift:84` | a Health result could never finish |
| A result needs an Energy debit row, which only the Hevy path writes | `SQLiteWorkoutOutcomeFinalizer.swift:69`, `Database.swift:219, 338` | nothing to finish against |
| Clue scrolls and the barbell equipment tag read Hevy sets and templates | `ClueScrolls.swift:206`, `ScoringWorkoutProcessor.swift:954` | these rewards need set-level evidence |
| Wire names say *workout* (`WorkoutOutcomePayload`, `sourceWorkoutID`, `workoutTitle`, `VIEW_WORKOUT`, `ProjectionReason.hevyImport`) | Core and server | naming only; no behaviour depends on it |

`WorkoutOutcomeSource` in Core already has a `healthKit` case; the database never
caught up with it.

## Target: sources are plugins, the game is one pipeline

A *source* is anything that can tell the game "this activity happened": Hevy today,
Apple Health today, Strava or Garmin later. A source's only job is to turn what it knows
into a recorded activity: a stable identity, when it happened, what kind of activity it
was, and whatever evidence it has (sets and loads, heart-rate bands, mindful minutes,
distance). Everything after that is shared and never asks which source it came from:

1. score the evidence (the source-agnostic scoring plan, `pr-activity-scoring`);
2. commit once: XP, history, projection replay, Kinetics, rewards, and a pending result;
3. finish the result: progression, presentation, level-up notices, pushes;
4. show it identically on phone and Watch.

Features that need richer evidence (clue scrolls need sets and reps) ask for the
evidence, never for the source. If a future app reports sets, it gets clue scrolls; if
Hevy stopped reporting them, it would lose them. Nothing in the core names Hevy.

This is reached in two stages, because stage 1 is small and fixes what Ollie can see
today, while stage 2 overlaps the scoring work another session has already started.

## Stage 1 — Apple Health gets the same result as Hevy

- **Store Health results.** A migration widens `game_event.source` to the
  `WorkoutOutcomeSource` values (`hevy`, `healthKit`). SQLite cannot alter a CHECK, so it
  rebuilds the table the way `WorkoutOutcomeSnapshotMigration` did, preserving every
  row, index and trigger; the next free migration number is taken at implementation time
  (v40 is the latest on master today).
- **Finish by source.** The finaliser takes the source instead of assuming Hevy.
- **Energy.** A Health award has no Energy evidence of its own. It is finished
  immediately with the existing neutral outcome (`immediateNeutral`, status
  `neutralUnavailable`), written in the same transaction, so the award's XP is exactly
  what it is today. No Energy formula changes.
- **One transaction.** `SQLiteDerivedAwardStore.record` opens the result and finishes it
  inside its existing write. A retried post of the same award returns the stored result
  and creates nothing new, as the idempotency check already guarantees for XP.
- **What the player gets,** subject to the existing notification preferences: one
  "Congratulations! Your Prayer level is now 5." per raised skill, the result push and
  inbox card on phone and Watch ("Mindful session", "Health workout" or "Mobility
  session", using the naming added in PR #118), and the Kinetics line when coins are
  forged.
- **No back-notifications.** Awards recorded before the release get no retrospective
  notices; the 22 September Prayer levels stay silent.
- **Rewards.** Rolled exactly as for a Hevy workout (decision A).

**Tests** (written first, failing on master): a Health award opens and finishes one
result with source `healthKit`; a level gain produces one notice per raised skill and
one delivery per registered device; a replayed identical post creates nothing; a Hevy
workout's result is byte-for-byte unchanged; the migration preserves existing results,
receipts and deliveries; the preference switches suppress Health pushes exactly as they
suppress Hevy ones. On the phone and Watch: a Health result decodes, shows in the inbox,
and its "View result" opens the Adventure Log entry without an exercise list.

**Release order.** The server must be deployed before any phone depends on it. The
installed phone should need no change to receive the pushes, because it already decodes
`healthKit` as a result source [ASSUMPTION: confirmed by reading `WorkoutOutcome.swift`,
not yet by a phone test]. Deployment
to Fly and any phone install need Ollie's go-ahead.

## Stage 2 — Hevy becomes one plugin

- A `RecordedActivity` value and an `ActivitySource` adapter per source in Core. HevyKit
  and the phone's HealthKit clients become adapters; the webhook and `/awards/derived`
  become two front doors to one commit path.
- One commit path replaces the two current ones (`commitScore` and
  `SQLiteDerivedAwardStore.record`), so a future source gets every feature by writing an
  adapter and nothing else.
- Rewards that need evidence declare it (clue scrolls: sets and reps; barbell tag:
  equipment), and are skipped, not failed, when a source lacks it.
- Wire names move from *workout* to *activity* behind versioned aliases, so installed
  phones keep working: `ActivityOutcomePayload` alongside `WorkoutOutcomePayload`,
  `sourceActivityID` alongside `sourceWorkoutID`, `ProjectionReason.sourceImport(source)`
  in place of `hevyImport`.
- This stage shares files and identity rules with phases 2 and 3 of
  `docs/superpowers/plans/2026-09-19-source-agnostic-activity-scoring.md`, whose phase 1
  is being worked now under `pr-activity-calibration`. Stage 2 is planned together with
  that work, not beside it, so the two do not build competing commit paths.

**Where it stands, 28 December 2026.** Workouts are logged in Ironroad itself, and `in-exercise-library` lets a server run
with no Hevy at all. The Watch's Log and Settings no longer take Hevy for granted. Two things are left and neither gives a
player anything:

- **The second names** (`ActivityOutcomePayload`, `sourceActivityID`, `sourceImport`). Installed apps read the old ones
  strictly, so both would be sent for good. Not worth doing until every installed app can be dropped at once.
- **One commit path.** `commitScore` and the activity path share the replay, the settlement and the result already. What
  is left apart is the lifting input (sets, rolling bests, the Energy debit). Join them when a source that sends sets
  arrives, and with the whole suite at hand, because every workout is paid there.

## Decisions taken — 22 September 2026

**A. Rewards: the same rolls on the same odds, whatever the source.** Ollie: different
odds for different recording apps "would be a complete loophole". Every reward a Hevy
workout can roll on generic facts (session drops, the equipment drop, skill pets, the
clue-scroll issue roll) is rolled for a Health session the same way. Where a rule needs
evidence a source does not supply (judging an active clue scroll against sets and reps;
the barbell tag on a Hevy template), that rule simply has nothing to match, exactly as a
Hevy workout without a barbell exercise has nothing to match; the odds themselves never
depend on the source.

**B. The result notification is the same.** Ollie: results "need to be indistinguishable
from how you did the workout or the activity. The notification should be the same." A
Health session sends the same result push and the same per-skill congratulations,
governed by the same preference switches.

*Exception, 22 December 2026, decided for Ollie as
[D39](../../product/2026-12-22-decisions-made-for-ollie.md):* a Health result finished a day or
more after the session ended sends no push and raises no banner of its own
(`WorkoutOutcomeNotices`). Apple Health can hand over twenty old walks at once; a late Hevy
workout comes singly and is still announced.

## Out of scope

Energy for Health sessions (whether a meditation should cost or restore Energy);
cross-source duplicate detection (D4 in the scoring plan); retrospective notices.
