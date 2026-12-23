# Ironroad data for analysts

This package is for **DataGrip on a local machine**. It creates a separate,
private SQLite reporting database from a consistent read of an existing
Ironroad SQLite snapshot. The application keeps its operational schema;
analysts get descriptive names, real foreign keys, a data dictionary and
queries with explicit row grains.

The database contains personal workout and health-related data. It is not an
anonymised public dataset. The default export omits operational queues, push
tokens, challenges, device identifiers, body-mass inputs and arbitrary JSON
payloads. `--include-calculation-inputs` explicitly adds restricted calculation
context, including body mass and device provenance, when required to reproduce
a calculation. Keep that extract private too. Do not run this on a
friend's account: the privacy policy says their information is used only to run
and fix the game, so the policy would have to change first.

## Start in DataGrip

1. Obtain an approved SQLite snapshot using the existing backup procedure.
   Preserve its backup timestamp and source release. A copied live SQLite file
   without its WAL is not a valid backup. Do not give analysts the unrestricted
   production backup as their reporting database.
2. Run `scripts/analyst_export.py` from this checkout with Python 3. Running it
   without arguments prompts for source snapshot path, a **new** output filename
   and the exact account ID. Use an SSD directory for the output on this Mac.
   It never overwrites a previous extract or changes the source. Each refresh is
   a new file, with a fresh export manifest.
3. Add a **SQLite** data source in DataGrip and select the exported file. Enable
   the data source's **Read-only** option. This is an extra client guard; the
   source is already separate and was opened read-only by the exporter.
4. Inspect `export_manifest`, `table_dictionary`, and `column_dictionary` first.
   Use DataGrip's diagram/navigation to inspect declared foreign keys.
5. Open [example queries](queries.sql). Replace named parameters in DataGrip's
   parameter dialog. Every account-owned join includes `account_id`.

Export creation time is **not** the snapshot's production freshness. Check the
backup provenance before drawing conclusions about current production. No
refresh daemon, hosted service or public database endpoint is introduced.

## What is ready to query

| Family | Tables | Grain and meaning |
|---|---|---|
| Workouts | `workouts`, `workout_exercises`, `workout_sets` | Current logged entities, distinguished by logged_entity_type; includes canonical activities, derived awards and legacy rows. Exercise/set indices are zero based. |
| Current lifting XP | `workout_set_skill_xp_current`, `workout_skill_xp_current` | Replayable allocations **before Energy**, not original receipts or final account totals. |
| Current Energy | `workout_energy_current` | Current status/tier/rational multiplier plus preserved original scored fields. |
| Initial calculations | `workout_calculations`, `calculation_skill_xp`, `calculation_set_skill_xp` | Immutable initial receipt after v72. No invented historical backfill. |
| Checks | `energy_checks`, `energy_check_skill_totals` | One accepted check, including unchanged confirmations; account before/after totals and level protection. |
| Historical components | `history_sources`, `history_original_skill_amounts`, `history_skill_adjustments` | Captured baseline and subsequent deltas, with capture reason and revision. |
| Activities | `activities`, `activity_records`, `activity_skill_base_xp` | Canonical activity, its source observations, and base skill allocation. |
| Source catalogue | `source_table_dictionary`, `source_column_dictionary`, `source_foreign_key_dictionary` | All source tables and declared relationships, including domains whose rows are intentionally not exported. |

A v71 source exports the same reporting shape, with empty calculation tables and
`receipt_capture_available=false`. A v72 source can still have older workouts
without receipts. Absence means **not captured**, not a zero award. An incomplete
legacy-input receipt is explicitly labelled `sourceInputsUnavailable`.

## Joining and counting correctly

```mermaid
erDiagram
    accounts ||--o{ workouts : owns
    workouts ||--o{ workout_exercises : contains
    workout_exercises ||--o{ workout_sets : contains
    workout_sets ||--o{ workout_set_skill_xp_current : allocates
    workouts ||--o| workout_calculations : originally_scored_as
    workout_calculations ||--o{ calculation_skill_xp : records
    workout_calculations ||--o{ calculation_set_skill_xp : records
    workouts ||--o{ energy_checks : checked_by
    energy_checks ||--o{ energy_check_skill_totals : records
    history_sources ||--o{ history_original_skill_amounts : baseline
    history_sources ||--o{ history_skill_adjustments : changes
    activities ||--o{ activity_records : observed_as
    activities ||--o{ activity_skill_base_xp : allocates
```

All arrows between account-owned tables use composite account+entity keys. Source
references that are not guaranteed to resolve are retained as identifiers rather
than fabricated foreign keys. In particular, `source_workout_id` on an activity
record is a source reference; the activity's `energy_workout_id` is its Energy
anchor. Those are different relationships.

Never join sets, skill allocations and checks together and then sum: the
one-to-many joins multiply each other. Aggregate each fact to the intended grain
first. Do not add initial receipt amounts, current projection amounts and
adjustments together: they are alternative views of the same history.

`history_sources.capture_reason=beforeEnergyCheck` denotes a later preserved
baseline, not necessarily the initial score. `resulting_xp` is a balance after an
adjustment, not an additive measure. `xp_delta` is signed; skill/component facts
remain distinct. Whole-account before/after totals can include changes to other
workouts from replay, so their difference is not simply the triggering workout's
XP. `calculation_set_skill_xp` indices refer to frozen original inputs; do not
join them to mutable current sets to infer original weights or repetitions.

The export intentionally does not invent a single all-skill current XP total.
That measure needs the application's complete activity, Energy, grant, muscle
memory, decay and level-protection rules and differential validation before it
becomes an analyst contract.

## Schema audit and next work

The baseline audit covers **95 application tables** at v71, plus GRDB's migration
ledger. v72 adds three immutable calculation tables. See the [schema audit](schema-audit.md)
and [access audit](access-audit.md) for the complete domain inventory, source
references, key weaknesses and proposed follow-up.

This is the first analyst mart, not a claim that every game subsystem is already
warehouse-ready. Items, world/journey, fights, rewards, notifications, forecasts
and ingestion operations are catalogued but their row data is not exported.
Those domains need their own reviewed measures and grains. Avoid a bulk physical
rename migration: descriptive reporting names solve discoverability without
breaking app SQL, historical migrations or operator tools. Account-aware source
foreign-key hardening remains a separate migration project after orphan analysis.

DataGrip references: [SQLite connection](https://www.jetbrains.com/help/datagrip/sqlite.html), [read-only connections](https://www.jetbrains.com/help/datagrip/configuring-database-connections.html), [database diagrams](https://www.jetbrains.com/help/datagrip/creating-diagrams.html).

The [complete column and foreign-key reference](source-schema-reference.md) is generated from the migrated v72 schema (98 application tables plus the migration ledger). Regenerate it with `scripts/analyst_catalog.py` against a fresh migrated schema fixture. Source account ownership is a mandatory join condition even where older primary keys remain globally unique.

See [calculation receipt contract](calculation-receipt.md) and [publication decisions](decisions.md) for exactly what changes and what remains outside this first mart.

[Qualification and known limits](qualification.md) records test results, private artifact provenance and deployment boundaries.
