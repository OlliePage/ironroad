# Decisions Claude made for Ollie, from 22 December 2026

**Status:** made by Claude, not by Ollie. On 22 December Ollie wrote: "use your initiative. I'm the
end-customer. you need to take ownership and deliver". These are the choices made under that instruction.
Ollie can overrule any of them by number. What Ollie decided in person is in
[Ollie's answers of 22 December](2026-12-22-owner-answers.md).

| # | Choice | Why | To undo it |
|---|---|---|---|
| D1 | The eight lift pictures held back for small drawing faults go into the app. | Ollie approved their look on 19 October, and said on 28 September "lets get this onto the app and we can improve later". | Remove the eight image sets (`docs/art/decision-log.md`, AD-047). |
| D2 | Hitpoints is one of the Watch face stats. A new Stats slot still starts on Total level. | Every other skill was there, and a placed slot must not change under anyone. | `docs/superpowers/specs/2026-10-05-nt-watch-stat-complications.md` |
| D3 | Eight older drafts are closed and their branches kept. | Each was replaced by later work or by a later decision of Ollie's. | Reopen the pull request. |
| D4 | An indoor bike's own distance earns no XP. The ride scores from power, then heart rate, then time. Rides already recorded keep their XP. | A tester's gym-bike ride paid 38,000 XP. Ollie's pricing was already 25 km/h outdoors or 150 W indoors. | `ActivityScoring.scoredDistance` |
| D5 | At Prayer 60, aura sight adds a creature's resistances only. | Its strength is already on every card (question 26). | `AuraSight` |
| D6 | Signing in with Apple works as set out in the [design](../superpowers/specs/2026-12-22-sign-in-design.md), its ten choices included. Only people Ollie lets in can join (questions 16 and 23). | It is the least to guard, it stays off until used, and Ollie's own record never moves. | Change a numbered choice in the design. |
| D7 | Erasing an account is immediate. The server's own snapshots go after 14 days, and any copy made by hand within 30 (question 17). | UK data protection law expects a deletion request to be met within a month. | `docs/operations/account-data.md` |
| D8 | Someone who comes back after an erase starts again like any new player (question 18). | Decision 7 of 6 September: everyone starts at level 1 with one recent session. | `pl-hevy-per-user` |
| D9 | Ollie runs exports and erases by command at first (question 19). AI assistants never see friends' records, or a copy of the live database once a friend is on it. *Changed the same day: Claude could run them before.* | Apple does not let Health information go to another company, even with permission, unless it gives the person a health service. The in-app button comes with sign-in. | `docs/operations/account-data.md`, and the [privacy policy](2026-12-22-privacy-policy.md) must then name the assistant |
| D10 | A friend's Hevy key with five-minute checks is enough; no webhook to set up (question 22). | It was the suggestion on record, and the checks already work. | `pl-hevy-per-user` |
| D11 | Nothing worn slows skill decay, the level-99 capes included (question 29). | Ollie's newer ruling of 3 October. | `it-equipment-ladder` |
| D12 | The Bonus XP potion waits for the next gym session, so a short walk cannot use it up (question 33). | It was the suggestion on record. | `it-potions` |
| D13 | The Lowlands is lowland moor, tier 1 (question 38). | Its den is the Moor Bandit's. | `Journey.Constants` |
| D14 | The Lowlands campfire stays two stops from the boss (question 39). | It is painted on the map. The three-stop rule still holds for every later region. | `fi-bosses` |
| D15 | If a walk passes a den and then a campfire, and the den's fight is lost, the traveller still wakes at that campfire. | The player paid for the whole walk, and the world contract (8.3) goes by time. | `Journey.standing` |
| D16 | No stretch of rest pays the comeback bonus twice. If a doubled workout's time is corrected, the next gap is measured from where the paid one ended. | Refusing the next return outright could cost someone a fair bonus over a five-minute correction. | `Comeback.earned` |
| D17 | A win counts for good, even one from before this change. Whoever beat the Anvil while testing will find it dead once the server is updated. | Ollie's answer 2 has no exception, and a second kill would pay its loot twice. | `fightBossDefeated` |
| D18 | A beaten boss's stop stops being a button, and the opened map says "Boss beaten". The marker keeps its look. | A stop that silently ignores a tap reads as a fault. New art waits for Ollie. | `ParchmentMapProjection.detail` |
| D19 | If the same boss ends another region, it must be beaten there too. | Each region needs an ending of its own; the bestiary already knows the boss by then. | `Journey.Constants.regionBosses` |
| D20 | From scoring version 8, a player's own exercise earns XP if it has a row in the authored table. With no row, only its loaded sets earn: weight and reps, or weighted bodyweight, for a muscle that has a skill. | Without a row nobody has checked it, and a stretch or a home bike would have paid thousands of XP. Loaded lifting is safe to price as it stands. | `HevyExerciseTemplate.scoring(under:)` and `docs/operations/content.md` |
| D21 | When a player's own exercise is changed so that it no longer trains a muscle, its past workouts keep the split they had. | Refusing the whole re-read, or wiping the split, would punish old workouts for an edit made today. | `SQLiteLiftingReattribution` |
| D22 | The neglect bonus pays the average's rate only until the gap is back to ten levels. The rest of the session earns at the muscle's own rate. | The spec says "until it closes the gap". Paying the high rate to the end made one long session worth more than two shorter ones. | `NeglectBonus.xpToCloseGap` |
| D23 | A phone that has never been asked for sleep access starts with Sleep recovery off, even if a backup says it was on. | Left on with no access, it would count no sleep at all, so Energy and XP would drain away. | `SleepRecoverySettingPolicy` |
| D24 | A plain or Thick Whey Shake cannot be drunk: it is refused and stays in the bag. | No effect is on record for either, so drinking one would only waste it. | `ItemDrinking` |
| D25 | Deleting the workout that used a creatine shake does not give the shake back. | The record is kept, so a refund can still be added later. | `SQLiteItemDrinkStore` |
| D26 | The item log lists the Preservation Potion only for a player who has found one. | It no longer drops, so nobody else could ever fill its place. | `log_when_found` in the content file |
| D27 | The item log lists Whey Shake, Lump of Whey and Creatine Salts only once found. The shakes that mixing makes have no place in it yet. | The ingredients cannot drop until mixing is switched on. The log counts what was found, and a shake is made. | `log_when_found` in the content file |
| D28 | Skill Grid Fragments keep dropping exactly as now. | Ollie put fragments aside on 4 October and has not said to stop them. | `SessionDropTable.default` |
| D29 | The bestiary goes in the Log's Collections tab, beside Item collection and Pets (question 40). It stays hidden while the world is closed. | Those two already hold what you have found, and so does this. | `fi-compendium` |
| D30 | The bestiary's creatures stand in a fixed, mixed-up order. | The server lists the nine bosses first, so its order would show which silhouettes are bosses. | `BestiaryPresentation.place(of:)` |
| D31 | From the first meeting a creature's card also shows its kind, tier, whether it is a boss, resistances, hit points, accuracy, defence, Max Hit, the names of its moves and your record against it. "?" stands for what is not known yet. | The server already sends them, and the fight names each move once it lands. | `BestiaryPresentation.Card` |
| D32 | The welcome's four Apple Health switches start off. | Its design had them all on, but UK law does not count a choice made in advance as consent to use health information. | `FirstRunHealthChoice` and the welcome's design |
| D33 | The health report leaves out workouts from before Hevy was connected, and says how many (question 13). | It was the suggestion on record. They are never brought in, so they are not missing, and they had kept the report red since September. | `SQLiteMonitoringStore` |
| D34 | The server calls a free heartbeat service, which emails Ollie when the calls stop (question 14). | It was the suggestion on record, and nobody outside needs a key. Nothing is called until Ollie sets the address. | Take the address away (production runbook, section 9). |
| D35 | Ten or more quiet days are a warning, not an alarm, while Hevy is answering and nothing was missed. A replaced phone counts as one failed notification, however many it lost. | A holiday or a new phone would otherwise send the email. | `MonitoringEvaluator`, `SQLiteMonitoringStore` |
| D36 | An Apple Health outing may read up to one second longer than its own start and end. The extra is cut off and never paid; anything longer is refused. | Times cross to the server rounded to the millisecond, so nearly half of all unpaused outings since 2 October were refused by a hair. | `HealthActivities.activeTimeAllowanceSeconds` |
| D37 | A Watch workout known only by its length waits up to an hour for its heart rate before it is scored. | Length alone pays half, and the first score stands. | `HealthActivityAdapter.heartRateWaitSeconds` |
| D38 | Outings refused since 2 October are sent once more. Visits from the Roadwarden missed meanwhile stay missed. | The XP was earned, and the fault was ours. | It cannot be undone once an outing is scored. To stop it before then, leave `HealthActivitySecondTry` out of the app. |
| D39 | An Apple Health result that comes a day or more after the session ended sends no notice and shows no banner. It waits unread, behind newer results. | Twenty old walks can arrive at once, each with its own notices. This is an exception to Ollie's decision of 22 September that results are the same whatever app recorded them: a late Hevy workout is still announced. | `WorkoutOutcomeNotices` |
| D40 | The seven Elite diary rewards are Barbell Vest, Twin Bell Gloves, Chalk Cape, Marathon Leggings, Mountain Hood, Sea Glass Necklace and Lotus Ring. | Ollie asked on 24 September for simpler names that are still interesting. | `item.name` in `content/ironroad-content.sqlite` |
| D41 | In the diaries an indoor ride ticks "Log a ride." and nothing else. When Apple Health marks a ride as indoor, other copies of it are treated the same. | An indoor bike's own distance is no measure (D4). | `DiaryOutings.markingIndoorCopies` |
| D42 | A ride averaging over 60 km/h does not count in the diaries. | It is more likely a drive or a bad recording. | `DiaryRules.maximumCyclingMetresPerSecond` |
| D43 | The Prayer diary counts the minutes a sitting was paid for: a day's first hour in full, the next half hour at half, nothing after that. | The server holds the XP of each sitting, not its length. | `DiaryOutings.mindfulSitting` |
| D44 | When several tiers of one diary finish together, the lock screen gets one notice, for the highest. This holds for every diary. | Publishing a new list judges all history at once. | `enqueueDiaryTierPushes` |
| D45 | The four Armoury weapons that workouts drop now have a line of description each. An item whose rarity nobody has recorded shows none, and the app does not guess one. | The four had no words of their own when examined. A guessed rarity would read as a ruling of Ollie's. | `examine` and `rarity` in the content file |

## From the October TestFlight reports

Made by the session that fixed the reports, under the same instruction.

| # | Choice | Why | To undo it |
|---|---|---|---|
| T1 | An achievement's sheet shows only sets that would earn it, opens at half height, and a finished row keeps the set beside its date. | The report asked what would earn it, not what falls short. | `DiaryGuide` |
| T2 | Levels that older results missed show when the result is opened. No notification goes out about them now. | They were reached weeks ago. | `restoringProgressionBeforeAward` |
| T3 | A walk recorded only in Apple Health does not finish a planned gym day. A swim finishes a planned swim. | A walk to work should not cancel an evening session. | `XPForecastService.settles` |
| T4 | A finished today can still take another session, and shows both what was earned and what is ahead. | People train twice in a day. | `XPForecastWeekModel` |
| T5 | Deleting an activity takes back its XP and any achievement it ticked. Kinetics already forged and loot boxes already opened stay. | Something already spent cannot be taken back fairly. | `activityIsDeletedSQL` |
| T6 | A page about an activity says a loot box is waiting and does not name what is in it. | Naming it would spoil the opening. | `ActivityReceiptPayload.findsSealed` |
| T7 | A loot box in the inventory opens into a sealed chest that needs one more tap, and the chest is drawn smaller inside a panel. | Nobody opens one by accident, and its buttons stay clear of the floating bar. | `PhoneSealedRewardPanel` |
| T8 | An exercise the player added in Hevy can win a rosette, and the page then names it. Barbell, dumbbell and machine versions of one lift share a record. | A rosette with nothing to explain it was the fault reported. | `LiftRecords` |
