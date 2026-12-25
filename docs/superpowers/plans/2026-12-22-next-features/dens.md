# Lane `dens`: every later road has monsters at home and places to gather

Node: `wd-region-tiers` (its "harder species"; no card owns generator 1.1.0). No migration, route or switch: this is pure logic in `tools/world` and `Sources/IronroadCore/World`, and nothing on screen changes. Start after the composer port is joined (`wd-composer-swift`, branch `claude/keen-dirac-1qeos2`): both regenerate `WorldRegistry+Data.swift`.

Decisions: `docs/world/world-contract.md`, 4.10, writes out every rule: the boss's campfire gap (step 5′), dens (14a), gathers (14b), the two new stop fields and the extra checks. The numbers are Appendix A's pending tables. Every later region keeps its last campfire three stops from the boss (`docs/product/2026-12-22-decisions-made-for-ollie.md`, D14). A den can be fought as often as you like (`docs/product/2026-09-03-fights-monsters-and-loot.md`, "Dens") and gathers roll again on arrival, which is what keeps a region from running dry (`docs/product/2026-09-06-grill-session-decisions.md`, 9). A region keeps the generator version it started with (contract, 8.3 and 10).

1. **Reference first.** In `tools/world/ironroad_world`, let `generate` take a version. 1.0.0 stays byte for byte, its `contract` string and parameter list included. 1.1.0 stamps contract 1.1.0 and adds the five pending parameters and stop kinds 6 and 7. Mirror every species' id, tier, biomes and boss flag from `Sources/IronroadCore/SpeciesRegistry.swift`, with an agreement test like the bosses' (W-BOSS-04).
2. **Names.** Section 9.2 needs last words for both kinds and records none. Dens take Den, Lair or Haunt. A gather takes the name of its own table in `Sources/IronroadCore/GatherTables.swift` (Orchard, Spring, Herb Patch, Warren), so a stop never promises what it does not hold. Hold them to W-COPY-01, add them to 9.2 and report them as open to change.
3. **Proof files.** Golden regions for the same three specs under `assets/world/regions/1.1.0/`, and a sweep of about two hundred under `assets/world/parity/1.1.0/`, made the way `tools/world/parity_sweep.py` makes its own: every biome, tiers 1, 2 and 3, the shortest and the longest road, and the roads lane `tiers` asks for (no forks or shortcuts, at 1, 2, 4, 7 and 10 Move Points a leg). Never change a 1.0.0 region, vista or sweep; only the manifests' fingerprints may move.
4. **Swift.** Port it behind `WorldGenerator.generate(version:…)`, keep 1.0.0 in `supportedVersions`, make 1.1.0 the version for new regions, and regenerate the registry with `tools/world/emit_swift_registry.py`, never by hand. If lane `tiers` is in, carry the den's species and the gather's table into its journey rules and payload.
5. **Report** what 4.10 asks of the sweep: refusals, how often a den or gather takes a stop a shortcut could have used, and dens per biome and tier (three biomes have no tier 1 species). If a step must change, bring the evidence before changing the contract.

Tests: every 1.0.0 golden and all 630 sweep rows unchanged; 1.1.0 goldens byte for byte in both languages; the campfire and longest-gap rules on every path; each den's species belongs to its band at the region's tier and is never a boss; each gather table resolves; counts within limits; a merchant, treasure or event is never displaced; two hundred seeds in a row build; an unknown version throws. For Python use `.venv/bin/python`, read-only, or a venv from `tools/world/requirements.txt`.

## New since this brief was written (read before you start)
- `wd-composer-swift` lives on the gear session's branch (draft pull request 428). Check that it is joined before you regenerate `WorldRegistry+Data.swift`; if it is not, stop and say so.

## Rulings (made for Ollie by Claude; they settle the open points, and Ollie may overrule any of them later)
- What are dens and gathering places called? Section 9.2 needs last words for both and records none. **Dens: Den, Lair or Haunt. A gathering place takes the name of its own table: Orchard, Spring, Herb Patch or Warren.** (The four gather names already exist in the game, and tying the name to the table means a stop never promises something it does not hold. The den words are mine. A region already opened keeps its names; later ones can change.)
- How many dens and gathering places does a region have? The recorded numbers are marked as placeholders. **Use them as they stand: one or two of each per region.** (They are the only numbers on record, and each region stores the ones it was made with, so later regions can differ.)
- Report each of these under `decisions_applied`, so they can go on the decisions page.

## Decisions already on record, with their sources
- The rules for the boss's campfire gap (step 5′), dens (14a) and gathers (14b), the two new stop fields, and the extra checks. (docs/world/world-contract.md:759-841 (4.10))
- Every later region keeps its last campfire at least three stops from the boss. (docs/product/2026-12-22-decisions-made-for-ollie.md (D14))
- A den holds one species of the band's biome at the region's tier or below, and can be fought as many times as you like. (docs/product/2026-09-03-fights-monsters-and-loot.md:454-461 ("Dens"))
- Encounters come back and gathers roll again on arrival, so the region a player stands in keeps giving. (docs/product/2026-09-06-grill-session-decisions.md:110-118 (decision 9))
- The contract moves to 1.1.0 together with this generator. A region keeps the generator version it started with, and an older version's files are never changed. (docs/world/world-contract.md:1182-1196 (8.3) and 1308-1342 (10))

## What already exists (from the scout, read only: check it)
Every rule is written and none is built: docs/world/world-contract.md:759-841 (4.10), with the numbers at 1562-1592 (Appendix A).
Python already lists the two stop kinds (tools/world/ironroad_world/contract.py:152-179) and the waiting parameters and per-biome tables (:674-703). Swift has the per-biome table (Sources/IronroadCore/World/WorldRegistry+Data.swift:96-106), the monsters of each biome (Sources/IronroadCore/SpeciesRegistry.swift:263-276) and the four gather tables (Sources/IronroadCore/GatherTables.swift:35-62).
The server already runs a gathering stop (Sources/IronroadPersistence/SQLiteJourneyStore.swift:246-253), and the phone's model already carries both kinds (Apps/Shared/Orchestration/WorldMapRegion.swift:8-50).
No generator places either kind: Sources/IronroadCore/World/WorldGenerator.swift:13 is still 1.0.0. No card owns the work.

## What a Mac still has to do afterwards (list it in your notes, corrected if you changed anything)
- Nothing for the logic. Drawing a den and a gathering place on a later road comes with the journey view.
