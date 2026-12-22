# The gear engine, built switched off

Roadmap node `it-progression-contracts`. Ollie picked option B on 22 December
2026 (decision 40, EP15) and said yes to building it switched off. The numbers
are in the [gear note](../../analysis/2026-12-22-gear-grade-options.md). This
page says how they become code and which calls were mine.

## What changes when it is on

1. **Sets pay a quarter.** A lifting set pays 25% of today's XP, and its
   automatic bonus is 1 + 4 × (level ÷ 99)² instead of 1 + 9 ×.
2. **Outfits pay the rest.** A full outfit multiplies lifting XP by 1.5 (early),
   2.5 (mid), 4.5 (late) or 7 (end). Its five pieces are equally strong, so each
   is the fifth root of that. A piece asks for a level in *any* lifting skill,
   judged on the player's best-ever level.
3. **One roll per workout.** The odds are the Ironbound Barbell's: 15% at
   20,000 XP, 17.5% at 30,000 and 20% from 40,000, rising evenly from zero. 80%
   of finds come from the best grade the player's level allows, 15% from the
   grade below and 5% from the grade above. Any of that grade's five pieces is
   equally likely, owned or not. The find goes in the workout's ordinary chest.

Switched off, which is the default, nothing changes: same XP, same chests, same
saved data.

## Calls made while building

| Question | Call | Why |
|---|---|---|
| What does the quarter rate touch? | Lifting sets only. Cardio, Pilates, Flexibility and Prayer score exactly as today | They were never measured |
| Energy costs, chest odds, weapon and clue odds | Still read the XP a workout earns at today's rate, before gear | A pay cut on paper must not make chests rarer or workouts cheaper |
| How far a workout walks | Same source, so as far as today | Otherwise the walk would drop to a quarter, then grow with gear |
| Coins | Still one per 4,000 XP (EP14), so they follow the new XP | Already settled; it does mean fewer coins until gear arrives |
| Pets | Untouched, so they follow the new XP too. Today's rule still makes a pet certain at level 99, which EP2 has ruled out | The new pet rule belongs to `in-equipment-xp-loot` |
| XP that sets a find's odds | Today's rate, with worn gear, before the automatic bonus | How option B was measured |
| A piece worn after a correction lowers the level | Stays on but adds nothing until the level is back | EP13 never unequips; EP5 checks the level when the effect applies |
| Workouts saved before the switch | Keep their XP and never gain a find | Replays must not mint old luck |
| Workouts edited later | Keep the gear and the roll from when they first arrived | No re-rolling by editing |
| Deleted workouts | Lose an unopened find; opened chests stay as they are | Same as every other drop |

## Approaches considered

- **New scoring version, with gear and the roll frozen in the workout's saved
  scoring input** (chosen). Edits, deletions and replays already read that
  record, so they get the right answer with no new table or migration.
- **New tables for the roll and worn gear.** Easier to query, but it adds a
  migration beside two branches that are both reserving numbers, for data
  nothing queries.
- **Change today's scoring version in place.** Less code, but it would re-score
  every past workout on the next replay.

## Shape

- `ScoringVersion.v9` is version 7 plus a `GearLedLifting` value: the share a
  set pays and the smaller bonus. It is registered but is not `current`.
  Version 8 is reserved by
  [OlliePage/ironroad#426](https://github.com/OlliePage/ironroad/pull/426). A test
  compares version 9 with today's version and fails if only today's moves on.
- `Outfits.swift` holds the grades, the versioned find rules, the ladder (four
  grades of five pieces, checked when it is made), a workout's frozen draw and
  its frozen worn pieces.
- `WorkoutScoringInput` gains one optional `outfit`. It is absent when the
  engine is off, so saved data is unchanged. It holds the worn pieces with their
  strengths, both rolls and the piece each grade would give, so later catalogue
  changes cannot rewrite old luck.
- The outfit is multiplied in each time a workout is scored, by one function
  that live scoring, replays and the forecast share. So a lift that is credited
  to other skills later keeps its outfit, and only version 9 counts one.
- The replay judges the find from the XP and best-ever level it has just
  calculated, then hands it to the code that already re-judges unopened chests.
- The switch is one optional value, the outfits the engine runs on, handed to
  scoring and to the forecast. Without it neither can use version 9, so nothing
  can be half on.
- `IRONROAD_GEAR_ENGINE` turns it on, default `false`. The server refuses to
  start with it on until the four outfits exist. None do yet: that is
  `it-equipment-ladder`.

## Not built here

- The four outfits, their art and their wording (`it-equipment-ladder`).
- The Watch's own narrow write key (`sh-watch-progression-items`).
- Phone and Watch screens for finds and worn outfits, and the skill page's list
  of active effects.
- "Next to wear" on the skill pages, which both open branches add. It lists items
  by the skill they name, so it needs teaching about outfit pieces, which name none.
- A way to turn it on in the local QA server.
- Gear for Endurance, Conditioning, Flexibility and Prayer, finds from recorded
  activities, and the new pet rule (`in-equipment-xp-loot`).
- Anything for players who already have levels but no gear.

## To settle before switching it on

1. What existing players start with. Without a starting outfit, their XP drops
   to a quarter or less overnight. A level-70 lifter would earn 14% of today's XP
   with nothing on and 61% in a full late outfit, so the gear note suggests giving
   each player the outfit their level allows.
2. The four outfits. Only Ironbound (mid) and Blackiron (end) are designed, and
   both ask for Endurance and Flexibility rather than a lifting level.
3. The skills option B left out. Cardio also pays leg, back and core skills at
   today's rate, so while sets pay a quarter, a run is worth four times as many
   sets as it is now.

## Rollout order

1. Deploy with the switch off.
2. Release an app build that knows scoring version 9 and items that ask for any
   lifting skill. An older app cannot rework a version 9 forecast or read such an
   item.
3. Switch on.

Switching off again is safe: workouts already scored under version 9 stay as they
are, and new ones score as before. `ironroad-server rescore` goes further and puts
a player's whole history on one version. Going back to an earlier version drops
the outfit bonus and any unopened find with the quarter rate. Going to version 9
would cut every older workout to a quarter, so leave that alone until point 1
above is settled.

## Proof

- `GearEngineCareerTests` puts the same simulated lifters as the option B study
  through the real scoring, wearing and find code. Every career must match,
  workout for workout.
- `GearEngineTests` runs real workouts through the server's own scorer and
  database: arrivals, edits, deletions, replays, rescoring, the forecast and the
  switch.
- Nineteen faults planted one at a time each made a test fail.
- With the switch off, a run of 120 workouts with edits, deletions, opened
  chests, a full replay and a forecast saves exactly what master saves, in every
  table. Only random IDs and one clock reading are left out of the comparison.
