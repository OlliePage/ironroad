# Rivals on the same road

31 December 2026 · Design for review · No changes to play or saved accounts

**Rook chooses his training. Ironroad scores it.** You meet at the same skill levels. From that moment your training and luck decide how your paths diverge. A month in, you might have the better squat and he might own the gloves you wanted. Open his Gear page, tap the gloves and see the workout where he found them.

## What needs attention

Eight screenshot reports, all attachments read, no crash reports. The four newest came from build 3687. The [version 74.1 app](https://github.com/OlliePage/ironroad/commit/5cff0767a) and [server](https://github.com/OlliePage/ironroad/commit/abd42e3c2) still contain the paths below. Apple listed build 3689 in internal testing. This review compares source and release ancestry. It does not certify the screens on a device.

| Report | Decision | First check |
| --- | --- | --- |
| Gear and identity, 3687 · `81892f8e58bc` | Correct the starting state, progression and portrait together | Check both first meetings and all 11 slots, offline and after loading |
| Levels, 3687 · `239034a0c035` | Fix the shared Friends layout | Conditioning, Hamstrings and Flexibility at 1 and 99 |
| Skills, 3687 · `7acc60ba4dcd` | Remove the figure from the Power line | The line still opens the guide |
| Forecast, 3687 · `f1128b9fd16e` | Add rival training and possible meetings | Show a solo day, a shared opportunity and a confirmed session |
| Phone frame, 3677 · `c4dcac453d45` | Continue [#850](https://github.com/OlliePage/ironroad/pull/850) | Its head `8354c619b` is absent from 3689 |
| Train space and search, 3675 · `e4b3cf0a41fb`, `83b44f8b5aef` | Covered by [#844](https://github.com/OlliePage/ironroad/pull/844) in 3689 | Check Cancel and selection from a long list |
| Workout logo, 3674 · `065392764e11` | Covered by [#839](https://github.com/OlliePage/ironroad/pull/839) in 3689 | Check the recording source against the receipt |

References below use [the reviewed tree](https://github.com/OlliePage/ironroad/tree/9d66acb9e). Report keys are prefixes of SHA-256 over compact UTF-8 JSON arrays of app ID, build string, comment and ordered attachment hashes. The full index, images and Apple identifiers stay private.

## 1. One rulebook for both careers

### What to keep and what to change

- [RivalCareer.swift, lines 14, 30–54 and 66–72](../../game/sources/IronroadCore/Train/RivalCareer.swift) selects the final outfit, converts supplied levels into starting XP and splits a daily amount across a muscle group. [RivalWardrobe.swift, lines 8–45 and 98–123](../../game/sources/IronroadPersistence/RivalWardrobe.swift) puts those items into real wagerable stock. Hiding the list would still let somebody win Blackiron.
- [RivalCalendar.swift, lines 35–55 and 89–123](../../game/sources/IronroadPersistence/RivalCalendar.swift) already supplies the player's current skill levels. Keep that one-time match. It also supplies past weekly earnings. [RivalTraining.swift, lines 54–124](../../game/sources/IronroadCore/Train/RivalTraining.swift) turns a target into daily XP. Two people could do different work and still be pulled towards the same weekly score.
- [RookWorkout.swift, lines 42–67](../../game/sources/IronroadCore/Train/RookWorkout.swift) builds practice turns from the human's previous sets. A new pair may have none. Matching the player's levels does not establish Rook's previous sets.

### The first meeting

| When the rivalry starts | Rook's opening skills | Rook's opening gear |
| --- | --- | --- |
| Both start together | Level 1 in all 15 skills, total 15, Power 1 | All 11 slots empty |
| An existing player meets Rook | Match each of the player's 15 current skill levels once. The same levels give the same total and Power | All 11 slots empty, even if the player wears a full outfit |
| They meet again | Use Rook's saved progress, including any fading | Use Rook's own saved equipment |

Take the snapshot in the transaction that first activates the rivalry. A preview, a deferred invitation or an unopened profile must leave it unset. Use [SQLiteFriendStore.levels](../../game/sources/IronroadPersistence/SQLiteFriendStore.swift) lines 88–93 at that instant, including current decay. A player whose Power is 30 and best is 34 meets a rival at Power 30. Derive Power and total from the individual levels. Matching only a total could swap a strong runner for a strong lifter.

Keep [the existing level conversion](../../game/sources/IronroadCore/Train/RivalCareer.swift) at lines 30–34. Each skill starts at the XP threshold of that level. This is an opening balance. No fractional progress, earlier bests, workout history, kit, wallet, drops, personal records or current season earnings transfer. Never pay a reward for setting the baseline. A retry on a second device, rename, resume, difficulty edit or new season cannot repeat it. From then on each earns progress independently. Ordinary clothes have no item ID, bonus or stake value.

Give them something they can do together straight away. Offer **Train together** without a stake. A first lift establishes each participant's own baseline. Show their sets side by side. If a comparison requires missing history, show “First session together” and save the baselines. No invented previous set, prize, verdict or advance on future training. On later visits he can ask to beat his own last set.

### From intention to result

| Decision | Rook controls | The shared game controls |
| --- | --- | --- |
| Plan | Which days to train, when to rest, whether to lift, run, ride or row | Valid activities, workout limits, eligibility and recovery |
| Perform | Exercises, sets, load, reps, distance, pace, breaks and stopping early | Which work counts, effort, XP split, energy cost and personal bests |
| Progress | Which earned kit to wear and how to respond to fatigue | Equip requirements, modifiers, level thresholds, fading and rewards |
| Compete | Whether to take an available meeting or offer an eligible stake | Weekly allowance, settlement, transfers and receipts |

Use a computer-controlled training policy with its own history. Choose a first session suited to the opening skills. Start gently when both are novices. Increase a load after completing the planned reps, hold it after a struggle, shorten the next session or rest after a hard day. Let preferences and occasional missed sessions give him a recognisable pattern. Difficulty can change adherence and choice of challenge. It cannot change reward odds, multiply earned XP, copy a player's performance or force a close finish. There is no weekly XP target. Comparable frequency comes from comparable opportunities per qualifying session.

1. **Record the work.** Give each planned session a stable ID in the private rivalry. Record its real simulated outcome, including partial sets or an abandoned outing. Freeze Rook's own starting levels, worn items, body and recovery inputs, prior performances, time and rule versions. Keep fictional evidence out of Health, human activity tables, public leaderboards and human rewards.
2. **Use the player's scoring code.** Pass lifting inputs through [WorkoutScoring](../../game/sources/IronroadCore/WorkoutScoring.swift) and [Projection.Accumulator](../../game/sources/IronroadCore/Projection.swift) (lines 39–152, 674–789). For cardio, pass typed evidence through [ActivityScoring.score](../../game/sources/IronroadCore/ActivityScoring.swift) (line 125) and the ordinary derived award. Use the same target, eligibility, effort, Energy, gear, comeback and bonus rules. A rest day can recover Energy and allow fading. It earns no workout. Use the same [level curve](../../game/sources/IronroadCore/LevelCurve.swift) and [headline calculations](../../game/sources/IronroadCore/HeadlineNumbers.swift). The [career rehearsal](../../game/sources/IronroadCalibration/Economy/CareerYears.swift) at lines 231–252 and 285–315 demonstrates feeding simulated training into these rules.
3. **Roll independently.** Use [SessionRewardDraws](../../game/sources/IronroadCore/SessionRewardDraws.swift) lines 33–66 and [GearDropTable](../../game/sources/IronroadCore/GearDrops.swift) lines 60–103 with the same unmodified skill XP, activity, earned share and enabled tables. Use the same equipment, pet and chest eligibility and settlement for every applicable reward. Lifting outfits use [OutfitDraw.find](../../game/sources/IronroadCore/Outfits.swift) lines 63–135 with geared XP and Rook's own best lifting level. Draw separately from the player and from the schedule. No guaranteed first piece, daily grant, compensation for a miss or reroll for a duplicate. Apply the ordinary acquisition route to items that require a fight, craft or other action. Never substitute a workout drop.
4. **Make the result durable.** Save wins and misses, rule versions, item copies, before/after skill XP and reward sources atomically under account, career and session ID. The same session seen through a meeting, catch-up, retries and a later sync pays once. Separate competition points from career XP. Replace the daily XP split and first-practice funding shortcut with the same settled earnings, respecting [the existing wallet ledger](../../game/sources/IronroadPersistence/SQLiteRookWagerStore.swift) at line 98. A replay uses the original draws. A forecast pays nothing.
5. **Show the journey.** Season lists what Rook did, including rest. Open a session to see the recorded work, XP by skill, a level gained and anything found. Gear links a find back to its session. Mark anything he cannot wear yet as “In the bag”. Test actual equip requirements before giving effects or offering a stake. A shared workout can yield several finds, one find or none. The opponent's session never gives the human free XP.

For example, under the current [outfit rules](../../game/sources/IronroadCore/Outfits.swift) a qualifying lift worth 20,000 geared XP gives either participant a 15% chance of an outfit find. With the same inputs, a 0.09 draw wins and 0.62 misses. Neither result affects the other's chance. The example covers one reward path. Weapons and skill gear have their own draws.

### A workout together

You choose Push. Rook decides to come along. You both bench, but his own last session determines his opening weight. He finishes three sets of eight and calls it a day. You add a set of presses. Each log shows the actual sets, personal bests, per-skill XP, Energy change and finds. If Rook gets a pair of gloves, his Gear page says “Found after Push” and opens those sets. If neither of you gets anything, the workout and level progress still stand. The same Rook carries that history into the next meeting, his training alone and the next season.

### Protect existing players

Version the private career record. New careers have an empty kit in both the model and store. A saved career needs an explicit upgrade because the wardrobe lives in `career_json`. Rehearse on a copy before rollout.

- For an untouched starter record with provable initial stock and no transfers, retire the seeded outfit alone. Preserve the original opening levels, even if the player has since improved. For played careers, preserve legitimately earned progress, records, results, meetings, balances, keepsakes and ownership. Rebuild from evidence where available. Never fabricate historic workouts from aggregate XP.
- Stop offering legacy starter pieces for new bets. Honour existing locked terms once. Keep every copy traceable through a wager, a return or a revoked source. Never take a player's winnings back. An ID alone cannot prove origin. Preserve ambiguous copies separately, out of wear and new stakes pending reconciliation. Keep an audit of the original state. Never reset a human account.
- Give a newly dropped rival barbell its own copy identity. The current `source` refers to a human equipment drop. Reusing it would risk revoking the new item or restoring the wrong copy. Keep wager returns, Stoker’s Gauntlets and the Plum Knot distinct. Test rollback with a reader that understands both records.

### Proof before release

- Begin together and verify 15 ones, Power 1 and no equipment. Defer on another account, train, then activate with uneven levels and a faded skill. Check all 15 current values individually, zero season earnings and empty slots. Advance each side separately, retry the introduction on a second device and cross a season boundary. Neither side should track the other.
- Feed a human fixture and Rook the same prior history, versions, dated workouts, Energy, worn gear and injected rolls. Require equal skill XP, fatigue, level crossings, Power, eligibility, odds and resulting items. Cover a first lift, a personal best, a short row with a target, a rest gap, a duplicate and a non-qualifying session.
- Change only the draws. Skill XP stays equal for that workout and finds can diverge. Change only reps, pace or prior recovery. Each result must match the player's scorer for that input. Change only the difficulty with work fixed. Awards stay identical. Repeat across paired seasons to check frequencies per eligible opportunity and reveal accidental extra rolls.
- Run interrupted saves, late sync, two devices, weeks away, pause, season rollover and two accounts. Verify one award per session, zero speculative rewards and no writes into the human's records. Include fresh and legacy versions of [RivalWagerTests](../../game/tests/IronroadPersistenceTests/RivalWagerTests.swift), which currently offers a Blackiron Cuirass on line 12.

## 2. Show the right person in the right place

**Skills.** Remove the 32 pt traveller from [PhoneSkillGridScreen.swift, lines 27–37](../../app/sources/iOS/PhoneSkillGridScreen.swift) and its equivalent in [PadSkillsPage.swift, lines 321–338](../../app/sources/iOS/Pad/PadSkillsPage.swift). Centre the Power line and optional best. Preserve the pet, guide button, fading treatment and total → Friends. Check a new account, a fallen level and a pet. Leave Equipment, the guide and Watch portraits alone.

**Gear.** [RivalProfileView.swift, lines 96–179](../../app/sources/iOS/Friends/RivalProfileView.swift) loads a paused run over a traveller portrait. Give the computer rival his own front-facing full body, hair to boots, with the face and work clothes of [the yard painting](../art/2026-12-31-rook-keepsakes.md). Keep that pose on cold load, offline and after downloading kit. The proposed front portrait needs art approval. Fit earned layers to the same body. Until a layer exists keep the base pose and name the worn item beside it. Never swap in the player or a running frame. Only show the Knot when held. Leave friends' sharing choices intact.

**Equipment slots.** Keep the full-body portrait beside the same linked board used on the player's [Equipment tab](../../app/sources/iOS/PhoneEquipmentScreen.swift) at lines 34–69, 489–570 and 733–805. Reuse the eleven `PhoneWornSlot` positions, `EquipmentRailLayer`, `PhoneWornSlotCard`, item art and the [stone surfaces](../../app/sources/iOS/EquipmentSurfacePrimitives.swift). Keep every socket visible even on the first day. The single head socket sits above cape, neck and ammunition. Weapon, body and shield run across the centre. Legs sit over hands, feet and ring.

- The 402 pt study uses a 236 × 262 pt board with 46 pt slots beside Rook. On narrow phones stack the portrait and full board in the scroll view before shrinking the slots further. Use [the iPad Equipment layout](../../app/sources/iOS/Pad/PadKitFigure.swift) in wider panes.
- Tap an empty socket for its name and “Nothing equipped”. Tap a worn piece for the item and its origin. A pair of gloves can open the workout that earned it. Show the blocked shield treatment for a two-handed weapon. Only worn gear fills sockets. Loose items, held stakes and visitor keepsakes stay separate.
- Read Rook's own loadout. Inspecting it cannot equip, drag, remove, sell or stake an item. Keep wager controls separate. Test all 11 empty, partially filled, full and two-handed states. A delayed response cannot display the player's gear or the last profile viewed.

**Levels.** [FriendsPieces.swift, lines 92–137](../../app/sources/iOS/Friends/FriendsPieces.swift) places two independent overlays in a name's area. Replace them with a dedicated 18 pt name row, 3 pt gap and a 30 pt row for the aspect-fitted icon and right-aligned number, with 5 pt padding. Use three columns, 6 pt gutters and at least 63 pt per tile including borders. Let the grid scroll before compressing it. If the longest name cannot fit, reduce columns and keep reading order. Pin the total above the resource bar. Check 320, 375, 402 and 430 pt phones and narrow iPad panes. Assert disjoint bounds for every name, icon and number, including level 99, on Rook and human profiles.

## 3. Let the player plan around Rook

**Home → XP forecast.** Give a training day an 8 pt plum diamond in a reserved strip below the existing figure. Keep the gold selection, green achievement, Power corner, missed mark and plus button. The diamond means “Rook trains”. Use the chosen rival name. Use “Rook trains” as the legend. Leave out the meeting counter. A month cell uses the same mark, with detail on selection.

| Selected day | What appears |
| --- | --- |
| Rook trains, player has nothing booked | Diamond and “Rook trains today” above Add to day |
| Player has two sessions and one is compatible | “Rook may join” on that session alone. Leave the other session unmarked |
| Rook has agreed to a joint session | “Training with Rook” against the confirmed session ID |
| Limit reached | Keep independent training dates visible. Omit suggestions for unavailable sessions |
| Rest, pause, deferral, missing or stale data | No invented attendance. Hide all rivalry decoration for an inactive rivalry |
| Past date | Use the completed session or confirmed meeting record. Remove predictions |

Today [RivalTraining.swift](../../game/sources/IronroadCore/Train/RivalTraining.swift) plans private weeks, while [LiveWorkoutStore.swift, lines 1196–1214](../../app/sources/Shared/Train/LiveWorkoutStore.swift) and [LiveRun.swift, lines 983–1010](../../app/sources/Shared/Train/LiveRun.swift) ask for attendance at start. Those are separate facts. Tie both views to the new session plan.

- Extend the owner's forecast with an optional projection of date, planned training, compatible session IDs, remaining weekly allowance, revision and expiry. Serve the week and month from the same read-only schedule. Only show dates the planner has resolved. Never expose seeds, draws, private stats or visitor rolls. A forecast read cannot advance the calendar, generate a prize, spend a meeting or lock a wager.
- Match on activity, availability, compatible routine and the real meeting rules. A forecast entry alone gives no entitlement. Revalidate at Start against [SQLiteRivalProfileStore.swift, lines 99–171 and 194–216](../../game/sources/IronroadPersistence/SQLiteRivalProfileStore.swift), including week, revision, cap, special visitors and row conditions. Preserve the first-session training option independently from scored matches. If the player changes the plan, recalculate suggestions. Unavailable company never blocks solo training.
- Use [the player's local day](../../game/sources/IronroadCore/XPForecastCalendar.swift) for display and the London week for limits. Resolve a dated session once, then map its instant into the displayed day. Refresh on edits, meetings, account changes, pause, expiry and week rollover. Discard late responses from the previous account.
- Check [week tiles](../../app/sources/iOS/XPForecast/XPForecastComponents.swift) at lines 241–322 and [month cells](../../app/sources/iOS/XPForecast/XPForecastSessionScreen.swift) at line 664 with the same date selected. Test DST, two devices racing for one place, multiple sessions, a renamed rival, offline fallback and an older server. The player's forecast XP and actual totals must stay identical with the overlay on or off.

## 4. Finish or verify earlier work

- **Frame.** The [current layout](../../app/sources/Shared/Orchestration/ShellLayout.swift) still defines a 7 pt outer margin at line 25. Use [the existing change](https://github.com/OlliePage/ironroad/pull/850) to extend the phone's backdrop and rail material to all four edges. Keep taps and words clear of the camera and home indicator. Check Home, Train search with the keyboard, an active workout and a return from the map. Preserve iPad spacing. Compare against the released build before closing.
- **Train.** [ChooserScreen.swift, lines 34–46 and 362–391](../../app/sources/iOS/Chooser/ChooserScreen.swift) puts the tally beside a 94 pt Start button. [TrainChooser.swift, lines 106–161](../../app/sources/iOS/Chooser/TrainChooser.swift) opens All routines with focus, results and Cancel. Keep the button reachable. Check visible rows, search past sessions, tick one, cancel and return to the previous scroll position. Compare with All exercises after the frame change.
- **Log.** [PhoneAdventureLogScreen.swift, lines 741 and 965–985](../../app/sources/iOS/PhoneAdventureLogScreen.swift) moves Ironroad into the recording metadata. Compare a native row, an import and an unknown source. The badge must never imply a prize and the detailed receipt must agree.

## Review order

Take the two independent layout fixes first. Resolve both first meetings, scoring and safe transition before offering new stakes. Review the front view in both empty and earned states. Build the forecast on the same schedule that produces Rook's workouts. Keep the earlier frame change separate. The checks above describe what an implementation must pass.
