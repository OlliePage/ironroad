# Coins and the Shop — Implementation Plan

> **For agentic workers:** one implementer builds this on the current branch, proved by
> `./scripts/test.sh` inside the running Swift 6.2.4 container
> (`docker exec ironroad-swift ./scripts/test.sh -j 3`; see HANDOVER.md, *Running it*, "The
> Linux gate with no toolchain on the host"). A second, independent reviewer reads the result
> adversarially before it is committed. Steps use checkbox syntax; tick them in the commit that
> completes them. Nothing here touches `Apps/`.

**Date:** 2026-09-06
**Roadmap node:** `wd-coins-shop` (claimed on `claude/fight-screen-xcode-gates-b45tnt`).
**Design:** `docs/product/2026-09-02-world-map-and-journey-progression.md`, *Coins and the shop*
("Coins come from selling loot and never from training directly … Stock is small, fixed per
visit and rotating … exactly one service: reforging"), and
`docs/product/2026-09-03-fights-monsters-and-loot.md`, *The shop* ("Stock may now include food,
potions, and gear at or above the local tier, since the equip requirement, not the shop, is
what stops a character buying its way past its level"). Depends on `fi-death` and
`it-bag-server` (both merged). Shop stock size, sale prices and reforge cost are listed under
*Open calibration decisions* as constants that "must be configurable rather than inlined".
**Architect:** this document is the design. Decisions Ollie may want to overturn are marked
**Assumption** and must be repeated in the commit message.

## Goal

The merchant's three verbs on the server: see today's stock, sell a bag item for coins, buy a
stocked item with coins. Coins are already a bag stack (`ItemCatalog.coins`, credited by fight
drops); this plan gives them somewhere to go and something to come from. Reforging is
**deferred**: gear has no modifiers to reroll (`ItemDefinition` carries none), so a reforge
service would be a name with nothing behind it. It becomes its own node, `wd-reforge`, blocked
on gear modifiers, and this node's summary says so.

## Decisions

1. **Stock is a pure function of the user and the day.** `ShopStock.stock(userSeed:day:rules:)`
   in `IronroadCore` returns the same list for the same inputs. Staples are always stocked:
   every catalogue item of kind `food` and every fight-side `potion` (`ledgerSide == false`),
   unlimited quantity. On top, `ShopRules.rotatingGearCount` (default **3**, **Assumption**)
   distinct weapons and armour are drawn without replacement from every non-ledger-side
   catalogue item of kind `weapon` or `armour`, by a `SeededStream(seed: userSeed, name:
   "shop", ordinals: [day])`, using `draw` in the contract's style. `userSeed` is
   `FNV1a64.hash(user.rawValue.utf8)`; `day` is `floor(now / ShopRules.rotationSeconds)` with
   `rotationSeconds` default **86,400** (**Assumption**: a visit is a UTC day until `wd-nodes`
   makes the merchant a place you arrive at). No equip-level ceiling on stock: the equip
   requirement is the gate, as the fights design says.
2. **Prices are the catalogue's, through two named multipliers.** Selling pays
   `sellPrice × quantity`. Buying costs `sellPrice × ShopRules.buyPriceMultiplier × quantity`
   with `buyPriceMultiplier` default **4** (**Assumption**; the sell-for-a-quarter convention
   that makes selling a sink rather than a swap). Both multipliers are `ShopRules` fields.
3. **What may be sold.** A catalogue item in the bag that is not coins, not worn
   (`worn_slot IS NULL`), and not ledger-side (`ledgerSide == false`: the Ironbound Barbell is
   unique and never re-rolls, and lamps, fragments and the ledger potions are XP-shaped, not
   coin-shaped — **Assumption**). Anything else is `409 shop_refuses` with a reason. Quantity
   must be `1...held`.
4. **What may be bought.** An item in today's stock, with enough coins, and with the bag's
   28-slot rule as `SQLiteFightStore.submit` already applies it when it credits drops (read
   it; do the same; do not invent a second rule). Not in stock is `409 not_in_stock`;
   insufficient coins `409 insufficient_coins`; a full bag whatever the fight store does.
5. **Every transaction is a request with an id, recorded append-only.** `POST /shop/sell` and
   `POST /shop/buy` take `{transactionID, itemID, quantity}`; `transactionID` matches
   `ShopConstants.transactionIDPattern`, `\Ashop-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z`
   (the derived-award pattern with its prefix; same anchoring lesson, same whole-match check).
   Migration `v18-shop-transaction`: `shop_transaction (id, user_id, transaction_id, kind
   CHECK (kind IN ('sell','buy')), item_id, quantity > 0, coins > 0, day, occurred_at, UNIQUE
   (user_id, transaction_id))`. A replay with the same id and the same `{kind, itemID,
   quantity}` answers `200` with `"duplicate": true` and the current bag; the same id with a
   different body is `409 shop_transaction_conflict`. Bag mutation and the transaction row are
   one SQLite transaction.
6. **Routes and payloads.** `GET /shop` (read key) → `ShopPayload {day, rotatesAt, stock:
   [{itemID, name, kind, buyPrice, sellPrice, requirement?, staple: Bool}], coins}`.
   `POST /shop/sell` and `POST /shop/buy` (app-write key) → `ShopTransactionResponse {kind,
   itemID, quantity, coins (delta, signed), bag: BagPayload, duplicate}`. `503` when the store
   is nil, `401`, `413` over `ShopConstants.maximumBodyBytes` (**4,096**), `400
   shop_request_invalid` for a malformed body or id.
7. **Multi-user seams.** `user_id` on the table; every query filters by it; a transaction id
   is unique per user, not global (the derived-award precedent chose global to catch
   cross-account collisions; here a collision across users is harmless because the row is
   keyed by user — say this in the commit).

## Tasks

### Task 1 — Core: `ShopRules`, `ShopStock`, payloads
- [x] `Sources/IronroadCore/Shop.swift`: `ShopRules {rotatingGearCount, rotationSeconds,
      buyPriceMultiplier}` with `.default` and `validate()`; `ShopConstants`; `ShopStock.day(at:rules:)`,
      `ShopStock.rotatesAt(day:rules:)`, `ShopStock.userSeed(_:)`, `ShopStock.stock(userSeed:day:rules:)
      -> [ShopStockEntry]`; `ShopStock.buyPrice(_:rules:)`; `ShopStock.sellable(_:worn:) -> Result`.
- [x] `ShopPayloads.swift`: `ShopPayload`, `ShopStockEntryPayload`, `ShopTransactionRequest`,
      `ShopTransactionResponse`.
- [x] Tests (`ShopTests`): determinism (same inputs, same list; next day differs for some seed);
      staples always present; exactly `rotatingGearCount` gear, distinct, none ledger-side; price
      arithmetic; the sellable rule for coins, worn, ledger-side; the id pattern refuses a trailing
      newline; `validate()` refuses zero or negative fields.

### Task 2 — Persistence: `v18-shop-transaction`, `SQLiteShopStore`
- [x] Migration per Decision 5; pin in `MigrationLedgerTests`/`DatabaseTests`; runbook ledger.
- [x] `ShopStore` protocol (`IronroadServer/Stores.swift`): `stock(at:for:)`, `sell(_:at:for:)`,
      `buy(_:at:for:)` returning a `ShopTransactionResult` (`.recorded`, `.duplicate`, `.conflict`,
      `.refused(reason)`). `SQLiteShopStore` implements it over `bag_item` using the fight store's
      `adjust` (extract to a shared helper rather than copying). Wire into `SQLiteStoreSet` and
      `ServerStores`.

      Implementation note: the protocol/result/refusal types live in a new
      `Sources/IronroadServer/ShopStores.swift` rather than inside the large, contested
      `Stores.swift`, mirroring the existing `FightStores.swift` precedent — `Stores.swift` itself
      was not edited. The `adjust` extraction had already been done by the session-drop
      implementer as a free function `bagAdjust` in `SQLiteFightStore.swift`; `SQLiteShopStore`
      reuses that directly rather than re-extracting.
- [x] Tests (`SQLiteShopStoreTests`): sell moves quantity to coins and writes the row atomically;
      buy the reverse; replay is a no-op with `duplicate`; conflict; refusals; the other user sees
      nothing; the full-bag behaviour pinned to the fight store's; a worn item cannot be sold.

### Task 3 — Server: routes, docs, roadmap
- [x] The three routes per Decision 6, registered through an optional `shop:` parameter of
      `WebhookRouter.build`. `ShopRouteTests` for every status.
- [x] README route paragraphs; HANDOVER *World* paragraph ("Coins and the shop on the server") with
      the assumptions of Decisions 1–3 and the reforge deferral.
- [ ] Roadmap: `python3 tools/roadmap/claim.py --new wd-reforge --area world --title "Reforging"
      --size S --depends wd-coins-shop --summary "The shop's one service: reroll a modifier on gear
      the user owns. Waits on gear having modifiers to reroll; ItemDefinition carries none."
      "Deferred from wd-coins-shop"` then release it `blocked` with blocker "Gear has no modifiers
      yet (a content decision for Ollie)". The architect releases `wd-coins-shop` after review.

      **Left unticked deliberately**: the implementer's brief for this session explicitly excludes
      running `tools/roadmap/claim.py` and reserves the `wd-reforge` node (and releasing
      `wd-coins-shop`) for the architect. No roadmap command was run from this session.

## Verification

`./scripts/test.sh -j 3` green; `FightEngineTests.golden` unmoved; ledger pinned through v18.
Note the migration number: this plan and the session-drop plan are built in parallel; whichever
lands second renumbers to the next free version. Do not both take v17.
