# Boots, shields and other owned kit can be worn

**Status:** Building (14 October 2026). Brief written 5 October 2026 so this is picked up in due course. This draft PR is its tracking home: build it on this branch (roadmap node `it-wear-armour`), tick the checklist, then mark the PR ready.

## Summary

A player can own boots, a shield and other armour and have no way to put any of it on. The Equipment screen shows eleven slots, but only the weapon slot is ever filled, and the bag menu offers Equip only for the Barbell. This card lets the player wear any owned piece from the bag into the slot it fits, take it off again, and see it on the Equipment screen. The server side of this already exists and is tested; what is missing is the phone's side and the rules that decide which of the two item systems owns a worn piece. It matters because the armoury items from `it-catalogue-drops-and-art` are pointless to collect if they cannot be worn, and it waits on the shared item contracts (`it-progression-contracts`) for the questions about requirements and ownership.

## What the player sees today

- **F34, Equipment: "Owned boots and shield can't be worn; only the weapon slot can fill."** Capture `design/reviews/2026-10-03-app-audit/before/23-equipment.jpg`. Canvas artboard: "Kit owned, nothing worn" (the Equipment board), whose fault note reads that this player owns 13 barbells, boots and a shield and wears none of them, and nothing on screen suggests equipping them.
- The register's cause, `Apps/iOS/PhoneEquipmentViewModel.swift:62` modelling only `equippedWeapon`, is still true on master (the property is at line 66 now). `PhoneEquipmentScreen` (`Apps/iOS/PhoneEquipmentScreen.swift:25-45`) passes an item to a slot card only for `.weapon` and an unequip handler only for `.weapon`; the other ten slots always draw their empty glyph.
- Related capture: `before/20-inventory.jpg` (the bag) and `before/21-inventory-barbell-menu.jpg`, which shows the Equip, Drop, Examine menu that only equipment-store items get.

## Ollie's decisions

- 3 October 2026, on PR #285: Ollie approved the item catalogue ("PC10 covers wearing armour and widening drops").
- 15 September 2026, equipment-led progression EP13: wearing gear follows best-ever (peak) level, so atrophy never strips equipment (`docs/product/2026-09-10-equipment-led-progression-and-loot.md`).
- 24 September 2026, answer 5: the Prayer exception is allowed, so the Abbey and Still-Hour outfits and holy books may ask for Prayer rather than Endurance or Flexibility. The balance draft itself is still at "pass" (undecided), see `docs/product/2026-09-23-item-concepts-and-drop-table.md`.
- 3 October 2026 design ruling: no tabs inside the inventory. Wearing is therefore done from the bag's existing item menu, not from a new inventory tab.
- Resource bar rulings of 4 October do not touch this screen's content, but the floating pill will sit above it (`sh-shell-floating-bar`).

## What to build

**Player-facing scope.** Tapping an owned wearable in the bag opens the same menu the Barbell gets, with Equip first (named "Wear" is acceptable if Ollie prefers it; the existing label is Equip). Equip puts the piece in its slot, replacing whatever is there. The Equipment screen shows the worn piece's picture in that slot and lets the player tap it to take it off, as the weapon slot does today. A piece the player is not high enough level for, or that a two-handed weapon blocks (shield), says why instead of failing silently; the existing shield-blocked treatment (`PhoneShieldSlotBlock`, `PhoneEquipmentScreen.swift:507-517`) already draws this for the Barbell. Armour defence and the other bonuses of what is worn are listed under the paper doll in place of the weapon-only bonus summary.

**What already exists (verified on master).**

- Server: `PUT /bag/worn/:slot` (`Sources/IronroadServer/WebhookRouter.swift:2154`) takes `{"itemID": "…"|null}`, runs `bagWear` in `Sources/IronroadPersistence/SQLiteFightStore.swift:486-520` and answers with the whole bag. `bagWear` checks the item exists, fits the slot, is owned, meets its requirement (`ItemCatalog.canEquip`, current levels today), handles a two-handed weapon removing the shield and the reverse, replaces the slot's occupant, and clears the Barbell's separate record when a weapon or shield goes on. Answers: updated, unknownItem, notOwned, wrongSlot, requirementNotMet.
- Client: `SkillsAPIClient.wear(itemID:slot:)` (`Apps/Shared/SkillsAPIClient.swift:364`) already calls it, and `BagPayload` already carries `worn: [WornItemPayload]` (`Sources/IronroadCore/FightPayloads.swift:84-105`). I found no caller of `wear` anywhere in `Apps/`, so nothing in the app can reach this route today. That is the surprising part: the wear path is built except for the phone.
- Fights already read worn gear: `Loadout` sums defence over `worn` (`Sources/IronroadCore/Loadout.swift`) and `SQLiteFightStore` reads the worn weapon (`:115-123`).

**What is missing.**

1. `PhoneBagStore` (`Apps/iOS/PhoneBagStore.swift`) is documented as "read-only canonical bag inventory" and has no write. Add a `wear(itemID:slot:)` that uses the write configuration, rejects stale scopes and cancelled work as `refresh()` does, and replaces `storedSnapshot` with the bag the server returns. The reference branch's version is a good template (see references).
2. `PhoneInventoryScreen` gives only equipment-store items (`equipmentItem(at:)`, `Apps/iOS/PhoneInventoryScreen.swift:42`) the Equip/Drop/Examine menu; every other bag stack opens a read-only detail sheet (`:322-325`). Offer Equip for any bag item whose `ItemCatalog` definition has a `slot`, through `PhoneBagStore.wear`.
3. The Equipment screen needs a second source for the worn pieces. `PhoneEquipmentViewModel` reads `/equipment` (`EquipmentStatePayload`, the Barbell's store) while worn armour is in `/bag` (`worn`). The screen should show the union: the weapon from the existing source until the two are merged, every other slot from `BagPayload.worn`, drawn through `ItemArtwork(itemID:)`.
4. The avatar's worn layer ignores everything but the weapon (`Apps/iOS/PhoneRootScreen.swift:1295-1299`, `liveWornItems`). Feed it from the bag's worn list so the character actually looks dressed. Check `AppearanceKey` and the bake index first: a new key may need a baked avatar that does not exist yet. If it does not exist, ship the slots and picture first and leave the avatar to the later visual work, noting that in the PR.
5. Requirements. `canEquip` compares current levels; EP13 says peak levels. Decide with the contracts node whether this card moves it, because a player whose level has decayed would otherwise find worn armour refused or stripped. Do not silently choose; see open questions.
6. One owner for a worn piece. The Barbell is worn through `equipment_drop` and everything else through `bag_item.worn_slot`, and `bagWear` papers over this by clearing one when the other changes. `it-progression-contracts` is the node that unifies them. Build against `bagWear` as it is, and do not add a third path.

## Out of scope

- Merging the two item stores or changing the Barbell's record (`it-progression-contracts`).
- Registering the armoury items and widening drops (`it-catalogue-drops-and-art`).
- Full-outfit bonuses, Chi, Stamina and other new effects from the balance draft; XP-boosting armour (`it-equipment-ladder`).
- The Watch; Watch item authority is a later restricted route.
- Fragment, mixing and cosmetics-only screens.

## Depends on and blocks

- Depends on `it-progression-contracts` (designed): the single item authority and requirement rule. The register marks F34 as gated on it.
- Depends on `it-catalogue-drops-and-art`: there are few wearable items to test with until more can drop. The phone work can be built and proven first against the items a player can already own (Wayfarer's Boots and Shield, the Road Amulet, the cosmetics).
- Related: `sh-shell-floating-bar` edits the Equipment screen's top; coordinate the screen file with it.
- Blocks `qa-audit-closeout` (needs F34 closed).

## References

- Register entry F34: `docs/product/2026-10-03-app-audit-register.json`; plan card PC10 and its decision 2: `docs/superpowers/plans/2026-10-03-app-audit-punchcards.md` (line 214).
- Captures: `design/reviews/2026-10-03-app-audit/before/23-equipment.jpg`, `20-inventory.jpg`, `21-inventory-barbell-menu.jpg`; runbook `design/reviews/2026-10-03-app-audit/capture-runbook.md`.
- Canvas: https://claude.ai/artifact/A5914tKZUcovcV7TP3HPES, artboard "Kit owned, nothing worn".
- `it-progression-contracts` docs: `docs/product/2026-09-06-grill-session-decisions.md` (decision 40), `docs/product/2026-09-10-equipment-led-progression-and-loot.md` (EP5, EP13), `docs/superpowers/plans/2026-09-10-equipment-led-progression.md` (card E1 for the item model and write authority, card E3 for the phone inventory states: owned, duplicate, below requirement, equipped, unknown newer item, offline).
- Item docs: `docs/product/2026-09-23-item-concepts-and-drop-table.md`, `design/items/approved/armoury-v1/balance-draft/README.md`.
- Reference implementation: closed PR #286, branch `origin/claude/eloquent-mccarthy-pzms2x`: `Apps/iOS/PhoneBagStore.swift` (`wear(itemID:slot:levelsBySkill:)` around line 118), `Apps/Shared/Orchestration/BagInventoryProjection.swift` (`BagWearAction`, line 70), `Apps/iOS/PhoneInventoryScreen.swift`, `Apps/iOS/PhoneEquipmentScreen.swift`, `AppsTests/iOS/PhoneBagStoreTests.swift`, `Tests/IronroadAppOrchestrationTests/BagInventoryProjectionTests.swift`. The comparison (`/Users/olliepage/Developer/ironroad/.claude/state/audit-branch-comparison.md`, row F34) judged it "careful code, but a new phone write path", medium risk, and advised holding it until Ollie answered decision 2, then porting with review. It never compiled; the two screens it rewrites have since changed, so port the store and projection first and redo the screens against current master.
- Related briefs: `it-catalogue-drops-and-art`.

## Acceptance and proof

- A player who owns Wayfarer's Boots can tap them in the bag, choose Equip, and see them in the Feet slot on the Equipment screen; tapping the slot removes them. The same for the shield, amulet, and any cosmetic with a slot.
- Equipping a two-handed weapon removes a worn shield, and equipping a shield beside one is refused with a plain reason, as the server already does.
- A piece above the player's level says what it needs ("Needs Endurance 25"); the server's `requirement_not_met` message already has this wording.
- The result survives a relaunch and a refresh; a stale or cancelled response never overwrites a newer bag.
- Guards: a test that every owned item with a slot has an Equip path (the plan's PC10 guard); store tests for success, each refusal, cancellation and scope change; keep the existing `bagWear` persistence tests green.
- Captures with the runbook into `design/reviews/2026-10-03-app-audit/after/PC10/`: Equipment with boots and shield worn, and the bag menu on an armour piece, beside `23-equipment.jpg` and `20-inventory.jpg`.
- Release-log line: "You can now wear boots, shields and other kit you've found." (59 characters).

## Answers (14 October 2026)

1. Requirements: Ollie approved the Armoury balance draft as starting values ("yes", 14 Oct, owner answers 3.5b), which keeps per-item skill requirements; the server judges wearing by best-ever (peak) level since PR #322 (Server v35, deployed 14 Oct). No further change needed here.
2. Label (decided by Claude, Ollie may overrule): Old School RuneScape conventions are intended (3 Oct ruling), so the menu says "Wield" for weapons and "Wear" for armour and cosmetics, the Barbell included.
3. Appearance (decided by Claude, Ollie may overrule): this release fills the Equipment slots and pictures only; the drawn character does not change, because the pixel-traveller art that dresses worn kit is not approved for building (draft PR #288).

## Open questions for Ollie (5 October, now answered above)

1. Do armour pieces need a skill level to wear? The 6 September catalogue ruling retired per-skill requirements for new items, yet the existing leather, chain and plate sets and the balance draft carry them. And should the level used be peak (EP13) rather than current?
2. Should the menu say Equip or Wear for armour? (Today it says Equip for the Barbell.)
3. Should wearing a piece change the character's drawn appearance in this release, or only fill the slot?

## Checklist

- [ ] Claim is in place (node `it-wear-armour`); read the E1 and E3 cards and the reference-branch store.
- [ ] Add the write to `PhoneBagStore` (`wear`) with tests for success, refusal, cancellation and scope change.
- [ ] Offer Equip in the bag menu for any item with a worn slot.
- [ ] Show every worn slot on the Equipment screen from the bag's `worn` list, with take-off, defence summary and the shield-blocked state.
- [ ] Decide and implement the requirement rule (current or peak level) with the contracts owner.
- [ ] Feed the avatar's worn layer, or record that the bake does not exist yet.
- [ ] Add the "every slotted owned item can be equipped" guard; run `./scripts/test.sh`.
- [ ] Retake the captures into `after/PC10/`; add the release-log line to `Apps/Shared/releases.json`.
- [ ] TestFlight build; add the afters beside the befores on the audit canvas.
- [ ] Release roadmap node `it-wear-armour` (`branch`, `merged`, `live`) and close F34 in the register.
