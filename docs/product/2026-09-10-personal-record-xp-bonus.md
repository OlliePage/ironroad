# Personal records and workout XP

**Date:** 2026-09-10. **Status:** requested direction and completed API
investigation; bonus rules below are recommendations for calibration, not live
behavior. Part of the [equipment-led progression amendment](2026-09-10-equipment-led-progression-and-loot.md).

Ollie wants Ironroad to celebrate the same achievement Hevy celebrates: a new
personal best should receive an XP bump. Prefer a Hevy-provided record marker
if its supported public API exposes one. Otherwise calculate from Hevy's
recorded history without requiring a hand-maintained list of exercise names.

## What Hevy currently exposes

Checked the official [public API documentation](https://api.hevyapp.com/docs/)
and its [published OpenAPI initializer](https://api.hevyapp.com/docs/swagger-ui-init.js)
on 2026-09-10. The published workout, exercise, set and exercise-history schemas
contain no personal-record flag, record category or medal count, and there is
no documented personal-record endpoint. There is a per-template
`GET /v1/exercise_history/{exerciseTemplateId}` endpoint, with date filters,
alongside paginated workouts and workout update/deletion events.

The useful fields are exercise-template identity/type and recorded weight,
repetitions, duration, distance and set type. This supports local calculation;
it does not provide Hevy's actual achievement decision. The fetched OpenAPI
document's SHA-256 after sorted, compact JSON encoding was
`51be0743b17f370db658d3cd441c60984fc235cf7d3325c1f11d5dbfa87127c2`.
No authenticated user endpoint, private app API or live workout was queried for
this check. Recheck the supported schema when implementing the adapter.

Hevy distinguishes per-repetition-count set records from the personal records
that earn an announcement/medal. Its available personal-record metrics vary by
exercise type; assisted exercises use rep records, not an assistance-weight
record. See [Hevy's record definitions](https://help.hevyapp.com/hc/en-us/articles/38279531346455-Set-Records-vs-Personal-Records).
Do not promise to reproduce its medals exactly: tie handling, first-use awards,
rounding and some metric calculations are not fully specified by that page.

## Cost and existing implementation

This is modest storage and computation. Keep rows keyed by user, stable Hevy
exercise-template ID and metric. Compare a new workout's sets against the
previous best for only those exercised templates, then update the affected
records. Storage grows with exercises actually performed and record categories,
not with a manually authored entry for every exercise in Hevy.

`HevyWorkout`, `HevyExercise` and `HevySet` already carry the source values used
for training. `LiftingXP`/`RollingBest` and the projection already maintain an
exercise e1RM peak and a separately decaying intensity reference. Reuse the
source identity and chronological processing, but **do not treat the decayed
reference as an all-time record**. A rest period must not make an old performance
count as a new lifetime best.

The main work is correctness and historical coverage. Current bootstrap
recovery imported one recent workout; Ironroad's best-known value is not proof
of the user's complete Hevy history. The records baseline must be independently
backfilled from available history before making an all-time claim. That import
must not retroactively grant training XP, loot or notifications for old
workouts. It must not alter scoring `rolling_best.peak`, `referenceValue`,
`lastObservation` or the existing projected XP: a separate PB history store owns
that baseline. Seeding the scoring best would change intensity and later XP.
API batching/rate limits, edited/deleted workouts and repeated imports
need explicit handling; no extra request per set is needed.

## Recommended first bonus contract

These recommendations make the requested feature concrete for the next
calibration/contract review. They have not been implemented or numerically
approved.

| Topic | Proposed behavior |
|---|---|
| Detection provenance | Distinguish `providerConfirmed` (only if a supported provider marker becomes available), `computedFromCompleteHistory` and `historyIncomplete`. Never label a locally inferred record as confirmed by Hevy. |
| Record baseline | Compare against strictly earlier valid source history. The first observed exercise establishes a baseline. Incomplete history yields no all-time PB claim or bonus. Show that history is still syncing where relevant. |
| Metric definitions | Version a small exercise-type-to-metric map. Start with metrics supported by valid scored exercise types; make any unsupported category explicit. Do not infer a weight PR for assisted movements or use equipment-amplified XP as a performance metric. |
| Improvement | Require a strict improvement in canonical source units under the metric's declared precision. Ties, duplicate source revisions and beating a decayed best do not qualify. |
| Bonus scope | A percentage bump on that exercise's eligible earned XP, following its existing skill attribution. If several categories are beaten in that exercise, list them but apply one exercise bonus; measure this recommendation against per-category alternatives before selection. |
| Amount | Compare 0%, 5% and 10% as experimental inputs, including equipment combinations. None is an approved release constant. Do not add a large whole-workout multiplier by default. |
| Relationship to loot | Explicitly compare including versus excluding the record bump in the loot input. The user approved a record XP bump; an extra independent record-triggered loot roll has not been requested. |
| Presentation | The existing workout result/log shows the exercise, metric, old/new performance and exact bonus contribution. Skill levels and their congratulations continue through the existing canonical award/outcome pipeline. No new tab or separate app. |

Record tracking uses athletic performance, so an equipment upgrade alone cannot
set a new PB. The bonus remains separate in the stored scoring explanation even
when its final amount stacks with equipment. Select earned/granted ledger
classification, order relative to P/Energy/Muscle Memory, and lamp interaction
in the contract card before adding it to production scoring.

## Implementation and proof card PRB

**Readiness:** investigation complete; implementation awaits selection of the
bonus/metric contracts and is included in the progression programme. It does
not block building the offline calibration tool.

- [x] Verify the current supported Hevy schema and distinguish it from our
  decoder's fields; save primary sources and scope of the finding.
- [ ] Define supported record metrics by `HevyExerciseType`, units, precision,
  equality, first observation and complete-history criteria. Prove representative
  weighted, bodyweight and assisted examples against source history.
- [ ] Define an incremental per-user/template/metric record projection and
  history-coverage cursor. Read-only baseline import is separate from XP ingest;
  no extra live XP, loot, outcomes or APNs during that backfill.
- [ ] Calibrate the proposed bump with identical exercise/gear inputs, with
  and without multiple simultaneous records. Include its contribution in the
  equipment economy report; do not retune v2 to make the test pass.
- [ ] Stamp record rules, before/after values, source workout/revision and
  bonus contribution in the new scoring input/trace. Keep the detection baseline
  before the workout; commit the award and record advancement atomically.
- [ ] Reconcile late imports, edits and deletions using their original rules;
  produce corrections through the existing projection without replaying old
  celebration deliveries. Derive idempotency from user/workout/template/rule
  identity, not request time or a new random UUID for each retry.
- [ ] Render the stored explanation on phone and Watch through existing results
  and Skills. Tests compare the actual rendered bonus and final canonical levels.
- [ ] RUNBOOK DELTA: history coverage/backfill status, resumable failure behavior,
  verification and rollback. No Hevy credentials on either client.

| Regression cell | Required result |
|---|---|
| First known exercise / partial history | Baseline or unknown; no fabricated all-time record |
| Record-history baseline backfill | Existing scoring bests, projected XP, ownership, outcomes and deliveries are byte/value-equivalent before and after; only the separate record/coverage store advances |
| Complete history, strict improvement | One classified record result and selected exercise bonus |
| Tie / tiny change below declared precision | No record bonus |
| Multiple records and sets in one exercise | One selected bonus scope; every displayed record has source provenance |
| Same workout retried, two imports racing, crash before commit | One awarded bonus, or complete rollback; no double record advancement |
| Level/rolling reference falls after a break | Lifetime best unchanged; repeat old performance earns no PB bonus |
| Gear changes with identical performance | Changes workout XP normally, never creates a PB |
| Workout/source edit, deletion or late history | Rebuilt affected record history and causal XP agree; old pushes are not resent |
| Another user / switched connection | No shared record state or publication into the wrong cache |

## HANDOFF NOTES

No personal-record XP bonus exists yet. The supported API check is complete;
locally computed records are feasible and inexpensive. Historical completeness
and exact Hevy parity are the substantive limitations. Start with the
progression calibration card, then finish PRB's metric/bonus contract before
dispatching its runtime implementation. Never recreate or award the deleted
September 9 test just to obtain a record fixture.
