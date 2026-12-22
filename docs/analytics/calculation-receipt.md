# Permanent workout calculation evidence

Migration `v72-workout-calculation-receipts` adds three tables to the application
SQLite database. They record new initial workout calculations in the same
transaction as the award. They do not change the XP formula or backfill invented
historical inputs.

| Table | Primary key | What it preserves |
|---|---|---|
| `workout_calculation_receipt` | user_id, workout_id | Original source/input JSON, scoring version, causal scoring context, original Energy result, snapshot contents, ticks and intervening debits |
| `workout_calculation_skill` | user_id, workout_id, skill | Initial earned XP before/after Energy, muscle-memory XP, and account totals/levels before/after ingestion |
| `workout_calculation_set` | user_id, workout_id, exercise_index, set_index, skill | Initial set allocation before/after Energy |

The receipt copies snapshot evidence rather than depending on a cache row that
can later be pruned. The stored snapshot ID is a historical reference, not a
foreign key to a permanent row. Original calculations remain unchanged through
later Energy checks, workout edits and projection replay. Existing
`recovery_energy_check` and history-adjustment rows record later changes; join
using both account and workout ID.

Children are written first under deferred foreign keys; the header is inserted
last and seals them. Triggers reject update, delete, replacement and later child
insertion. A failure rolls back the whole original scoring transaction. Retries
reuse the existing original receipt.

There are two different notions of “before”: the frozen pure scoring trace has
the causal totals and rolling bests immediately before that workout in the
chronological fold; account totals in the skill rows are the account as seen
before/after this ingestion transaction. For a backdated import those can differ.
Do not use the account difference as the workout's XP award.

The trace retains adapted exercise loads, source coordinates, attribution,
modifiers, effective body mass, rolling bests, unmodified scoring, pre-level
scoring, progression before Energy and raw muscle-memory bonus. It is produced
by an additional read-only pass through the same scoring fold after nested
settlements, once per newly scored workout. This adds work proportional to
account history; it does not run on every receipt read or later replay. The
qualification record describes the checks proving agreement with committed XP.

From scoring version 8 the context also has `neglect`: the lifting average
before the session and, for each skill that started more than ten levels behind
it, the base XP that earned at that average's `P`. The rest of that skill's base
earned at its own `P`, so its XP divided by its base can be a blend that matches
no single level. A session the comeback bonus doubled also has
`comeback_multiplier`, and one that used a creatine shake has
`drink_multiplier`, which multiplied its lifting XP only.

Receipts with complete replay inputs are labelled `complete`; older ingestion
interfaces without them are labelled `sourceInputsUnavailable`. Workouts scored
before v72 have no new receipt. All three cases must remain distinguishable.

Raw source/context/snapshot JSON is restricted reproducibility evidence. The
normal DataGrip extract exposes scalar results and child rows; opting into
private calculation inputs adds sensitive body-mass and device provenance.
