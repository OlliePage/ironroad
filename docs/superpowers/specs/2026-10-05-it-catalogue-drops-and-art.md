# All 48 approved items can drop, and every item shows its picture

**Status:** Not built. Brief written 5 October 2026 so this is picked up in due course. This draft PR is its tracking home: build it on this branch (roadmap node `it-catalogue-drops-and-art`), tick the checklist, then mark the PR ready.

## Summary

Today a player who trains finds the same thing over and over, the Ironbound Barbell, because it is the only item the workout drop table can give. Forty-eight pieces of armoury artwork were approved on 23 September and none of them is a game item yet, so none can drop. Separately, most tiles in the item collection are blank, including the Barbell's own, because the screen asks for a picture by a guessed name instead of through the one lookup the rest of the app uses. This card does two things in order. First it puts every picture behind one lookup and adds tests so a blank tile cannot come back; that part can be built now. Then it registers the approved armoury as game items and widens the drop table; that part waits for Ollie to answer the still-open question on the armoury balance numbers, and should ideally ride on the data-driven catalogue (`it-self-serve-catalogue`).

## What the player sees today

This is the catalogue half of audit card PC10. The equipment half (wearing boots and shields) is a separate brief, `it-wear-armour`.

- **F26, Inventory: "Only one of 48 approved items can drop, so barbells fill the inventory."** The before capture is `design/reviews/2026-10-03-app-audit/before/20-inventory.jpg`: 13 of the 28 slots hold the same Barbell. Canvas artboard: "One droppable item fills the inventory" (the Inventory board). The register's cause was `Sources/IronroadCore/Equipment.swift:3-5` (a single `EquipmentItemID` case) and `:266-272` (one drop row); both are still true on master at the same lines.
- **F46, Item collection: "The barbell tile has no picture; most catalogue tiles would be blank."** Capture `before/28-item-collection.jpg`, canvas artboard "A thin menu, then a missing picture" (the Collections board). I counted the catalogue on master: the item log lists 54 item slots (the pet slots are separate), and 45 of them have no imageset named `Item_<id>`. The lookup in `Apps/Shared/ItemArtwork.swift:34-45` special-cases six of those (the Barbell, the Roadwarden's boots and the four lamps), so about 39 tiles still have no picture anywhere in the app. They are blank today only because this player has not found them; once found they would show nothing.
- **F31, Casket: "Fragments show a cardboard-box placeholder."** Fixed by PR #308 ("Fragments get real artwork"), which is on master and not yet in a TestFlight build. Do not redo it; `AppsTests/Shared/FragmentArtTests.swift` already guards it. After this card ships, retake `before/22-inventory-casket-menu.jpg` to confirm it.
- **F32, Casket: "Fragment names don't say what they are for."** Parked, see the decisions below. Do not build it here.

## Ollie's decisions

- 3 October 2026, on PR #285: Ollie approved the item catalogue ("PC10 covers wearing armour and widening drops").
- 23 September 2026 (AD-032): the artwork of the 48 armoury images is approved. The approval covers appearance only; registration, statistics, drop rates, mixing and wearing were left separate (`design/items/approved/armoury-v1/README.md`).
- 24 September 2026, answers to the item concepts document (`docs/product/2026-09-23-item-concepts-and-drop-table.md`, "Ollie's answers"): the first cut is the 38 items that need no new game rules plus the Blued-Steel, Star-Iron and Lodestone Barbells (answer 1); accept the wait for a first wearable, with no generous early odds (answer 7); monsters and bosses may now also drop XP-boosting gear, which needs an amendment pass against `docs/product/2026-09-03-fights-monsters-and-loot.md` first (answer 11). Answer 9, the Armoury stats draft, is "pass": neither approved nor rejected. Ask again before building on its numbers.
- 4 October 2026, fragments: "pass on fragments for now. not a priority piece of work". F32 stays parked.
- 3 October 2026 design rulings that bind: random outcomes stay random with no pity (equipment-led progression, EP2); Old School RuneScape conventions are intended.

## What to build

**Stage 1, ready to build now: one art lookup and the guards.**

Every screen draws an item's picture by asking `ItemArtwork(itemID:)` (`Apps/Shared/ItemArtwork.swift:56-81`), which calls `ItemArtworkAsset.name(for:imageExists:)`. The item collection is the exception. `PhoneItemLogArt` (`Apps/iOS/PhoneItemLogScreen.swift:107-121`) calls `Image(entry.assetName)` with the string `ItemCatalog` built as `"Item_\(id.rawValue)"` (`Sources/IronroadCore/ItemCatalog.swift:27-86`). Change it to draw `ItemArtwork(itemID:)` for any entry that has an `itemID`, keeping the existing pet branch and the darkened silhouette for items not yet found.

Then stop deriving picture names from ids. The reference branch did this by adding one table in Core, `Sources/IronroadCore/ItemArt.swift`, mapping item id to imageset name for exactly the items that have art, and leaving `assetName` empty otherwise. Port that: it also lets a Core test, which cannot see `UIImage`, check names against the asset folders on disk. `ItemArtworkAsset.name` keeps its role but reads the table. Keep the unhappy path: an item with no art shows the existing bronze box (`ItemArtwork.swift:77`) rather than nothing.

Two guards, both ported from the reference branch:

- `Tests/IronroadCoreTests/CatalogueArtTests.swift`: every `ItemCatalog.all` entry and every `ItemLogCatalogue.all` slot (except retired coins) resolves to an imageset that exists on disk, or is listed in a shrinking allowlist `Tests/Allowlists/catalogue-art-gaps.txt`. The allowlist may only get shorter.
- `Tests/IronroadCoreTests/ApprovedArmouryRegisterTests.swift`: every row of `design/items/approved/armoury-v1/catalogue.csv` is either registered (its `asset_id` or `game_item_id` names an `ItemCatalog` item) or listed in `Tests/Allowlists/armoury-v1-deferred.txt` against a real roadmap node. This stops a newly approved picture from sitting unregistered and unowned.

**Stage 2, waits on Ollie and on the catalogue becoming data: register the armoury and widen the drops.**

The approved set (`design/items/approved/armoury-v1/catalogue.csv`, 48 rows) is 31 armour pieces in six five-piece families (Ironbound, Blackiron, Abbey, Still-Hour, Fellrunner, Tidewalker; Ironbound and Blackiron are Strength, Abbey and Still-Hour are Prayer, Fellrunner and Tidewalker are Endurance), 6 weapons, 3 capes, 7 provisions and 1 book. No row has a `game_item_id`; none matches an `ItemCatalog` id. In particular `blued_steel_barbell` must not be silently mapped to the existing `ironbound_barbell`. The proposed names, requirements and numbers are in `design/items/approved/armoury-v1/balance-draft/` (`catalogue.json` is the design source, with a matching CSV).

What stage 2 needs, in order:

1. Ollie's answer on the balance draft (open question below).
2. A decision on how items are added. `it-self-serve-catalogue` (status open) plans a repository SQLite file that Ollie edits, art dropped in a folder named by item id, and a validator. Registering 48 items as Swift literals in `ItemCatalog.swift` would be work thrown away by that node, so prefer to build on it, or agree the interim in the PR.
3. Export the 1254 by 1254 masters to app imagesets. `verification.md` says export sizes and pixel-grid treatment "still require their own qualification", so check the existing `Item_*` imagesets under `Apps/Shared/SkillAssets.xcassets/Items/` for the size convention and run the art quality gate before Ollie sees any export.
4. Widen the drop source. `EquipmentItemID` (`Equipment.swift:3-5`) is an enum with one case, `EquipmentSlot` has one case (`weapon`), and `EquipmentDropTable.default` (`:266-272`) has one entry, rolled in `SessionRewardDraws.draw` (`Sources/IronroadCore/SessionRewardDraws.swift:29-31`). Adding table rows is easy; adding items that are not `EquipmentItemID` cases is the real change, because `SQLiteEquipmentStore` (`Sources/IronroadPersistence/SQLiteEquipmentStore.swift:203`) rejects any id that is not an `EquipmentItemID`. The two item lists (`EquipmentCatalog` and `ItemCatalog`) are meant to merge under `it-progression-contracts`; a builder must read that plan (`docs/superpowers/plans/2026-09-10-equipment-led-progression.md`, card E1) before choosing between widening the enum and routing new drops into the generic bag (`bag_item`, as session-drop items already are).
5. Keep drop rolls random with no pity, and add rows for the items in the first cut only. Each item's odds come from the approved drop table in the concepts document, once the draft is settled. Do not invent odds.

## Out of scope

- Wearing boots, shields and the rest: brief `it-wear-armour`.
- Fragment names and what they are for (F32): parked by Ollie on 4 October.
- Mixing recipes (`it-mixing`) and the shake variants.
- The new rules that 61 of the 99 concept items need (set bonuses, Chi, aura sight and so on).
- The Watch item screens.
- Any change to approved artwork. If a picture is not good enough, that is a new art task through the quality gate.

## Depends on and blocks

- Depends on `sh-audit-punchcards` (merged): the register and the reference branch it produced.
- Stage 2 depends on Ollie's answer on the balance draft, and benefits from `it-self-serve-catalogue` (open): the data-driven catalogue this would otherwise duplicate by hand.
- Stage 2 touches the same contracts as `it-progression-contracts` (designed): one item authority. Agree the order with whoever owns that node.
- Blocks `it-wear-armour`: nothing worth wearing exists until items beyond the Barbell can drop. Also blocks `qa-audit-closeout`, which needs F26 and F46 closed.
- Related existing nodes: `it-catalogue` (merged, the eleven worn slots and `ItemCatalog`), `it-mixing` (designed).

## References

- Register: `docs/product/2026-10-03-app-audit-register.json` (F26, F31, F32, F46).
- Plan card PC10 and its open decision 2: `docs/superpowers/plans/2026-10-03-app-audit-punchcards.md` (PC10 at line 214).
- Captures: `design/reviews/2026-10-03-app-audit/before/20-inventory.jpg`, `22-inventory-casket-menu.jpg`, `28-item-collection.jpg`; runbook `design/reviews/2026-10-03-app-audit/capture-runbook.md`.
- Canvas: https://claude.ai/artifact/A5914tKZUcovcV7TP3HPES, artboards "One droppable item fills the inventory" and "A thin menu, then a missing picture".
- Approved art: `design/items/approved/armoury-v1/` (`README.md`, `catalogue.csv`, `manifest.json`, `verification.md`, `balance-draft/`).
- Product docs: `docs/product/2026-09-23-item-concepts-and-drop-table.md`, `docs/product/2026-09-24-owner-answers.md`, `docs/product/2026-09-10-equipment-led-progression-and-loot.md`.
- Concept page: `design/concepts/items/2026-09-23-armoury/armoury.html`.
- Reference implementation: closed PR #286, branch `origin/claude/eloquent-mccarthy-pzms2x`. Port `Sources/IronroadCore/ItemArt.swift`, `Tests/IronroadCoreTests/CatalogueArtTests.swift`, `Tests/IronroadCoreTests/ApprovedArmouryRegisterTests.swift` and the one-line change in `Apps/iOS/PhoneItemLogScreen.swift`. The comparison (`/Users/olliepage/Developer/ironroad/.claude/state/audit-branch-comparison.md`) judged the F46 work "good, low risk, port as-is" and the F26 guard "useful"; it never compiled, so build and run it. Its `ItemArtwork.swift` edit also changes the file that #308 touched, so rebase by hand.
- Related briefs: `it-wear-armour`; roadmap nodes `it-self-serve-catalogue`, `it-catalogue`, `it-progression-contracts`.

## Acceptance and proof

- Every tile in the item collection that has art shows it, found or not (darkened until found), including the Barbell.
- Every item with a catalogue entry either has a real imageset or is on the shrinking gap list. No tile is blank without an entry on that list.
- Stage 2: a run of simulated workouts can drop more than one kind of item; each registered armoury item has a picture and a name; no `catalogue.csv` row is unaccounted for.
- Guard: `CatalogueArtTests` and `ApprovedArmouryRegisterTests` fail if an item loses its art or an approved picture is neither registered nor deferred.
- Captures to retake with the runbook, saved under `design/reviews/2026-10-03-app-audit/after/PC10/`: the item collection, the casket contents, the Inventory and Equipment.
- Release-log line for `Apps/Shared/releases.json`, today's entry: "Every item in your collection now shows its picture." (52 characters). Stage 2 adds its own line when finds vary: "You now find a wider range of kit from your workouts." (53 characters). [ASSUMPTION] wording to be adjusted to what ships.

## Open questions for Ollie

1. The armoury balance draft: your answer on 24 September was "pass", which leaves it undecided. May the names, requirements and numbers in `balance-draft/` be used as the starting values for the first cut, or should they be redrafted? Stage 2 cannot start until this is answered.
2. Should the 38 no-new-rules items and the three barbells go in as one release, or a few families at a time, given the "ship small and often" rule?

## Checklist

- [ ] Claim is in place on this branch (node `it-catalogue-drops-and-art`); read the PC10 card and the reference-branch files.
- [ ] Stage 1: add the single item-to-picture table and route `PhoneItemLogArt` through `ItemArtwork(itemID:)`.
- [ ] Add `CatalogueArtTests` with its gap allowlist, and `ApprovedArmouryRegisterTests` with its deferral list; run `./scripts/test.sh`.
- [ ] Ship stage 1 on its own as a small release.
- [ ] Stage 2 (after Ollie answers): export and gate the art, register the first-cut items, widen the drop source, add drop rows.
- [ ] Update the allowlists as items gain art and registration.
- [ ] Retake the captures into `after/PC10/`.
- [ ] Add the release-log line(s) to `Apps/Shared/releases.json`.
- [ ] TestFlight build; add the afters beside the befores on the audit canvas.
- [ ] Release roadmap node `it-catalogue-drops-and-art` (`branch`, then `merged`, then `live`) and close F26, F31 and F46 in the register.
