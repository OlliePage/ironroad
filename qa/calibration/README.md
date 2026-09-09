# Progression calibration inputs

These are offline evidence fixtures. The `ironroad-calibrate` executable and
experiment manifest are **not implemented yet**. Build them using
[E0's work order](../../docs/superpowers/plans/2026-09-10-progression-calibration.md).
This directory is not an ingest inbox; never submit its deleted test to a live
server.

## Saved real-workout inputs

| File | Original recorded v2 award | SHA-256 |
|---|---:|---|
| `fixtures/2026-09-04-verified-workout.json` | 26,032.29738911912 XP | `c10123c7da12f01e446915d70af64a24444097b7c773dac88ac8ecccd5b56f49` |
| `fixtures/2026-09-09-deleted-test-workout.json` | 12,533.342458229146 XP | `dd0376d9559eba53a43779ddab931053abfdd5d7365b9096b0829e556e7c0b47` |

Both schema-version-1 files are explicitly **database-reconstructed** from a
verified read-only copy taken before September 9's test deletion. They preserve
only the exercised templates, raw sets, effective loads, frozen scoring inputs,
canonical outcome/skill snapshots and relevant pre-workout context. They are
not original Hevy HTTP responses. Unavailable source fields are listed inside.
The September 9 lifecycle separately records its subsequent deletion.

The 109 kg value is the recorded adaptation input, not proof of a measured
weigh-in. Empty prior exercise bests mean no earlier occurrence in Ironroad's
imported history, not a lifetime PB. Current effective before/after totals are
labelled separately from pre-entry ledger components; the latter were verified
against prior earned rows and zero grant/decay/MM/derived rows in that snapshot.

Archival checks passed for JSON/finite numbers, source equality, field allowlist,
set/skill/receipt reconciliation, all 15 before/after levels and stored pre-P
bases within `1e-8` XP. The source database hash stayed unchanged. This is
arithmetic/source verification, **not a fresh Swift scoring test**; E0 adds that
test through the actual shared scorer.

The existing raw fixtures `qa/fixtures/full-body-a.json` and
`qa/fixtures/oli-and-chris.json` are September 1 and August 28 respectively.
Neither is the September 4 workout. Use their companion template fixture and
the existing pure adapter with E0's declared synthetic mass; do not infer load
types from exercise names.

## HANDOFF NOTES

E0 should register these local schema/fixture IDs in its manifest, retain
provenance and hashes in generated reports, and document its completed CLI
here. No credential, raw database, token or unrestricted Hevy response belongs
in this directory. Context can be cleared without retaining private `/tmp`
copies for the planned calibration task.
