# Analyst access and warehouse design audit

Read-only source audit, 6 October 2026. Base d4761253d, worktree da-workout-audit. No production calls, database copies, migrations, builds or private rows inspected. This report evaluates source contracts; it cannot claim live row completeness or data quality. Report is under 80 KB. SSD UUID verified 74D12A56-7E2E-3D69-8DC7-16D8FA0AA851; writable, 315 GiB external / 36 GiB internal free. Only this small report was written.

## Recommendation

Publish a versioned analyst semantic layer, schema dictionary, join map and runnable examples for local DataGrip. Keep current application table names stable. The primary deliverable should be a separate private SQLite analyst extract containing descriptive real tables and declared foreign keys DataGrip can navigate, populated only from an explicit allowlist using one consistent read transaction against an approved snapshot. Reporting views may help implement the extraction, but do not give DataGrip the unrestricted source backup as the analyst product. Source-table renames add migration risk without making semantics clearer. SQLite views have no access-control boundary: exposing a full source copy plus views exposes every underlying row too. Do not describe this as a public or sanitised data warehouse merely because names are improved.

The foundation is useful but is not yet an analyst contract: business meaning resides in Swift joins and replay rules; tables mix mutable projections, immutable receipts, operational queues and caches. No CREATE VIEW or dedicated analyst data dictionary was found in the inspected source/docs/tools search. Existing backup and migration tooling is strong and should be reused rather than replaced.

## Findings and evidence

1. **Critical interpretation risk: XP tables are not immutable lifetime ledgers.** `SQLiteProjectionStore.swift:194–206` deletes and rebuilds earned `xp_event`, `muscle_memory_event` and `workout_set_xp` rows for replayable sources. `SQLiteEnergyHistoryAccounting.swift:6–7` explicitly distinguishes stable accounting identities from replaced XP rows. The old schema comments in `Database.swift:93` and early migrations are historical and misleading if presented as current guarantees. Do not use `xp_event.id` as a durable fact identifier across extracts; do not sum multiple snapshots together. Label these current projections. Durable calculation receipts and revision history must be separate facts.
2. **Workout IDs are overloaded business identities.** `SQLiteActivityAwards.swift:23–51` explains that activity XP and muscle-memory rows use an activity ID in a column called `workout_id`; Energy outcomes use a real Hevy workout ID. The correct outcome join resolves `activity.energy_workout_id` first, and always includes `user_id`. A naive workout join silently loses Energy on Hevy-founded activities. Expose `award_source_id`, `award_source_type`, `activity_id`, and `energy_workout_id` as separate fields; only call an ID `workout_id` where that meaning is true.
3. **A SQL sum of xp_event.xp is not current player XP.** `SQLiteStores.swift:1124–1218` scales earned and muscle-memory amounts using the activity-aware Energy outcome, adds grants and subtracts decay. `SQLiteRecoveryEnergyXPStore.swift:752–779` applies rational multipliers, leaves grants unscaled, and excludes pending earned XP from progression. Final account totals also clamp balances in the core model. Retain exact numerator/denominator and separate components. Never sum base XP, current credited XP, original receipt XP and correction deltas together.
4. **Account scoping is a logical requirement beyond the physical FK graph.** `Database.swift:517–549` added user_id to legacy workout tables but deliberately retained globally unique Hevy workout keys; newer tables use composite `(user_id, activity_id)` and `(user_id, source_kind, source_id)` keys. New reporting relations must expose account_id and every relationship must include it, even when a physical legacy FK omits it. Do not invent an account dimension with profile attributes: IDs alone can be collected from the exported account scope.
5. **Timestamp and source vocabulary need a translation layer.** Dates are mostly DOUBLE Unix seconds (see store Date conversions), not SQLite datetime strings; `occurred_at`, `received_at`, `recorded_at`, `checked_at`, `captured_at` and `finalized_at` are distinct clocks. Publish epoch seconds and ISO UTC display columns, explicit units and null meanings. `source` values vary by domain (`health`, `healthKit`, `hevy`, `phoneAttestation`, `serverReestimate`); use a domain-specific column name, not a generic globally normalised source column. Flexibility day boundaries are currently Europe/London (`SQLiteActivityAwards.swift:6–18`), not arbitrary host-local time.
6. **JSON hides analytical measures.** `Database.swift:1611–1648`, `2200–2213`, `2484–2523` store replay inputs, correction totals and activity revision base XP as JSON. Reporting should flatten stable typed measures into child views with a stated grain, while preserving JSON as optional technical provenance. Parsing every JSON property as a measure is unsafe: display snapshots contain historical titles/exercises, not necessarily current truth.
7. **Original Energy calculation provenance is incomplete.** `SQLiteRecoveryEnergySnapshotStore.swift:63–78` prunes unreferenced snapshots after 14 days, protecting current outcome references and accepted check references. Later outcome changes can move the current reference. `Database.swift:2434–2442` keeps initial scored balance/tier/multiplier but not a full initial calculation breakdown. The new immutable receipt should capture evidence facts and calculation steps directly, not rely on retained logs or a cache reference. Legacy workouts need an explicit unavailable/legacy provenance state; never reconstruct an apparently original receipt from today's projection.
8. **Private and operational fields make raw-copy publication inappropriate.** `Database.swift:851–875` stores device push token BLOBs, installation IDs and app versions. `Database.swift:1682–1694` stores body mass. `Database.swift:2172–2193` stores activity duration, distance, watts and derived heart-rate base XP. Workout titles and precise times are personal training history. Energy snapshots include store-instance IDs and evidence cursors. Exclude token BLOBs, installation IDs, raw inputs, push payloads, challenges, operational failure details and device fingerprints from the default analyst export. Health/training measures still require explicitly authorised private sharing; omission of tokens does not anonymise them.
9. **Log evidence is not durable analytics.** Runbook `docs/operations/production-runbook.md:1164–1181` says no durable log drain exists and defines cached Energy log fields. Logs cannot provide the promised permanent explanation. The same section bans raw Health/sleep facts, credentials and storeInstanceID from logging; do not remedy auditability by expanding sensitive logging.
10. **A verified SQLite acquisition path already exists.** `scripts/verify-sqlite-backup.sh:3–7, 69–111` uses read-only source plus online backup, includes committed WAL, creates private outputs and validates integrity/FKs. Runbook `:332` warns against copying the main file alone, `:638–640` requires encrypted private copies mode0600. An export should run against an approved consistent snapshot, use one read transaction, record source migration ledger/source commit/extract time and integrity results, and refuse overwrite. Do not attach production for ad hoc analyst joins or run migrations against the live source.

## Smallest useful analyst layer

Use lower_snake_case descriptive names and version the extract contract in a metadata table. The `analytics_v1_` names below identify proposed relations; in the dedicated file they can be shortened to `workouts`, `workout_exercises`, `energy_checks`, etc. Build physical reporting tables with named composite primary/foreign keys, not views alone, so DataGrip introspection provides navigation and diagrams. DDL, dictionary and extraction SQL ship in source control; example data must be synthetic. These are proposed contracts, not existing views.

| Relation | Grain / composite business key | Main meaning |
|---|---|---|
| analytics_v1_workouts | account_id, workout_id | Scored workout display facts; started/ended UTC, deletion status; distinguish imported-only lift history |
| analytics_v1_workout_exercises | account_id, workout_id, exercise_index | Exercise occurrence, not template identity; repeated template occurrences remain separate |
| analytics_v1_workout_sets | account_id, workout_id, exercise_index, set_index | Recorded measurements with units and is_scored flag |
| analytics_v1_current_set_skill_xp | previous set key, skill_code | Current set-level base projection; explicitly not original receipt or all-skill total |
| analytics_v1_activities | account_id, activity_id | One linked real-world effort; scored_record_id, method, rules/scoring versions, founding base, Energy anchor |
| analytics_v1_activity_records | account_id, record_id | Source observations mapped many-to-one to an activity; link_state and source_workout_id |
| analytics_v1_current_skill_xp_components | account_id, award_source_type, award_source_id, skill_code, component_type | Current contribution with base amount, Energy rational, effective amount; grants/decay separate |
| analytics_v1_energy_checks | account_id, energy_check_id | One accepted check, including unchanged checks; old/new balance and multiplier, checked_at, projection run |
| analytics_v1_xp_adjustments | account_id, operation_id, source_type, source_id, skill_code, component_type | Signed delta and resulting amount; operation time distinct from source occurrence time |
| analytics_v1_original_xp_components | account_id, source_type, source_id, skill_code, component_type | Captured original amounts plus captured_at and capture_reason; beforeEnergyCheck is not initialScore |
| analytics_v1_workout_calculations | account_id, calculation_id | New immutable calculation header: original score or explicit subsequent calculation, versions, evidence quality, policy and timestamps |
| analytics_v1_calculation_skill_xp | account_id, calculation_id, skill_code, component_type | New immutable per-skill calculation amounts; keys to calculation header |
| analytics_v1_projection_runs | account_id, projection_run_id | One recomputation operation, reason/time/affected count; audits, not XP facts |

Do not join sets, checks and skill amounts together then SUM without preaggregation: three one-to-many joins multiply facts. Source kind is part of the history source key, never omit it. Only include current account skill totals once the view is differentially tested against the actual application totals implementation, including linked activities, pending states, grants, decay, muscle memory and floor credits.

A complete all-table inventory can precede broader views. Classify every physical table as source facts / current projection / immutable receipt / world state / cache / queue / configuration. Include exclusion reasons for non-reporting tables so analysts know deliberate omissions. Database.swift alone is not the complete schema: helper migration files create game_event, correction, reward and notification tables. Inventory must reflect the fully applied migration schema, not count textual CREATE TABLE statements that include temporary rebuild names.

## Dictionary and join map requirements

For every exposed column record: descriptive name, business definition, physical source expression, SQLite type, unit, nullable meaning, accepted values, grain, key role, join target, account scope, mutability, clock, formula version and sensitivity. Mark missing historical provenance explicitly. Publish declared FKs separately from verified logical relationships. Prefer generated live-schema metadata from a synthetic fully migrated fixture plus manually reviewed business definitions; fail verification on undocumented additions.

Join map: account+workout → exercises → sets → set skill XP. account+activity → activity records, with scored_record_id identifying one chosen observation. account+activity.energy_workout_id → Energy outcome. account+workout → immutable calculation headers → skill/detail facts. account+operation_id → Energy check → projection run and adjustment facts. account+source_kind+source_id → original/history amounts. Every arrow needs cardinality and optionality. Legacy globally unique IDs do not remove the account requirement.

## Example analyst questions and query templates

These templates target the proposed view contract; they are not claims that current source tables already have these names. Use named parameters through an analyst client. Avoid inventing data or requiring terminal multiline commands.

```sql
-- One workout's immutable score receipt, one row per skill/component.
SELECT c.calculation_id, c.calculated_at_utc, c.evidence_status,
       c.energy_balance, c.energy_multiplier_numerator,
       c.energy_multiplier_denominator, x.skill_code, x.component_type,
       x.base_xp, x.credited_xp
FROM analytics_v1_workout_calculations c
JOIN analytics_v1_calculation_skill_xp x
  ON x.account_id = c.account_id AND x.calculation_id = c.calculation_id
WHERE c.account_id = :account_id AND c.workout_id = :workout_id
ORDER BY c.calculated_at_epoch_seconds, c.calculation_id, x.skill_code, x.component_type;

-- Audited net changes from accepted checks, no join fan-out.
WITH deltas AS (
 SELECT account_id, operation_id, SUM(xp_delta) AS xp_delta
 FROM analytics_v1_xp_adjustments
 WHERE operation_type = 'energyCheck' AND account_id = :account_id
 GROUP BY account_id, operation_id
)
SELECT c.energy_check_id, c.checked_at_utc, c.changed,
       c.from_energy_balance, c.to_energy_balance, COALESCE(d.xp_delta, 0) AS xp_delta
FROM analytics_v1_energy_checks c
LEFT JOIN deltas d ON d.account_id = c.account_id AND d.operation_id = c.operation_id
WHERE c.account_id = :account_id AND c.workout_id = :workout_id
ORDER BY c.checked_at_epoch_seconds, c.energy_check_id;
```

## Acceptance and delivery boundaries

Deliver: (1) full schema/domain audit, (2) new immutable calculation migration/writer/retention protection, (3) versioned physical reporting tables and explicit allowlisted export for local DataGrip, (4) data dictionary/ER map/examples, (5) synthetic demonstration database and reproducible refresh instructions. Start with the scoring domain; catalogue all remaining domains before promising a universal warehouse. Validate DataGrip table/FK introspection and the example queries if it is available, without installing software unnecessarily.

Tests must prove account-isolated joins using overlapping logical source IDs; no fan-out; activity Energy resolution; initial vs revised/current amounts; neutral/pending/provisional cases; original evidence survives cache pruning and replay; no fabricated legacy receipt; atomic rollback and retry idempotency; integrity and FK checks; export excludes sensitive operational columns; read-only source bytes/row counts unchanged; dictionary/view schema match; repeat export refuses overwrite; SQL examples execute against synthetic fixtures. Floating-point aggregation is not bitwise-equivalent to the application's compensated history summation (`SQLiteEnergyHistoryReaders.swift:97–111`); explain precision and compare deliberately. Do not hide accounting differences behind arbitrary rounding.

Publicly publishable: schema definitions, dictionary, ER diagram, example SQL, synthetic fixtures, versioned code. Private by default: any real workout/Health/Energy rows, derived receipts, copied databases, timestamps, source IDs and account IDs. A schema-ready PR is not evidence that private data has been published or that production migration has shipped. Deployment and permitted analyst recipient/access path remain separate explicit operational steps.


## DataGrip-specific delivery refinement (owner clarification)

The target is one private local SQLite extract opened in DataGrip, not hosted BI, a browser dashboard or remote production access. Give the analyst a durable SSD path, schema version, generated-at UTC, captured source migration ledger and source revision, extraction scope/account selection, source snapshot identity (not secret/path leaks), per-table row counts, integrity/FK results, and an explicit “data as of” timestamp. Place a small manifest beside the database and duplicate essential metadata inside `extract_metadata`. Refresh creates a new dated file; it never silently overwrites the active analyst database. The operator can switch DataGrip to the new file after verification. One consistent transaction defines the source cut; per-table timestamps taken independently do not.

Physical-table contract: `accounts(account_id)` contains only selected authorised account keys, not fabricated profile data. Parent/child tables use matching composite keys and explicit FKs; create parent rows before children with `PRAGMA foreign_keys=ON`. For a potentially missing historical lookup, retain its raw provenance ID as a documented non-FK field and expose the optional resolved relationship separately; do not manufacture a parent or filter away a fact solely to make FKs pass. Include `schema_tables`, `schema_columns`, and `schema_relationships` as in-database dictionary tables so definitions are searchable without leaving DataGrip. Dictionary distinguishes physical extracted keys, logical source joins and unsupported semantics. Fixed enumerations may have small descriptive dimensions (skills, source kinds, components) with explicit contract versions.

DataGrip handoff instructions should say: add an SQLite data source pointing at the supplied extract; enable its Read-only data-source option; refresh/synchronise introspection; select the exported schema; inspect foreign-key navigation/diagrams and run bundled parameterised sample queries. The specific menu labels should be verified against the installed DataGrip version by the implementing task rather than treated as confirmed by this source-only audit. File mode0600 restricts other users; DataGrip read-only is a usability safeguard, not de-identification. Keep canonical production credentials and live DB paths out of the project configuration. No hosted endpoint or new service is needed.

**Narrow initial coverage:** scored workout/exercise/set facts; captured calculation headers and skill lines; original Energy/history components and correction deltas; Energy checks and projection operation metadata; selected activity identity/source links necessary to understand Energy ownership. Include explicit current/initial/history labels. Defer “one universally correct current XP balance fact” until parity with the application is proven. Defer full inventory/loot/fight/journey/diary analytical facts, behavioural notification analytics and forecast success metrics; audit their source schemas now and explain exclusions rather than flatten them into misleading generic events. Imported lift history is a separate source-history domain: do not UNION it into scored-workout facts without deduplication/status semantics.

**Safe initial allowlist (still private personal data):** account key, documented business IDs, source kind, workout/activity type, exercise/template IDs, exercise/set ordinal, durations/distances/weights/reps with units, score eligibility, skill code, base/current/original/delta/floor XP clearly separated, formula/rules versions, Energy balance and rational multiplier, evidence status, event/calculation/check timestamps, projection reason/count, lineage IDs and extraction metadata. Workout/exercise titles can be useful but remain potentially identifying free text: document their sensitivity and make inclusion deliberate. **Exclude by default:** device_push_registration entirely; every delivery/outbox table; token/challenge/store_instance_id fields; raw webhook archives; operational failure text; lease/provider identifiers; raw Health or scoring input JSON; arbitrary presentation/display JSON; body_mass_reading; notification preferences and device timezones. Detailed body mass or original scoring evidence needed for specialised reproducibility should live in a separately documented restricted calculation detail scope, not leak through SELECT *.

Reproducibility vs minimisation must be explicit: if the new receipt stores a body-mass input needed to reproduce strength XP, either include it in the authorised private calculation-details scope with a sensitive classification or expose a documented redaction and say the default extract is explanatory rather than fully replayable. Never claim complete replayability while omitting required inputs.
