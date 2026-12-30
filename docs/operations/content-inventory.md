# What the game names, and what it still lacks

Written by `python3 tools/content/inventory.py --write`. Do not edit it by hand: change the game, or the lists
`tools/content/inventory-gaps.json` and `tools/content/rights.json`, and write it again. `--check` refuses a table that is behind.

| | How many | Words | Numbers | Where it comes from | Picture |
|---|---|---|---|---|---|
| Items | 137 | 134 of 137 | all | 134 of 137 | 90 of 137 |
| Creatures | 18 | all | all | all | 0 of 18 |
| Places | 20 | all | all | all | 0 of 20 |
| Exercises | 438 | all | all | all | 395 of 438 |
| Skills | 15 | all | all | all | all |
| Pets | 15 | all | all | all | 0 of 15 |
| Visitors | 6 | all | all | all | all |
| Diaries | 10 | all | all | all | all |

## Missing, by card

### Every exercise has a picture, starting with Bench Press (Dumbbell) (`ch-exercise-picture-coverage`)

- **43 without a picture.** The app draws a plain weight for each. Bench Press (Cable), Bicep Curl (Machine), Chest Dip (Assisted), Chest Dip (Weighted), Chest Fly (Machine), Crunch (Weighted), Glute Bridge (Barbell), Hack Squat (Machine), Hammer Curl (Cable), High Knee Skips, Incline Bench Press (Smith Machine), Jump Shrug, Lat Pulldown (Machine), Lateral Raise (Cable), Lunge, Lying Neck Curls, Lying Neck Curls (Weighted), Lying Neck Extension, Lying Neck Extension (Weighted), Mountain Climber, Overhead Squat, Pilates, Power Clean, Power Snatch, Preacher Curl (Dumbbell), Press Under, Pull Up (Assisted), Pullover (Machine), Push Up (Weighted), Reverse Curl (Cable), Reverse Curl (Dumbbell), Reverse Lunge (Barbell), Reverse Lunge (Dumbbell), Romanian Deadlift (Smith Machine), Shoulder Press (Machine Plates), Skullcrusher (Dumbbell), Split Jerk, Squat (Machine), Thruster (Barbell), Triceps Extension (Cable), Walking Lunge, Warm Up, Yoga.

### The pet on the road (`ch-pet-rig`)

- **15 without a picture.** Until a pet is drawn it wears its skill's icon with a small mark. There is a concept of all fifteen in design/research. Back pet, Biceps pet, Calves pet, Chest pet, Conditioning pet, Core pet, Endurance pet, Flexibility pet, Forearms pet, Glutes pet, Hamstrings pet, Prayer pet, Quads pet, Shoulders pet, Triceps pet.

### Two drawings per creature over a blockout (`fi-creature-art`)

- **18 without a picture.** Each needs two drawings: standing, and wound up to strike. Bog Zombie, Dark Wizard, Drowned Knight, Fell Wolf, Grove Sprite, Hart Stalker, Iron Golem, Moor Bandit, Quarry Ghoul, The Anvil, The Ash King, The Cairn Wight, The Drowned Abbot, The Drowned Warden, The Iron Reeve, The Moss Witch, The Pale Hart, The Quarry King.

### The Whetstone (`it-charged-items`)

- **1 without a picture.** A plain box is drawn. One is found about once in 13 million XP. Whetstone.

### Cosmetics applied (`it-cosmetics`)

- **3 without words.** What a fragment is for is Ollie's question 44, so its line waits for the answer. Ash Icon Fragment, Iron Frame Fragment, Moor Palette Fragment.

### The ladder's pictures and last finds (`it-ladder-pictures`)

- **46 without a picture.** A plain box is drawn for each. All but the Star-Iron and Lodestone Barbells and the Gilded Laurel come from fights, the world and the shop, which are closed. Abbot's Blade, Ash King's Brand, Ash Spear, Basalt Tower Shield, Belted Plaid, Bent Collar Clip, Bog-Iron Lump, Bowl of Porridge, Bumper-Plate Buckler, Chain Coif, Chain Hauberk, Chain Leggings, Chalked Hatchet, Cracked Iron Plate, Drowned Hymnal, Ember Brand, Empty Shaker Flask, Fell Haggis, Frayed Skipping Rope, Gilded Laurel, Hart Spear, Heather Kilt, Hex-Bar Halberd, Hobnailed Boots, Iron Maul, Iron Plate Targe, Kipper, Larch Caber, Linen Vest, Linen Wrist-Wraps, Lodestone Barbell, Moor Cudgel, Mug of Raw Eggs, Odd Glove, Oxblood Draught, Pitch Torch, Quarry Blade, Reeve's Hammer, Roast Hen and Barley, Rusted Dirk, Sandbag Cosh, Skipping-Rope Lash, Star-Iron Barbell, Sweat-Stained Towel, Wheelwright's Axle, Wolf-Chewed Boot.
- **54 without a rarity.** No approved record gives one, and the app shows none rather than guess (decision 45). Abbot's Blade, Ash King's Brand, Ash Spear, Barbell Vest, Bonus XP Potion, Bread, Chain Coif, Chain Hauberk, Chain Leggings, Chalk Cape, Ember Brand, Gatepost Sash, Greater Lamp, Hart Spear, Hawkeye Tonic, Iron Maul, Ironbound Barbell, Leather Hood, Leather Jerkin, Leather Leggings, Llama Wool Scarf, Lotus Ring, Marathon Leggings, Moor Cudgel, Mountain Hood, Pie, Pitch Torch, Plate Cuirass, Plate Gauntlets, Plate Greaves, Plate Helm, Plate Sabatons, Preservation Potion, Quarry Blade, Radiant Lamp, Reeve's Hammer, Road Amulet, Roadwarden's Boots, Rusted Dirk, Sea Glass Necklace, Standard Lamp, Stew, Stoker's Gauntlets, Stoneskin Draught, Strength Draught, Tattered Cape, Thick Creatine Shake, Thick Whey Shake, Twin Bell Gloves, Waller's Ring, Wayfarer's Boots, Wayfarer's Shield, Withy Wreath, Woodcutter's Axe.
- **3 without a source.** No workout leaves a piece before it has a picture. Gilded Laurel, Lodestone Barbell, Star-Iron Barbell.

### Script-authored stage props (`wd-stage-props`)

- **20 without a picture.** Trees, rocks, markers and the things that stand at each stop. The world is closed until they exist. Basalt quarry, Boss stage, Campfire stage, Den stage, Event stage, Flooded causeway, Forge road, Gather stage, Herb Patch, High fell, Lowland moor, Merchant stage, Orchard, Pine scarp, Shingle coast, Spring, Still grove, Treasure stage, Warren, Waypoint stage.

## How a player comes by an item

- A workout: 63
- Fights, still closed: 51
- A diary: 7
- A visitor: 6
- Mixing: 3
- No way yet: 3
- Level 99 in its skill: 3
- Kept by those who have one; no longer found: 1

## Whose it is

| What | Files | By what right | Where it came from |
|---|---|---|---|
| Exercise pictures | 398 | Made for us with an image tool | OpenAI's image tool, from prompts we wrote and kept beside each drawing; approved in batches |
| Pictures of a runner, a gym bike, a rowing boat and a cyclist | 4 | Ours | put together in code from the exercise pictures, 28 December 2026 |
| Pictures of items | 174 | Made for us with an image tool | an image tool, from prompts we wrote and kept; approved piece by piece from September to October 2026 |
| Diary and visitor rewards, the food and the draughts | 48 | Ours | eleven recoloured by script from the approved item pictures, and five drawn by script, 29 December 2026 (AD-058, AD-060) |
| The things beside the 3D road | 25 | Ours | modelled and painted by script, 29 December 2026 (AD-062) |
| Five visitors, and the ring, the sash and the scarf | 14 | Made for us with an image tool | Apple Image Playground in its Any Style, which is Apple's own and not ChatGPT's, from words we wrote and kept, 28 and 29 December 2026; the scarf is cut from the llama's painting |
| Six recoloured leather and plate pieces | 18 | Ours | recoloured by script from the approved item pictures (AD-048) |
| The Ironbound Barbell | 3 | Given to us by Ollie | cut from the icon Ollie gave us on 2 September 2026 |
| Fourteen skill icons | 14 | Given to us by Ollie | cut from Ollie's own screenshots of 1 September 2026 |
| The Flexibility icon | 1 | Made for us with an image tool | an image tool, from prompts we wrote and kept; chosen by Ollie on 4 October 2026 |
| The rusted stone behind a fading skill | 9 | Ours | drawn by script; approved on 27 December 2026 |
| Eleven worn-gear icons, and the Fitness icon copied from one | 39 | NOT CLEAR | they arrived with the equipment screen on 2 September 2026 |
| Icons of the tab bar | 18 | Given to us by Ollie | cut from Ollie's picture of the bar, September 2026 |
| The Train tab's dumbbell | 2 | Ours | drawn in code for the Train tab |
| The boot of Energy and the moon of sleep | 9 | Given to us by Ollie | cut from sheets Ollie gave us on 2 September 2026 |
| App icons, and the mark cut from them | 4 | Made for us with an image tool | OpenAI's image tool, from prompts we wrote and kept; approved by Ollie on 8 September 2026 |
| The old map and its traveller | 2 | Made for us with an image tool | an image tool, as concept art for the first map |
| The heart of hit points, and the traveller on the Watch | 12 | Made for us with an image tool | an image tool, from prompts we wrote and kept, for the Watch in September 2026 |
| The forge, its hammer and coins, and the pouches | 14 | Made for us with an image tool | OpenAI's image tool, from prompts we wrote and kept; September and October 2026 |
| Medals, coins and training scenery | 19 | Ours | Composed from the game's own art. OpenAI ImageGen drew the new scenery from Ironroad references in December 2026. |
| Layered athletes, kit, bicycle and skiff | 397 | Made for us with an image tool | OpenAI ImageGen illustrations from Ironroad references, assembled in jointed poses in December 2026. |
| The road at rest, the loaded bar, and the Train tab's stone | 50 | Ours | put together in code from the app's own pictures, December 2026 |
| The run map's pieces | 71 | Ours | painted by script, December 2026 |
| The rosette of a personal best | 2 | Made for us with an image tool | an image tool, from prompts we wrote and kept; approved on 15 October 2026 (AD-044), and made smaller for the Watch |
| The Roadwarden, the lamps, the boots and the loot casket | 58 | Made for us with an image tool | OpenAI's image tool, from prompts we wrote and kept; September and October 2026 |
| The Watch's stone background | 1 | Ours | made in code for the Watch, December 2026 |
| The closed gate, its parchment and the curtain of a pause | 4 | Made for us with an image tool | OpenAI's image tool, from prompts we wrote and kept; September and October 2026 |
| RuneScape UF, the font of every screen | 1 | Cleared by Ollie | listed by Nathan P on DaFont, downloaded on 1 September 2026; cleared for public distribution by Ollie on 3 and 4 October 2026. Its own terms (Creative Commons, attribution, no derivatives) are kept: the file is unchanged and Settings names its maker |
| A tenth of a second of silence | 1 | Ours | made for the Lock Screen panel, so that Apple's alert makes no sound; the app carries no music and no other sound |
| Every sentence in the game, and the names of its items, creatures and places |  | Ours | written for Ironroad; the words in the content file and in `DisplayCopyRegistry` |
| Names of exercises |  | Ours | the plain names lifters use, spelt as in Hevy's list so that a workout can be matched |
| Which muscles an exercise trains, and the facts shown at rest |  | Ours | written in our own words from published studies, each named and linked; eighteen exercises rest on plain anatomy instead |
| Apple's symbols and system sounds |  | Apple's, for use in apps | asked for by name while the app runs; no file is carried |

## Without a clear right

- **The Ironbound Barbell.** The notes say Ollie supplied the icon it was cut from, not how that icon was made. One line from Ollie settles it.
- **Fourteen skill icons.** The notes call them the user's artwork and do not say how they were made. One line from Ollie settles it.
- **Eleven worn-gear icons, and the Fitness icon copied from one.** Nothing in the repository says who drew them or with what. One line from Ollie settles it; failing that they can be drawn again.
- **Icons of the tab bar.** The notes do not say how the picture of the bar was made. One line from Ollie settles it.
- **The boot of Energy and the moon of sleep.** The notes do not say how the two sheets were made. One line from Ollie settles it.

## Clear for a free game, open before it is sold

- **Five visitors, and the ring, the sash and the scarf.** Clause 2B(i) lets a private person use a macOS that came through the App Store or an automatic download only for personal, non-commercial use; clause 2A, for a macOS that came with the Mac, has no such words. Our reading: a free game among friends is not a sale. Whether these pictures may be in a game that is sold is Ollie's question, for somebody who knows the law.

## Terms that were read

**Five visitors, and the ring, the sash and the scarf**

- Read on 29 December 2026: Apple's software licence for macOS 27, document EA2005 of 11 July 2026, as it stands on this Mac.
- Clause 6E, Artificial Intelligence: Apple claims no ownership of what comes out, and sets no limit there on selling it. Whoever uses a picture must judge for themselves what rights they have in it, and somebody else may be given one like it.
- The same clause forbids taking off a label or watermark that marks a picture as made by AI (xi), and training another AI model with it (xii). So every one of these files says inside it that an image model made it, and `tools/art/picture_label.py` keeps it so.
- These pictures were copied from the app's window and not saved from it as files. Whatever Apple writes into its own file was therefore never in ours, and the label in them is our own. From now on such a picture is taken out with Share.

## Things with a picture, a sound or words but no file

The apps' small drawn marks are code (`app/sources/Shared/PixelIcon.swift` and its neighbours). They use Apple's own symbols and
system sounds by name, and no code by anybody else: every app target builds on `IronroadCore` alone.
