# Lane `prices`: a Kinetics ledger, and things you can sell and buy

Node: `wd-move-point-economy`. Migration: next free. One new switch, `IRONROAD_SHOP_OPEN`, on unless set to false: no app calls these routes until `wd-shop-ui`, and Ollie says what is built and switched off is forgotten (card `it-lifting-outfits`).

Decisions:
- Junk sells for 0.25, 0.5 or 1 Kinetics by rarity, gear for 2, 4 or 8, and the shop charges four times that (answer 4, `docs/product/2026-12-22-owner-answers.md`). Gear goes by tier (A8, `docs/superpowers/plans/2026-09-06-grill-session-pivots.md:62`).
- Junk is session drops, gathered items and fight spoils alike (decision 22, `docs/product/2026-09-06-grill-session-decisions.md`). Sales and purchases never replay (decision 4).
- Kinetics is the one currency (`docs/product/2026-09-24-owner-answers.md`, "Coins picture").

1. **Ledger.** A new append-only table: user, transaction id (unique per user), kind, item, quantity, signed whole thousandths, date. Balance is whole forged coins times 1,000, plus its sum. `bankedKineticsUnits` stays the gross: `Kinetics.forge` throws on a negative bank and runs inside the XP write, so no debit may reach it.
2. **Prices are rows.** Add a `sell_thousandths` column to the content file's `item` table, read as `GearDropTable.builtIn` reads its rows and kept off `ItemDefinition`. Blank means never sold, bought or stocked. The check allows 250, 500 or 1,000 for junk and 2,000, 4,000 or 8,000 for gear. Fill in:
   - Tiers one to three, for weapons and for leather, chain and plate: `docs/superpowers/plans/2026-09-04-fights-monsters-and-loot.md:1127`.
   - Common: Bread, Stew, the three fight potions, Tattered Cape. Uncommon: Pie and the six visitor cosmetics (`docs/product/2026-09-23-item-concepts-and-drop-table.md`, a proposal).
   - My reading, easy to change: Stack-Pin Dirk and Plate Flail are tier one, Braemar Hammer two; of the lifting outfits, once they exist, Leather, Ironbound and Plate are tiers one to three.
   - The rest, Blackiron included, stay blank.

   The file is binary and Git cannot merge it: keep the change as SQL too (`docs/operations/content.md`).
3. **Selling and buying.** Start from `git show 565ec82a:Sources/IronroadPersistence/SQLiteShopStore.swift`: it already handles retries, conflicts, worn and ledger-side items, food packed for an open fight, and overflow. Put the ledger where coins were. The routes' whole-number coin fields become thousandths.
4. **What installed apps refuse.** A wallet below zero makes phone and Watch reject the whole skills page (`Apps/Shared/ReadSnapshotCache.swift:121`): send whole coins, rounded down, never below zero, and the thousandths as an optional new field on `KineticsWallet`. The forge receipt is read with exactly five keys (`Apps/Shared/WorkoutOutcomeClient.swift:868`) and needs `balanceAfter >= forged`, as does its table: add nothing, and store what is left after spending, never less than `forged`. `SQLiteXPForecastStore` builds its own wallet: share one helper.
5. **The pile** still sheds its lowest value first (C6, listed beside A8): order by the new price, then by today's `sell_price`. An unpriced item borrows the price of the dearest priced item of its kind, junk or gear, whose `sell_price` is no higher than its own. Without that, a Fellrunner's Spear would be the first thing lost. (29 December: the pile now sheds its dearest thing first, and a lost fight does take outfit pieces. The order of values above still holds.)
6. Add the table to `AccountTableManifest` and `MigrationLedgerTests`. Correct `docs/operations/content.md`, which says a shop pays `sell_price`. Leave Move Points alone (question 34).

Tests: a replay and a full reconciliation leave the ledger alone; forging continues after spending; a correction below what was spent still scores, and the wallet reads zero; two users; a retry and a conflict; an old database; every buying price is four times the selling price and none is zero; a year of daily stock never offers an unpriced item; the forge receipt's JSON is unchanged; the old wallet type still decodes the new one; the spear survives a knock-out; no `Double` in the money path (a source guard).

## Rulings (made for Ollie by Claude; they settle the open points, and Ollie may overrule any of them later)
- OVERRIDES ITEM "One new switch": `IRONROAD_SHOP_OPEN` is OFF unless set to true. The stall (lane `stall`) shows its door whenever the server says the shop is open, so an open shop would appear in the first app that has the stall, before its gear has pictures and while walking may still turn out to cost Kinetics (question 34). Everything else in the brief stands.
- `items` has added a `rarity` column to `item`. Read it if it is there; the price column is yours.
- Which tier is gear that has no written tier? **Go by its approved grade: Stack-Pin Dirk and Plate Flail 2 Kinetics, Braemar Hammer 4; of the lifting outfits, Leather 2, Ironbound 4 and Plate 8. End-grade gear (Fellrunner's Spear, Blackiron) gets no price.** (The rule has three steps and there are four grades, so the top grade has no recorded price. Question 30, which asks for prices for the Armoury pieces that have none, is still open.)
- Do food, fight potions and cosmetics count as junk, and at what rarity? **Yes, at the rarities in the September item table.** (That table is only a proposal, but it is the one place a rarity is written down.)
- What about items with no recorded tier or rarity? **Never sold, bought or stocked: Wayfarer's Boots and Shield, Road Amulet and the seven diary cosmetics among them.** (Any price would be a guess. A blank cell can be filled in later without changing code.)
- May the wallet go below zero when a Hevy correction removes coins already spent (question 35)? **Keep the true figure on the server, show zero, and refuse purchases until it is back above zero.** (Nobody loses an item they bought, Move Points already work this way, and the installed phone and Watch apps reject a negative wallet.)
- Where do unpriced items sit in the pile after a lost fight? **Order by the new price, then by today's coin price. An unpriced item borrows the price of the dearest priced item of its kind whose coin price is no higher than its own.** (Treating a blank as zero would make a Fellrunner's Spear the first thing lost. I checked this order against every item in today's content file and the spear comes out as the most valuable.)
- Should the shop be open on the server before it has a screen? **Yes, with a switch that can shut it.** (No app can reach it yet, and Ollie says what is built and switched off is forgotten. The earlier briefs/prices.md had it off by default; if you prefer that, it is a one-word change.)
- May the shop sell pieces of the lifting outfits? **Yes, the three priced grades. Look again once `rehearsal` has measured it, before the screen ships.** (The September design lets the shop stock gear. My hand estimate is that it brings a first 99 forward by 15 to 20 workouts, about one in twenty.)
- Report each of these under `decisions_applied`, so they can go on the decisions page.

## Decisions already on record, with their sources
- Junk sells for 0.25, 0.5 or 1 Kinetics by rarity, gear for 2, 4 or 8, and the shop charges four times the selling price. (docs/product/2026-12-22-owner-answers.md, answer 4)
- Gear is priced by tier. The pile keeps its lowest-value-first rule in the new unit, and amounts are whole thousandths. (A8 and C6, docs/superpowers/plans/2026-09-06-grill-session-pivots.md:62 and :56; card wd-move-point-economy)
- Junk means session drops, gathered items and fight spoils alike. (Decision 22, docs/product/2026-09-06-grill-session-decisions.md)
- Sales and purchases are world state and never replay. (Decision 4, docs/product/2026-09-06-grill-session-decisions.md)
- Kinetics is the one currency; coins are gone. (docs/product/2026-09-24-owner-answers.md, "Coins picture"; card it-coins-removed)
- The shop may stock gear, because the level needed to wear it, not the shop, stops a character buying their way ahead. (docs/product/2026-09-03-fights-monsters-and-loot.md, "The shop")
- A lost fight takes outfit pieces like anything else, since 29 December 2026. (Card fi-death)

## What already exists (from the scout, read only: check it)
- The routes exist: GET /shop, POST /shop/sell and POST /shop/buy (Sources/IronroadServer/WebhookRouter.swift:2940, :2964, :3008). Every sale and purchase is refused with `coinsRetired` (Sources/IronroadPersistence/SQLiteShopStore.swift; the reply is WebhookRouter.swift:3315). No code in Apps/ calls them.
- The daily stock, the limits and the four-times multiplier are built (Sources/IronroadCore/Shop.swift:143, :168, :177; settings at Sources/IronroadServer/ServerConfiguration.swift:831-841).
- The working sell and buy code, removed with coins, is `git show 565ec82a:Sources/IronroadPersistence/SQLiteShopStore.swift`. Its design is docs/superpowers/plans/2026-09-06-coins-and-shop.md.
- Kinetics are forged and banked in `kinetics_forge` (Sources/IronroadPersistence/Database.swift:1780; SQLiteKineticsStore.swift:17, :24, :82) with no way to spend them.
- `shop_transaction` (Database.swift:1268) holds whole coins, so the ledger needs its own table.
- Items carry an old coin `sell_price` (Sources/IronroadContent/ContentFile.swift:145). Nothing holds a Kinetics price, a tier or a rarity.

## What a Mac still has to do afterwards (list it in your notes, corrected if you changed anything)
- The shop screen (`wd-shop-ui`). This brief changes no native file.
- Showing parts of a Kinetic on phone and Watch. Until then they show whole coins, rounded down.
