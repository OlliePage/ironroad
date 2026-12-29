# Your former self: how it was built

**Date:** 2026-12-28. **Status:** built on `claude/fi-former-self-boss`, behind the closed world. The idea is Ollie's
approved one (`docs/product/2026-10-03-former-self-boss.md`, 3 October 2026). The answers below to the questions it
left open are Claude's, taken overnight, and Ollie may overrule any of them.
**Roadmap:** `fi-former-self`. The drawing is `fi-former-self-art`.

## What a player gets

Near the end of a region's road, with no announcement, the traveller you were 90 days ago is standing there. It has
the hit points, accuracy, defence and armour of that day and swings the weapon you carried. The card says "As you were
90 days ago" and "Total level 512 then, 553 now." Beat it and the ending reads "Outgrown. Beaten by 41 total levels."
That margin is the reward, and the bestiary keeps it.

## The open questions, answered

| Question | Answer | Why | To change it |
|---|---|---|---|
| Weaker than 90 days ago? | It is not there. It appears only when the total level now is higher than it was. | The idea's own second reading: the game never rubs in time off. | The one `guard` on the two totals in `SQLiteFormerSelf.swift` |
| How far back? | Always 90 days. | Ollie's own words. | `FormerSelf.daysBack` |
| How often? | Once a region. It waits on the last leg before the boss that does not end at a den. Lost to, it is there again on the way back. Beaten in a region, it stays beaten there. | One meeting that matters, in the place a rehearsal for the boss belongs. | `Journey.Constants.formerSelfLeg` |
| What does it give? | The margin, on the ending and in the bestiary. No loot and no XP. | The idea says a record suits it better than power. | `FormerSelf.species` holds an empty drop table |
| New players? | Nobody is there until something recorded is 90 days old. | The idea says so. | |
| Its look? | The plain silhouette for now. | No drawing exists. Its own card waits on the traveller in the fight's style. | `boss_former_self` in the asset catalogue is picked up by itself |

**The first one can be met on 24 March 2027.** The server has kept what each player wears since 23 December 2026. A
former self from before then would have to wear a guess, so there is none.

Walking past it is free, as with anything met on the road. It is not waiting there afterwards.

## How it fights

- It is a boss with the weapon's two attacks, each reading the figure it had that day.
- A player attacks as often as Stamina allows, and an enemy once a turn. So each of its blows is as heavy as the
  attacks its Stamina returned in a turn would have been together. Without this an exact equal falls almost untouched:
  tried on paper at level 40, the player kept 85% of their hit points, and 73% with it.
- That makes its cheaper attack the heavy one. It lands on every third turn and is told a turn ahead: "It draws breath
  the way you do."
- No damage type is worth more or less against it.
- It does not pray. No enemy can, and teaching them would be a new version of the fight rules. The idea lists its
  prayers, so this is a difference from it.

A player who has grown beats it nearly every time in those paper trials, and more easily the more they have grown.
Somebody who has since taken their weapon off does not.

## Where it lives

- Nothing is stored until it is fought. `SQLiteJourneyStore.formerSelf` works it out from the history, the worn gear
  record and the latest walk. Everything is judged as of that walk, so the walk's answer, a read after a lost answer,
  the card and the fight all tell of the same one.
- The fight keeps its own copy in `FightInput.formerSelf`, so a replay never goes back to the history. The field holds
  no date (invariant 22) and is absent from every other fight, whose fingerprints do not move.
- It reaches the phone as a wild encounter does, in `wildSpeciesID`, and takes the place of that leg's own roll.
- There is no migration, no new route and no new switch.
