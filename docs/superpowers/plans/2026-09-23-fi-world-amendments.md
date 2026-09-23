# World contract amendments for dens, gathers and species: plan

> **For agentic workers:** executed inline by the node's builder (one shared document and its mirrors; subagents would collide on `contract.py`). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The world contract (`docs/world/world-contract.md`) says what the app already does and what the next generator must do: it registers the `den` and `gather` node kinds and their stages, points its boss table at the species registry, and writes den and gather placement, the per-biome encounter rates and gather tables, and `boss_camp_gap_min` as rules pending generator 1.1.0. Generator 1.0.0's output stays byte-identical.

**Roadmap node:** `fi-world-amendments` (claimed on `claude/fi-world-amendments`).

**Source:** `docs/product/2026-09-03-fights-monsters-and-loot.md`, sections *Monsters*, *Campfires are far from bosses*, *Amendments to the world contract*, invariants 30, 33 and 38, and *Open calibration decisions*.

## What each amendment says

| Contract section | Amendment |
|---|---|
| §2.1 node kinds | Append `den` (#6, `stage_den`) and `gather` (#7, `stage_gather`); the list mirrors `WorldMapNode.Kind` and the server's `JourneyNodeKind`, no longer "extended by nothing". |
| §2.8 bosses | The species registry (`Sources/IronroadCore/SpeciesRegistry.swift`) is the one record of every species, bosses included. The table stays as the world's read of it (id, name, tier, lean, weakness, stage radius, art) and must agree with the registry (new check W-BOSS-04). The `drops` column is retired: the registry carries each drop table inline, and the `drops_*` ids never existed in the app. |
| §2.10 overlays | The pile overlay may sit on a den as well as the boss. |
| §4.10 (new) | Pending for generator 1.1.0: the boss campfire gap (a change to step 5), den placement and species choice, gather placement and table choice, the region document fields `species` and `gather_table`, and the per-biome encounter rate. Written, not implemented. |
| §5 stages | Append `stage_den` (`monster_mark`, `pile_mark`) and `stage_gather` (`yield_mark`). |
| §10 versioning | Generator 1.0.0's node-kind prefix is #0–#5; the contract's own version moves to 1.1.0 with generator 1.1.0. |
| §12 conformance | New rows W-BOSS-04 (bosses agree with the species registry) and W-GEN-03 (a generator places only the node kinds of its prefix; pending rates are well formed). |
| Appendix A | Two new tables: pending parameters (`boss_camp_gap_min`, den and gather counts) and per-biome rates (encounter per mille, gather tables). |

The fights document's line saying the contract "lives on an unmerged branch" becomes a one-line pointer to the amendment.

## Files

- `docs/world/world-contract.md`: the amendments above.
- `tools/world/ironroad_world/contract.py`: mirror the new rows (`NODE_KINDS`, `STAGE_SOCKETS`, the node-kind prefix), drop `Boss.drops`, add `PendingParams`/`PENDING_PARAMS_1_1_0` and `BiomeRates`/`BIOME_RATES_1_1_0`. `GenParams` is **not** touched: every field of it is serialised into every region document, so a new field would change every golden file.
- `tools/world/tests/test_foundations.py`: W-REG-01 for the new tables; W-GEN-03 contract-level checks.
- `tools/world/tests/test_generate.py`: W-GEN-03, 1.0.0 places only its prefix kinds across the W-GEN-01 seeds and the golden regions.
- `tools/world/emit_swift_registry.py` and the regenerated `Sources/IronroadCore/World/WorldRegistry+Data.swift`: bosses gain weakness and art; the per-biome rates are emitted for the Swift side to check. The emitter gains `--check`, run by the new `tools/world/tests/test_emit_swift_registry.py`, so the Swift copy the W-BOSS-04 test reads cannot go stale.
- `tools/world/tests/test_geometry_data.py`: one `Boss(...)` fixture loses its `drops` argument.
- `Sources/IronroadCore/World/WorldRegistry.swift`: `WorldBoss` gains `weakness` and `art`; two small pending-data types.
- `Tests/IronroadCoreTests/SpeciesRegistryTests.swift`: W-BOSS-04 against `WorldRegistry.bosses`.
- `Tests/IronroadCoreTests/GatherTablesTests.swift`: every pending per-biome gather table id resolves in `GatherTables`.
- The nine manifests under `assets/world/regions/1.0.0/` and `assets/world/vistas/1.0.0/`: only `contract.py`'s hash and the fingerprint change (the 2026-09-22 reseed precedent).
- `docs/product/2026-09-03-fights-monsters-and-loot.md`: the one outdated line.

## Tests, and the bug each catches

- W-REG-01 node kinds and stage sockets (existing tests, now over the appended rows): the contract gains a kind or socket that `contract.py` lacks, or the other way round.
- W-REG-01 pending tables (new): Appendix A's pending parameters or per-biome rates drift from `contract.py`.
- W-GEN-03 prefix (new): someone adds `den` or `gather` to generator 1.0.0's placement without a generator bump, which would silently change recorded regions.
- W-GEN-03 rates (new): a pending rate outside 0 to 1,000, a biome with no gather table, a biome missing from the table, or a `boss_camp_gap_min` that step 5's amendment cannot satisfy (not less than `camp_gap_max`, or leaving no room after the first campfire).
- W-BOSS-04 (new, Swift): the world generator's boss picks and the fight's boss species drift apart in id, name, tier, lean, weakness or art.
- Gather ids (new, Swift): a pending per-biome gather table names a table the app does not have.
- Byte identity (existing): the three golden regions, six vistas, W-MAN-01, `parity_sweep.py --check` and the Swift "World generator parity" suite, all unchanged.

## Assumptions

- `[ASSUMPTION]` `boss_camp_gap_min` = 3 legs; den count 1 to 2 and gather count 1 to 2 per region; encounter rate 150 per mille in pine scarp, still grove, high fell and flooded causeway (the fights document's "woods, forests, fells and causeways") and 100 elsewhere; gather tables per biome as in Appendix A. All placeholders, all listed as open calibration in the fights document.
- `[ASSUMPTION]` Stage socket positions: `monster_mark` (0, 0, 3000) yaw 180, `pile_mark` (1200, 0, 2000) yaw 0, `yield_mark` (−600, 0, 800) yaw 180, all inside the default 4 000 mm stage radius.
- `[ASSUMPTION]` The placement rules in §4.10 are a written proposal binding from generator 1.1.0; the implementer of 1.1.0 may revise them with evidence from its own sweep, as the 2026-09-22 reseed amendment did for 1.0.0.
- `[ASSUMPTION]` The contract version stays 1.0.0 in code until generator 1.1.0: generator 1.0.0 stamps `contract: 1.0.0` into every document it emits, so bumping it now would change every golden file.
- `[ASSUMPTION]` Retiring the `drops` column (see above) rather than keeping ids that name nothing.

## Steps

- [x] Plan committed, branch pushed, draft PR opened.
- [x] Red: amend §2.1, §5 and Appendix A in the contract; run W-REG-01 and watch it fail on the missing mirrors.
- [x] Green: mirror in `contract.py` (edited through scripted replacements, never a formatter); W-REG-01 passes.
- [x] Red then green: W-GEN-03 prefix and rates tests; prove the prefix test by temporarily adding `den` to 1.0.0's placement kinds and watching it fail.
- [x] §2.8 pointer, `drops` column retired, §2.10, §4.10, §10, §12 prose; W-REG-01 bosses test adjusted.
- [x] Emitter and regenerated Swift data; W-BOSS-04 and gather-id tests red then green in Swift.
- [x] Refresh the nine manifests (contract.py hash and fingerprint only) and confirm W-MAN-01.
- [x] Fights document line.
- [x] Gates: world Python suite; `parity_sweep.py --check`; full Swift suite; `git diff origin/master -- tools/world` holds only intended lines.
- [ ] PR ready, claim left active, report to the strategist.
