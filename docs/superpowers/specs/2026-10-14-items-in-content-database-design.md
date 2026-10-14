# Items live in the content database, and the first Armoury weapons drop

**Status:** design agreed 14 October 2026, building on draft PR #322 (roadmap `it-catalogue-drops-and-art`).
**Owner rulings this rests on:** the 23 September Armoury numbers approved as starting values (14 October, owner answers 3.5b); items as rows Ollie edits in DataGrip and pushes to the server without Claude (22 September, `it-self-serve-catalogue`; restated 14 October); the 48 Armoury pictures resized for the phone (14 October, PR #386).

## What Ollie gets

Every game item becomes a row in `content/ironroad-content.sqlite`, the same file the diaries already live in. Ollie opens it in DataGrip and sees an `item` table by id and name, with one column per number: requirement skill and level, defence, sell price, whether the shop sells it, and the like. A weapon's two attacks sit in an `item_move` table, and workout drop odds sit in `gear_drop` as "1 in N per full-size workout". He edits a cell and presses Submit; `python3 tools/content/content.py check` checks every row and compiles the result into the game.

The first release built on this adds the four Armoury weapons that need no new game rules: Braemar Hammer, Fellrunner's Spear, Plate Flail and Stack-Pin Dirk. They drop from workouts at the odds the item concepts document gives. They appear in the loot box with their approved pictures, go into the bag, can be worn and fought with. Gear is now worn by best-ever skill level, as the approved draft and EP13 require.

Live publishing (edit, press Publish, the server and phones use the new values with no app release) is the next pull request, `it-self-serve-catalogue`. It needs the phones to download the item list, because fights are calculated on the phone and checked by the server: a weapon whose power differs between the two would have every fight rejected. Until then an item edit reaches players through a TestFlight release.

## Decisions

1. **One item authority, read from the content file.** `ItemCatalog.all` stops being a Swift literal and decodes the `items` and `itemMoves` arrays of the compiled content document (`BuiltInContent.swift`), exactly as `DiaryCatalogue.builtIn` decodes diaries. Every caller keeps calling `ItemCatalog.all` and `ItemCatalog.item(_:)`; nothing else changes shape. Row order is the `position` column, so the shop's seeded draws and every test that walks the list see the same order as today.
2. **The move is proved lossless.** Before the switch, the current catalogue is frozen to a JSON fixture; after it, a test proves the decoded catalogue equals the fixture item for item, apart from the rows this work adds.
3. **`EquipmentCatalog` (the Ironbound Barbell's workout-drop record and its XP boost) stays in code.** Merging the two item authorities is plan card E1 (`it-progression-contracts`); this work does not pre-empt it. The Barbell's bag twin `ironbound_barbell` moves into the table like every other item.
4. **The four weapons are ordinary bag weapons**, like the Moor Cudgel: worn through `PUT /bag/worn/weapon`, fought with through `ItemCatalog.item(weapon).moves`. Values come from `design/items/approved/armoury-v1/balance-draft/catalogue.json` unchanged. Their pictures move from `design/items/approved/armoury-runtime-v1/imagesets/` into `Apps/Shared/SkillAssets.xcassets/Items/`.
5. **Found, not bought.** A new `sold_in_shop` column (true for every existing weapon and armour row, false for Armoury rows) keeps the shop's rotating gear from selling an epic spear for coins. The rarity bands only mean something if the item must be found.
6. **Gear drops get their own table and their own saved rolls.** The existing workout drop table cannot grow: rebuilding a workout's unopened loot expects exactly nine saved rolls in a fixed order (`SQLiteProjectedSessionDrops.swift:37-49`), so one more row would break every past workout's unopened loot. Instead:
   - `gear_drop(item_id PRIMARY KEY, one_in REAL)` in the content file; `GearDropTable` in Core, compiled like the items.
   - Chance per workout = `min(1, baseWorkoutXP / 1,250) / one_in`: a full-size workout (1,250 base XP, item concepts document line 81) gets exactly 1 in N; smaller workouts scale down in proportion, as the live tables already do. Unmodified base XP, so equipment never improves odds.
   - Each item's roll comes from its own source keyed by the item id (in activity settlement, a seeded stream named `gear:<item id>` from the settlement's seed), never from the shared roll sequence. Every existing draw (equipment, pets, session table, clue scroll and the equipment-pilot roll after them) is therefore untouched, and adding, removing or reordering `gear_drop` rows never shifts any other outcome. (Ruling 14 Oct, after the first build showed that drawing gear from the shared sequence moved the pilot roll.)
   - Each roll is saved in a new server table `gear_drop_roll(user_id, workout_id, item_id, roll, one_in)`, keyed by item id, never by position, with the odds in force when it was drawn. Adding, removing or reordering rows in DataGrip therefore never shifts or re-judges a past workout. A replay re-judges a stored roll against its stored `one_in` and the workout's current base XP, the same way the session table re-judges against base XP today; a row added after a workout was recorded draws nothing for it.
   - A win becomes an ordinary unopened `session_drop` row, so it appears in the loot box beside lamps and potions and goes into the bag when opened. The unopened-loot rebuild learns to keep gear rows it can justify from `gear_drop_roll` instead of deleting them.
7. **Odds** (item concepts document, per-item table): Stack-Pin Dirk 1 in 150, Plate Flail 1 in 400, Braemar Hammer 1 in 1,000, Fellrunner's Spear 1 in 4,000 per full-size workout. Fight-kill odds are not built here; monster loot tables stay in code until a later card.
8. **Best-ever level to wear.** `bagWear` and the equipment-discovery wear path check the requirement against each skill's `peakLevel`, not its current level. This applies to every item, as EP13 and the approved draft's `requirement_basis: "peak"` state. Other uses of `levels(for:)` (the Watch character, fights' damage skills) keep current levels.
9. **Checks Ollie's edits must pass** (`ContentChecker`, same words in the tool, the server and the tests): unique item ids in snake case; a known kind, slot, skill and damage type; a level from 1 to 99; non-negative defence, heals, sell price and potion percent; a weapon has exactly two moves with power from 1 to 99, stamina 1 or 2 and stagger 0 to 100; armour and weapons have a slot; every `gear_drop` row names a weapon or armour item that is not ledger-side, with `one_in` of at least 1; every diary reward names an item in the document's own item table. Picture names are checked by a test against the asset folders on disk, because the content tool cannot see the app bundle.
10. **Publishing stays diary-only for now.** `content.py publish` strips the item tables (as it strips attribution) and the server keeps using its compiled items, so a publish can never make the phone and server disagree before downloadable items exist.

## Out of scope

Live item publishing and the DataGrip Publish button (`it-self-serve-catalogue`, next); fight-kill drops of Armoury gear; the other 44 Armoury items (they need outfit bonuses, XP gear and the other new rules); the Barbell's XP boost and `EquipmentCatalog`; the Watch inventory's art for bag weapons it does not already draw.

## Acceptance

- `ItemCatalog.all` equals the frozen fixture apart from the four new weapons; `ItemCatalogTests` and every existing suite pass unchanged.
- Changing a number in the `item` table and running `content.py check` changes the compiled catalogue and nothing else; a bad row is refused with its table, row and column named.
- A simulated full-size workout series drops each weapon at its odds within statistical tolerance; a workout recorded before the table existed keeps exactly its old loot through a replay; a table edit after a workout does not change that workout's loot.
- In the app, a dropped weapon shows its picture in the loot box, the bag and the item collection, can be worn at its best-ever level and used in a fight.
- `Apps/Shared/releases.json` line: "Four new Armoury weapons can now drop from your workouts."
