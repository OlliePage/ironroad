# How hard a fight is

**Date:** 2026-12-29. **Cards:** `qa-fights-hard`, `fi-fights-souls`. **Status:** fight rules v7. New
fights open under it, and the world they happen in is still closed.

Ollie's measure is the Souls games: "famous for being difficult... people have a sense of
achievement when they actually beat even the smallest of creatures" (passed on by the lead). The
targets below are Claude's reading of that, not Ollie's own.

## The targets, and what was measured

| Player | Meeting | Should win | Won |
|---|---|---|---|
| Careless | anything, at any level, in any gear | at most 1 in 100 | 0 in 100 |
| Careful | a boss, the first time | about 1 in 10 | 5 in 100 |
| Careful | a boss whose blows they know | about half | 48 in 100 |
| Careful | an ordinary creature they know | about 3 in 4 | 70 in 100 |
| Careful | who they were, exactly as strong | about half | 50 in 100 |
| Careful, gone soft by three levels a skill | who they were | hardly ever | 5 in 100 |
| Careful, stronger by three levels a skill | who they were | mostly | 85 in 100 |

These are the fourth sweep's: commit `3af4a3d5f`, 29 December 2026, the engine itself, seeds 1 to 60
for each player, creature and level, at every level from 1 to 99. The numbers were found on other
seeds (10,001 to 10,120). A few were moved afterwards and not measured again: see "After the last
sweep".

By level, won in 100:

| Levels | A boss, first meeting | A boss, known | The rest, first meeting | The rest, known |
|---|---|---|---|---|
| 1 to 9 | none met | none met | 24 | 71 |
| 10 to 19 | 10 | 49 | 44 | 73 |
| 20 to 32 | 7 | 43 | 27 | 66 |
| 33 to 37 | 8 | 53 | 26 | 74 |
| 38 to 59 | 6 | 40 | 50 | 67 |
| 60 to 69 | 8 | 48 | 60 | 72 |
| 70 to 89 | 4 | 53 | 48 | 72 |
| 90 to 99 | 1 | 50 | 44 | 68 |

A known fight takes 8 to 9 turns on average, and 7 to 10 for any one creature.

**Gear.** The careful player wears the best the shop sells at their level. In the best gear there is
they beat 64 known bosses in 100, in broken armour 1, and with everything broken none. Against
ordinary creatures it is 79, 11 and none.

## The players

They are code, in `Tests/IronroadCoreTests/FightPlayers.swift`. They see only what the fight screen
shows, and carry five of the food usual at their level.

- **Careless:** the strongest weapon it owns, all its Stamina into attacks, nothing read.
- **Careful:** answers the wound-up blow with Stone Skin or Block, eats, prays, attacks with the rest.
- **Careful, and knows it:** also brings what the creature is weak to, knows when each heavy blow
  comes and how big it is, and has Block up for a boss's second blow.

A boss's strength never bends to a player who keeps losing.

## What rules v7 change

| | v6 | v7 |
|---|---|---|
| Level of a creature | fixed | its own (bosses 10, 40 or 70 by tier, the rest 1, 40 or 70), or five below the traveller if that is higher |
| Its three figures | the registry's | its level, keeping the registry's distances between them |
| Hit points | the registry's | its own number at each level where a traveller steps up, and at the level below |
| The heavy blow | any turn, and can miss | opens the fight, comes every third turn (every second for the Pale Hart), always lands |
| The heavy blow on no Block | the same | three times as hard |
| A boss's second blow, below 70 | none | straight after the opening one, with no warning; always lands, and is heavy on no Block |
| Stone Skin | as often as Chi allows | once a fight |
| Whole numbers | a hit is cut at every step | a hit is cut once, at the end |
| Who you were | as it was | a bar for its level, an opening blow and a steady one, stronger for each level a skill lost since |

Everything else is v6's, and v2 to v6 play exactly as they did.

A traveller steps up at 5, 10, 20, 25, 30, 33, 35, 50, 55, 60, 66, 70 and 99: a weapon, a piece of
armour, a food, a prayer, or one more Stamina a turn. With no number just below a step there is a wall
there, and that is what the second sweep found.

## The numbers

All of them are one value, `CreatureStrength.v7`, at 34 levels. At some of those:

| Level | 1 | 10 | 20 | 30 | 40 | 50 | 60 | 70 | 99 |
|---|---|---|---|---|---|---|---|---|---|
| A boss's heavy blow (power) | | 55 | 85 | 115 | 150 | 177 | 226 | 243 | 277 |
| Its second blow, on no Block (percent) | | 440 | 320 | 290 | 230 | 230 | 290 | none | none |
| **Bosses, hit points** | | | | | | | | | |
| The Anvil | | 84 | 191 | 488 | 730 | 765 | 1,530 | 3,294 | 4,218 |
| The Drowned Warden | | 67 | 240 | 326 | 477 | 774 | 1,011 | 2,067 | 2,864 |
| The Moss Witch | | 91 | 157 | 465 | 673 | 679 | 1,379 | 3,009 | 4,072 |
| The Ash King | | | | | 550 | 683 | 1,379 | 3,009 | 4,072 |
| The Cairn Wight | | | | | 414 | 545 | 1,040 | 2,045 | 2,884 |
| The Quarry King | | | | | 461 | 580 | 1,231 | 2,546 | 3,358 |
| The Iron Reeve | | | | | | | | 2,180 | 3,290 |
| The Pale Hart | | | | | | | | 1,997 | 3,320 |
| The Drowned Abbot | | | | | | | | 1,758 | 2,855 |
| **The rest, hit points** | | | | | | | | | |
| Moor Bandit | 82 | 143 | 192 | 427 | 622 | 675 | 1,221 | 2,505 | 3,250 |
| Bog Zombie | 49 | 120 | 146 | 415 | 613 | 648 | 1,231 | 2,475 | 3,259 |
| Grove Sprite | 43 | 156 | 178 | 342 | 512 | 542 | 1,023 | 2,007 | 2,531 |
| Quarry Ghoul | | | | | 422 | 826 | 1,058 | 2,177 | 2,691 |
| Dark Wizard | | | | | 468 | 991 | 1,159 | 2,399 | 3,276 |
| Fell Wolf | | | | | 477 | 651 | 1,308 | 2,637 | 3,068 |
| Iron Golem | | | | | | | | 1,633 | 2,437 |
| Drowned Knight | | | | | | | | 1,827 | 2,689 |
| Hart Stalker | | | | | | | | 2,152 | 3,401 |

An ordinary creature's heavy blow is 85% of a boss's. A lighter blow is 16% of the heavy one for a
boss and 25% for the rest. The Anvil and the Bog Zombie strike lighter than their kind.

## Choices about losing

They are Claude's.

- An opening blow left unanswered knocks out somebody at full health, in the first turn, the smallest
  creature's too.
- A boss's second blow has no warning, on the screen or anywhere else. Its page in the bestiary tells
  of it only once the boss is beaten. It takes up to about three fifths of a full bar from somebody with no
  Block up, and all of it only with a critical. Somebody hurt by the opening blow can die of it.
- From 70 a boss has no second blow: a stranger already loses there about nineteen times in twenty (7
  won in 100 to 89 and 3 from 90, in the third sweep, which had none), and knowing the boss still wins
  about half.
- Losing makes no boss easier.

## After the last sweep

Moved by arithmetic, and not measured again:

- **Four bosses have about 5% fewer hit points**, where they were won 20 to 33 times in 100: the Anvil
  from 38 to 49, the Drowned Warden from 38 to 59, the Quarry King from 50 to 59 and the Cairn Wight from 49 to
  59. That should bring them to about 40.
- **The second blow** was found level by level and jumped about, so it was evened out, and left out
  from 70. Whoever knows a boss has 2 Stamina more in the second turn there, and may win a little
  oftener than the table says.

## What is known to be left

- **Levels 38 to 59 came out low**, at 40 for a known boss and 67 for the rest. Most of that is the
  measuring and not the fights. Every level was played with the same sixty seeds, so twenty levels in a
  row were one throw of the dice: neighbouring levels differ by 4 in 100, where separate dice would
  make it 9. On the 120 seeds they were found on, those numbers won about 50 and 75. Taken together, about
  47 and 72 is the best guess. The sweep now gives each level its own seeds.
- **Levels 38 and 39 are a little harder than 40.** The pool of Stamina grows by one every ten levels,
  and that is not counted as a step, so there is no number at 39.
- **Pairs outside their range.** 104 of 1,107 pairs of creature and level lie outside 35 to 65 for a
  boss and 60 to 90 for the rest. Beside those above, the furthest are the Moss Witch at 15 to 22 and
  at 38 and 39 (32), the Fell Wolf at 59 (50), the Moor Bandit at 55 (52) and the Drowned Knight at 82
  to 98 (52 to 58). On the easy side, the Cairn Wight at 72 to 77 (70) and the Iron Reeve at 80.
- **A stranger beats a creature a little oftener than somebody who knows it** in a few pairs: the Moor
  Bandit at 30 and 55 and the Bog Zombie at 90 to 92, by 8 to 12 in 100. Over all levels knowing helps
  against every creature, by 17 in 100 or more.
- **A stranger is only a stranger once.** Whoever has learned of the second blow from one boss will
  look for it in the next, and the measured stranger never does. Later bosses are easier to meet for
  the first time than the table says.
- **Careless play can beat a former self three levels behind** just past a step: 23 times in 100 at 20,
  and never at the other levels tried.
- **Potions are not measured**, and nobody has yet played a fight under v7 by hand.

These can all be tuned until the world opens. After the first fight has been opened under v7 its
numbers are frozen, and new ones need rules v8.

## How to measure again

`FightDifficultyTests` holds the shares, with seeds 1 to 60 and room for luck. When a new item changes
what the shop sells, it names the item. Then:

    IRONROAD_FIGHT_SWEEP='{}' swift test --filter FightSweepTests

measures what ships at every level. With `'{"fit":true}'` it first finds the numbers and prints them,
in about three minutes on the M5. `"seconds":200` stops it after that many.
