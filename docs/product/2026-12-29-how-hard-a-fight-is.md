# How hard a fight is

**Date:** 2026-12-29. **Card:** `qa-fights-hard`. **Status:** built as fight rules v7, not switched on.

Ollie's measure is the Souls games: "famous for being difficult... people have a sense of
achievement when they actually beat even the smallest of creatures" (passed on by the lead). The
targets below are Claude's reading of that, not Ollie's own.

## The targets

| Player | Meeting | Wins |
|---|---|---|
| Careless | anything, at any level | never |
| Careful, at their own level | a boss, the first time | about 1 in 10 |
| Careful, at their own level | a boss whose blows they know | about half |
| Careful, at their own level | an ordinary creature | about 3 in 4 |
| Careful, far above it | the smallest creature | not always |

A boss's strength never bends to a player who keeps losing. A careful player wins by reading the
blows, eating and praying in time.

- **Careless:** the strongest weapon it owns, all its Stamina into attacks, nothing read.
- **Careful:** answers the wound-up blow with Stone Skin or Block, eats, prays, attacks with the rest.
- **Careful, and knows it:** also brings what the creature is weak to, and knows when each heavy blow
  comes and how big it is.

They are code, in `Tests/IronroadCoreTests/FightPlayers.swift`.

## What rules v6 do

From a Python copy of the engine that reproduces the engine's own recorded v6 fingerprint, 100
fights each, before the limit. A grove sprite loses to everybody at every level measured, careless or
not. The three bosses of the first tier lose every fight from level 30 up. At level 50 a careless
player still wins 53 in 100 against the Reeve and 37 against the Drowned Abbot, and every one against
the other seven. From level 70 nobody loses to anything. Most of those wins take one turn, because a
full Stamina pool can be spent at once and a creature never grows.

## What rules v7 change

| | v6 | v7 |
|---|---|---|
| Level of a creature | fixed | its own (10, 40 or 70 by tier), or five below the traveller if that is higher |
| Its three figures | the registry's | its level, keeping the registry's distances between them |
| Boss's hit points | 110 to 360 | 90 at level 10, 250, 475, 725, 875, 1,450, 2,900, 3,000, 3,200 at level 90 |
| Other creature's hit points | 28 to 120 | 45% of a boss's at its level |
| Boss's heaviest blow (power) | 12 to 30 | 40, and 3 for each level |
| Other creature's heaviest blow | 8 to 26 | 85% of a boss's |
| Lighter blows (power) | 5 to 20 | 16% of the heaviest for a boss, 25% for the rest |
| A heavy blow | can miss | always lands |
| Stone Skin | as often as Chi allows | once a fight |
| A creature with no timetable | any blow, any turn | the heavy one every third turn |

Everything else is v6's, and v2 to v6 play exactly as they did.

## How far to trust the numbers

They are a first guess. The hit points come from two runs made after the day's testing limit was
reached, then rounded and raised by about a quarter from level 20 by judgement. The numbers for
ordinary creatures were never measured. They count as set when `FightDifficultyTests` has passed, and
only then does v7 become the rules a new fight opens under.

The former self keeps the strength its own design gives it. It has not been measured under v7 and is
probably too easy beside the bosses.
