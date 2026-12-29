# Item concepts and the drop table

**Date:** 2026-09-23. **Status:** proposal from a design session with Ollie. Nothing here is
approved, balanced or built. **Roadmap:** `it-item-concepts`, which feeds `it-equipment-ladder`.
**Catalogue page, with concept art:** [`design/concepts/items/2026-09-23-armoury/armoury.html`](../../design/concepts/items/2026-09-23-armoury/armoury.html).
**Data behind it:** `catalogue.py` in the same folder is the single source; it writes
`items.json`, and `odds.py` adds the odds in `odds.json`.

## What Ollie asked for

Ollie asked for a design session on the items that drop from monsters or from a finished
workout. The documents describe drop rules and odds at length, but the game has one drawn item,
the Ironbound Barbell. He wanted items, potions, food, extra weapons and extra equipment mocked
up with stats, with some tenuous relation to real training. It should not be a gimmick: the
Barbell, half barbell and half leather-gripped mace, is the register, and not everything should
be like it. Rarer items should be less common and more fashionable, drawing on World of
Warcraft, RuneScape and Slay the Spire, with nods such as monk's robes and prayer beads for the
Prayer skill. Level and rarity are separate: rare does not have to mean high level. It should end
in a drop table giving each item, its stats and any level requirement.

During the session he added four ideas, all folded in below: items you combine, in the way
RuneScape's fletching puts feathers on shafts and tips on headless arrows (a protein shake you
add creatine to, a pre-workout that works like rage, chalk for grip); holy books for Prayer,
including a Book of the Dead after the Tibetan text; an aura that higher Prayer lets you read on
a monster; and diving goggles that pun on night vision. He also briefly proposed a barefoot
Prayer bonus, then withdrew it in favour of keeping the Rope Sandals, as more intuitive.

## What exists today

The Ironbound Barbell is the only item with art. It is a two-handed crush weapon (Press 9, Slam
11) and gives +5% Chest XP from barbell exercises; a full-size workout has up to a one-in-four
chance of dropping it. Besides coins, another 43 items are defined as data with no art: twelve
weapons in three tiers, nine pieces of leather, chain and plate armour, three foods, three fight
potions, a cape, six random-event cosmetics and the session table's two XP potions, four lamps
and three cosmetic fragments (shown as one row in the table). The game keeps two item lists, one for XP gear (`EquipmentCatalog`) and one
for everything a fight uses (`ItemCatalog`); merging them is already planned under
`it-progression-contracts`.

## The three rules the catalogue keeps

**The nod lives in the object, never the exercise.** `FightSurfaceStyle` scans every item name
and attack name in `ItemCatalog` and fails the build on any skill name, muscle word or workout
word, and `DisplayCopyPolicy` bans exercise names, loads and schedules across the app. "Prayer
Beads" would fail on "prayer", so the beads are named Breath-Counting Beads, for what you do with
them. The nods come through gym objects and strength traditions instead: kettlebells, weight
plates, chalk, knurling, lifting belts, heeled lifting shoes, smelling salts, whey and creatine,
the Highland games' caber and hammer, the Thomas Inch dumbbell and Apollon's Wheels. Every new
name, attack name, effect line and flavour line was checked against the lists read straight from
the Swift source: 312 strings, all clean after five fixes ("split", "workout", "a week", "sets"
and "clean" each slipped into a line, and the game bans all five as training words). Across
all 141 items, 41 carry an obvious nod (29%), 44 a subtle one (31%) and 56 belong purely to the world (40%).

**Rarity and level are separate axes.** Better usually means rarer, but the catalogue puts items
in every corner: the Heather Kilt is epic at Flexibility 10 because it is a fashion piece; the
Basalt Tower Shield is common at Endurance 60 because it is only a very heavy slab; the Blackiron
set is uncommon at levels 75 to 85 so end-game progress never waits on luck alone; the Tin Whistle
is rare with no requirement at all.

**Fights never pay XP gear.** *(Reversed by Ollie on 24 Sep 2026 and settled on 28 Dec: fights may
leave lifting outfit pieces, and nothing else that raises XP. See "Decisions for Ollie", item 11,
below. What follows is the rule as it stood.)* The fight design forbids a monster from dropping anything that
changes real-life XP. Every item with a real-life XP boost therefore comes only from workouts,
and so does every ingredient of a mix that touches XP: a monster can drop the empty shaker flask
but never the creatine. This session also proposes that gear boosting a Health-recorded skill
rolls only on a day that earned that skill's XP: meditating is how you find the monk's robes, and
swimming is how you find the goggles.

## Rarity bands, grades and odds

Six bands, with World of Warcraft's colour convention moved onto the game's palette:

| Band | Meaning | Gear per full-size workout | Gear per fight kill |
|---|---|---|---|
| Junk | Broken or grubby; sells for a coin | never | 1 in 4 |
| Common | Plain and serviceable at every grade | 1 in 150 | 1 in 60 |
| Uncommon | A better material or one useful extra | 1 in 400 | 1 in 200 |
| Rare | Distinctive; a clear step up for its grade | 1 in 1,000 | 1 in 800 |
| Epic | Rich materials; fashion pieces live here | 1 in 4,000 | 1 in 3,000 |
| Legendary | The best of its kind; some players never see one | 1 in 15,000 | bosses only |

Odds are per item and independent, with no pity, as the accepted equipment design (EP2) and the
repeat-drops spec (R3) require. A full-size workout is one that reaches the cap today's tables
use, 1,250 base XP; a smaller workout scales each chance down in proportion, as the live tables
already do. Consumables and ingredients roll more often: common 1 in 15 per full-size workout,
uncommon 1 in 40, rare 1 in 150. Boss uniques have their own odds per kill, between 1 in 6 and 1
in 25.

Grades follow the four settled on 15 September (decision 40): early for requirements 1 to 19,
mid 20 to 44, late 45 to 69 and end 70 to 99. Weapon power and armour defence extend the ladder
the existing items use into a fourth tier (weapon attacks of roughly 29 to 38 at the end grade,
body armour defence 32).

XP boosts are proposals whose ratios matter more than their size, since calibration sets the
scale: the barbell line gives +5%, +10%, +20% and +35% across the four grades, armour and
jewellery +1% to +15%, a full outfit a further +3%, all multiplying with no cap as grill
decision 2 requires.

## Additions from the session

**Mixing.** Use one bag item on another to make a third, from a list of recipes kept as data.
The adopted recipes use Whey Shake, Lump of Whey and Creatine Salts. Stirring Creatine Salts into
a Whey Shake makes a Creatine Shake. Mixing pays no XP; the separate drinking rule proposes
+10% to the next lifting award. No shake or other item pauses decay (owner ruling, 5 October 2026). Pitch-Black Brew (strong black coffee) with Tingleroot,
whose prickle nods to the pre-workout tingle, makes Red Mist Draught: +40% maximum hit for 20%
less hit chance over three turns, free on the first turn so it works as the drink before the
fight. The same brew with a Fell Wolf's Heart makes Wolfblood Brew, which costs 12 hit points
for +50% maximum hit, the trade RuneScape's Zamorak brew makes.

**Chalk and grip.** A Chalk Block played as a card makes you Chalked for three turns, plus one
per 25 Forearms levels, since grip strength is Forearms. While Chalked, heavy weapons (every
barbell, the caber, the axle and Inchworth's Dumbbell) hit 25% harder and any other weapon gains
10% hit chance. Chalk with Pine Resin makes Tacky Chalk, the strongman's tacky, which lasts the
whole fight. The Chalk Pouch makes the first Chalk Up of each fight free, and the Quarry King's
Chalk starts every fight Chalked. Ollie suggested grip might help equip heavier gear; this
version makes heavy gear hit harder instead, because the fight design lets only real-life level
decide what can be worn.

**Loading.** Any barbell takes one extra Iron Plate: +2 power on both attacks and a little
stagger, for a requirement five to ten levels higher. The plate comes off again at will.

**The prayer build.** Holy books take the shield hand, as in RuneScape, so a prayer build gives
up two-handed weapons: a Book of Hours early, a Memento Mori Ring in the middle (the Stoics kept
death in view, and Tudor mourning rings carried a skull for the same reason), and the Book of the
Dead at the end grade, which also does 15% more damage to the dead, like RuneScape's salve
amulet.

**Aura sight.** A perk of Prayer level that skips steps in the compendium's reveal ladder: at
Prayer 40 a monster's weakness shows before the first fight, at 60 its strengths and resistances,
at 80 what its warning moves mean before kills have earned it. It never shows predicted damage,
which intent-only combat forbids. The Book of the Dead counts as 20 more Prayer levels for aura
sight.

**Diving goggles.** There is no Swimming skill, since swims earn Endurance XP through Apple
Health. Pearl-Diver's Goggles (uncommon, Endurance 10) and Night-Diver's Goggles (rare,
Endurance 40, the night-vision pun) boost Endurance XP from swims, roll only on days with a swim,
and see through murk: a better hit chance against drowned and bog creatures, and for the rare
pair immunity to poison, once the Moss Witch's Blight can poison.

## Look and tone

Ollie's verdict on the first icons was that they were too shiny, too childish and not in the
app's style. He asked for a souls-like game crossed with old-school RuneScape, with muted colour
rather than monochrome, for players who are adults in their twenties to forties. The catalogue
page now shows every icon through one treatment (`pixel.js`): drawn small enough to count the
pixels (56 on a side), colour muted and earthed, highlights crushed, light falling away to the
lower right, and the near-black outline and drop shadow of the game's own equipment glyphs. Glows
are stripped at build time. Three drawings were redrawn because their shapes were cartoonish on
their own (a sparkling root, a valentine heart, a cartoon skull). Every flavour line was
rewritten in the terse, grave register of a souls-game item description: "Down in one. Do not
think about it." became "Cracked into a mug and taken in one swallow. Not pleasant, but it does
the work."

## Pacing

Counting only the equipment any workout can roll, a full-size workout finds a piece about one
time in five (one in 4.9). Ollie's 22 September aim is about one equipment drop a fortnight,
averaged. As a worked example only, four full-size workouts a week gives about 1.6 a fortnight;
calibration converts using his real logged cadence and workout sizes. Over a thousand full-size
workouts the odds give about nine rares, one or two epics and an 18% chance of any legendary. The
skill-gated gear rolls on top of this. The Barbell's live one-in-four odds are excluded, since
they predate the ladder and `it-repeat-drops` is revisiting them.

## What the game would need

38 of the 99 new items fit the rules the game's items already follow: a weapon with two
attacks, armour with a defence number, food that heals, a potion from the existing three buffs.
The other 61 each need at least one new rule, listed on the catalogue page with the items that
use it. In short: XP boosts that apply to Apple Health XP (meditation, runs, swims, mobility) and
to a whole skill rather than one tagged exercise type; a dumbbell exercise tag, a wider barbell
tag and a swim tag; worn fight effects (Chi, flee chance, hit and critical chance, hit points,
maximum hit, first-turn Stamina, a once-a-fight second wind, fire resistance, bonuses against a
monster family, the Chalked state); new consumable effects (Stamina restore, effects over several
turns, one-turn buffs, draughts with a cost); poison as a status; an all-lifting-skills decay
pause and a next-XP boost; mixing and loading; aura sight; mastery capes at 99; set bonuses;
skill-gated drop rows; and boss drop tables. Every item also needs its painted production art
and a row in a drop table.

## Decisions for Ollie

1. **Which items go in first.** The ladder planned on 6 September wants 60 to 70 items. A first
   cut could be the 38 that need no new code, plus the Barbell's line.
2. **Chalk and heavy weapons.** Keep grip as extra power once equipped, or let chalk lower a
   requirement for one fight?
3. **Mixing as a system.** Build a small recipe list before the ladder, or after?
4. **Aura sight.** It changes what Prayer does in fights, so it belongs with the fight design as
   much as with items.
5. **Boost gear naming the skill it boosts.** Armour must currently ask for Endurance or
   Flexibility. The Abbey outfit and the holy books ask for Prayer. Keep the exception?
6. **Gear that rolls only on its own kind of day.** New: today every roll reads the whole
   workout, whatever it trained.
7. **The first wearable.** Decision 40 wants one within a few workouts; the fortnight aim and
   these odds may make a newcomer's smaller first workouts wait longer. Keep the Barbell as a
   generous starter drop, or accept the wait?
8. **How cruel legendary should be.** About an 18% chance of any legendary over a thousand
   full-size workouts.

### Ollie's answers, 24 September 2026

Full context and quotes: [`docs/product/2026-09-24-owner-answers.md`](2026-09-24-owner-answers.md).
Actually adding any of this to the game is separate, later work (`it-item-concepts`,
`it-equipment-ladder`); this only records the calls.

1. **Which items go in first — answered.** The 38 no-new-rules items plus the Blued-Steel,
   Star-Iron and Lodestone Barbells.
2. **Chalk and heavy weapons — answered.** Chalk makes heavy weapons hit harder once equipped, as
   proposed; no level-requirement bypass.
3. **Mixing as a system — answered.** Built before the equipment ladder.
4. **Aura sight — answered.** Yes: a high enough Prayer level reveals a monster's info before the
   first fight against it. Ollie answered "yes" without choosing between the two scheduling channels
   the working session's `decisions.json` offered — designed as part of the fight work, or built
   alongside the items — so that choice (item 4 above: "it belongs with the fight design as much as
   with items") is left open. *Built:* `fi-aura-sight`,
   as part of the fight work (`AuraSight` in `IronroadCore`). At 60 only the resistances are new,
   because a creature's lean is already on every card (decided by Claude, Ollie may overrule). The
   Book of the Dead's twenty extra levels wait for the item.
5. **Boost gear naming the skill it boosts — answered.** Yes, the Prayer exception is allowed for
   the Abbey/Still-Hour outfits and the holy books.
6. **Gear that rolls only on its own kind of day — answered.** Yes, Health-recorded-skill gear
   drops only from that skill's own kind of workout.
7. **The first wearable — answered.** Accept the wait; no generous early Barbell odds for
   newcomers.
8. **How cruel legendary should be — answered.** Keep the roughly 18% chance over 1,000 full-size
   workouts.
9. **The Armoury stats draft — still open.** Ollie's reply was "pass": not approved, not
   rejected, still undecided. Ask again before building on the draft's numbers; "pass" is not an
   approval of them as starting numbers for testing, only an unanswered question.
10. **Level-99 mastery capes — answered.** Awarded automatically on reaching level 99 in that
    skill, not a random drop.
11. **Monsters, bosses and XP gear — answered, and it reverses a standing rule.** Monsters and
    bosses may now drop XP-boosting gear as well as from workouts. This reverses both this
    document's own "Fights never pay XP gear" rule (above, under "The three rules the catalogue
    keeps") and the 4 September fight design's rule that every real-life XP boost comes from
    workouts alone. Whoever builds this needs an amendment pass against
    `docs/product/2026-09-03-fights-monsters-and-loot.md` before any fight or boss table adds an
    XP-boosting drop — including how it interacts with answer 6 above (Health-recorded-skill gear
    drops only from that skill's own kind of workout). The amendment pass must settle, for example,
    whether a monster can ever drop monk's robes, or whether Health-skill gear stays workout-only
    even after this reversal for everything else. **Settled 28 Dec 2026** by the amendment pass
    (`docs/superpowers/specs/2026-12-28-fight-gear-design.md`): the lifting outfits come from both;
    monk's robes and the rest of the Health-skill gear stay workout-only, because answer 6 says
    where they are found and answer 11 did not take it back. The "Gear per fight kill" column above
    is about fighting gear and does not set these odds; `FightGearOdds` does.

## How this was checked

`vocab_check.py` reads the banned lists from `DisplayCopyPolicy.swift`, `FightSurfaceStyle.swift`
and `Skill.swift`, replicates `CopyTokeniser`, and judges names and attack names under the fight
rule and flavour and effect lines under the app-wide rule. The concept icons are hand-authored
SVG on one shared material kit (`kit.svg`), shown through the `pixel.js` treatment, rendered on
the bag's stone tile in headless Chrome and reviewed; icons that did not read as their object,
or read as cartoonish, were redrawn.
`python3 tools/art/validate_art.py` passes. The icons are concept targets for the painted
production art, not production assets, and no `approved-visuals.json` anchor changes.

## The drop table

Every item, new first, then those the game already defines. Workout odds are per full-size
workout; "(Prayer workouts only)" and the like mark the skill-gated rows.

| Item | Type | Rarity | Needs | In a fight | Real life | Workouts (full-size) | Fights, bosses, gathering | Sells for |
|---|---|---|---|---|---|---|---|---|
| Gilded Laurel | Cosmetic (head) | Legendary | — | — | — | 1 in 15,000 | — | 1500 |
| Wheelwright's Axle | Weapon, two-handed | Legendary | Quads 75 | Crush: Roll Out 32, Axlebreak 38 (35% stagger) | — | 1 in 15,000 | 1 in 25 from The Quarry King | 2600 |
| Inchworth's Dumbbell | Weapon | Legendary | Forearms 80 | Crush: Crushing Grip 33, Unyielding 38 (35% stagger) | +40% XP in every skill from dumbbell exercises | 1 in 15,000 | — | 2400 |
| Cape of the Iron Bar | Mastery cape (cape) | Legendary | Chest 99 | — | Halves decay in Chest while worn | — | earned at level 99 | — |
| Cape of the Long Road | Mastery cape (cape) | Legendary | Endurance 99 | — | Halves decay in Endurance while worn | — | earned at level 99 | — |
| Cape of the Still Hour | Mastery cape (cape) | Legendary | Prayer 99 | — | Halves decay in Prayer while worn | — | earned at level 99 | — |
| Belted Plaid | Cosmetic (cape) | Epic | — | — | — | 1 in 4,000 | 1 in 3,000 kills | 300 |
| Heather Kilt | Armour (legs) | Epic | Flexibility 10 | Defence 5 | — | 1 in 4,000 | 1 in 3,000 kills | 400 |
| Forge-Born Cape | Trinket (cape) | Epic | Endurance 50 | Defence 5; Take 20% less fire damage | — | — | 1 in 8 from The Anvil | 700 |
| Ring of the Second Wind | Trinket (ring) | Epic | Endurance 50 | Once a fight, when Stamina runs out, regain 3 | — | 1 in 4,000 | 1 in 3,000 kills | 600 |
| Coal Kettle | Weapon | Epic | Hamstrings 60 | Fire: Scatter Coals 25, Stoke 29 | +22% Glutes, Hamstrings and Core XP | 1 in 4,000 | — | 650 |
| Drowned Abbot's Rosary | Trinket (neck) | Epic | Prayer 60 | +6 Chi | +15% Prayer XP | 1 in 4,000 (Prayer workouts only) | — | 700 |
| Book of the Dead | Armour (shield) | Epic | Prayer 70 | Defence 3; +6 Chi; 15% more damage against the dead; aura sight as if Prayer were 20 levels higher | +15% Prayer XP | 1 in 4,000 (Prayer workouts only) | — | 900 |
| Fellrunner's Spear | Weapon | Epic | Calves 70 | Pierce: Long Stride 29, Downhill Charge 34 | — | 1 in 4,000 | 1 in 3,000 kills | 800 |
| Medal of the Long Road | Trinket (neck) | Epic | Endurance 70 | +10 hit points | +12% Endurance XP | 1 in 4,000 (Endurance workouts only) | — | 750 |
| Tidewrack Greatsword | Weapon, two-handed | Epic | Back 70 | Slash: Undertow 30, Breaker 35 (25% stagger) | — | — | 1 in 3,000 kills; 1 in 8 from The Drowned Warden | 850 |
| Lodestone Barbell | Weapon, two-handed | Epic | Back 75 | Crush: Press 31, Groundshaker 36 (30% stagger) | +35% XP in every skill from barbell exercises | 1 in 4,000 | — | 900 |
| Fell Haggis | Food | Rare | — | Heals 75 | — | 1 in 150 | 1 in 80 kills | 20 |
| Oxblood Draught | Potion | Rare | — | +30% max hit for 3 turns | — | 1 in 150 | 1 in 80 kills | 25 |
| Tin Whistle | Trinket (neck) | Rare | — | +1 Stamina on your first turn | — | 1 in 1,000 | 1 in 800 kills | 90 |
| Wolfblood Brew | Potion | Rare | — | Costs 12 hit points to drink; +50% max hit and 15% less defence for 3 turns | — | — | mix Pitch-Black Brew with Fell Wolf's Heart | 30 |
| Braemar Hammer | Weapon | Rare | Triceps 30 | Crush: Spin 15, Release 19 (20% stagger) | — | 1 in 1,000 | 1 in 800 kills | 180 |
| Knurled Gauntlets | Armour (hands) | Rare | Endurance 30 | Defence 4; +5% hit chance | +8% Forearms XP | 1 in 1,000 | — | 220 |
| Memento Mori Ring | Trinket (ring) | Rare | Prayer 30 | +3 Chi | +5% Prayer XP | 1 in 1,000 (Prayer workouts only) | — | 240 |
| Kettlebell Morningstar | Weapon | Rare | Glutes 35 | Crush: Arc 17, Bell Toll 21 (25% stagger) | +12% Glutes and Hamstrings XP | 1 in 1,000 | — | 280 |
| Globe Dumbbell | Weapon | Rare | Shoulders 40 | Crush: Knock 17, Counterweight 20 (20% stagger) | +12% Shoulders, Biceps and Triceps XP from dumbbell exercises | 1 in 1,000 | — | 300 |
| Hex-Bar Halberd | Weapon, two-handed | Rare | Hamstrings 40 | Slash: Hook 18, Sweep 22 (20% stagger) | — | 1 in 1,000 | 1 in 800 kills | 260 |
| Night-Diver's Goggles | Armour (head) | Rare | Endurance 40 | Defence 3; Immune to poison; +10% hit chance against drowned and bog creatures | +10% Endurance XP from swims | 1 in 1,000 (Swim workouts only) | — | 260 |
| Quarry King's Chalk | Trinket (ammunition) | Rare | Forearms 40 | Start every fight Chalked; +5% critical chance | — | — | 1 in 6 from The Quarry King | 260 |
| Wooden-Heeled Boots | Armour (feet) | Rare | Flexibility 40 | Defence 4 | +8% Quads XP from barbell exercises | 1 in 1,000 | — | 240 |
| Torc of the Fell | Trinket (neck) | Rare | Endurance 45 | +12 hit points | — | 1 in 1,000 | 1 in 800 kills | 280 |
| Star-Iron Barbell | Weapon, two-handed | Rare | Quads 50 | Crush: Press 23, Slam 27 (25% stagger) | +20% Chest, Quads and Back XP from barbell exercises | 1 in 1,000 | — | 320 |
| Beetroot Tonic | Potion | Uncommon | — | +1 Stamina at the start of each turn, for 3 turns | — | 1 in 40 | 1 in 10 gathers | 10 |
| Creatine Salts | Ingredient | Uncommon | — | — | — | 1 in 40 | — | 5 |
| Creatine Shake | XP item | Uncommon | — | — | Pauses decay in every lifting skill for two days, and +10% on the next lifting XP you earn | — | mix Whey Shake with Creatine Salts | — |
| Curds and Whey | Food | Uncommon | — | Heals 25 and restores 1 Stamina | — | 1 in 40 | 1 in 25 kills; 1 in 10 gathers | 6 |
| Fell Wolf's Heart | Ingredient | Uncommon | — | — | — | — | 1 in 25 kills | 6 |
| Red Mist Draught | Potion | Uncommon | — | +40% max hit and 20% less hit chance for 3 turns; free on your first turn | — | — | mix Pitch-Black Brew with Tingleroot | 12 |
| Roast Hen and Barley | Food | Uncommon | — | Heals 40 | — | 1 in 40 | 1 in 25 kills | 9 |
| Smelling Salts | Potion | Uncommon | — | +30% max hit for one turn | — | 1 in 40 | 1 in 25 kills | 10 |
| Tacky Chalk | Fight consumable | Uncommon | — | Chalked for the rest of the fight | — | — | mix Chalk Block with Pine Resin | 5 |
| Wild Honeycomb | Food | Uncommon | — | Heals 12 and restores 2 Stamina | — | 1 in 40 | 1 in 10 gathers | 6 |
| Abbey Cowl | Armour (head) | Uncommon | Prayer 5 | Defence 1; +2 Chi | +2% Prayer XP | 1 in 400 (Prayer workouts only) | — | 20 |
| Book of Hours | Armour (shield) | Uncommon | Prayer 5 | Defence 1; +2 Chi | +2% Prayer XP | 1 in 400 (Prayer workouts only) | — | 25 |
| Abbey Robe | Armour (body) | Uncommon | Prayer 10 | Defence 2; +3 Chi | +3% Prayer XP | 1 in 400 (Prayer workouts only) | — | 30 |
| Abbey Robe Skirt | Armour (legs) | Uncommon | Prayer 10 | Defence 1; +2 Chi | +2% Prayer XP | 1 in 400 (Prayer workouts only) | — | 25 |
| Pearl-Diver's Goggles | Armour (head) | Uncommon | Endurance 10 | Defence 1; +5% hit chance against drowned and bog creatures | +4% Endurance XP from swims | 1 in 400 (Swim workouts only) | — | 30 |
| Fellrunner's Cap | Armour (head) | Uncommon | Endurance 15 | Defence 2; +3% chance to flee | +2% Endurance XP | 1 in 400 (Endurance workouts only) | — | 20 |
| Plate Flail | Weapon | Uncommon | Forearms 15 | Crush: Whirl 11, Flail 13 (20% stagger) | — | 1 in 400 | 1 in 200 kills | 45 |
| Willow-Weave Trousers | Armour (legs) | Uncommon | Flexibility 15 | Defence 2 | +2% Flexibility XP | 1 in 400 (Flexibility workouts only) | — | 20 |
| Willow-Weave Wrap | Armour (body) | Uncommon | Flexibility 15 | Defence 3 | +3% Flexibility XP | 1 in 400 (Flexibility workouts only) | — | 25 |
| Breath-Counting Beads | Trinket (neck) | Uncommon | Prayer 20 | +3 Chi | +6% Prayer XP | 1 in 400 (Prayer workouts only) | — | 40 |
| Fellrunner's Breeches | Armour (legs) | Uncommon | Endurance 20 | Defence 3; +3% chance to flee | +2% Endurance XP | 1 in 400 (Endurance workouts only) | — | 25 |
| Fellrunner's Vest | Armour (body) | Uncommon | Endurance 20 | Defence 4; +5% chance to flee | +3% Endurance and Conditioning XP | 1 in 400 (Endurance workouts only) | — | 30 |
| Skipping-Rope Lash | Weapon | Uncommon | Calves 20 | Slash: Lash 13, Crack 16 | — | 1 in 400 | 1 in 200 kills | 40 |
| Blued-Steel Barbell | Weapon, two-handed | Uncommon | Chest 25 | Crush: Press 15, Slam 18 (15% stagger) | +10% Chest and Quads XP from barbell exercises | 1 in 400 | — | 120 |
| Fellrunner's Studs | Armour (feet) | Uncommon | Endurance 25 | Defence 2; +5% chance to flee | +3% Endurance XP | 1 in 400 (Endurance workouts only) | — | 30 |
| Quilted Knee-Wraps | Armour (legs) | Uncommon | Flexibility 25 | Defence 7 | +5% Quads XP | 1 in 400 | — | 90 |
| Iron Plate Targe | Armour (shield) | Uncommon | Endurance 30 | Defence 10 | — | 1 in 400 | 1 in 200 kills | 70 |
| Strongman's Harness | Armour (body) | Uncommon | Endurance 35 | Defence 12 | +5% Back XP | 1 in 400 | — | 160 |
| Larch Caber | Weapon, two-handed | Uncommon | Back 45 | Crush: Topple 21, Toss 25 (25% stagger) | — | 1 in 400 | 1 in 200 kills | 110 |
| Blackiron Helm | Armour (head) | Uncommon | Flexibility 75 | Defence 16 | — | 1 in 400 | 1 in 200 kills | 500 |
| Blackiron Cuirass | Armour (body) | Uncommon | Endurance 80 | Defence 32 | — | 1 in 400 | 1 in 200 kills | 800 |
| Blackiron Greaves | Armour (legs) | Uncommon | Flexibility 85 | Defence 24 | — | 1 in 400 | 1 in 200 kills | 650 |
| Bowl of Porridge | Food | Common | — | Heals 18 | — | 1 in 15 | 1 in 8 kills; 1 in 3 gathers | 3 |
| Chalk Block | Fight consumable | Common | — | Chalk Up: Chalked for 3 turns, and 1 more for every 25 Forearms levels | — | 1 in 15 | 1 in 8 kills; 1 in 3 gathers | 1 |
| Collar Ring | Trinket (ring) | Common | — | +1 max hit | — | 1 in 150 | 1 in 60 kills | 5 |
| Iron Plate | Ingredient | Common | — | — | — | 1 in 15 | 1 in 8 kills | 4 |
| Jug of Whey | Ingredient | Common | — | — | — | 1 in 15 | — | 2 |
| Kipper | Food | Common | — | Heals 22 | — | — | 1 in 8 kills; 1 in 3 gathers | 4 |
| Mug of Raw Eggs | Food | Common | — | Heals 8 | — | 1 in 15 | 1 in 8 kills; 1 in 3 gathers | 1 |
| Pine Resin | Ingredient | Common | — | — | — | — | 1 in 8 kills; 1 in 3 gathers | 2 |
| Pitch-Black Brew | Potion | Common | — | Restores 2 Stamina | — | 1 in 15 | 1 in 8 kills; 1 in 3 gathers | 5 |
| Tingleroot | Ingredient | Common | — | — | — | 1 in 15 | 1 in 8 kills; 1 in 3 gathers | 2 |
| Whey Shake | XP item | Common | — | — | Pauses decay in every lifting skill for two days | — | mix Empty Shaker Flask with Jug of Whey | — |
| Wintergreen Liniment | Potion | Common | — | Heals 5 at the start of each turn, for 4 turns | — | 1 in 15 | 1 in 8 kills; 1 in 3 gathers | 6 |
| Hex Iron | Weapon | Common | Biceps 1 | Crush: Knock 8, Hammer 10 | +5% Biceps XP from dumbbell exercises | 1 in 150 | — | 15 |
| Linen Vest | Armour (body) | Common | Endurance 1 | Defence 3 | — | 1 in 150 | 1 in 60 kills | 4 |
| Linen Wrist-Wraps | Armour (hands) | Common | Flexibility 1 | Defence 1 | — | 1 in 150 | 1 in 60 kills | 3 |
| Rope Sandals | Armour (feet) | Common | Prayer 1 | — | +1% Prayer XP | 1 in 150 (Prayer workouts only) | — | 5 |
| Sandbag Cosh | Weapon | Common | Core 1 | Crush: Thump 8, Wallop 10 | — | 1 in 150 | 1 in 60 kills | 8 |
| Barefoot Bindings | Armour (feet) | Common | Flexibility 5 | — | +1% Flexibility XP | 1 in 150 (Flexibility workouts only) | — | 5 |
| Chalk Pouch | Trinket (ammunition) | Common | Forearms 5 | Your first Chalk Up each fight is free and uses no chalk | — | 1 in 150 | 1 in 60 kills | 6 |
| Hobnailed Boots | Armour (feet) | Common | Endurance 5 | Defence 2 | — | 1 in 150 | 1 in 60 kills | 6 |
| Stack-Pin Dirk | Weapon | Common | Forearms 5 | Pierce: Stab 8, Pin 10 | — | 1 in 150 | 1 in 60 kills | 10 |
| Bumper-Plate Buckler | Armour (shield) | Common | Endurance 10 | Defence 5 | — | 1 in 150 | 1 in 60 kills | 14 |
| Cast-Iron Kettlebell | Weapon | Common | Glutes 10 | Crush: Arc 10, Heave 12 | +5% Glutes XP | 1 in 150 | — | 20 |
| Chalked Hatchet | Weapon | Common | Shoulders 10 | Slash: Chop 10, Hack 12 | — | 1 in 150 | 1 in 60 kills | 12 |
| Loaded Ironbound Barbell | Weapon, two-handed | Common | Chest 10 | Crush: Press 11, Slam 13 (10% stagger) | +5% Chest XP from barbell exercises | — | mix Ironbound Barbell with Iron Plate | 44 |
| Basalt Tower Shield | Armour (shield) | Common | Endurance 60 | Defence 18 | — | 1 in 150 | 1 in 60 kills | 150 |
| Bent Collar Clip | Junk | Junk | — | — | — | — | 1 in 4 kills; 1 in 6 gathers | 1 |
| Bog-Iron Lump | Junk | Junk | — | — | — | — | 1 in 4 kills; 1 in 6 gathers | 2 |
| Cracked Iron Plate | Junk | Junk | — | — | — | — | 1 in 4 kills; 1 in 6 gathers | 3 |
| Drowned Hymnal | Junk | Junk | — | — | — | — | 1 in 4 kills; 1 in 6 gathers | 4 |
| Empty Shaker Flask | Junk | Junk | — | — | — | — | 1 in 4 kills; 1 in 6 gathers | 1 |
| Frayed Skipping Rope | Junk | Junk | — | — | — | — | 1 in 4 kills; 1 in 6 gathers | 1 |
| Odd Glove | Junk | Junk | — | — | — | — | 1 in 4 kills; 1 in 6 gathers | 1 |
| Sweat-Stained Towel | Junk | Junk | — | — | — | — | 1 in 4 kills; 1 in 6 gathers | 1 |
| Wolf-Chewed Boot | Junk | Junk | — | — | — | — | 1 in 4 kills; 1 in 6 gathers | 1 |
| Ash King's Brand | Weapon | Epic | Calves 60 | Fire: Immolate 24, Conflagration 28 | — | — | 1 in 8 from The Ash King | 240 |
| Hart Spear | Weapon | Rare | Glutes 50 | Pierce: Pierce 22, Impale 26 | — | — | 1 in 800 kills; 1 in 8 from The Pale Hart | 210 |
| Abbot's Blade | Weapon | Rare | Hamstrings 55 | Slash: Rend 23, Sunder 27 | — | — | 1 in 800 kills; 1 in 8 from The Drowned Abbot | 220 |
| Reeve's Hammer | Weapon | Rare | Quads 55 | Crush: Crush 24, Earthshaker 28 (25% stagger) | — | — | 1 in 800 kills; 1 in 8 from The Iron Reeve | 220 |
| Ironbelly Sash | Cosmetic (cape) | Uncommon | — | — | — | — | a random-event visitor's reward | 3 |
| Llama Wool Scarf | Cosmetic (neck) | Uncommon | — | — | — | — | a random-event visitor's reward | 3 |
| Pie | Food | Uncommon | — | Heals 60 | — | 1 in 40 | 1 in 25 kills; 1 in 10 gathers | 15 |
| Quarryman's Ring | Cosmetic (ring) | Uncommon | — | — | — | — | a random-event visitor's reward | 3 |
| Roadwarden's Boots | Cosmetic (feet) | Uncommon | — | — | — | — | a random-event visitor's reward | 3 |
| Stoker's Gauntlets | Cosmetic (hands) | Uncommon | — | — | — | — | a random-event visitor's reward | 3 |
| Willow Wreath | Cosmetic (head) | Uncommon | — | — | — | — | a random-event visitor's reward | 3 |
| Iron Maul | Weapon | Uncommon | Back 25 | Crush: Heavy Blow 16, Stagger 12 (25% stagger) | — | 1 in 400 | 1 in 200 kills | 60 |
| Quarry Blade | Weapon | Uncommon | Biceps 25 | Slash: Slash 15, Riposte 13 | — | 1 in 400 | 1 in 200 kills | 60 |
| Ember Brand | Weapon | Uncommon | Shoulders 30 | Fire: Sear 15, Blaze 18 | — | 1 in 400 | 1 in 200 kills | 65 |
| Plate Helm | Armour (head) | Uncommon | Flexibility 50 | Defence 12 | — | 1 in 400 | 1 in 200 kills | 120 |
| Plate Cuirass | Armour (body) | Uncommon | Endurance 55 | Defence 24 | — | 1 in 400 | 1 in 200 kills | 200 |
| Plate Greaves | Armour (legs) | Uncommon | Flexibility 60 | Defence 18 | — | 1 in 400 | 1 in 200 kills | 160 |
| Bonus XP Potion | XP item | Common | — | — | — | up to 1 in 10 (live today) | — | — |
| Bread | Food | Common | — | Heals 12 | — | 1 in 15 | 1 in 8 kills; 1 in 3 gathers | 2 |
| Cosmetic fragments (three sets) | XP item | Common | — | — | — | up to 1 in 2 (live today) | — | — |
| Greater Lamp | XP item | Common | — | — | — | up to 1 in 33 (live today) | — | — |
| Hawkeye Tonic | Potion | Common | — | +15% accuracy for 3 turns | — | 1 in 15 | 1 in 8 kills; 1 in 3 gathers | 8 |
| Lesser Lamp | XP item | Common | — | — | — | up to 1 in 5 (live today) | — | — |
| Preservation Potion | XP item | Common | — | — | — | up to 1 in 10 (live today) | — | — |
| Radiant Lamp | XP item | Common | — | — | — | up to 1 in 200 (live today) | — | — |
| Standard Lamp | XP item | Common | — | — | — | up to 1 in 12.5 (live today) | — | — |
| Stew | Food | Common | — | Heals 30 | — | 1 in 15 | 1 in 8 kills; 1 in 3 gathers | 6 |
| Stoneskin Draught | Potion | Common | — | +20% defence for 3 turns | — | 1 in 15 | 1 in 8 kills; 1 in 3 gathers | 8 |
| Strength Draught | Potion | Common | — | +20% max hit for 3 turns | — | 1 in 15 | 1 in 8 kills; 1 in 3 gathers | 8 |
| Tattered Cape | Cosmetic (cape) | Common | — | — | — | — | 1 in 60 kills | 3 |
| Ironbound Barbell | Weapon, two-handed | Common | Chest 1 | Crush: Press 9, Slam 11 | +5% Chest XP from barbell exercises | up to 1 in 4 (live today: 25% cap at 1,250 base XP) | — | 40 |
| Leather Hood | Armour (head) | Common | Flexibility 1 | Defence 3 | — | 1 in 150 | 1 in 60 kills | 5 |
| Leather Jerkin | Armour (body) | Common | Endurance 1 | Defence 6 | — | 1 in 150 | 1 in 60 kills | 8 |
| Moor Cudgel | Weapon | Common | Back 1 | Crush: Clout 8, Heavy Clout 10 | — | 1 in 150 | 1 in 60 kills | 12 |
| Rusted Dirk | Weapon | Common | Forearms 1 | Pierce: Stab 7, Lunge 9 | — | 1 in 150 | 1 in 60 kills | 10 |
| Leather Leggings | Armour (legs) | Common | Flexibility 5 | Defence 4 | — | 1 in 150 | 1 in 60 kills | 6 |
| Pitch Torch | Weapon | Common | Triceps 5 | Fire: Scorch 7, Flare 9 | — | 1 in 150 | 1 in 60 kills | 10 |
| Woodcutter's Axe | Weapon | Common | Shoulders 5 | Slash: Chop 9, Cleave 11 | — | 1 in 150 | 1 in 60 kills | 14 |
| Ash Spear | Weapon | Common | Chest 20 | Pierce: Thrust 14, Lunge 17 | — | 1 in 150 | 1 in 60 kills | 55 |
| Chain Coif | Armour (head) | Common | Flexibility 20 | Defence 7 | — | 1 in 150 | 1 in 60 kills | 30 |
| Chain Hauberk | Armour (body) | Common | Endurance 25 | Defence 14 | — | 1 in 150 | 1 in 60 kills | 50 |
| Chain Leggings | Armour (legs) | Common | Flexibility 30 | Defence 10 | — | 1 in 150 | 1 in 60 kills | 40 |

### Shake decay ruling, 5 October 2026

The earlier shake pause proposals are void. No item pauses or softens decay. Only the pause button in Settings pauses it and closes the curtains. The four approved recipes are implemented as mixing only; drinking and ingredient-drop activation remain separate.

**Update, 22 December 2026:** the Preservation Potion no longer drops, so its "live today" odds above are
history. Whey Shake, Lump of Whey and Creatine Salts now drop at the odds above, and a creatine shake can be
drunk, all behind the mixing switch, which goes on with the release after December's. See
[the mixing brief](../superpowers/specs/2026-10-05-it-mixing.md).
