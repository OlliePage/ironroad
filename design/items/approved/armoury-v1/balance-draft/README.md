# Armoury: names, requirements and first-pass balance

**Approved as starting values by Ollie on 14 October 2026** (drafted 23 September 2026; owner answers 3.5b). The artwork is approved under AD-032; the names, requirements and balance below are the starting values for building and playtesting, to be tuned from play. Two effects stay unsettled by that approval: gear that halves skill decay while worn conflicts with the 3 October ruling that nothing softens atrophy, and fight drops of XP gear await their amendment pass. [ASSUMPTION] Every number in this draft is a starting value for playtesting and progression calibration.

All **48 approved assets** have one base item entry, joined by their stable `asset_id`. Two mixed-drink variants reuse existing shake art; they are additional proposed content records, not extra images. The [JSON catalogue](catalogue.json) is the design source; the [CSV](catalogue.csv) is a matching flat export. Neither is a runtime import or an approved game schema. The approved image manifest and its empty game-item mappings remain unchanged.

Strength outfits reward all eleven lifting skills and carry the most armour. Prayer outfits trade protection for Chi and Prayer XP. Endurance outfits improve Endurance XP, with some Stamina and escape utility. Each of the six outfits has five pieces; boots, gloves and headgear still work individually.

## How to read the numbers

- Requirements are **best-ever (peak) skill levels**, following accepted EP13. Strength is a theme, not a sixteenth skill. The existing runtime still supplies current levels, so peak-level enforcement must be integrated before release.
- Defence is a flat armour rating, **not a percentage reduction**. The five pieces add together. Weapon power is an input to damage, **not displayed Max Hit**. Chi and Stamina bonuses add to the maximum pool at fight creation; they do not regenerate it or unlock prayers. Abbey's extra Chi becomes useful when the first prayer unlocks at Prayer 20.
- Every listed XP bonus multiplies eligible XP already earned in its named skills. Gear creates no XP in an untrained skill. Piece bonuses and the five-piece bonus multiply, without an aggregate cap. No partial outfit bonus is proposed.
- A full outfit needs exactly its five named pieces in head/body/legs/hands/feet. Its XP bonus applies only to subsequent eligible awards, using the worn-state snapshot before first successful ingest. Old awards keep their recorded effects.
- Physical armour retains Endurance/Flexibility requirements. Abbey and Still-Hour explicitly propose Prayer-only exceptions, including zero-defence Rope Sandals. This needs a rules/test amendment; it is not currently supported catalogue content.
- Rarity and grade are separate: early levels 1–19, mid 20–44, late 45–69, end 70–99. Rarity does not promise a drop rate or a stronger item. Level-free supplies are ungraded.

## Outfit totals

XP totals include all five pieces and the full-outfit bonus, applied to the same eligible skill award. Other equipment and consumables are excluded here.

| Outfit | Role | Requirements across pieces | Defence | Other fight bonuses | Total XP gain |
|---|---|---|---:|---|---:|
| Ironbound | Strength | Endurance 20–35; Flexibility 25–40 | 33 | — | +27.7% |
| Blackiron | Strength | Flexibility 75–85; Endurance 75–80 | 84 | — | +93.9% |
| Abbey | Prayer | Prayer 1–10 | 5 | +4 Chi | +18.2% |
| Still-Hour | Prayer | Prayer 45–55 | 17 | +9 Chi | +57.0% |
| Fellrunner | Endurance | Endurance 15–25; Flexibility 10–15 | 12 | +1 maximum Stamina; +5 escape chance points | +20.6% |
| Tidewalker | Endurance | Endurance 50–60; Flexibility 50–55 | 34 | +3 maximum Stamina; +10 escape chance points | +59.9% |

## Ironbound outfit

Full outfit: +5% lifting XP, multiplying with the pieces below.

| Item | Slot | Peak requirement | Rarity | Defence | Piece boost | Other fight bonus |
|---|---|---|---|---:|---|---|
| [Ironbound Headguard](../images/ironbound_headguard.png) | Head | Endurance 20 | Uncommon | 6 | +4% lifting XP | — |
| [Ironbound Harness](../images/strongmans_harness.png) | Body | Endurance 35 | Uncommon | 12 | +4% lifting XP | — |
| [Ironbound Knee-Wraps](../images/quilted_knee_wraps.png) | Legs | Flexibility 25 | Uncommon | 7 | +4% lifting XP | — |
| [Knurled Gauntlets](../images/knurled_gauntlets.png) | Hands | Endurance 30 | Rare | 4 | +4% lifting XP | — |
| [Wooden-Heeled Boots](../images/wooden_heeled_boots.png) | Feet | Flexibility 40 | Rare | 4 | +4% lifting XP | — |

## Blackiron outfit

Full outfit: +10% lifting XP, multiplying with the pieces below.

| Item | Slot | Peak requirement | Rarity | Defence | Piece boost | Other fight bonus |
|---|---|---|---|---:|---|---|
| [Blackiron Helm](../images/blackiron_helm.png) | Head | Flexibility 75 | Uncommon | 16 | +12% lifting XP | — |
| [Blackiron Cuirass](../images/blackiron_cuirass.png) | Body | Endurance 80 | Uncommon | 32 | +12% lifting XP | — |
| [Blackiron Greaves](../images/blackiron_greaves.png) | Legs | Flexibility 85 | Uncommon | 24 | +12% lifting XP | — |
| [Blackiron Gauntlets](../images/blackiron_gauntlets.png) | Hands | Endurance 75 | Uncommon | 6 | +12% lifting XP | — |
| [Blackiron Sabatons](../images/blackiron_sabatons.png) | Feet | Flexibility 80 | Uncommon | 6 | +12% lifting XP | — |

## Abbey outfit

Full outfit: +3% Prayer XP, multiplying with the pieces below.

| Item | Slot | Peak requirement | Rarity | Defence | Piece boost | Other fight bonus |
|---|---|---|---|---:|---|---|
| [Abbey Cowl](../images/abbey_cowl.png) | Head | Prayer 5 | Uncommon | 1 | +3% Prayer XP | +1 Chi |
| [Abbey Robe](../images/abbey_robe.png) | Body | Prayer 10 | Uncommon | 2 | +5% Prayer XP | +2 Chi |
| [Abbey Skirt](../images/abbey_robe_skirt.png) | Legs | Prayer 10 | Uncommon | 1 | +3% Prayer XP | +1 Chi |
| [Abbey Handwraps](../images/abbey_handwraps.png) | Hands | Prayer 5 | Uncommon | 1 | +2% Prayer XP | — |
| [Rope Sandals](../images/rope_sandals.png) | Feet | Prayer 1 | Common | 0 | +1% Prayer XP | — |

## Still-Hour outfit

Full outfit: +5% Prayer XP, multiplying with the pieces below.

| Item | Slot | Peak requirement | Rarity | Defence | Piece boost | Other fight bonus |
|---|---|---|---|---:|---|---|
| [Still-Hour Cowl](../images/still_hour_cowl.png) | Head | Prayer 45 | Uncommon | 3 | +8% Prayer XP | +2 Chi |
| [Still-Hour Robe](../images/still_hour_robe.png) | Body | Prayer 55 | Uncommon | 6 | +12% Prayer XP | +3 Chi |
| [Still-Hour Skirt](../images/still_hour_skirt.png) | Legs | Prayer 50 | Uncommon | 4 | +10% Prayer XP | +2 Chi |
| [Still-Hour Handwraps](../images/still_hour_handwraps.png) | Hands | Prayer 45 | Uncommon | 2 | +6% Prayer XP | +1 Chi |
| [Still-Hour Slippers](../images/still_hour_slippers.png) | Feet | Prayer 50 | Uncommon | 2 | +6% Prayer XP | +1 Chi |

## Fellrunner outfit

Full outfit: +3% Endurance XP, multiplying with the pieces below.

| Item | Slot | Peak requirement | Rarity | Defence | Piece boost | Other fight bonus |
|---|---|---|---|---:|---|---|
| [Fellrunner's Cap](../images/fellrunners_cap.png) | Head | Endurance 15 | Uncommon | 2 | +3% Endurance XP | — |
| [Fellrunner's Vest](../images/fellrunners_vest.png) | Body | Endurance 20 | Uncommon | 4 | +4% Endurance XP | +1 maximum Stamina |
| [Fellrunner's Breeches](../images/fellrunners_breeches.png) | Legs | Flexibility 15 | Uncommon | 3 | +3% Endurance XP | — |
| [Fellrunner's Gloves](../images/fellrunners_gloves.png) | Hands | Flexibility 10 | Uncommon | 1 | +2% Endurance XP | — |
| [Fellrunner's Boots](../images/fellrunners_studs.png) | Feet | Endurance 25 | Uncommon | 2 | +4% Endurance XP | +5 escape chance points |

## Tidewalker outfit

Full outfit: +5% Endurance XP, multiplying with the pieces below.

| Item | Slot | Peak requirement | Rarity | Defence | Piece boost | Other fight bonus |
|---|---|---|---|---:|---|---|
| [Tidewalker Hood](../images/tidewalker_hood.png) | Head | Endurance 50 | Uncommon | 6 | +8% Endurance XP | +1 maximum Stamina |
| [Tidewalker Coat](../images/tidewalker_coat.png) | Body | Endurance 60 | Uncommon | 12 | +12% Endurance XP | +1 maximum Stamina |
| [Tidewalker Breeches](../images/tidewalker_breeches.png) | Legs | Flexibility 55 | Uncommon | 9 | +10% Endurance XP | +1 maximum Stamina |
| [Tidewalker Gloves](../images/tidewalker_gloves.png) | Hands | Flexibility 50 | Uncommon | 3 | +6% Endurance XP | +5 escape chance points |
| [Tidewalker Boots](../images/tidewalker_boots.png) | Feet | Endurance 55 | Uncommon | 4 | +8% Endurance XP | +5 escape chance points |

## Weapons

The five requested weapons are accompanied by the earlier Blued-Steel Barbell. Every first attack costs 1 Stamina; every second attack costs 2. Stagger is checked only on a landed second attack. Two-handed weapons exclude the book/offhand; server enforcement still needs to be added.

| Weapon | Peak requirement | Rarity | Hands | Damage type | First move: power | Second move: power | Second-move stagger | XP boost |
|---|---|---|---:|---|---|---|---:|---|
| [Stack-Pin Dirk](../images/stack_pin_dirk.png) | Forearms 5 | Common | 1 | Pierce | Stab: 8 | Pin: 10 | 0% | — |
| [Plate Flail](../images/plate_flail.png) | Forearms 15 | Uncommon | 1 | Crush | Whirl: 11 | Flail: 13 | 20% | — |
| [Blued-Steel Barbell](../images/blued_steel_barbell.png) | Chest 25 | Uncommon | 2 | Crush | Press: 15 | Slam: 18 | 15% | +10% Chest / Quads XP from barbell work |
| [Braemar Hammer](../images/braemar_hammer.png) | Triceps 30 | Rare | 1 | Crush | Spin: 15 | Release: 19 | 20% | — |
| [Fellrunner's Spear](../images/fellrunners_spear.png) | Calves 70 | Epic | 1 | Pierce | Long Stride: 29 | Downhill Charge: 34 | 0% | — |
| [Tidewrack Greatsword](../images/tidewrack_greatsword.png) | Back 70 | Epic | 2 | Slash | Undertow: 30 | Breaker: 35 | 25% | — |

## Capes and individual equipment

The capes keep their original level-99 mastery role. Their proposed acquisition is a mastery reward, not a random drop; that policy still needs approval. A peak-level requirement lets the player keep wearing the cape after decay. Cape decay protection multiplies ordinary loss by 1/2 while worn; it never restores XP or changes protected XP.

| Item | Slot | Peak requirement | Rarity | Defence | Boosts |
|---|---|---|---|---:|---|
| [Cape of the Iron Bar](../images/cape_of_the_iron_bar.png) | Cape | Chest 99 | Legendary | 3 | +3 max-hit rating; 50% less ordinary Chest decay while worn |
| [Cape of the Long Road](../images/cape_of_the_long_road.png) | Cape | Endurance 99 | Legendary | 3 | +2 maximum Stamina; 50% less ordinary Endurance decay while worn |
| [Cape of the Still Hour](../images/cape_of_the_still_hour.png) | Cape | Prayer 99 | Legendary | 3 | +3 Chi; 50% less ordinary Prayer decay while worn |
| [Book of the Dead](../images/book_of_the_dead.png) | Shield | Prayer 70 | Epic | 3 | +15% Prayer XP; +6 Chi |
| [Night-Diver's Goggles](../images/night_divers_goggles.png) | Head | Endurance 40 | Rare | 3 | +10% Endurance XP from swims |
| [Leather Grips](../images/leather_palm_guards.png) | Hands | Flexibility 5 | Common | 2 | +5% Forearms XP |

## Shakes, ingredients and fight supplies

These six items have **no level requirement**. Leather Grips are the requested lifting gloves and appear in the equipment table above. Shake effects are game rules, separate from the objects they reference.

| Item | Rarity | Use | First-pass effect |
|---|---|---|---|
| [Whey Shake](../images/whey_shake.png) | Common | outside fight | Mixing base; no standalone effect and no decay pause |
| [Creatine Shake](../images/creatine_shake.png) | Uncommon | outside fight | +10% on next eligible lifting award; no decay effect |
| [Lump of Whey](../images/whey_lump.png) | Common | mix only | Mixing ingredient; no boost on its own |
| [Creatine Salts](../images/creatine_salts.png) | Uncommon | mix only | Mixing ingredient; no boost on its own |
| [Chalk Block](../images/chalk_block.png) | Common | fight | Chalked: heavy weapon damage ×1.25; other weapons +10 hit-chance points; 3–6 turns |
| [Red Mist Draught](../images/red_mist_draught.png) | Uncommon | fight | +40% damage buff; −20 hit-chance points; 3 turns |

### Mixing the whey and creatine

Each recipe consumes one of each input and makes one output. Ingredients have no effect when used alone.

| Inputs | Result | Effect |
|---|---|---|
| Whey Shake + Lump of Whey | Thick Whey Shake | Thick variant; no decay effect |
| Whey Shake + Creatine Salts | Creatine Shake | +10% on the next eligible lifting award; no decay effect |
| Creatine Shake + Lump of Whey | Thick Creatine Shake | The same +10% next-award boost; no decay effect |
| Thick Whey Shake + Creatine Salts | Thick Creatine Shake | Same result whichever ingredient was added first |

The thick variants reuse their base shake image and need distinct content identities. There is no recipe to fortify an already thick shake. Mixing itself pays no XP or loot and must be an atomic, idempotent inventory operation.

Drinking a shake consumes one item. No shake pauses or changes decay: only the pause button in Settings does that (owner ruling, 5 October 2026). Drinking effects are a separate implementation from bag mixing. A Creatine Shake leaves one pending +10% multiplier for the next newly ingested positive lifting award. Another Creatine Shake cannot be used while that boost is pending and is not consumed. It multiplies with equipment, affects all eligible lifting XP in that one award, and survives retries without paying twice. Lamps, granted XP, old-source rescoring and failed/zero-XP awards cannot spend it.

### Chalk and Red Mist

Chalk costs 1 Stamina and one block. The duration is `3 + floor(current Forearms / 25)` player turns, including the application turn: three turns at 1–24, four at 25–49, five at 50–74 and six at 75–99. Heavy weapons gain a ×1.25 damage multiplier; other equipped weapons gain +10 **percentage points of final hit chance**. Unarmed attacks get neither. In this pack, the Blued-Steel Barbell and Tidewrack Greatsword are tagged heavy. The existing Ironbound Barbell should receive that tag when this mechanic is integrated. Reapplying refreshes the duration without duplicating the effect.

Red Mist contributes +40 to the existing strength-buff percentage and subtracts 20 percentage points from hit chance for three player turns, including the application turn. It costs one item and 1 Stamina, or 0 Stamina on turn one. At most one Red Mist instance is active; another refreshes its duration. Existing strength potions/prayers keep their additive buff semantics. Chalk's conditional damage factor then multiplies the result. Neither effect changes critical chance. All hit-chance additions/penalties apply before the existing 10–95% clamp; escape additions apply before its existing 10–95% clamp and never unlock Run when the character is below the creature's escape threshold. The implementation must expose remaining duration and the combined trade-off.

## Arithmetic checks and balance context

Existing leather, chain and plate head/body/legs total 13, 31 and 54 defence. This draft's five-piece Ironbound outfit totals 33; Blackiron totals 84 at much higher requirements. An armour rating of 84 does not mean 84% mitigation: with character defence 80, the incoming-damage factor is `100 / (100 + 80 + 84) = 37.88%`, compared with `55.56%` without worn armour. That is about 31.82% less incoming damage than the same character unarmoured, before integer rounding, criticals, potions or Block. Block also benefits from half the armour total rounded down, so combat playtesting must cover both effects.

- **Ironbound:** 1,000 eligible XP in one affected skill becomes 1,277.49 before the established award rounding boundary (×1.277486).
- **Blackiron:** 1,000 eligible XP in one affected skill becomes 1,938.58 before the established award rounding boundary (×1.938576).
- **Abbey:** 1,000 eligible XP in one affected skill becomes 1,182.01 before the established award rounding boundary (×1.182014).
- **Still-Hour:** 1,000 eligible XP in one affected skill becomes 1,569.77 before the established award rounding boundary (×1.569768).
- **Fellrunner:** 1,000 eligible XP in one affected skill becomes 1,205.53 before the established award rounding boundary (×1.205531).
- **Tidewalker:** 1,000 eligible XP in one affected skill becomes 1,599.39 before the established award rounding boundary (×1.599386).

Blackiron plus the Blued-Steel Barbell and one queued Creatine Shake multiplies eligible Chest/Quads XP from barbell work by **×2.345677**: 1,000 becomes **2,345.68** before award rounding. Other lifting skills in the same award miss the weapon's extra factor; unrelated Prayer/Endurance XP gets no lifting boost. No cap or calendar progression claim is hidden in these examples.

At a lifting mean of 25, the Barbell's second move has power 18 but starts from `floor(18 × 175 / 100) = 31` damage before other factors; a critical can raise it further. Keep power labels distinct from the game's calculated Max Hit display.

These are arithmetic checks, not evidence that reaching 99 takes a particular number of workouts. EP1/EP10 require calibration alongside the starting XP rate and automatic level multiplier. The high-grade equipment must be tested on identical recorded inputs, including strong combinations and long dry loot runs, before choosing released values.

## What changed from the earlier concepts

The stable asset IDs and all image bytes are unchanged. Five draft display names are tightened: Strongman's Harness → Ironbound Harness; Quilted Knee-Wraps → Ironbound Knee-Wraps; Abbey Robe Skirt → Abbey Skirt; Fellrunner's Studs → Fellrunner's Boots; Leather Palm-Guards → Leather Grips. Existing names such as Book of the Dead and Rope Sandals are retained.

The 48-item draft supersedes the earlier **proposed** numbers only for these items if Ollie accepts it. Ironbound and Blackiron get coherent all-lifting XP roles; the newer outfits have complete stat budgets. Fellrunner's Breeches now ask for Flexibility 15, and the outfit's gloves add a second physical requirement skill. All existing weapon move values in this selection are retained.

Book of the Dead keeps Chi and Prayer XP in this first cut; undead damage and aura sight stay out of this draft. The goggles keep swim XP, with poison immunity and creature-specific accuracy deferred. Loaded-barbell attachments, drop rates and sell prices remain separate design work. This keeps the first implementation's effects measurable without discarding those later ideas.

## Integration boundaries

All 48 items are still absent from the runtime catalogue. Five ordinary weapons have move data that fits the current shape; that does not supply ownership, drops, exports or registration. The XP and special effects here require the work below, so copying rows into SQLite alone would not activate them.

1. Review these names and numerical assumptions, then run progression/combat calibration. Keep AD-032 artwork approval separate from balance approval.
2. Agree the shared SQLite catalogue and asset-store contract. Join these proposal IDs to the approved image IDs explicitly; preserve existing Ironbound Barbell identity, effects, ownership and old rewards.
3. Implement peak-level eligibility and required mechanics in shared rules, with server authority and versioned effects. Honour the two-handed/offhand rule in authoritative code.
4. Qualify native image exports and integrate inventory/equip/drop flows on both iPhone and Watch. Preserve source/award idempotency and the first-ingest cutoff.

The structured catalogue lists each item's `requires_mechanics`; its `mechanics` object defines each key. There is no new requirement to use the earlier concept drop rates. In particular, this pass does not settle whether fights may drop XP gear; the accepted equipment amendment leaves that as a separate policy decision.

## Source and verification

Runtime baseline inspected: `origin/master` at `1c72017d`, merged into this worktree before authoring. Source anchors: `game/sources/IronroadCore/Item.swift`, `ItemCatalog.swift`, `Equipment.swift`, `CombatStatistics.swift`, `DamageArithmetic.swift`, `CombatRules.swift`, `game/tests/IronroadCoreTests/ItemCatalogTests.swift`, and `docs/product/2026-09-10-equipment-led-progression-and-loot.md` (especially EP13 and uncapped stacking).

See [verification.md](verification.md) for coverage, numerical and naming checks. No live database, scoring rule, drop table, runtime item definition or approved artwork bytes were changed.
