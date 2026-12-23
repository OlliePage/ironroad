# Brief: how long the climb takes, what a workout buys and how dry luck runs

Node: `qa-economy-balance`, first piece. No migration, switch or release line: it reads the game's rules and changes none.

Written on 22 December, before the outfits joined; the joined branch already has the simulator, so copy nothing. At the time: do not wait for the gear engine (`origin/claude/keen-dirac-1qeos2`): its tests show its simulator gives the same careers. If it has not joined, copy the simulator from its tip, byte for byte so it still merges: `Sources/IronroadCalibration/Gear/`, `Sources/ironroad-gear-calibrate/`, `GearPacingTests.swift`, `qa/calibration/gear-grades/report.md` and two `Package.swift` lines.

Decisions:
- Count in workouts, never days, and show the lucky and the unlucky tenth (EP2, EP7, EP12, `docs/product/2026-09-10-equipment-led-progression-and-loot.md`).
- Report, never retune (`docs/roadmap/2026-09-08-full-game-audit.md`, line 35).
- 4,000 final XP forges one Kinetic (`docs/product/2026-09-10-kinetics-forging.md`).
- Brew odds, prices, comeback: answers 3 to 5, `docs/product/2026-12-22-owner-answers.md`. Limits on both bonuses: D16 and D22, `docs/product/2026-12-22-decisions-made-for-ollie.md`.
- The gear engine goes on by default, and existing players start with nothing on (card `it-lifting-outfits`). Kinetics then follow the new XP; chests and walking still read today's, so divide by `xpRate` first.

1. **Players**, from `GearPacing`'s styles. Beginner: `short`, workouts 1 to 100. Midgame: `regular`, 101 to 200. Maxed: `hard`, the 100 after the first 99. Run all three to a first 99. Lopsided: `regular` without squat, deadlift and leg press for 100, then with them for 100. Returning: `regular` for 100, sixty days off, 40 more. Sixth: `regular` every eighth day, which the comeback bonus always doubles.
2. **One workout**, in new `Sources/IronroadCalibration/Rehearsal/`: score with `Projection.Accumulator`, forge with `Kinetics.forge`, roll with `SessionRewardDraws.draw`. Copy no number `IronroadCore` holds. What forges is the rise in earned plus muscle-memory XP: `lastWorkoutScoringResult` leaves out the comeback and drink factors.
3. **Rules and switches.** Today's rules, then the gear rules (`GearPacing.options[1]`; its outfit roll is private, so write it again). Midgame and maxed players change over as their window opens. Under each: nothing switched on; comeback, neglect and brewing alone; all three. Same luck throughout. Set `neglect` on a copy of each version.
4. **Purse.** One shopper never buys. Another, after each workout, buys the dearest piece in `ShopStock.stock` that they can wear, lack and afford. Under the gear rules, a third also finds outfit pieces there, early to late grade at tiers one to three (give `stock` an `items` argument that defaults to the catalogue): that pace was measured on finds alone. Until `prices` joins, its table is one named input.
5. **Finds.** The longest run without a lamp, without gear, without anything. Potions found and usable: nothing uses a Bonus XP Potion yet.
6. **Report.** `ironroad-rehearse --output <new-file>`, modelled on `ironroad-gear-calibrate`, writes `qa/calibration/career-rehearsal/report.md` from 100 seeds a player.
7. **Ollie's page**, `docs/analysis/<date>-career-rehearsal.md`, in plain English: the climb; what a workout earns and buys; when nothing is left to buy; the waits between finds; what each bonus is worth; what looks wrong. Recommend, never decide. No pass marks.

State every assumption and omission: fights, deaths, regions, repairs, cardio, pets, rubbed lamps, the Barbell's 5%.

By hand: a first hard workout is about 32,100 XP, so 8 Kinetics and 32 Move Points; under the gear rules, 2 and still 32. The 21 priced pieces cost 392 Kinetics; a pure lifter can wear 14 at most, for 240.

Tests: those figures; the same answer with any number of workers; coins forged equal spent plus left; with nothing switched on, workouts to 99 match `GearPacing.career` seed for seed under both rules; the returning player's comeback pays once, `regular`'s never; neglect pays the lopsided player nothing before workout 101; no bonus moves a drop roll; a stale report fails, as in `GearPacingTests.reportIsCurrent`. Under a minute. The Linux image holds `qa/calibration`, not `docs` or `design`.

## Rulings (made for Ollie by Claude; they settle the open points, and Ollie may overrule any of them later)
- If the gear branch has joined your base, use its simulator where it is and copy nothing.
- How is each player named on the card modelled? **As item 1 of the brief says: the training styles already measured for the gear report, cut into windows. The lopsided player skips squat, deadlift and leg press for 100 workouts, then trains them.** (The card names the players but does not define them. Reusing the measured styles keeps the two reports comparable, and someone who never trains the skipped muscles would hardly show the neglect bonus at all.)
- How does a shopper behave? **One never buys. Another buys the dearest piece they can wear, lack and afford after every workout.** (Nothing is on record. The two extremes show the whole range without inventing a habit.)
- How long is a workout, for measuring the seven-day gap? **One hour, and half an hour for the `short` style.** (The styles are described that way, and the gap runs from the end of one workout to the start of the next.)
- What result counts as a pass? **Nothing yet. The report gives figures and no verdict.** (No target is on record, so any pass mark would be an invented number.)
- Report each of these under `decisions_applied`, so they can go on the decisions page.

## Decisions already on record, with their sources
- Count progress in workouts, never days, and show the lucky and the unlucky tenth as well as the middle. (EP2, EP7 and EP12, docs/product/2026-09-10-equipment-led-progression-and-loot.md)
- One balance pass by versioned full-career simulations. Unresolved tuning stays visible and nothing is altered quietly. (docs/roadmap/2026-09-08-full-game-audit.md line 35; card qa-economy-balance)
- 4,000 final XP forges one Kinetic and the remainder carries. There is no target for a first workout. (docs/product/2026-09-10-kinetics-forging.md; EP14)
- The brewing ingredient odds, the sell prices with the four-times shop price, and what breaks the gap for the comeback bonus. (docs/product/2026-12-22-owner-answers.md, answers 3, 4 and 5)
- No stretch of rest pays the comeback bonus twice. The neglect bonus pays the higher rate only until the gap is back to ten levels. (D16 and D22, docs/product/2026-12-22-decisions-made-for-ollie.md)
- Gear option B: a set pays a quarter of today's XP with a smaller level bonus, and a full outfit multiplies lifting XP by 1.5 to 7. It goes on by default, and existing players start with nothing on. (Decision 40 and EP15 as recorded on card it-progression-contracts; docs/analysis/2026-12-22-gear-grade-options.md (gear branch); card it-lifting-outfits)
- Under the gear rules Kinetics follow the new, lower XP, while chest odds and walking still read today's XP before gear. (docs/superpowers/specs/2026-12-22-gear-engine-design.md (gear branch), "Calls made while building")

## What already exists (from the scout, read only: check it)
Nothing today joins workouts to coins, drops and the shop under the current rules.

- Sources/IronroadCalibration/CalibrationRunner.swift:185-200 adds up Move Points and Kinetics over a career, but on old version 2 scoring and with nothing to spend them on. Do not extend it.
- On origin/claude/keen-dirac-1qeos2 (tip 1753757d), Sources/IronroadCalibration/Gear/GearPacing.swift has the training styles, a seeded career loop, a parallel runner and gear option B. GearPacingReport.swift, Sources/ironroad-gear-calibrate/Entrypoint.swift and GearPacingTests.swift show how the report, the command and the stale-report test are done. GearEngineCareerTests.swift on the same branch checks that the real engine gives the same careers. The simulator files use nothing from the gear engine, so they can be copied alone.
- Public functions to call: Projection.Accumulator (Sources/IronroadCore/Projection.swift:38), Kinetics.forge (Kinetics.swift:18), SessionRewardDraws.draw (SessionRewardDraws.swift:29), ShopStock.stock (Shop.swift:143), Comeback.earned (Comeback.swift:44), NeglectBonus.xpToCloseGap (NeglectBonus.swift:76), GearDropTable.builtInWithIngredients (GearDrops.swift:51), ItemRecipeBook.builtIn (ItemMixing.swift), ItemDrinking.boostMultiplier (ItemDrinking.swift:10).
- The Linux image holds qa/calibration but not docs or design. To run it: swift run -c release ironroad-rehearse --output qa/calibration/career-rehearsal/report.md

## What a Mac still has to do afterwards (list it in your notes, corrected if you changed anything)
- The card's playtest half: real workouts, buying and fighting on a signed phone. The report does not replace it, so the card stays open after this piece.

