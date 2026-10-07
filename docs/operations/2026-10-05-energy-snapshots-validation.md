# Energy snapshots — slice 2 validation

5 October 2026. Candidate implementation: core `4a9007a7`, server
`92ff27be`, phone `694ea33e`, on `codex/en-snapshots` / PR #338.

This slice gives the server a dated, derived Energy reading from the phone.
It does not enable Energy XP scoring. Production configuration remains
`immediateNeutral`; cached immediate scoring and background checks follow.

## Verification

| Area | Evidence |
|---|---|
| Core payload and roll-forward | 29 focused tests, including 2,000 seeded truthful-prefix cases; all 1,320 core tests passed. Worked balances: 44, 91, 22, 43. |
| Snapshot server | 27 focused tests; all 562 persistence and 860 server tests passed. Tests cover authentication, scoped writes, concurrent retries, raw-byte conflicts, age/cursor validation and retention. |
| Native migration | 23 database tests and the v69 rehearsal passed on a closed synthetic v68 database. Integrity, foreign keys, protected row counts, XP sum and game events remained valid/unchanged. This is macOS evidence, not Linux evidence. |
| Phone | 45 focused tests passed across upload policy, lifecycle, workout coordinator and history reads. |
| Actual upload | The real phone store, production network client, TLS QA server and protected-file persistence completed an upload. A corrected run explicitly using `immediateNeutral` executed one test, stored one snapshot and confirmed that policy through authenticated `/sync`. |
| Complete package | 3,700 tests in 434 suites passed, exit 0. The native bundle was reused after verifying there were no package source/test changes since its build. Current source/release scans also passed. |
| Review | Independent core, server and phone reviews approved their changes with no Critical or Important findings. Whole-slice review at `76289633` also approved with no Critical or Important findings. Release-image rehearsal remains a separate deployment gate. |

The phone tests cover failed-upload retry, unchanged revision after an
acknowledgement, coalescing, newer local facts during a held upload,
account/credential switches, future-effective events, and a refresh crossing
a passive-recovery tick. They caught and corrected the new receipt's date
decoder: the endpoint uses `APIJSONCoding`, unlike the existing debit route.

The first QA setup used the wrong environment-variable name and therefore
ran the server's default `energyEvidence` policy. No workouts were imported
or scored. That run remains functional upload evidence only. The separate
corrected run used `WORKOUT_XP_FINALIZATION_POLICY=immediateNeutral`, with
runtime `/sync` readback. Production was not changed by either test.

## Boundaries and remaining gates

Launch, foreground, Energy-detail pull-to-refresh, HealthKit observation and
new-workout callbacks converge on the tested refresh path. Their composition
was inspected in source; this is not a manual gesture, physical iPhone or
paired Watch walkthrough. Real phone snapshot arrivals remain rollout evidence.

The snapshot references introduced by the later scoring/check schemas must
be exempted from pruning when those schemas are added. The newest snapshot
and the fourteen-day window are protected now. A non-blocking review note
records that body-collection transport failures currently share the oversized
body response; existing compiler/test-harness diagnostics are also recorded.

Before deployment: rehearse the exact Linux
release image against a verified snapshot. Deploy the server before uploading
the phone build to TestFlight. The final multiplier switch remains subject to
the scoring, reconciliation and real-workout gates in the implementation plan.

## Evidence and resources

External evidence root:
`/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/en-multiplier-on/continuation`.
Task receipts, commands, logs, closed synthetic fixture backups and hashed
xcresults are preserved there. Detailed task/review reports are in this
worktree's ignored `.superpowers/sdd/2026-10-05-en-multiplier-on/` directory.

Task-owned simulator clones `034DC648-849B-4195-AFEE-EF88AEC1FA86` and the
subsequent neutral-proof clone were removed with UUID/path absence checked.
Both task-owned QA servers were stopped; temporary credentials and credential-
bearing test-run files were removed. Shared QA resources were not touched.
The task receipt records the second clone's exact ID and all cleanup proofs.
Necessary temporary internal simulator storage used standing owner permission;
source, build outputs and durable evidence remained on the verified SSD.
