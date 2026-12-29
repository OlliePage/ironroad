# Lane `whetstone`: a rare stone that doubles one skill's XP until half a level is paid

Node: `it-charged-items`. Migration: next free. Start once lanes `brews` (same loot files) and `account` (its table list) are joined. Server half only, behind `IRONROAD_WHETSTONE`, `"false"` in `fly.toml`.

Decided:
- It doubles earned XP only; lamps, potions and bonus events pass through and use no charge. Every stone holds half a level. No 3x tier. The player picks the skill, and stones can be won again (`ironroad-app-spec.md` 615-672, "Settled 2026-09-06").
- A stone is never guaranteed, and its odds need rules of their own (`docs/product/2026-09-10-equipment-led-progression-and-loot.md`, EP2 and line 68).
- After a correction, used things stay used and unopened loot is judged again at the new size (grill decision 4).

Chosen here, each in one named place:
- Half a level is measured when the stone is used, from the level shown then, rounded up: 413,472 XP at 94.
- One stone at work per skill. A second is refused and stays in the bag. Refused at 99, like a lamp.
- One roll wherever a session rolls its other loot. Chance = that award's earned XP before Energy, all skills together, ÷ 13,034,431.
- Muscle memory is not doubled. Worn gear and the neglect rule count as ordinary XP.

1. **Rules.** `IronroadCore/Whetstone.swift`: charge, odds, bonus (the smaller of charge left and XP to match), award id `whetstone:<use>:<source>`, request and response types.
2. **Item.** Catalogue row `whetstone`: ledger-side, sells for 0, not in the shop, its own `ItemKind`. Leave the row as SQL too: the content file is binary. The Item log lists it only once found, as `brews` does with `retiredIDs`.
3. **Switch.** A state row, as the comeback has. Off stops new finds and new uses; a stone at work keeps paying.
4. **Using one.** Copy `SQLiteLampStore`. Table `whetstone_use` (request id, skill, level, charge, left, finished at), with a partial unique index allowing one unfinished stone per skill. `POST /bag/whetstones/use`; `GET /bag/whetstones` lists stones at work and what each session was paid.
5. **Paying.** Beside both calls to `writeSkillPetDrops` (`SQLiteStores.swift`, and `recordSessionRewards` in `SQLiteDerivedAwardStore.swift`), before the outcome is finished. XP to match = the session's earned XP in that skill after Energy, with the weekend, comeback and drink factors divided out. Write a granted award dated by the server's clock; in the workout commit, defer Energy history as its own award does.
6. **Ledger title** "Whetstone" in `SQLiteSkillLedgerStore.fallbackTitle` and `SQLiteEnergyHistoryLedger`, which know only lamps.
7. **Finding one.** In the same two places, store roll, chance and base XP in `whetstone_roll`. Teach `reconcileUnopenedSessionDrops` to read it, scaling the chance by corrected base over stored base, and run it again for that session. Seed the roll from account and session id; for an activity, from its paying records like its other loot. Never touch the nine-row session table.

If time runs short, leave out 7: an operator can grant a stone.

Tests:
- Switch off: rows and payloads exactly as before.
- Charge running out mid-session pays what is left, then finishes.
- Weekend, comeback and shake together use only the plain award's charge; half Energy halves the bonus.
- Replay, edit, deletion, Energy check: no second bonus, none removed. A failed commit pays nothing and spends no charge.
- Retry, changed body, not held, busy skill, level 99, two users.
- Pets, neglect and Kinetics do not move.
- An unopened stone survives an unrelated replay; a deleted workout's does not.
- A receipt whose level-up came from the bonus passes `validateWorkoutOutcome`, which installed phones run.

## New since this brief was written (read before you start)
- Lanes `brews` and `account` are joined. The shake's factor is `readDrinkFactors` in `Sources/IronroadPersistence/SQLiteItemDrinkStore.swift`; the comeback's is `readComeback`; both live in the joined branch now, and every path above that names a lane's checkout means the same file in yours.
- Every player route goes through `PlayerRoutes` in `Sources/IronroadServer/WebhookRouter.swift` (`players.get(…, .scope)`, then `caller.user`). A new route raises the count in `PlayerRouteAccessTests`. A new store that a write needs also goes into `writeStores` and `OperatorSummaryTests`.
- Every new table needs a line in `AccountTableManifest.tables`; a new column on a shared or special table must be named there too.
- An item's place in the log, its examine text and its rarity are columns of the content file since lane `items`. Keep your row as SQL that can run twice, because Git cannot merge the content file.
- Runs, rides and swims now hand over loot of their own (`v87-activity-chests`): see how `SQLiteDerivedAwardStore.recordSessionRewards` and the activity chests roll before you choose where the stone is rolled.

## Rulings (made for Ollie by Claude; they settle the open points, and Ollie may overrule any of them later)
- The 10 September document says building the Whetstone "remains deferred". Build it now? **Build the server half now, switched off. Ollie says when it goes live.** (His 22 December instruction is to deliver, and nothing reaches a player while it is off. The odds are tied to XP, so they stay in proportion if gear or early XP change later.)
- Is half a level measured when the stone is won or when it is used? (question 31) **When it is used, from the level shown at that moment, rounded up to whole XP.** (The spec says to "hold it for the 97 push", which only makes sense if the amount is set on use. Lamps are priced the same way. Each use stores its own charge, so a change touches only later uses.)
- What are the odds, and where do they sit in the drop table? (question 31) **One roll wherever a session rolls its other loot. The chance is that award's earned XP before Energy, all skills together, divided by 13,034,431.** (This is the recorded curve without the guaranteed end that EP2 withdrew. It averages one stone per 13 million XP: 1 in 2,607 for a 5,000 XP session, 1 in 652 for 20,000. It adds about 3% XP on average at level 94. Each roll stores its odds, so a change touches only new sessions.)
- May two stones work on one skill at once? **No. The second is refused and stays in the bag. Different skills may each have one at work.** (Two at once would triple the XP, and the spec rules out a 3x tier.)
- Do the weekend, comeback and Creatine Shake boosts count as "bonus events and potions"? **Yes. Divide them out before matching. Worn gear and the neglect rule count as ordinary XP.** (The spec says bonus events and potions use no charge, but the code multiplies them into earned XP. Neglect works by lending a skill a higher rate, so there is no separate factor to remove. This only changes how fast a stone pays, never how much.)
- Is the muscle-memory bonus doubled too? **No.** (It is kept in its own ledger, apart from earned XP, and is already a bonus. This also only changes how fast a stone pays.)
- Which sessions count? **Every session first scored while the stone is at work and earning XP in that skill: gym workouts, recorded activities and mindful minutes.** (The player may pick any of the 15 skills, so a Prayer or Endurance stone must be able to pay. Gear and the shake also go by when a workout is first scored.)
- What happens if a paid session is later corrected or deleted, or an Energy check changes it? **The bonus and the spent charge both stand.** (Used things never replay (decision 4). A stone can never pay more than its half level, so nobody gains or loses by it.)
- May it be used on a skill already at level 99? **No. Refuse it, as a lamp is refused.** (There is no next level to take half of, so the stone would be wasted.)
- Can an unused stone be lost in a knock-out? **Treat it as lamps are treated today, and let Ollie look at the rule before switch-on.** (A knock-out keeps the three items that sell for most. Lamps sell for nothing, so they are left behind first and rot first. That is harsh for a prize this rare. A stone already at work has left the bag and is safe.)
- Report each of these under `decisions_applied`, so they can go on the decisions page.

## Decisions already on record, with their sources
- It doubles earned XP only. Lamps, potions and bonus events pass through untouched and use no charge. (ironroad-app-spec.md:658, under "Settled 2026-09-06 (Ollie)")
- Every stone holds half a level of bonus XP, whatever its rarity. (ironroad-app-spec.md:663)
- It only ever doubles. There is no rarer 3x tier. (ironroad-app-spec.md:667)
- The player picks the skill. (ironroad-app-spec.md:639)
- It is used up, can be won again, and can be held for a later push. (ironroad-app-spec.md:627-633)
- It gets likelier as the grind grows, on a curve measured against the XP of level 99 (13,034,431). (ironroad-app-spec.md:643-652. EP2 later withdrew the part that made it certain.)
- No drop is ever guaranteed, and Whetstone odds need rules of their own. (docs/product/2026-09-10-equipment-led-progression-and-loot.md:36 (EP2) and :68)
- After a correction, opened and used things stand, and unopened loot is judged again at the corrected size. (docs/product/2026-09-06-grill-session-decisions.md:66-67 (decision 4))
- A retry or correction never creates a fresh roll. (docs/product/2026-09-10-equipment-led-progression-and-loot.md:114-115)
- Granted XP never moves the pets or the neglect rule. (ironroad-app-spec.md:806)

## What already exists (from the scout, read only: check it)
Nothing of the Whetstone itself exists: no item, table, route or screen. In Sources/ the word appears only in the calibration tool, which leaves it out (Sources/IronroadCalibration/CalibrationManifest.swift:135).

What it would copy is already there:
- Using an item for XP: Sources/IronroadPersistence/SQLiteLampStore.swift:34, route Sources/IronroadServer/WebhookRouter.swift:2552, rules Sources/IronroadCore/Lamps.swift.
- The only two places a session pays its rewards: Sources/IronroadPersistence/SQLiteStores.swift:910 and Sources/IronroadPersistence/SQLiteDerivedAwardStore.swift:349.
- Rolls stored with their odds and judged again on replay: Sources/IronroadPersistence/Database.swift:2564, Sources/IronroadPersistence/SQLiteStores.swift:1614, Sources/IronroadPersistence/SQLiteProjectedSessionDrops.swift:19.
- The weekend and comeback stamps to divide out: Sources/IronroadPersistence/SQLiteBonusWeekendStore.swift:107 and Sources/IronroadPersistence/SQLiteComebackStore.swift:105.
- The shake's factor, on master since: readDrinkFactors in Sources/IronroadPersistence/SQLiteItemDrinkStore.swift.
- An operator command that can put any catalogue item in a bag: Sources/IronroadPersistence/SQLiteOperatorItemGrantStore.swift.

## The picture still to be painted
`Item_whetstone`, for `Apps/Shared/SkillAssets.xcassets/Items`, 768 x 768 with a transparent
ground, lit from the upper left like the lamps and the kit:

> One worn hand whetstone, lying at a slight angle, its long side running from lower left to upper right. A blunt,
> oblong bar of blue-grey slate, about four times as long as it is thick, its corners rounded and its top face hollowed
> by years of blades. Three or four pale scratches run along the hollow. Its lower third is bound in a dark leather grip,
> held by two bands of the game's own bronze (#8B6A35), with a short loop of cord at the end. A thin, warm gold light
> (#FFE93F, softened) lies along the hollow, as if the edge just drawn over it had left it there: the one sign that it is no common
> stone. Painted as the lamps are, thick dark outline, few flat planes of colour, no writing, no sparks, no blade, no
> hand, no shadow on the ground. It must still read as a whetstone at 44 points, beside the Greater Lamp.

When it is in, strike `whetstone` off `Tests/Allowlists/catalogue-art-gaps.txt`.

## Built on 28 December 2026
Both halves are built. The server's is `Whetstone.swift`, `SQLiteWhetstoneStore.swift` and migration `v110-whetstone`.
The app's is Use on the stone's menu in the bag, a sheet that asks for the skill, the charge left on the skill's page, and
a line for each skill it paid on the workout's result and in the Log (`WhetstoneBook.swift`, `PhoneWhetstoneSheet.swift`).
It is on in `fly.toml`: Ollie, 28 December 2026, "if it's merged and deployed, it should be switched on by default, and that
applies to every feature" (`docs/product/2026-12-28-owner-answers-train.md`). This replaces the first ruling's "switched off".

The XP Forecast counts a stone at work: every planned session's XP, levels and dates hold what it will add until it runs
out, the session's page says how much of its XP that is, and a day already done counts it too. In TRAIN a workout's figure is
its own XP, as on its result, where the stone has a line of its own.

Two things differ from the steps above. A find is written straight into the session's shut box, because running the whole
reconcile again there would have taken away an outfit found in the same session; later corrections do judge it again from
`whetstone_roll`. And the Watch cannot use one: its key may not call the route.

## What a Mac still had to do when this was written
- A "use" button on the stone in the bag and a skill picker. Model: Apps/iOS/PhoneLampSpendSheet.swift.
- The stone at work and its charge left, shown on the skill page.
- A line on the workout result saying what the stone paid. Read it from GET /bag/whetstones, because installed phones refuse new fields on the result itself.
- The painted picture, asset name Item_whetstone. Until then both apps draw a plain box, and the item needs a line with a reason in Tests/Allowlists/catalogue-art-gaps.txt.
- The release note line, on the day it is switched on.
