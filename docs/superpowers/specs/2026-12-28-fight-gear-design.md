# Outfit pieces from fights

Roadmap node `fi-progression-loot-sources`, branch `claude/fi-progression-loot-sources`.
Fights are closed until the 3D world is ready, so no player meets any of this yet.

## What is settled

Ollie was asked on 24 September 2026 whether monsters and bosses should ever drop
gear that raises real-workout XP: **"monsters & bosses as well as from workouts."**
([the record](../../product/2026-09-24-owner-answers.md), 3.5.) A fight still pays
no XP itself (EP6).

Nobody has said which gear, or how often. The rest of this page is a proposal.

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

- The road means the creature that stepped out on that leg, one that lives at the
  den on it, or the region's boss. The server works out which from the walk.
- Fighting the same den again leaves nothing more. Another walk is another chance,
  and walks are paid for in Move Points, which are training.
- A boss is beaten once in each region, so it is one chance a region.
- Your former self leaves nothing, as its own page says.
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

**Worked example.** A later region has 12 stops to walk to, at 10 Move Points each,
so 120 for the region.

1. It holds about 2.7 ordinary creatures (1.5 dens, and 9.5 other legs that each
   have about one chance in eight of something stepping out) and one boss.
2. Beating them all finds 2.7 × 1% + 5% = **0.077 pieces a region**, about one in
   every thirteen regions.
3. A hard workout of 30,000 XP is 30 Move Points with nothing worn, a quarter of
   that region. Outfits raise the XP, and so the Move Points.

| Worn | Move Points a workout | Pieces from its fights | Pieces from the workout itself | Fights add |
|---|---|---|---|---|
| Nothing | 30 | 0.019 | 0.175 | a ninth |
| Ironbound | 75 | 0.048 | 0.20 | a quarter |
| Plate | 135 | 0.087 | 0.20 | two fifths |
| Blackiron | 210 | 0.135 | 0.20 | two thirds |

The leg prices are themselves proposals (question 34, `wd-region-tiers`). If every
leg stayed at 1 Move Point, fights would find ten times as much for the same
training, so these odds must be looked at again whenever that price moves.

No simulated careers have been run with these numbers. That is still to do before
fights open.

## Other ways it could go

- **More from fights.** Bosses at 10% and creatures at 2.5% is close to what the old
  tables gave, and past Plate fights would find as much as training does.
- **Only bosses.** Take the three ordinary rows out of the table; nothing else changes.
- **By the player's level** and not the creature's tier, as workouts do. A strong
  player on an easy road would then find strong pieces there, so it was not chosen.
- **Prayer and Endurance gear too.** Only if Ollie changes the answer above.

## For whoever joins the region work

`SQLiteFightStore.gearFind` reads the Lowlands' road from `Journey.Constants`. Once
`wd-region-tiers` gives each player their own road, it must read that one, and the
region needs its `Wilds`. Until then a made region's boss and creatures leave no piece.
