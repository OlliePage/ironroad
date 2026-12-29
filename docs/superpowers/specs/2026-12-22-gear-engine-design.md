# The gear engine, on by default

Roadmap nodes `it-progression-contracts` (the rules) and `it-lifting-outfits`
(the outfits, and turning it on). Ollie picked option B on 22 December 2026
(decision 40, EP15). It was first built switched off; the same day he said that
something built and switched off is forgotten, so it is now on by default and
goes live when it is merged and deployed. The numbers are in the
[gear note](../../analysis/2026-12-22-gear-grade-options.md). This page says how
they become code and which calls were Claude's, for Ollie to overrule.

## What it does

1. **Sets pay a quarter.** A lifting set pays 25% of today's XP, and its
   automatic bonus is 1 + 4 × (level ÷ 99)² instead of 1 + 9 ×.
2. **Outfits pay the rest.** A full outfit multiplies lifting XP by 1.5 (early),
   2.5 (mid), 4.5 (late) or 7 (end). Its five pieces are equally strong, so each
   is the fifth root of that. A piece asks for a level in *any* lifting skill,
   judged on the player's best-ever level.
3. **One roll per workout.** The odds are the Ironbound Barbell's: 15% at
   20,000 XP, 17.5% at 30,000 and 20% from 40,000, rising evenly from zero. 80%
   of finds come from the best grade the player's level allows, 15% from weaker
   grades, shared evenly between them, and 5% from the grade above. Any of that
   grade's five pieces is equally likely, owned or not. The find goes in the
   workout's ordinary chest.

4. **Existing players start with nothing on** (Ollie, 22 December). A level-60
   lifter earns about 14% of today's XP for the same lifting until they find or
   put on a piece, and about 65% in a full Plate outfit. Leather and Plate
   pieces they already own count as soon as they wear them.

## The outfits

| Slot | Leather (early) | Ironbound (mid) | Plate (late) | Blackiron (end) |
|---|---|---|---|---|
| Head | Leather Hood, 1 | Headguard, 20 | Plate Helm, 50 | Helm, 75 |
| Body | Leather Jerkin, 1 | Harness, 35 | Plate Cuirass, 55 | Cuirass, 80 |
| Legs | Leather Leggings, 5 | Knee-Wraps, 25 | Plate Greaves, 60 | Greaves, 85 |
| Hands | Leather Grips, 5 | Knurled Gauntlets, 30 | Plate Gauntlets, 50 | Gauntlets, 75 |
| Feet | Wayfarer's Boots, 1 | Wooden-Heeled Boots, 40 | Plate Sabatons, 55 | Sabatons, 80 |
| Each piece | +8% | +20% | +35% | +48% |
| All five | ×1.5 | ×2.5 | ×4.5 | ×7 |

The number is the best-ever level the piece asks for, in any lifting skill.
Ironbound and Blackiron are the approved designs with their Endurance and
Flexibility requirements changed to lifting. Leather and Plate were already in
the game for fights, apart from their gloves and Plate's boots. Those three and
all of Ironbound and Blackiron are the 13 new items, and can only be found.

Where the Armoury draft had no number, Claude picked one: Plate Gauntlets and
Sabatons block 5 each, and the sell prices of six pieces (Leather Grips 5,
Ironbound Headguard 80, Plate Gauntlets and Sabatons 100, Blackiron Gauntlets
and Sabatons 400). The shop is closed, so no price is used yet.

## Calls made while building

| Question | Call | Why |
|---|---|---|
| What does the quarter rate touch? | Every way of training a lifting skill: sets, and the leg, back and core XP that runs, rides and rows pay. Endurance, Conditioning, Flexibility, Prayer, Move Points and activity loot score exactly as today | Decision 17 set cardio's muscle share beside today's sets, and decision 39 balanced it there. Left alone, three half-hour runs beside three workouts a week would go from about 16% of someone's leg XP to 43%; paid the same way, they stay at 16% |
| Do outfits multiply cardio? | No, sets only | An outfit asks for lifting levels and is found by lifting. Gear for cardio is [`in-equipment-xp-loot`](2026-12-28-equipment-xp-loot-design.md) |
| A lost fight | **Overruled on 29 December 2026:** the outfit falls like everything else. The three dearest things are kept, four with Protect Item, worn or carried; the rest lies where the traveller fell and must be fetched back. Claude's call had been that a lost fight never takes an outfit piece, worn or spare. Ollie: "this whole soft parenting thing where you win participation trophies and you can never lose is just so pathetic" | One lost fight took four of five Leather pieces, and no screen fetches a death pile back |
| Leather, Plate and Wayfarer's Boots requirements | Ask for any lifting level, instead of Endurance, Flexibility or nothing | Otherwise a lifter cannot wear them. Nothing already worn is taken off |
| Pieces found before the change | Follow today's rules too. A find keeps a copy of the item as it was, but the app is shown the item as it is now | Otherwise an older Plate Cuirass find would ask for Endurance 55 while the bag asked for a lifting level |
| Where weaker finds land (23 December) | Shared evenly between every grade under the best one. The study gave them all to the grade just below, and that stays as version 1 of the rules | Nobody past level 50 could have found a Leather piece, nor past 75 an Ironbound one, though the Log keeps a place for each. The odds of a find and the pace to 99 stay as Ollie picked them |
| Energy costs, chest odds, weapon and clue odds | Still read the XP a workout earns at today's rate, before gear | A pay cut on paper must not make chests rarer or workouts cheaper |
| How far a workout walks | Same source, so as far as today | Otherwise the walk would drop to a quarter, then grow with gear |
| Coins | Still one per 4,000 XP (EP14), so they follow the new XP | Already settled; it does mean fewer coins until gear arrives |
| Pets | Untouched, so they follow the new XP too. Since 28 December no level makes a pet certain (EP2) | The new pet rule is in [`in-equipment-xp-loot`](2026-12-28-equipment-xp-loot-design.md) |
| XP that sets a find's odds | Today's rate, with worn gear, before the automatic bonus | How option B was measured |
| Bonus weekends | Pay a worn outfit's XP 1.5 times over, and leave the odds of a find alone | No other drop is likelier on one |
| A workout that runs past a bonus weekend's end | Counts, as does one that runs into its start | The phone shows the bonus for a session begun before the end. Going by the finish alone, it was then paid without it |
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

- `ScoringVersion.v9` is version 8 plus a `GearLedLifting` value: the share a
  set pays and the smaller bonus. It is registered but is not `current`. So XP
  for custom exercises, the neglect bonus and the cap on one very long set go live
  with it, and the neglect bonus lends a lagging skill the average's smaller bonus. A test compares
  version 9 with version 8 and fails if anything but the lifting pay differs.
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
- `OutfitLadder.live` is the twenty pieces above. Their names, levels, defence
  and pictures are rows in the content file, where `requirement_skill` can now be
  `any_lifting`; the content check refuses a ladder with a hole in it. Strengths
  and odds are rules in code, because each workout saves the version it used.
- Production runs with them by default. `IRONROAD_GEAR_ENGINE=false` is an
  emergency brake, not a release step.

## What players are told

The server says what worn pieces add and the app repeats it, so an app released
before the server promises nothing it does not pay:

- **Bag and Equipment screen:** `GET /bag` gains `liftingXPMultiplier`. Equipment
  shows "Lifting outfit +50% XP on every lift", one total rather than a row a
  piece, because pieces multiply: five rows of +8% read as 40% and pay 50%.
- **Each piece:** its bag details show its bonus, defence, required level and slot.
- **An opened chest:** a line under it says what a found piece adds and the level
  it asks for. The find screens on iPhone and Watch show the same facts as the bag.
- **A lifting skill's page:** lists "Lifting outfit" among its active effects.
  The server writes that text, so today's app shows it as well.
- **The in-app guide:** explains the four outfits, once the server counts them.

## Not built here

- The Watch's own narrow write key (`sh-watch-progression-items`). Built since, in
  [the Watch's own key](2026-12-26-watch-key-design.md).
- "Next to wear" on the skill pages, which the December release adds. It lists items
  by the skill they name, so it needs teaching about outfit pieces, which name none.
  Three of its tests fail until then, so the merge cannot forget it.
- Outfits drawn on the character. A worn piece shows in its slot, not on the body.
- Gear for Conditioning and Flexibility. Prayer's, Endurance's and the new pet rule
  are [`in-equipment-xp-loot`](2026-12-28-equipment-xp-loot-design.md).

## Rollout

Deploy the server first and release the app build the same day.
Until a phone updates, it shows a new outfit piece by its raw id and cannot rework
a planned workout's forecast. Every workout that arrives after the deploy counts
gear; every older one keeps its XP.

- **To stop it, set `IRONROAD_GEAR_ENGINE=false`.** Workouts already scored stay as
  they are and new ones score as before.
- **Do not put an older server back** once it has scored a workout. That server does
  not know version 9 and refuses to score anything more for that player.
- **`ironroad-server rescore --to 9` is refused.** It would cut every older workout to
  a quarter.

## Proof

- `GearEngineCareerTests` puts the same simulated lifters as the option B study
  through the real scoring, wearing and find code. Every career must match,
  workout for workout. The outfits in the game ask for slightly different levels
  from the study's, so it runs them too: the pace must stay within 2%.
- `GearEngineTests` runs real workouts through the server's own scorer and
  database: arrivals, edits, deletions, replays, rescoring, the forecast and the
  switch.
- Fifty-two faults planted one at a time each made a test fail: nineteen in the
  scoring and finds, then thirty-three in the outfits, cardio, fights, both
  servers' set-up and what the app is told.
- The QA server, started with its default settings and joined with the December
  release, was sent 45 workouts. Four outfit pieces came out of the chests. With
  three Ironbound pieces on, the app was told ×1.73 and the next workout paid 1.75
  times as much: skill by skill, exactly the outfit and the skill's own level
  bonus. Switched off, it paid the old rate and kept every level. Switched on
  again and replayed, nothing moved.
- With the switch off, a run of 120 workouts with edits, deletions, opened
  chests, a full replay and a forecast saves what master saves, in every table.
  The one difference is intended: saved finds of the Leather Hood, Plate Cuirass
  and Wayfarer's Boots name their new lifting level. Only random IDs and one clock
  reading are left out of the comparison.
