# Node Behaviours — Implementation Plan

> **For agentic workers:** one implementer builds this on the current branch, proved by
> `./scripts/test.sh` inside the running Swift 6.2.4 container. A second, independent reviewer
> reads the result adversarially before it is committed. Steps use checkbox syntax; tick them in
> the commit that completes them. The one file under `Apps/` this touches is the test that pins
> the server's mirror of the map (Task 1).

**Date:** 2026-09-06
**Roadmap node:** `wd-nodes` (claimed on `claude/fight-screen-xcode-gates-b45tnt`).
**Design:** `docs/product/2026-09-02-world-map-and-journey-progression.md`, *Nodes*: Campfire
"Restore Energy, upgrade equipment, and **set the respawn point**"; Merchant "Sell unwanted loot
for coins; buy gear; one reforge service"; Treasure "A guaranteed drop"; Event "A clue scroll or a
lamp"; Boss "The region's encounter". Depends on `wd-move-points` (merged). Den and gather
arrived with fights; boss encounters are `fi-bosses`.
**Architect:** this document is the design. Decisions Ollie may want to overturn are marked
**Assumption** and must be repeated in the commit message.

## Goal

Arriving at a node does something on the server, inside the same transaction as the spend that
got there, recorded append-only and reported in the spend's response: a campfire becomes the
respawn point, a treasure pays its guaranteed drop once, an event pays a lamp or a clue scroll
once, a merchant is recorded as visited (the shop already exists). Energy restoration and
equipment upgrades are not built here: Energy is the phone's ledger and upgrades are
`wd-reforge`. Nothing yet *uses* the respawn point — death still leaves the position where it is
— because the walk back to the pile is `fi-death`'s deliberately absent piece; this plan gives it
the number it will need.

## Decisions

1. **The server mirrors the map's node kinds, as it already mirrors its leg count.**
   `Journey.Constants` gains `regionNodeKinds: [String: [Int: JourneyNodeKind]]` with the
   lowlands entry (`campfire` at 2 and 9, `merchant` at 3, `treasure` at 5, `event` at 6, `den`
   at 8, `boss` at the last leg, `waypoint` elsewhere — read `WorldMapRegion.lowlands` and copy
   it exactly). `JourneyNodeKind` is a `String` enum in `IronroadCore` with the same raw values
   as `WorldMapNode.Kind`. `WorldMapRegionTests` gains `journeyMirrorsTheNodeKinds` beside the
   existing `journeyMirrorsTheLegCount`, so the two cannot drift.
2. **Arrival is every node walked through, not only the one landed on.** A spend from
   `position` to `toLeg` arrives at every leg in `position+1 … toLeg`, in order (**Assumption**:
   the avatar walks the road; a multi-leg spend does not tunnel past a campfire). Behaviours run
   in that order inside `SQLiteJourneyStore.spend`'s existing write transaction, after the
   `journey_spend` insert.
3. **Behaviours.**
   - `campfire`: record a `rest`; the respawn point is the leg of the latest rest. Repeats on
     every pass.
   - `treasure`: once per `(user, region, leg)`. One item from `TreasureTable.default`, drawn by
     `SeededStream(seed: FNV1a64.hash(user.rawValue.utf8), name: "treasure:<region>",
     ordinals: [leg])` over weighted entries (`perMille` per entry, `DropRoll`'s style, but a
     single guaranteed pick: normalise the weights and draw one). Default table (**Assumption**):
     `lamp_standard` 400, `lamp_greater` 150, `lamp_radiant` 50, `stew` 200, `pie` 200. Credited
     to the bag immediately with `bagAdjust`; the node is the opening.
   - `event`: once per `(user, region, leg)`. Draw from `SeededStream(…, name: "event:<region>",
     ordinals: [leg])`: with `JourneyNodeRules.eventLampPerMille` (**500**, **Assumption**) a lamp
     (grade by `TreasureTable.lampWeights`: `lamp_lesser` 500, `lamp_standard` 300,
     `lamp_greater` 150, `lamp_radiant` 50), otherwise a clue scroll through the granting seam
     in Decision 5; if the seam is absent or returns nil (capped, nothing eligible), fall back
     to the lamp so the node always pays (**Assumption**).
   - `merchant`: record a `visit`; the response says `shop: true`. Nothing else: `GET /shop` is
     the merchant.
   - `waypoint`, `den`, `boss`: record nothing (dens and bosses have their own systems).
4. **Persistence, migration `v20-journey-node-event`** (the clue-scroll plan takes v21):
   `journey_node_event (id INTEGER PRIMARY KEY, user_id, region_id, leg INTEGER, kind TEXT CHECK
   (kind IN ('rest','treasure','event','visit')), spend_ordinal INTEGER, item_id TEXT NULL,
   quantity INTEGER NULL, clue_scroll_ref TEXT NULL, occurred_at DOUBLE)`, plus a partial unique
   index `ON (user_id, region_id, leg, kind) WHERE kind IN ('treasure','event')` so once-only
   behaviours are once-only by constraint. Append-only.
5. **The clue-scroll seam is a closure, not a type.** `SQLiteJourneyStore.init` gains
   `grantClueScroll: (@Sendable (_ db: Database, _ user: UserID, _ at: Date, _ sourceRef:
   String) throws -> String?)? = nil` returning the granted scroll's reference or nil. It is
   built in parallel with the clue-scroll plan; do not reference that plan's types. Composition
   passes nil for now; the architect wires the real closure when both land. Test the seam with a
   recording closure.
6. **What the read side shows.** `JourneyStatePayload` gains `respawnLeg: Int?` (nil until a
   campfire has been rested at) and `nodeKind: String` for the current position.
   `POST /journey/spend`'s success payload gains `arrivals: [{leg, kind, outcome}]` where
   `outcome` is `{rest: true}`, `{item: {itemID, quantity}}`, `{clueScroll: ref}`, `{shop: true}`
   or absent, and a repeated treasure or event arrival reports `{alreadyClaimed: true}`. New
   fields are optional on the wire so the phone's decoder is unaffected.
7. **Multi-user seams.** `user_id` on the table and every query; the seeded streams key on the
   user so two users' treasure differs.

## Tasks

### Task 1 — Core: node kinds mirror, treasure table, rules, payloads
- [ ] `JourneyNodeKind`; `Journey.Constants.regionNodeKinds` with the lowlands mirror and
      `nodeKind(regionID:leg:)`; `JourneyNodeRules` (+`.default`, `validate()`); `TreasureTable`
      (`default`, `lampWeights`, `pick(stream:) -> ItemStack`); `Journey.arrivals(from:to:)` (the leg
      range, pure); `JourneyArrivalPayload`, the new `JourneyStatePayload` fields and the spend
      response shape (a new `JourneySpendResponsePayload` if the success shape is today just the
      state payload; keep every existing field).
- [ ] `WorldMapRegionTests.journeyMirrorsTheNodeKinds` (in `Tests/`, beside the leg-count pin; check
      where that test lives and put it there).
- [ ] Tests (`JourneyNodesTests`): the mirror; treasure pick determinism and weights; the arrival
      range for single and multi-leg spends; `validate()`.

### Task 2 — Persistence
- [ ] Migration `v20-journey-node-event` and its partial unique index; pin in
      `MigrationLedgerTests`/`DatabaseTests`; runbook ledger.
- [ ] `SQLiteJourneyStore.spend` runs the behaviours per Decisions 2–5 inside its transaction;
      `state` reads `respawnLeg` (latest `rest`) and `nodeKind`. Use the shared `bagAdjust`.
- [ ] Tests (`SQLiteJourneyNodeTests`): campfire sets and updates the respawn leg; treasure credits
      once and reports `alreadyClaimed` the second time, with the audit row; event pays a lamp with a
      nil seam, a scroll with a recording seam that returns a ref, and a lamp when the seam returns
      nil; merchant visit; a multi-leg spend walks through every node in order; everything rolls
      back with the spend if the spend fails; other user invisible.

### Task 3 — Server: route payloads, docs
- [ ] `POST /journey/spend` returns the arrivals; `GET /journey` returns the new fields;
      `JourneyRouteTests` extended. `SQLiteStoreSet`/`ServerComposition` pass `grantClueScroll: nil`
      with a comment naming the clue-scroll plan as the provider.
- [ ] README route paragraphs; HANDOVER *Move Points and the journey* paragraph extended with every
      assumption and the statement that death does not yet use the respawn point.

## Verification

`./scripts/test.sh -j 3` green; `FightEngineTests.golden` unmoved; ledger pinned through v20.
