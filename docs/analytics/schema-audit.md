# Ironroad analyst schema audit — 6 October 2026

## Scope and conclusion

Read-only source audit of the registered migrations through `v71-energy-checks`, helper migrations and selected authoritative writers/readers at baseline master `d4761253d`. No production connection, data download, database copy or native build was performed. Final DDL was cross-checked against the parent-provided metadata-only `source-schema-v71.json` from an existing isolated migrated rehearsal: 96 tables including `grdb_migrations`, of which 95 are application tables. In-memory empty schema introspection was used solely to verify declared primary keys; no data rows were loaded. This is a schema/semantic audit, **not a measured production data-quality or query-performance certification**. The inventory below enumerates logical application table names inferred from source, excluding intermediate rebuild tables, SQLite internals and GRDB's migration ledger. Verify the live schema with `sqlite_schema` and PRAGMAs on an approved consistent export before publication.

The operational database has useful natural keys, extensive checks, transactions, replay evidence and recent account-scoped foreign keys. It is **not ready to be handed to ordinary analysts as an undocumented raw database**. The principal obstacle is semantic: multiple tables represent the same XP at different processing stages, current projection rows are replaced, source records can describe the same activity, and a few names conceal different kinds of key or unit. A curated read-only reporting layer and dictionary are justified; wholesale physical renaming is not.

## Severity-ranked findings

| Priority | Finding and evidence | Consequence | Recommended remedy |
|---|---|---|---|
| P1 | **“Immutable” XP comments are obsolete for current projections.** `Database.swift:92,182` describes append-only/original rows, but `SQLiteProjectionStore.swift:194–196` deletes `xp_event` and `workout_set_xp`, then replaces them; `SQLiteWorkoutReingestion.swift:74` updates scoring input and revision. | A historical analysis of what the player originally received changes after replay. Row `xp_event.id` is unsuitable as a durable analytical fact identity across runs. | Label these as current projection; use stable account/source/skill/component keys. Capture immutable initial calculation receipts, with input/revision/version and evidence frozen at calculation time. Keep later calculations/corrections separately linked. Correct stale prose in the dictionary. |
| P1 | **XP has several grains and stages, not a single additive `xp` measure.** `SQLiteEnergyHistoryAccounting.swift:69–106` applies the activity-aware Energy join, sums muscle memory, subtracts decay and adds balance clamps. `game_event_skill_award` is a delivered outcome; `derived_award` and `lamp_spend` audit amounts already enter the XP ledger (`Database.swift:1126–1140,1870`). | Summing raw `xp_event.xp` undercounts/overcounts current credited XP. UNIONing grants/derived awards/receipts with the ledger counts the same award again. Adding every `after_amount` adds snapshots rather than movements. | Publish explicitly named facts: base/current XP, frozen initial awarded XP, signed XP movements, current balance. Expose source kind, component and units; reconcile against the application's canonical totals reader. Never merge audit copies into the balance fact. |
| P1 | **Partial historical evidence is indistinguishable without coverage metadata.** `energy_history_source.capture_reason` distinguishes `initialScore` and `beforeEnergyCheck` (`Database.swift:2445`); the latter is a later baseline, not original score time. Cached outcomes have one mutable `energy_snapshot_row`; pruning preserves only currently referenced outcome/check snapshots (`SQLiteRecoveryEnergySnapshotStore.swift:62–77`). | A plausible-looking receipt may represent a later capture; original Energy inputs can disappear after reference replacement and retention pruning. Historical data cannot be truthfully retrofilled with today's state. | New immutable calculation evidence must embed the values needed to reproduce its explanation, preserve referenced evidence or a complete frozen copy, label capture stage and completeness. Expose `not_recorded`, `legacy_baseline`, `complete` coverage; do not fabricate originals. |
| P1 | **Account ownership is not consistently enforced by relational constraints.** v9 adds `user_id` to globally workout-keyed tables but retains workout-only foreign keys (`Database.swift:526–558`). `body_mass_reading.projection_run_id` has an ID-only FK (`:1682`); fight/drop and random-event reward ownership also have ID-only FKs (`:1009`, `SQLiteRandomEventStore.swift:25`). New Energy check and adjustment FKs are correctly compound (`:2460–2524`). | A valid parent ID does not itself prove the child's account matches the parent. A generic tool that learns joins from FKs misses the mandatory account predicate. This is a schema gap, **not evidence of current cross-account corruption**. | Every analyst join includes `user_id` plus entity key. Export one authorised account by default and validate ownership. Later add compound unique parent keys/FKs for selected gaps only after orphan/owner audits and a portable rebuild rehearsal; never “repair” mismatches silently. |
| P2 | **Source/workout/activity identity is overloaded.** `activity_record` can contain both Hevy and Health records for one canonical `activity` (`Database.swift:2142–2200`). `workout_log` also carries derived awards, and `xp_event.workout_id` names synthetic grants/activity IDs as well as source workouts. `game_event` source spelling `healthKit` differs from activity-record `health`. | Counting rows across logs/imports/activity records overstates actual workouts; joining a source-workout ID directly to activity ID is wrong. | Publish an entity type plus ID, a canonical activity fact and a source-record bridge. Keep historical lift imports separate from scored workouts. Map source enums in views while retaining raw values. |
| P2 | **No analyst contract or relational dictionary exists in the schema.** No reporting `CREATE VIEW` was found in the baseline persistence sources. Catalogues for skill/item/diary/region labels largely live in code/content; no universal account dimension is declared. `source_ref`, `evidence_ref`, `cause_key`, `operation_key` contain domain-specific identities. | Analysts must reverse-engineer Swift/JSON and prefix conventions before making safe joins. “FK absent” does not mean unrelated; “same suffix” does not mean same entity. | Publish versioned views, table/column dictionary, relationship catalogue including logical vs enforced status, grain/additivity/lifecycle tags and examples. Resolve content labels using a versioned content extract, not guesses from IDs. |
| P2 | **JSON fields contain important repeatable facts.** Examples: scoring input, activity revisions, Energy check `final_totals_json`, history `display_json`, fight choices, rewards, forge/diary content. | BI software cannot discover fields/relationships and naïve JSON expansion multiplies parent measures. Some fields are sensitive or large. | Expand selected repeated children into separate reporting facts (check skill totals, calculation skills/steps, activity record bridge) with explicit parent keys. Keep raw JSON out of the default analyst surface, offer controlled drill-down. Do not dynamically expose arbitrary JSON paths as stable columns. |
| P2 | **Time and unit names are inconsistent.** `*_at` is Unix epoch seconds (Double/Real) in writers; `since`, `last_observation`, `window_start`, `passive_anchor`, `as_of` are also instants. `xp_forecast_nudge.day` is a local calendar date while `shop_transaction.day` is an integer rotation day. `kinetics_forge.current_units`/`eligible_units` use integer units whose scale is not in their name; `cost` is Energy points in one domain and movement points in another. | Wrong epoch/date conversion, timezone bucketing and unit mixing create believable wrong analyses. | Expose both `*_at_unix_seconds` and documented UTC ISO timestamps; retain fractional epoch precision. Publish local-date timezone rules explicitly; never reinterpret local day as UTC. Rename in views to `energy_cost_points`, `movement_cost_points`, `energy_balance_points`, `xp_amount`, etc. Confirm forge scale from Core before conversion. |
| P2 | **Nulls and state transitions need documentation.** Energy pending/neutral/applied shapes, missing old scoring input/base values, pending outcomes, uncompleted fights, open decay pauses and no prior workout start are distinct (`Database.swift:336–419,1620,1783`). | `COALESCE(...,0)` turns unknown/unavailable into a measured zero; missing receipts become “zero reward”. | Provide state and coverage columns. Document null per field and eligible population; use explicit denominators and LEFT JOIN for optional relationships. Only coalesce additive missing child totals where business semantics prove zero. |
| P2 | **Indices are application-oriented, not yet analyst-tested.** Useful account-leading indexes exist for imports, Energy checks and snapshots; `xp_event` skill/time indexes lack account prefix, `game_event` chronological index starts state rather than account, `workout_log` has no account/end-time index. `activity_record` has no account/activity-id-leading index (match index uses account/type/source/window). | Account date-range extracts and parent-child reporting could scan more rows than necessary. No production latency or row-volume regression is established. | Test representative queries on a consistent export using EXPLAIN QUERY PLAN and realistic volume. Add analytical indexes to exported marts first: `(user_id, ended_at, workout_id)`, `(user_id, skill, occurred_at, id)`, `(user_id, activity_id, record_id)`. Add OLTP indexes only when measured benefit justifies write/storage cost. |
| P2 | **Operational delivery/configuration tables should not be the default analyst dataset.** Device registrations contain push tokens; delivery rows contain operational IDs and failure details; source payloads can contain health/workout detail (`Database.swift:851–941`). | An entire production SQLite file is a much wider disclosure than a reporting dataset. SQLite views in the same file are not an access-control boundary. | Produce an explicit allowlisted export, read-only and account scoped; exclude tokens, challenge material, raw content and provider error payloads by default. Include extraction time/schema/source commit and dataset coverage in its manifest. |
| P3 | **Migration names do not establish order and original CREATE is not final schema.** v33 precedes v29/v34/v24/v25; game_event and others are rebuilt by helper migrations (`Database.swift:1543–1680`; `OutcomeSourceMigration.swift:32`). | A static parser or human reading only the first CREATE reports obsolete keys/checks/columns. | Generate final-schema metadata from a freshly migrated empty DB or approved snapshot. Record registered migration order, `sqlite_schema`, `table_xinfo`, `foreign_key_list`, `index_list/index_xinfo`. No need to renumber shipped migrations. |

## Recommended publication shape

1. **Operational store unchanged except additive audit receipts:** preserve stable production table names; avoid wide rebuilds for cosmetic improvements.
2. **Versioned `analytics_*` interface:** views or a separate export provide descriptive columns, UTC dates, explicit entity/grain and source/coverage tags. Version and test this interface like an API.
3. **Analyst-safe SQLite mart:** a consistent export with only approved tables/views, no live service credentials/tokens; immutable manifest containing schema version, extraction timestamp, account scope and record counts. A plain file containing excluded raw tables is not safe just because the default view hides them.
4. **Human documentation:** one start-here page, domain map, generated dictionary with PK/FK/uniqueness/units/null semantics, “how to join” examples and reconciled golden queries.
5. **Keep future warehouse migration optional:** A local DataGrip connection to the curated SQLite export is a practical first publication target; production scale and performance remain unmeasured. The curated grain/keys allow later DuckDB/Postgres/Parquet ingestion without changing the game store now.

### Suggested facts / dimensions

| Interface | One row per | Important keys / measures |
|---|---|---|
| `analytics_workouts` | account + scored/logged entity | Account and workout ID; explicit entity kind; start/end UTC; deletion and score coverage. Do not imply every log row is a physical workout. |
| `analytics_workout_sets` | account + workout + exercise occurrence + set occurrence | Preserve occurrence indices (repeated templates are distinct); kg, repetitions, metres, seconds, scored state. |
| `analytics_workout_set_skill_xp` | above + skill | Current attributed XP, projection/version label; do not place parent workout totals on every row as summable measures. |
| `analytics_activities` / `analytics_activity_records` | canonical activity / source record | Account+activity key, account+record key; source bridge and link state; avoid counting both source records as separate activities. |
| `analytics_calculation_receipts` / `analytics_calculation_skill_xp` / `analytics_calculation_steps` | immutable calculation / skill / ordered calculation step | Parent receipt ID with account; source/workout/activity references, formula/scoring/Energy versions, evidence completeness; typed base/factor/credited measures. |
| `analytics_energy_checks` / `analytics_energy_check_skills` | accepted check / check+skill | Account+operation key; changed flag, from/to balances and factors; direct XP delta and floor credits separately; parent/source impact may include later workouts. |
| `analytics_xp_movements` | stable source+skill+component+operation or opening baseline | Signed movements with initial-score versus legacy-baseline distinction; never union raw event + derived audit + delivered receipt as additive facts. |
| `analytics_xp_balances` | account+skill at export time | Reconciled current totals including Energy, bonuses, decay/clamp/grants. It is a point-in-time fact, not an append-only movement. |
| `analytics_skills`, `analytics_items`, `analytics_content_versions` | published catalogue item/version | Stable IDs plus human labels; versioned extract from real catalogue, not strings inferred from ID format. |

### Join and aggregation rules

- Use account plus full compound keys even when a raw PK is globally unique. Never join on `id` or `source_ref` without naming its domain.
- Join workout → exercise on `(user_id, workout_id)`; exercise → set also `exercise_index`; set → skill XP also `set_index`. Aggregate XP before joining another one-to-many child, such as drops or activity records.
- Energy history source → origin/adjustment joins on `(user_id, source_kind, source_id)`; amount grain additionally includes skill+component. Adjustments have operation+revision and are signed movements; `after_amount` is a checkpoint. Do not sum checkpoints.
- Check → adjustments joins on `(user_id, operation_key)` with `operation_kind='energyCheck'` and matching projection ID; a changed workout check can also affect later progression and level-floor grants. Its total effect is not necessarily only that workout's direct XP change.
- Activity → source record joins on account+activity; one canonical activity can have several source records. Source-workout linkage is not always one-to-one with canonical activity.
- Outcome `game_event` → skill award/progression must use account+event ID, with schema version where the relationship declares it. Outcome before/after skill totals are snapshots, not additive earnings.
- `derived_award`, `lamp_spend`, `operator_item_grant`, drop/reward tables are distinct audit perspectives; do not count them again beside the corresponding balance/ledger facts.
- Historical lift-import tables are unscored display/history evidence, not additional credited sessions. Plans/nudges are intentions, not completed workouts.

### Publication acceptance checks

- Generate final-schema table/column/PK/FK/index inventory; every published field has meaning, units, null meaning and lineage; every fact has an explicit unique grain.
- Validate scoped parent ownership and foreign keys, missing logical parents, unique grain, JSON shape/version and finite numerical values without mutating data.
- Check analyst current totals against the server's canonical totals reader on synthetic fixtures covering all Energy tiers, muscle memory, activity linking, grants, decay, clamps, deletions, source edits and rescores.
- Verify immutable receipts survive input updates, replays, later Energy checks and cache pruning; repeated operations do not duplicate receipts; legacy coverage remains explicit.
- Demonstrate one workbook-friendly SQL answer to: “Which inputs and multipliers produced this workout's initial XP, and which later checks changed its credited XP?”
- Validate query plans and row counts for date/account extracts; confirm exported file excludes tokens/raw operational payloads and preserves a transactionally consistent snapshot.

## Logical table inventory

Every table below is a baseline operational table, not a proposed rename. Primary keys are verified against the parent-provided final v71 DDL. Source references identify the originating declaration (later migrations can widen it); use the generated final-schema metadata for authoritative column details. Always include `user_id` in analytical joins even when the physical PK omits it. Lifecycle tags are semantic summaries, not proof that SQL itself forbids UPDATE/DELETE.

**Inventory: 95 application tables.** Internal `sqlite_sequence` and `grdb_migrations` are not business facts.

### Workout ingestion and replay

| Table | Declared final primary key | Role and lifecycle | Source declaration |
|---|---|---|---|
| `ingest` | `workout_id` | Mutable ingest state and error; not training fact | `Database.swift:62` |
| `exercise_template` | `id` | Mutable source catalogue cache; nullable descriptive fields | `Database.swift:118` |
| `workout_log` | `workout_id` | Current logged/scored entity, can be soft deleted; not exclusively physical workouts | `Database.swift:135` |
| `workout_exercise` | `workout_id`, `exercise_index` | Current ordered exercise trace | `Database.swift:150` |
| `workout_set` | `workout_id`, `exercise_index`, `set_index` | Current set measurements and scoring status | `Database.swift:162` |
| `workout_set_xp` | `workout_id`, `exercise_index`, `set_index`, `skill` | Current replayable set-skill XP | `Database.swift:184` |
| `workout_exercise_attribution` | `user_id`, `workout_id`, `exercise_index`, `skill` | Persisted scoring attribution share | `Database.swift:1496` |
| `workout_scoring_input` | `user_id`, `workout_id` | Latest replay input JSON and source revision | `Database.swift:1611` |
| `workout_base_award` | `user_id`, `workout_id` | Current base XP stages; nullable legacy coverage | `Database.swift:1620` |
| `workout_revision` | `id` | Observed source discrepancy, not proof it was applied | `Database.swift:1273` |
| `workout_revision_application` | `user_id`, `cause_key` | Applied revision audit and prior input | `Database.swift:1629` |
| `scoring_rescore_operation` | `user_id`, `operation_id` | Rescore idempotency and projection linkage | `Database.swift:1640` |
| `projection_run` | `id` | Replay execution audit, changed levels JSON | `Database.swift:1524` |
| `reconciliation_cursor` | `user_id` | Mutable source polling cursor | `Database.swift:1293` |
| `workout_import_state` | `user_id` | Mutable bootstrap/import progress | `Database.swift:1702` |
| `workout_import_queue` | `user_id`, `workout_id` | Import queue, not guaranteed scored | `Database.swift:1719` |
| `lift_history_import` | `user_id` | Mutable full-history/rescan progress | `Database.swift:2055` |
| `lift_history_workout` | `user_id`, `workout_id` | Imported display history, not XP ledger | `Database.swift:2066` |
| `lift_history_exercise` | `user_id`, `workout_id`, `exercise_index` | Imported historical exercise occurrence | `Database.swift:2075` |
| `lift_history_set` | `user_id`, `workout_id`, `exercise_index`, `set_index` | Imported historical set measurements | `Database.swift:2087` |

### XP and progression

| Table | Declared final primary key | Role and lifecycle | Source declaration |
|---|---|---|---|
| `xp_award` | `workout_id`, `kind` | Idempotency award marker; earned or granted | `Database.swift:83` |
| `xp_event` | `id` | Current replayable ledger XP, before Energy projection | `Database.swift:94` |
| `rolling_best` | `user_id`, `exercise_id` | Mutable/rebuilt peak and reference cache | `Database.swift:71` |
| `skill_decay_event` | `id` | Decay debit ledger; xp_removed is positive magnitude | `Database.swift:1050` |
| `muscle_memory_event` | `id` | Bonus XP component before Energy projection | `Database.swift:1109` |
| `derived_award` | `id` | Receipt/idempotency audit; already represented in XP ledger | `Database.swift:1140` |
| `body_mass_reading` | `id` | Health/manual observation and optional replay linkage | `Database.swift:1682` |
| `decay_pause` | `user_id`, `pause_id` | Requested intervals; effective allowance is computed | `Database.swift:1783` |
| `kinetics_policy` | `id` | Feature effective-time configuration | `Database.swift:1748` |
| `kinetics_forge` | `user_id`, `workout_id` | Forge unit and balance accounting, current/replay-sensitive | `Database.swift:1752` |
| `lamp_spend` | `id` | Lamp redemption receipt; XP already in ledger | `Database.swift:1874` |

### Energy and immutable history

| Table | Declared final primary key | Role and lifecycle | Source declaration |
|---|---|---|---|
| `recovery_energy_workout_debit` | `sequence` | Energy debit, insertion cursor differs from occurrence time | `Database.swift:217` |
| `recovery_energy_xp_outcome` | `workout_id` | Current Energy outcome plus selected original scored fields | `Database.swift:251` |
| `recovery_energy_snapshot` | `id` | Accepted cache evidence; unreferenced old rows pruned | `Database.swift:2413` |
| `recovery_energy_check` | `id` | Accepted immutable check receipt, changed or unchanged | `Database.swift:2484` |
| `energy_history_source` | `user_id`, `source_kind`, `source_id` | Frozen display and baseline capture context | `Database.swift:2445` |
| `energy_history_origin_amount` | `user_id`, `source_kind`, `source_id`, `skill`, `component` | Frozen initial or legacy-baseline amount | `Database.swift:2452` |
| `energy_history_adjustment` | `user_id`, `operation_key`, `source_kind`, `source_id`, `skill`, `component` | Signed append-only differences and after-value checkpoint | `Database.swift:2460` |

### Canonical activity and planning

| Table | Declared final primary key | Role and lifecycle | Source declaration |
|---|---|---|---|
| `activity` | `user_id`, `activity_id` | Canonical current physical effort, scoring/rules revisions | `Database.swift:2145` |
| `activity_award_skill` | `user_id`, `activity_id`, `skill` | Current priced base skill XP, replaced on identity changes | `Database.swift:2162` |
| `activity_record` | `user_id`, `record_id` | Source recording linked to canonical activity, possibly pending | `Database.swift:2172` |
| `activity_revision` | `user_id`, `activity_id`, `revision` | Identity/scoring decision history | `Database.swift:2200` |
| `activity_settlement` | `user_id`, `activity_id` | One settled loot decision and seed | `Database.swift:2270` |
| `activity_correction_operation` | `user_id`, `operation_id` | Applied operator correction receipt | `Database.swift:2354` |
| `xp_forecast_plan` | `user_id`, `plan_id` | Mutable intended session, never completed-workout evidence | `Database.swift:2373` |
| `xp_forecast_library` | `user_id` | Last routine-library cache | `Database.swift:2383` |
| `xp_forecast_nudge` | `user_id`, `kind`, `day` | Decided planner notice, not workout completion | `SQLiteXPForecastNudgeStore.swift:13` |

### Player outcome and communications

| Table | Declared final primary key | Role and lifecycle | Source declaration |
|---|---|---|---|
| `game_event` | `event_id` | Pending then terminal workout outcome receipt | `Database.swift:662` |
| `game_event_skill_award` | `event_id`, `skill` | Delivered award by skill, not current balance | `Database.swift:751` |
| `game_event_progression` | `event_id`, `skill` | Before/after progression snapshot distinct from awarded amount | `WorkoutOutcomeSnapshotMigration.swift:153` |
| `game_event_presentation` | `event_id` | Stored user-facing outcome copy | `Database.swift:773` |
| `game_event_reward` | `event_id` | Sealed drop descriptor, not independent item grant | `SealedRewardOutcomeMigration.swift:26` |
| `event_receipt` | `event_id` | Seen/acknowledged state | `Database.swift:808` |
| `notification_preference` | `user_id`, `singleton_id` | Mutable user preferences | `Database.swift:826` |
| `device_push_registration` | `installation_id`, `platform` | Mutable registration containing sensitive push token | `Database.swift:851` |
| `push_delivery` | `delivery_id` | Per-registration mutable outbox state, not user engagement | `Database.swift:886` |
| `workout_level_up_notice` | `notification_id` | Per-skill or fitness milestone notice; inspect final v38 key | `PerSkillLevelUpNotificationMigration.swift:13` |
| `level_up_push_delivery` | `delivery_id` | Milestone outbox | `PerSkillLevelUpNotificationMigration.swift:37` |
| `correction_event` | `event_id` | Replay correction presentation/seen audit | `CorrectionOutcomeMigration.swift:10` |
| `correction_push_delivery` | `delivery_id` | Correction outbox | `CorrectionOutcomeMigration.swift:38` |
| `decay_digest_event` | `event_id` | Decay summary notice and seen state | `DecayDigestMigration.swift:8` |
| `decay_digest_push_delivery` | `delivery_id` | Decay outbox | `DecayDigestMigration.swift:32` |
| `random_event_arrival_notice` | `event_id` | Visitor arrival notice | `SQLiteRandomEventStore.swift:292` |
| `random_event_push_delivery` | `delivery_id` | Visitor outbox | `SQLiteRandomEventStore.swift:307` |
| `equipment_discovery_notice` | `event_id` | Equipment notice | `SQLiteEquipmentDiscoveryPush.swift:11` |
| `equipment_discovery_push_delivery` | `delivery_id` | Equipment outbox | `SQLiteEquipmentDiscoveryPush.swift:26` |
| `diary_tier_notice` | `user_id`, `diary_id`, `tier` | Announced completion receipt, possibly baseline | `SQLiteDiaryTierPush.swift:10` |
| `diary_tier_push_delivery` | `delivery_id` | Diary outbox | `SQLiteDiaryTierPush.swift:27` |
| `diary_tier_push_baseline` | `user_id` | One-time silent baseline marker | `SQLiteDiaryTierPush.swift:72` |
| `xp_forecast_nudge_push_delivery` | `delivery_id` | Planning nudge outbox | `SQLiteXPForecastNudgeStore.swift:30` |

### Inventory, rewards and fights

| Table | Declared final primary key | Role and lifecycle | Source declaration |
|---|---|---|---|
| `bag_item` | `user_id`, `item_id` | Current item quantity/worn state | `Database.swift:994` |
| `equipment_drop` | `user_id`, `source_workout_id`, `item_id` | Earned equipment and equip state; not whole inventory | `Database.swift:492` |
| `equipment_pilot_roll` | `user_id`, `workout_id`, `item_id` | Roll outcome, including losses | `Database.swift:1896` |
| `equipment_discovery` | `id` | Discovery and frozen item content | `Database.swift:1911` |
| `equipment_discovery_action` | `user_id`, `operation_id` | Player discovery decision audit | `Database.swift:1927` |
| `skill_pet` | `id` | Once-earned pet proof | `Database.swift:1169` |
| `session_drop` | `id` | Loot grant with mutable opened timestamp | `Database.swift:1204` |
| `session_drop_roll` | `user_id`, `workout_id`, `entry_index` | Seeded/replay roll evidence, no declared workout FK | `Database.swift:1514` |
| `operator_item_grant` | `id` | Every operator grant, operation ID intentionally not unique | `Database.swift:2401` |
| `shop_transaction` | `id` | Sale/buy audit; coins are legacy after retirement migration | `Database.swift:1240` |
| `fight` | `id` | Mutable open fight then submitted result; input/choice JSON | `Database.swift:967` |
| `fight_drop` | `id` | Fight item reward, parent fight logical ownership requires account join | `Database.swift:1009` |
| `pile_item` | `id` | Dropped/recovered item state | `Database.swift:1020` |
| `random_event_capability` | `user_id` | Mutable opt-in/capability | `SQLiteRandomEventStore.swift:8` |
| `random_event` | `id` | Visitor event and completion state | `SQLiteRandomEventStore.swift:13` |
| `random_event_reward` | `event_id`, `item_id` | Reward proof; account must match parent | `SQLiteRandomEventStore.swift:25` |

### Journey and diaries

| Table | Declared final primary key | Role and lifecycle | Source declaration |
|---|---|---|---|
| `journey_spend` | `id` | Movement-point spend log | `Database.swift:1074` |
| `journey_node_event` | `id` | Arrival effects; repeated rest/visit vs once-only treasure/event | `Database.swift:1316` |
| `journey_gather` | `id` | Gather attempt including empty reward, items JSON | `Database.swift:1423` |
| `clue_scroll` | `id` | Issued challenge and completion; final schema has no expiry | `Database.swift:1561` |
| `diary_outing` | `user_id`, `outing_id` | Submitted Health outing evidence | `SQLiteDiaryStore.swift:15` |
| `diary_reward_claim` | `user_id`, `diary_id`, `tier` | Persisted claim and reward items | `SQLiteDiaryStore.swift:21` |
| `diary_strike` | `user_id`, `task_id`, `evidence_ref` | Persisted strike | `SQLiteDiaryStore.swift:25` |
| `diary_notice` | `user_id`, `task_id` | Remembered notice evidence/seen state, not all diary completion facts | `SQLiteDiaryStore.swift:29` |
| `content_version` | `version` | Published diary content snapshot | `SQLiteDiaryStore.swift:34` |

## Proposed physical schema changes vs naming changes

- **Now:** additive immutable calculation receipts/children, clear account-scoped parent keys and uniqueness, durable formula/evidence coverage; reporting metadata/views/export and documentation.
- **Next, evidence-led:** selected missing scoped foreign keys and indexes after consistent-export quality checks and portable migration rehearsal.
- **Do not do now:** bulk rename production tables/columns, renumber migrations, blindly rebuild every table, turn all nullable columns into zero, or invent user/item dimensions unsupported by real source data. Human-facing aliases achieve naming improvements with less migration risk.
- **Coverage caveat:** this inventory is intentionally source-based. It does not assert that every table has rows in production, that every historical row meets logical ownership rules, or that all old evidence exists. Publish those measurements only after the approved export is examined.
