# Outfit pieces from fights

Roadmap node `fi-progression-loot-sources`, branch `claude/fi-progression-loot-sources`.
Fights are closed until the 3D world is ready, so no player meets any of this yet.

## What is settled

Ollie was asked on 24 September 2026 whether monsters and bosses should ever drop
gear that raises real-workout XP: **"monsters & bosses as well as from workouts."**
([the record](../../product/2026-09-24-owner-answers.md), 3.5.) A fight still pays
no XP itself (EP6).

Since 29 December 2026 fights also take gear. A lost fight drops everything but the
three dearest things, four with Protect Item, worn or carried
([the gear engine](2026-12-22-gear-engine-design.md)). The rest lies where the
traveller fell, loses its dearest thing every three days, and is gone for good if
they fall again before fetching it
([Death](../../product/2026-09-03-fights-monsters-and-loot.md)).

Nobody has said which gear a fight leaves, or how often. That part is a proposal.

## What a fight may leave

| | From a fight? | Why |
|---|---|---|
| Leather, Ironbound, Plate and Blackiron | **Yes** | This is the gear the answer is about |
| Prayer and Endurance gear | No | Ollie, the same day: it drops only from that skill's own kind of workout. That is the more exact of the two answers |
| Ironbound Barbells | No | Each copy is recorded by the workout it came from |
| Lamps, XP potions, Whetstones, creatine, pets | No | Each would be XP from a fight |

A piece found in a fight is the same piece a workout finds. It asks for its level,
counts from the next workout done in it, and changes nothing already earned.

## When a fight can leave one

Once for each creature the road puts in front of the player: the first win against
it, where it stands, since the walk that met it.

- The road means the creature that stepped out on that leg, the den's own, or the
  region's boss. The server works out which from the walk.
- Fighting the same den again leaves nothing more. Another walk is another chance,
  and walks are paid for in Move Points, which are training.
- A boss is beaten once in each region, so it is one chance a region.
- Your former self leaves nothing, as its own page says. Losing to it costs what any
  lost fight does.
- The server rolls, after the win is checked. The phone knows a fight's seed, so a
  roll made from that could be read beforehand. A lost answer asked for again is
  the same answer.
- With the gear engine switched off nothing here happens, and fights drop what they
  did before.

Some creatures' own tables have named Leather and Plate pieces since 4 September, at
2.5% to 25%, from before those pieces raised XP. The phone works those rolls out
itself, so the tables cannot change without failing fights on phones not yet
updated. The server holds those pieces back instead, as it does coins, and the
spoils and the Bestiary show what was really given.

## The odds: a proposal for Ollie

One table, `FightGearOdds.proposed` in `Sources/IronroadCore/FightGear.swift`. The
finds, the Bestiary's figures and its words all read it.

| Tier | An ordinary creature | A boss |
|---|---|---|
| 1 | Leather 1% | Leather 4%, Ironbound 1% |
| 2 | Ironbound 1% | Ironbound 4%, Plate 1% |
| 3 | Plate 1% | Plate 4%, Blackiron 1% |

Every piece of a grade is equally likely. There is no pity and no certain find (EP2).

**The aim:** training stays the main source at every stage, and a boss is worth
hoping for.

### Worked example: what fights leave

A later region has 12 stops to walk to, at 10 Move Points each, so 120 for the region.

1. It holds about 2.7 ordinary creatures (1.5 dens, and 9.5 other legs that each
   have about one chance in eight of something stepping out) and one boss.
2. Beating them all finds 2.7 × 1% + 5% = **0.077 pieces a region**, about one in
   every thirteen regions.
3. A hard workout of 30,000 XP is 30 Move Points, a quarter of that region. That is
   paid on the work alone, so an outfit does not make a workout walk further.
4. So fights find 0.019 pieces for each hard workout. The workout itself finds 0.175
   with nothing worn and 0.20 in any full outfit. **Fights add about a tenth.**

(The first version of this page said a ninth to two thirds, rising with the outfit. It
had wrongly let outfits raise Move Points.)

The first five regions are cheaper, at 1, 2, 4, 7 and 10 Move Points a leg. All five
together take about ten hard workouts and their fights find 0.38 pieces, beside about
1.8 from the workouts: a fifth. The leg prices are themselves proposals (question 34,
`wd-region-tiers`). If every leg stayed at 1, fights would find as much as the workouts
do, so these odds must be looked at again whenever that price moves.

### Worked example: what a fall takes

A traveller in a full outfit, with an Iron Maul and some stew and no spare pieces, at
today's sell prices:

| Worn | Falls off | Lifting XP until it is back | With Protect Item | Hard workouts to find it again |
|---|---|---|---|---|
| Leather | 3 pieces | ×1.5 becomes ×1.18 | 2 pieces, ×1.28 | 49 |
| Ironbound | 2 pieces and the Maul | ×2.5 becomes ×1.73 | 1 piece, ×2.08 | 47 |
| Plate | 2 pieces and the Maul | ×4.5 becomes ×2.47 | 1 piece, ×3.33 | 47 |
| Blackiron | 2 pieces and the Maul | ×7 becomes ×3.21 | 1 piece, ×4.74 | 44 |

The last column is the average wait if the pile is never fetched and Protect Item was
not there: four months at three workouts a week.

- **Fetching it is a hard workout or more.** The last campfire is at least three stops
  before a boss, and three legs cost 30 Move Points. Done within three days, nothing is
  lost.
  Each three days after that takes the dearest piece still lying there.
- **One lost pile undoes 26 regions.** Two pieces are what fights leave in 26 regions
  with every fight won: 96 fights, or 104 hard workouts. Whoever loses more than about
  one pile in a hundred fights ends with less gear than if they had never fought.
- **Fights are a risk taken with gear that training found.** They are not a way to
  collect it, at these odds.
- **Spares make a fall worse.** Every copy counts as a thing of its own. With two spare
  Blackiron Cuirasses in the bag, the three things kept are three cuirasses, four of
  the five worn pieces fall, and ×7 becomes ×1.48. Workouts find spares often, so a long
  career tends this way. It follows from the rule as written, and is for Ollie to see
  before fights open.

These are averages worked out by hand. No simulated careers have been run with these
numbers. That is still to do before fights open.

## Other ways it could go

- **More from fights.** Bosses at 10% and creatures at 2.5% is close to what the old
  tables gave. Fights would then add about a fifth to what training finds, and one lost
  pile would undo 12 regions instead of 26.
- **Only bosses.** Take the three ordinary rows out of the table; nothing else changes.
- **By the player's level** and not the creature's tier, as workouts do. A strong
  player on an easy road would then find strong pieces there, so it was not chosen.
- **Prayer and Endurance gear too.** Only if Ollie changes the answer above.

## For whoever joins the region work

`SQLiteFightStore.gearFind` reads the Lowlands' road from `Journey.Constants`. Once
`wd-region-tiers` gives each player their own road, it must read that one, and the
region needs its boss, its dens and its `Wilds`. Until then nothing met in a made
region leaves a piece.
