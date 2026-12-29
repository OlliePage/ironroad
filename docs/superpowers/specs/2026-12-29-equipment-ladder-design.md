# The equipment ladder

Roadmap node `it-equipment-ladder`, branch `claude/it-equipment-ladder`. What needs
drawings is split off into `it-ladder-pictures`.

## What a player gets

**Today, from workouts:**

- **The Blued-Steel Barbell** can turn up in a workout, about 1 in 400 full-size
  sessions. It asks for Chest 25 and adds 10% to Chest and Quads XP from every
  barbell lift while it is in your hands.
- **Three capes**, one each for Chest, Endurance and Prayer. Reach level 99 and it is in
  the bag.
- 21 pieces of Prayer and Endurance gear now have a price at the shop.

**When the World and its fights open:**

- 13 weapons and pieces of armour, one cape worn for its looks, six foods and draughts,
  and nine kinds of junk, from creatures and bosses. Three of the foods and all the junk
  are also gathered along the road.
- Worn gear counts for more than defence: robes add Chi, running gear adds Stamina or a
  better chance to flee, and a cape at level 99 makes blows harder.

## What was already settled

The items, their numbers, their words and how rare each is are Ollie's list of 23
September 2026 ([items.json](../../../design/concepts/items/2026-09-23-armoury/items.json)).
The capes' numbers are the approved Armoury's. `tools/content/rows/equipment_ladder.py`
holds every row to both files and refuses to write one that differs.

Of what Ollie said on [24 September](../../product/2026-09-24-owner-answers.md), this
builds the items that need no new fight rules, the three barbells, and "level-99 capes
are awarded at 99".

## The barbells

| | Asks for | In every barbell lift | Found |
|---|---|---|---|
| Ironbound | as before | Chest +5%, in lifts that work the chest first | as before |
| Blued-Steel | Chest 25 | Chest and Quads +10% | 1 in 400 |
| Star-Iron | Quads 50 | Chest, Quads and Back +20% | when drawn, 1 in 1,000 |
| Lodestone | Back 75 | every lifting skill +35% | when drawn, 1 in 4,000 |

A barbell multiplies with the outfit. Everything together is now worth 8.91 times at the
very top, with a whole Blackiron outfit and the Lodestone.

**Example.** A bench press that pays 1,000 Chest XP pays 1,100 with the Blued-Steel in
hand and 1,350 with the Lodestone.

A workout keeps the boost it arrived with. Editing it later, or putting the barbell down,
changes nothing, and nothing already earned moves.

## The capes

- One is given when XP lands in the skill and it **stands at 99 today**. A skill that has
  faded below 99 gives none, whatever it once reached.
- Its bonus in a fight counts only while the skill still stands at 99. Below that it can
  be worn, and it is a cape and no more.
- A lost fight can take it like anything else. It is the dearest thing carried, so it is
  the first thing kept, and the first to go from a pile that is not fetched. Another is
  given only once the old one has left both the bag and the pile.

## What creatures leave

Each find is its own roll, once for each creature a walk meets, as outfit pieces are
(`fi-progression-loot-sources`). There is no pity and no certain find.

| | Common | Uncommon | Rare | Epic |
|---|---|---|---|---|
| Weapons, armour and the Belted Plaid | 1 in 60 | 1 in 200 | 1 in 800 | 1 in 3,000 |
| Food and draughts | 1 in 8 | 1 in 25 | 1 in 80 | |

- One win in four leaves a piece of junk.
- Weapons and armour fall in the country that suits their level: below 20 in the first
  tier, below 45 in the second, and the rest in the third.
- The Drowned Warden carries the Tidewrack Greatsword 1 time in 8. The Quarry King
  carries the Wheelwright's Axle 1 time in 25, and nothing else ever leaves one.

**They are rolled by the server, never written into a creature's own table.** A phone
works that table out itself from the copy it was built with, so a changed table would
make the server refuse the fight.

## What wears out

By the rule in [points and wear](../../product/2026-12-28-points-and-wear.md), a barbell
wears in the workouts it raises and lasts 20. The other weapons and armour, capes
included, wear in fights and last 40. At 0 a piece breaks, comes off, and gives nothing
until Kinetics repair it.

## Choices made here

| Question | Call | Why |
|---|---|---|
| A cape for a faded skill? | No | It is a prize for standing at 99, not for having once been there |
| A lost fight | Takes barbells, Prayer and Endurance gear and capes like everything else | Ollie, 29 December 2026: a lost fight is lost |
| Which lifts count as barbell lifts? | Every one with "barbell" in its name | It is the only mark Hevy's list has |
| Prices ([question 30](../../product/2026-12-22-questions-for-ollie.md)) | 2 Kinetics below level 20, 4 below 45, 8 below 70. Junk and food a quarter, a half or one, by rarity | The three tiers already on record |
| No price yet | Anything from level 70 up, the capes, and the epic and legendary looks | Blackiron has none either. 16 is the next step by doubling |
| Boots that help you flee | Raise the chance, and never open Flee below Endurance 50 | The level is asked of the legs |
| Undrawn pieces | Never found in a workout. They wait in `it-ladder-pictures` | A rare find with an empty box for a picture is a poor prize |
| Pieces that nobody can find yet | Hidden from the item log until found | A log full of what cannot be had says nothing |

Left out: chalk, the red mist, and creatures leaving gear that raises XP beyond the
outfits they already do.

## Where it is

| | |
|---|---|
| Rows | `tools/content/rows/equipment_ladder.py`. After another branch's content file is kept, take its `BuiltInContent.swift` too and run this again |
| Finds | `WildFinds.swift`, rolled in `SQLiteFightStore.roadFinds`; `GatherTables.swift` |
| Barbells | `Barbells.swift`, and `EquipmentExerciseTags.swift` for which lifts count |
| Capes | `SkillCapes.swift`, given in `SQLiteSkillCapes.swift` from every write of XP |
| Worn bonuses | `WornFightBonuses.swift`. They go into the numbers a fight opens with, so no new fight rules |
