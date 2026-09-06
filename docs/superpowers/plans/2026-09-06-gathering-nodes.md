# Gathering Nodes — Implementation Plan

> **For agentic workers:** one implementer builds this on the current branch, proved by
> `./scripts/test.sh` inside the running Swift 6.2.4 container. A second, independent reviewer
> reads the result adversarially before it is committed. Steps use checkbox syntax; tick them in
> the commit that completes them. Two files under `Apps/` change: the shared region model (which
> `swift test` compiles) and one iOS marker switch (a text edit; it cannot be compiled here).

**Date:** 2026-09-06
**Roadmap node:** `fi-gathering` (claimed on `claude/fight-screen-xcode-gates-b45tnt`).
**Design:** `docs/product/2026-09-03-fights-monsters-and-loot.md`, *Gathering nodes*: "A second
new node kind, **gather**: an orchard, a spring, a herb patch, a warren, placed by the generator
per biome the way dens are. Walk up and gather. The yield is rolled from the node's table, keyed
to the spend log entry (region seed, node id, arrival ordinal), so replay reproduces it and the
projection rule holds. The yield goes to the bag: food, potions, and the odd thing worth selling.
**One gather per arrival** … No gather node ever yields anything that touches the ledger, and
gather tables fall under the same route-disjointness test as species drop tables." Depends on
`fi-core` and `wd-nodes` (both merged).
**Architect:** this document is the design. Decisions Ollie may want to overturn are marked
**Assumption** and must be repeated in the commit message.

## Goal

The map gains the `gather` node kind with a named table per node; arriving at one, inside the
spend's transaction, rolls its yield from the spend-log entry and credits the bag, once per
arrival, audited. The lowlands gets two gather nodes in place of two of its waypoints so the
kind is reachable today. Nothing a gather yields is ledger-side, by test.

## Decisions

1. **The map.** `WorldMapNode.Kind` gains `gather`; `WorldMapNode` gains `gatherTableID:
   String?` (required for a gather, nil otherwise; `validate()` gains `gatherWithoutTable`, the
   den precedent). The lowlands' leg 4 `crossing` becomes `kind: .gather, gatherTableID:
   "orchard"` and leg 10 `causeway` becomes `kind: .gather, gatherTableID: "spring"`
   (**Assumption**: two of the three waypoints, leaving the gate and the scarp as plain road;
   positions and ids unchanged so the plate art still fits). `Apps/iOS/WorldMap/
   WorldMapNodeMarker.swift`'s exhaustive glyph switch gains `case .gather: "leaf.fill"` by text
   edit; say in the commit and HANDOVER that it was not compiled here.
2. **The server mirror.** `JourneyNodeKind` gains `gather`; `Journey.Constants.regionNodeKinds`
   for the lowlands changes legs 4 and 10; `regionGatherTables: [String: [Int: String]]` mirrors
   the table ids, and `journeyMirrorsTheNodeKinds` (both directions) plus a new
   `journeyMirrorsTheGatherTables` pin all of it against `WorldMapRegion.lowlands`.
   `Journey.Constants.validate()` also checks every gather leg has a table id and every table id
   resolves in the registry.
3. **Yield tables, a registry.** `GatherTables.all: [String: GatherTable]` with four tables
   (**Assumption**, all quantities and weights; items are existing catalogue content, nothing
   new is authored):

   | Table id | Name | Entries (`perMille`, `minimum…maximum` quantity) |
   |---|---|---|
   | `orchard` | Orchard | `bread` 600 (1…3), `pie` 250 (1…1), `stew` 150 (1…1) |
   | `spring` | Spring | `stoneskin_draught` 450 (1…1), `hawkeye_tonic` 350 (1…1), `stew` 200 (1…1) |
   | `herb_patch` | Herb Patch | `strength_draught` 500 (1…1), `hawkeye_tonic` 300 (1…1), `bread` 200 (1…2) |
   | `warren` | Warren | `stew` 600 (1…2), `pie` 250 (1…1), `tattered_cape` 150 (1…1) |

   A gather rolls `DropRoll`'s way — every entry independently at its rate, quantity drawn in
   its range, no coins — over `SeededStream(seed: FNV1a64.hash(user.rawValue.utf8), name:
   "gather:<region>:<nodeID>", ordinals: [spendOrdinal])`, the design's (region seed, node id,
   arrival ordinal) with the user seed standing in for the region seed the server does not yet
   hold (**Assumption**, the treasure node's precedent). A roll that yields nothing is still a
   gather ("the patch was bare"), recorded with no items. `GatherTables.disjointFromLedger` is
   pinned: no entry is ledger-side or coins, the species-drop-table test's shape.
4. **One gather per arrival, by constraint.** Migration `v22-journey-gather`:
   `journey_gather (id INTEGER PRIMARY KEY, user_id, region_id, leg INTEGER, table_id TEXT,
   spend_ordinal INTEGER, items_json TEXT, occurred_at DOUBLE, UNIQUE (user_id, region_id, leg,
   spend_ordinal))`. A second arrival at the same leg is a later spend with a later ordinal, so
   it gathers again — which is the design's "leaving and coming back". Credited to the bag with
   `bagAdjust` in the spend's transaction; rolled back with it.
5. **Behaviour wiring.** `SQLiteJourneyStore.spend` handles `.gather` beside the other kinds
   (Decision 2 of the node-behaviours plan: every leg walked through). The arrival outcome is
   `{gather: {tableID, items: [{itemID, quantity}]}}` (empty `items` for a bare patch).
   `JourneyStatePayload.nodeKind` already reports `gather` for the current position.
6. **What stays out.** The generator placing gather nodes per biome is `wd-generator-swift`;
   food's "floor, not a swing" is the fight engine's existing rule and nothing here changes it.

## Tasks

### Task 1 — Map and mirror
- [x] `WorldMapNode.Kind.gather`, `gatherTableID`, validation; lowlands legs 4 and 10; the iOS
      marker glyph by text edit; `WorldMapRegionTests` updated (any test counting kinds or
      waypoints) plus `journeyMirrorsTheGatherTables`.
- [x] `JourneyNodeKind.gather`; `Journey.Constants.regionNodeKinds`/`regionGatherTables`;
      `validate()` extended; `JourneyNodesTests` extended.

### Task 2 — Core: `GatherTables`
- [x] `Sources/IronroadCore/GatherTables.swift`: `GatherTable {id, name, entries: [DropEntry]}`,
      `GatherTables.all`, `GatherTables.table(_:)`, `GatherTables.roll(tableID:stream:)` via `DropRoll`
      (a `DropTable` with `coinsMaximum: 0`), `GatherTables.streamName(regionID:nodeID:)`.
- [x] Tests (`GatherTablesTests`): every table id resolves; disjoint from ledger-side and coins;
      determinism per (user, region, node, ordinal) and difference across ordinals; quantity within
      range; a bare roll is `[]`; names pass the banned-word scan.

### Task 3 — Persistence and route
- [x] Migration `v22-journey-gather`; pin in `MigrationLedgerTests`/`DatabaseTests`; runbook ledger.
- [x] `SQLiteJourneyStore.spend` gathers on arrival per Decisions 3–5; the arrival payload gains the
      `gather` outcome; `JourneySpendResponsePayload` unchanged otherwise.
- [x] Tests (`SQLiteJourneyGatherTests`): arrival credits the bag and writes the row; the same
      (leg, ordinal) cannot be written twice; a later arrival at the same leg gathers again with a
      different roll; a bare patch writes a row with no items and credits nothing; rollback with the
      spend; other user invisible; the golden yield for `.owner` at leg 4 ordinal 1 pinned.
- [x] `JourneyRouteTests` sees the `gather` outcome; README and HANDOVER updated with every
      assumption and the uncompiled iOS glyph note.

## Verification

`./scripts/test.sh -j 3` green; `FightEngineTests.golden` unmoved; ledger pinned through v22.
