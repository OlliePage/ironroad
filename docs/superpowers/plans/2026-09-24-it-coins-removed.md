# Removing Coins; Kinetics is the one currency — scope map and plan

**Date:** 2026-09-24. **Status:** the map below (written first) is what led
to the review-fix pass that actually shipped the removal; a second,
independent review then found that pass broke fight replay for the
installed app, and a second review-fix pass corrected it. Read the second
update first, then the first as its own (partly superseded) history.
**Roadmap:** `it-coins-removed` (`active`, depends on nothing — see the
updates). **Owner's instruction (24 Sep, verbatim):** "just remove coins
from the game now if it isnt already. we use kinetics here."

## Update, second review-fix pass (same day)

A second independent review of the first review-fix pass (below) found a
blocker: discarding the coins stack inside `DropRoll.roll` changes what a
won fight's log contains, and `FightLog.fingerprint()` hashes the whole log,
drops included. The phone computes its own fingerprint from its own
compiled `FightEngine`/`DropRoll` before it ever talks to the server
(`FightSession.swift`), so once a server built from the first pass
deployed, every win from the already-installed iPhone build would fail
`POST /fights/:id/plays` with `422 replay_mismatch` — the exact "a fight
opened under v2 replays under v2 forever" promise `CombatRules.swift` makes
would have broken it. The first pass's own comment claiming that keeping
the coin *draw's stream position* was enough to keep old fights replaying
was wrong: an old client's fingerprint is computed from its own log, which
already excludes coins in a build made before this shipped; a new client's
matches the new server either way; keeping the stream position never
changes that.

This pass fixes it by moving where coins are discarded, one layer down:

- **`DropRoll.roll` is reverted to fully unchanged behaviour.** It rolls
  and appends a coins stack exactly as before this item started; the log,
  the fingerprint, and the golden fixtures (`FightEngineTests.golden`,
  `FightFixtureGoldenTests`, `moor-bandit-win.json`) are all back to their
  pre-this-item values. Any client, old or new, computes the same
  fingerprint it always did, and the server's replay always agrees.
- **`SQLiteFightStore.submit`** is where coins are actually retired now:
  its `.won(drops)` handling skips any drop whose `itemID` is
  `ItemCatalog.coins` — never credited to `bag_item`, never recorded in
  `fight_drop`. The accepted `FightResultPayload`'s `outcome` is filtered
  the same way, so a client never has a coins line to render even though
  the raw log (and its fingerprint) still names one.
- The two `FightEngineTests` added by the first pass to prove the discarded
  draw kept the stream position (`dropRollDiscardsCoinsButKeepsStreamPosition`,
  `dropRollSkipsTheDrawWhenThereIsNoCoinRange`) are removed: `DropRoll` no
  longer discards anything, so there is no stream position to protect.
  `SQLiteFightStoreTests.win` gains the coverage the first review actually
  asked for: win a real moor_bandit fight whose log contains coins, and
  check the accepted result's bag holds none, its `fight_drop` history
  records none, and its response outcome shows none.
- A new `DatabaseTests` migration test pins what `v50-coins-retired`
  actually does — seeds coin and non-coin rows in `bag_item`, `pile_item`,
  `fight_drop` and `shop_transaction`, migrates, and checks only the two
  live tables' coin rows are gone, everything else (including history)
  unchanged. Nothing previously covered this; the migration's body, or the
  `pile_item` line alone, could have been deleted and the suite stayed
  green.
- **README's "Coins and the shop"** section is rewritten to lead with the
  shop's actual current behaviour (closed outright, `409 shop_closed`,
  `GET /shop`'s `coins` always `0`) rather than "as built and still on
  master," which stopped being true the moment this item shipped.
- The `it-coins-removed` roadmap node's summary is corrected to match: it
  no longer claims "the draw stays, so a fight already open across the
  deploy still replays" (true now only because the draw's *result* is
  unchanged too, not because its position is preserved).

Everything else the first pass shipped — the shop closing outright, the
`v50` migration's shape, the phone bag's coin filter, the Kinetics wording
— is unaffected and still stands; only where-coins-are-discarded moved.

## Update, review-fix pass (same day)

An independent review of the first pass (map + plan only, no code) rejected
it: the "stop at a plan" exit only covers the parts of this item that
genuinely need the whole Move Point/Kinetics economy — the shop's *pricing*.
The removal itself does not, and the "What can move now, safely" section
below was already most of the way to saying so. This pass built it:

- **`DropRoll.roll`** (`Sources/IronroadCore/DropRoll.swift`) no longer
  appends a coins stack to a fight's drops. The coin range is still drawn
  from the seeded stream and discarded, rather than skipped, because
  `species.drops` is read live from `SpeciesRegistry` at open, preview *and*
  submit time — never frozen into the stored `FightInput` the way
  `CombatRules` is — so deleting the draw would have shifted every later
  entry's stream position and broken replay for any fight already open
  across the deploy. See `FightEngineTests.dropRollDiscardsCoinsButKeepsStreamPosition`.
- **The shop is closed**, not repriced: `SQLiteShopStore.sell`/`.buy` both
  refuse every request with a new `ShopTransactionRefusal.coinsRetired`
  (`409 shop_closed`), before touching the ledger. No client has ever called
  `GET /shop`, `/shop/sell` or `/shop/buy` (confirmed again in this pass —
  still no `ShopPayload`/`shop/sell`/`shop/buy` reference anywhere under
  `Apps/`), so closing outright needed no client-side change and no pricing
  decision. `GET /shop` itself is untouched (it only reads, never mints).
- **Migration `v50-coins-retired`** (`Sources/IronroadPersistence/Database.swift`)
  deletes `item_id = 'coins'` rows from both `bag_item` *and* `pile_item`,
  forward-only, without conversion. `pile_item` matters as much as
  `bag_item`: a coin stack left in an unrecovered death pile would otherwise
  come back the next time `SQLiteFightStore.recoverPile` folds it into the
  bag. `shop_transaction` and `fight_drop` (history) are untouched.
- **The phone bag** (`Apps/Shared/Orchestration/BagInventoryProjection.swift`)
  filters `ItemCatalog.coins` out of `rows(_:)`, so a leftover coins stack —
  possible until every environment has run the migration — never shows up
  as a second, dead currency slot beside the Kinetics pouch.
- **Player-facing copy** that still said "coins" for the Kinetics pouch
  (`Apps/iOS/PhoneWikiScreen.swift`'s "Coins and pouches" article,
  `Apps/WatchComplicationSupport/WatchComplicationData.swift`'s complication
  description) was reworded to say Kinetics.
- `ItemCatalog.coins` itself is kept (not deleted), exactly as this plan's
  "safe now" list said, so historical `bag_item`/`shop_transaction`/
  `fight_drop` rows still resolve a name and asset.
- Golden fixtures were re-recorded on purpose (`FightEngineTests.golden`,
  `FightFixtureGoldenTests`): removing an item from a fight's drops changes
  the logged outcome, which the fingerprint hashes.
- **[ASSUMPTION]** carried over unchanged from the "safe now" list below: no
  coins→Kinetics conversion rate exists anywhere, so the migration deletes
  rather than exchanges.
- **Still deferred**, and now the *entire* remaining scope of
  `wd-move-point-economy` (renamed to name Kinetics rather than Move
  Points — Ollie's 24 Sep answer supersedes decision 22's currency choice,
  not its fractional-pricing shape): pricing shop stock in fractional
  Kinetics by rarity, and the Kinetics debit ledger
  (`SQLiteKineticsStore`'s own comment: "No Kinetics spending is enabled in
  this release; future spending must use a debit ledger") that a repriced
  shop would need. `it-coins-removed` no longer depends on that node —
  removal did not need it after all — but whoever reopens the shop should
  start there.
- Two corrections to this document's own numbers, caught in review: 18
  registered species carry a coin range (not "~15"), and the range across
  them is 1–400 (`SpeciesRegistry.swift` line 154 has `coinsMinimum: 1`),
  not "2–400".
- Four `SQLiteFightStoreTests` (`knockOut`, `recover`,
  `pileMergesAcrossOpenPiles`, `protectItemPerk`) relied on a single
  moor_bandit win's coins to push the bag past `keptItemsOnDeath` units, so
  a knock-out actually dropped something into the pile. A single win
  without coins averages under one unit of loot, so all four now farm real
  wins (seed 1 upward against moor_bandit) until the bag clears the
  threshold, instead of a fixed count — see
  `SQLiteFightStoreTests.farmPurse`.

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
   `designed`, size L, not started; this item's own claim depended on it at
   this point in the day — see the update at the top for why it no longer
   does).

2. **Pricing "in Kinetics" needs a rate decision that has not been made.**
   `docs/product/2026-09-10-kinetics-forging.md` fixes forging at 4,000
   eligible workout XP → 1 Kinetic, and says explicitly: *"This is the
   next-version forging conversion authority, replacing older Move Points
   conversion proposals for this design... A change to the rate needs a new
   user decision"* and *"the equipment-led progression amendment still
   requests lower starting XP... these implementation contracts remain
   open."* Existing `sellPrice`/`buyPrice` integers in `ItemCatalog.swift`
   and monster `coinsMinimum`/`coinsMaximum` ranges in `SpeciesRegistry.swift`
   (1–400 per kill, across 18 registered species) are denominated in the old
   coin economy. Kinetics is a whole, precious unit (a full workout's XP),
   not a 1–400-per-kill drop.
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
- `Species.swift` / `SpeciesRegistry.swift` — every one of the 18 registered
  monster species hardcodes a `coinsMinimum`/`coinsMaximum` range (1–400).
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

## Recommended next step (superseded — see the update at the top)

The three "safe now" steps above were folded into the review-fix pass
instead of waiting for `wd-move-point-economy`; see "Update, review-fix
pass" for exactly what shipped and how the stream-position and `pile_item`
hazards below were handled. What is left for `wd-move-point-economy`
(`wd-move-points-projection` merges under `codex/scoring-replay-repairs`
first) is only:
- Land the fixed-point fractional pricing scheme from decision 22, priced in
  Kinetics rather than Move Points (rarity tiers, byte-for-byte
  Python/Swift agreement).
- Add the Kinetics debit ledger as its own append-only table, excluded from
  `reconcileKinetics`'s replay loop, with the same idempotency guarantees
  `shop_transaction` used to have.
- Re-point `SQLiteShopStore.sell`/`.buy` at that ledger instead of refusing
  outright, and rename the wire fields (`coins` → `kinetics`) — no client
  depends on the old names.

## What this item did do

**First pass (map + plan):**
- Mapped every Coins reference across core logic, persistence, server,
  both apps, tests, calibration and docs (above).
- Confirmed the apps' bag-slot UI already treats Kinetics as the one
  currency slot, and found the one place (`BagInventoryProjection.rows`)
  where a leftover coins stack would still show up as a second slot today.

**Review-fix pass (same day, after an independent review rejected stopping
at the plan):** delivered the removal itself — see "Update, review-fix
pass" at the top for the full list (`DropRoll`, the closed shop, migration
`v50-coins-retired`, the phone bag filter, the reworded copy, the
re-recorded goldens) — and left `it-coins-removed` `active` on
`claude/remove-coins`, no longer depending on `wd-move-point-economy`.
