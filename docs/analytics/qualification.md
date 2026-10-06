# Analyst package qualification — 6 October 2026

## Verified

- Full native gate: **3,798 tests in 442 suites across nine targets**, exit 0.
  Server 577; QA 431; persistence 940; core 1,321; content 13; calibration 62;
  orchestration 327; Hevy 108; APNs 19.
- Exporter: **12 Python tests**, covering account isolation, no source changes,
  no overwrite, missing schemas, broken ownership, original receipt rows,
  unsupported receipt versions, activity classification, check flattening,
  complete curated column dictionaries, restricted-input opt-in, non-finite
  measures, metadata-only catalogue and every example SQL statement.
- Fresh v72 database: 99 tables including the migration ledger; integrity OK,
  zero foreign-key errors. Three new calculation tables and composite ownership
  index match the executable migration.
- Retained v71 rehearsal source exported successfully: 21 logged entities,
  integrity OK and zero foreign-key errors. These include multiple entity types,
  not 21 independently counted physical workouts. All example queries execute.
- Independent receipt and exporter reviews passed after corrections.

Receipt proofs cover immutability through replay/edit/check, original snapshot
survival, atomic rollback, retries and account isolation. Causal context tests
include earlier history, neutral scoring, a backdated import and nested activity
settlement. A cached-Energy case reconstructs the original balance from two
recovery ticks and one intervening debit. Per-set results are reconciled by
skill aggregate; coordinate-level parity and a nonzero muscle-memory case are
not separately proven by the new receipt tests.

## Regression found and repaired

Adding the composite account/workout index changed SQLite scan order. Forecast
previous-set selection had assumed reverse query order meant newest workout.
A clean d4761253d baseline passed the unchanged forecast fixtures; the changed
branch failed them. Explicit sorting by `ProjectionEntry.precedes` restored all
fixture parity, and a new test pins non-chronological insertion/ID order.
No forecast fixtures were regenerated.

An adversarial history-isolation test deliberately changes a workout owner.
The new receipt FK correctly prevented that corruption. Its synthetic fixture
now disables foreign-key enforcement only while constructing the bad data,
then restores enforcement and runs the original defensive-reader assertions.
Production constraints were not weakened.

## Evidence and publication boundary

Private logs and source-hash manifests are under
`/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/da-workout-audit/reports/`.
The final native log is `receipt-full-final.log`; Python evidence is
`export-final-tests.log`; review reports are `receipt-review.md` and
`export-review.md`. Small evidence is retained at least 90 days.

A private DataGrip file and SHA-256 receipt are under
`/Volumes/2TB_SSD_Storage/MacOffload/Archives/ironroad/analytics/2026-10-06-energy-audit/`.
Its source is snapshot `vs_NXnv7eo5jLLXt0Jp6ZOKv` from **06:24:29 UTC** on
6 October, taken before Energy activation and used by the isolated migration
rehearsal. It is **not a fresh production extract**. New calculation tables are
empty because that source is v71. No production migration/deployment or physical
DataGrip UI session is claimed by these checks.

Capture adds one extra read-only scoring fold for each new workout. Correctness
is tested; large-account latency has not been benchmarked. Baseline verification
worktree and shared native cache remain on acceptance hold; no unrelated cache,
production-copy evidence or another session's data was removed. All new bulk
outputs are on the verified SSD; the analyst file is private and outside Git.
