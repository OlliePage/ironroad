# Removing Coins; Kinetics is the one currency — scope map and plan

**Date:** 2026-09-24. **Status:** map complete, plan written; no runtime code
changed. **Roadmap:** `it-coins-removed` (released `designed`, depends on
`wd-move-point-economy`). **Owner's instruction (24 Sep, verbatim):** "just
remove coins from the game now if it isnt already. we use kinetics here."

## Why this stopped at a plan

The brief for this item allowed exactly this outcome: *"If the change turns
out far larger than a focused PR (for example it needs the whole Move Point
economy), stop after the map and a written plan ... release the node to
designed ... and report that."* Having mapped every place Coins exist, that
is where this lands, for four independent reasons, each with a citation in
this repository:

1. **The repo already says the shop-for-coins design is being replaced, not
   patched.** `docs/product/2026-09-02-world-map-and-journey-progression.md`
   introduces its own "Coins and the shop" section with: *"Coins and the shop
   below describes what was built and is being replaced."* The replacement is
   decision 22 in `docs/product/2026-09-06-grill-session-decisions.md`:
   *"Coins are deleted... Junk loot sells for fractional Move Points scaled by
   rarity... Fractions must be fixed-point integers, never floating point."*
   That is exactly the roadmap node `wd-move-point-economy` (status
   `designed`, size L, not started), which this item's own claim depends on.

2. **Pricing "in Kinetics" needs a rate decision that has not been made.**
   `docs/product/2026-09-10-kinetics-forging.md` fixes forging at 4,000
   eligible workout XP → 1 Kinetic, and says explicitly: *"This is the
   next-version forging conversion authority, replacing older Move Points
   conversion proposals for this design... A change to the rate needs a new
   user decision"* and *"the equipment-led progression amendment still
   requests lower starting XP... these implementation contracts remain
   open."* Existing `sellPrice`/`buyPrice` integers in `ItemCatalog.swift`
   and monster `coinsMinimum`/`coinsMaximum` ranges in `SpeciesRegistry.swift`
   (2–400 per kill) are denominated in the old coin economy. Kinetics is a
   whole, precious unit (a full workout's XP), not a 2–400-per-kill drop.
   Reusing those numbers as Kinetics amounts would silently produce an absurd
   economy (loot outpricing a week of training); pricing them correctly needs
   the fractional, fixed-point scheme decision 22 calls for and which is not
   yet specified per-item. That specification is exactly what
   `wd-move-point-economy` is for.

3. **Kinetics deliberately has no spend path yet, and building one safely is
   its own project.** `Sources/IronroadPersistence/SQLiteKineticsStore.swift`
   says outright: *"No Kinetics spending is enabled in this release; future
   spending must use a debit ledger."* The wallet balance is
   `SUM(kinetics_forge.current_units)`, and `reconcileKinetics` rewrites every
   `kinetics_forge` row's `current_units` from replayed workout XP on every
   correction. A spend recorded anywhere inside that table (e.g. a shop
   purchase keyed by a synthetic "workout id") would be silently erased the
   next time a correction replays — refunding every purchase for free. A
   correct debit ledger needs its own append-only table, netted against the
   forge total, kept outside `reconcileKinetics`'s replay loop, with the same
   idempotency and overflow-safety this codebase holds everywhere else (see
   `shop_transaction`'s design in `Sources/IronroadPersistence/Database.swift`
   and `SQLiteShopStore.swift`). That is real, correctness-sensitive design
   work, not a rename.

4. **`wd-move-points-projection` (a dependency of the L-sized economy node)
   is `active` right now under a different, concurrent session**
   (`codex/scoring-replay-repairs`). Landing any part of the real economy
   rework here would race that work.

Given 1–4, the "smallest coherent change" the brief asks for turns out to
still require a rate decision, a new ledger primitive, and to sit downstream
of in-flight work elsewhere — i.e. it needs the whole Move Point economy, the
brief's own named example of "far larger than a focused PR."

## What "Coins" touches today (the map)

**Core game logic (`Sources/IronroadCore`)**
- `Item.swift` — `ItemKind.coin`.
- `ItemCatalog.swift` — `ItemCatalog.coins: ItemID = "coins"`, the one
  `.coin`-kind catalogue entry, `sellPrice: 1`.
- `Shop.swift` — `ShopRules`, `ShopStock.sellable`/`buyPrice`, refuses selling
  the coins item itself (`ShopSellRefusal.isCoins`). The entire shop's unit of
  account is this item's bag quantity.
- `ShopPayloads.swift` — `ShopPayload.coins`, `ShopTransactionResponse.coins`
  (the wire balance/delta fields).
- `FightPayloads.swift` — `BagPayload.coins` (mirrors the coins stack
  quantity for convenience).
- `DropRoll.swift` — rolls `table.coinsMinimum...coinsMaximum` and appends a
  coins `ItemStack` to fight drops.
- `Species.swift` / `SpeciesRegistry.swift` — every one of the ~15 registered
  monster species hardcodes a `coinsMinimum`/`coinsMaximum` range (2–400).
- `GatherTables.swift` — reuses `DropTable` with `coinsMaximum: 0` (gathers
  never drop coins today).
- `DeathResolution.swift` — a doc comment example ("five hundred coins").
- Note: `Kinetics.swift`, `CalibrationManifest/Report/Runner/Sensitivities`
  use `coin` only as internal naming for "one whole Kinetic" (`xpPerCoin`,
  `unitsPerCoin`). That is not the Coins item and is out of scope for this
  item — it is a pre-existing naming quirk in the Kinetics forging code, not
  the game concept Ollie is asking to remove.

**Persistence (`Sources/IronroadPersistence`)**
- `Database.swift` — the `shop_transaction` table (`coins INTEGER NOT NULL
  CHECK (coins > 0)`), migration `v18-shop-transaction`.
- `SQLiteShopStore.swift` — `coinBalance` reads `bag_item` for
  `ItemCatalog.coins`; `sell`/`buy` credit/debit that same row.
- `SQLiteFightStore.swift` — `bagReadBag` mirrors the coins stack into
  `BagPayload.coins` (line ~570); fight submission credits coin drops into
  `bag_item` alongside other loot.
- `SQLiteKineticsStore.swift` — unaffected; confirms no spend path exists
  (see reason 3 above).

**Server (`Sources/IronroadServer`)**
- `ShopStores.swift` — `ShopSellRefusal.isCoins`, `ShopTransactionRefusal
  .insufficientCoins`.
- `WebhookRouter.swift` — `/shop/sell` and `/shop/buy` routes; JSON error
  bodies `"reason": "is_coins"` / `"code": "insufficient_coins"`, user-facing
  strings "Coins cannot be sold." / "Not enough coins for that purchase."
- `ServerConfiguration.swift` — references the coins-and-shop plan for the
  shop's read ordering.

**Apps — phone and Watch**
- `Apps/iOS/PhoneBagStore.swift`, `PhoneWikiScreen.swift`,
  `PhoneWorkoutOutcomeScreen.swift`, `PhoneKineticsForgeView.swift`,
  `PhoneRootScreen.swift`, `PhoneInventoryScreen.swift`.
- `Apps/Shared/Orchestration/BagInventoryProjection.swift`,
  `InventoryArrangement.swift`, `Apps/Shared/ReadSnapshotCache.swift`,
  `Apps/Shared/KineticsViews.swift`.
- `Apps/WatchComplicationSupport/WatchComplicationData.swift`,
  `WatchComplicationView.swift`, `Apps/watchOS/WatchResourceIsland.swift`,
  `WatchEquipmentScreens.swift`.
- **Important finding:** the apps layer has *already* moved the visible
  currency slot to Kinetics. `InventoryArrangement.currencyID = "kinetics"`;
  `PhoneInventoryScreen.availableIDs` and `WatchEquipmentScreens`'s
  equivalent list the Kinetics wallet balance as a virtual bag slot
  (`"\(balance) Kinetics"`), separately from `bagItems`. But
  `BagInventoryProjection.rows(_:)` does **not** filter the literal `"coins"`
  item out of `payload.stacks`, so if a player ever holds coins (from a shop
  sale), today's phone bag would show *both* the Kinetics pouch *and* a
  separate "Coins" stack — which is precisely the redundant, confusing state
  Ollie is asking to remove. The `KineticCoin`/`KineticsThreeCoins`/
  `KineticsCoinPile`/pouch art (`InventoryArrangement.KineticsInventoryStage`)
  is the Kinetics wallet's own visual form and stays; it is not the thing
  being removed.
- No shop screen exists in either app yet (`ShopPayload`/`shop/sell`/
  `shop/buy` are not referenced anywhere under `Apps/`) — the shop is
  server-only and untested by any client today, which lowers the risk of a
  later wire-format change but does not remove the pricing/ledger problem
  above.

**QA, fixtures, calibration, docs**
- `Sources/IronroadQA/QAResetPlan.swift` — resets `bag_item` generically
  (including coins) on QA reset; no coins-specific QA path found.
- `Sources/IronroadCalibration/*` — "coin" here means Kinetics unit (see
  note above); not in scope.
- Roughly 25 files under `Tests/` and 8 under `AppsTests/`/
  `Tests/iOSUITests/` reference "coin" in some form — most exercise
  `ShopTests.swift`, `SQLiteShopStoreTests.swift`, `ShopRouteTests.swift`,
  `FightPayloadsTests.swift`, `ItemCatalogTests.swift`,
  `SpeciesRegistryTests.swift`, `BagRouteTests.swift`, plus the
  `KineticCoin`-art and `xpPerCoin`-naming tests that are out of scope.
- Docs referencing the coins-and-shop design: `docs/superpowers/plans/
  2026-09-06-coins-and-shop.md` (the shop's own founding plan, decisions
  1–6), `docs/product/2026-09-02-world-map-and-journey-progression.md`
  ("Coins and the shop"), `docs/product/2026-09-06-grill-session-decisions
  .md` (decisions 22, 32).

## What can move now, safely, without a new economy decision

These do not need the fractional-pricing rate or a debit ledger, and are
good candidates for a small, focused follow-up PR once claimed:

1. **Stop new coins from being minted.** Zero every species'
   `coinsMinimum`/`coinsMaximum` in `SpeciesRegistry.swift` (or drop the
   fields once no species uses them) so `DropRoll` never appends a coins
   stack to a fight's drops again.
2. **An append-only migration that removes existing coin balances.**
   Per this item's own instructions, remove without conversion (no rate is
   documented anywhere for a coins→Kinetics exchange — decision 22 prices
   *loot*, not a legacy coin stockpile, and inventing one here would be an
   uncosted design decision of its own). Zero (or delete) `bag_item` rows
   where `item_id = 'coins'`, forward-only, never touching historical
   `shop_transaction` or fight-drop rows so old fights and sales still read
   and replay correctly.
3. **Stop the shop from creating new coin balances via `sell`.** With (1)
   nothing forges new coins and with (2) old ones are gone; `sell` crediting
   coins and `buy` debiting them would then operate on an economy that can
   only run down to zero and stay there. Whether the shop should be closed
   outright (refuse `buy`/`sell` with a clear reason) or left dormant is a
   product call for whoever picks up `wd-move-point-economy`, not something
   to decide unilaterally in this stop-short pass.
4. **Keep the `ItemCatalog.coins` definition itself** (do not delete the
   catalogue row) so historical `bag_item`/`shop_transaction`/fight-drop
   records still resolve a name and asset for old data — only stop it being
   newly granted and hide it from the live UI once balances are zero.

## Recommended next step

Pick up `wd-move-point-economy` once its dependency
`wd-move-points-projection` is merged (it's `active` under
`codex/scoring-replay-repairs` as of this writing). That work should:
- Land the fixed-point fractional pricing scheme from decision 22 (rarity
  tiers, byte-for-byte Python/Swift agreement).
- Add the Kinetics debit ledger as its own append-only table, excluded from
  `reconcileKinetics`'s replay loop, with the same idempotency guarantees as
  `shop_transaction`.
- Re-point `Shop.swift`/`SQLiteShopStore.swift`/`ShopPayloads.swift` at that
  ledger instead of the `bag_item` coins row, and rename the wire fields
  (`coins` → `kinetics`) since no client depends on the old names yet.
- Fold in the three "safe now" steps above as its first commits, so the
  coins item is already gone by the time pricing changes land.

## What this item did do

- Mapped every Coins reference across core logic, persistence, server,
  both apps, tests, calibration and docs (above).
- Confirmed the apps' bag-slot UI already treats Kinetics as the one
  currency slot, and found the one place (`BagInventoryProjection.rows`)
  where a leftover coins stack would still show up as a second slot today.
- Left the roadmap node `it-coins-removed` at `designed`, depending on
  `wd-move-point-economy`, with this plan as evidence, so this doesn't need
  re-mapping when someone picks it up.

No Swift source under `Sources/`, `Apps/` or `Tests/` was changed by this
item. The only branch changes are this plan and the roadmap graph update.
