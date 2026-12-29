# The release after December: what it holds, and what is still switched off

It is one branch, [#428](https://github.com/OlliePage/ironroad/pull/428). That holds everything in
[#426](https://github.com/OlliePage/ironroad/pull/426) after `a2e58c49`, the lifting outfits, bonus
weekends, and the switch-on of the extra XP, the comeback bonus and the creatine shakes that #426
built. It also holds `claude/watch-inventory-items`, the Mac's own work for this release: a page for
each item in the Watch's Inventory, totals on Achievements, and small faults in both apps.
**It is out**, on 23 December 2026: server v39 and TestFlight build 3608
([the record](2026-12-23-outfits-release.md)). Only the list of the two new diaries still waits to be
published. Each piece added its line below in the change that joined it.

## What is new for the server

| Change | Migration | Setting |
|---|---|---|
| The release checks have a key of their own, and one call answers them (`GET /operator/summary`) | none | `OPERATOR_API_KEY`, a secret, not set. Make it once, before the deploy, with section 4 of the [runbook](production-runbook.md) |
| Every player's route asks in one place who is calling. There is one player, so nothing changes for them | none | none |
| Two diaries, Cycling and Prayer. Rides count, and mindful time is read from Prayer awards already held | none | none; players see neither diary until the list is published |
| In every diary, minutes and hours round down, and one judging pass sends one notice at most | none | none; from the deploy |
| A diary goal still unmet never prints as met. The Log counts muscle memory earned inside a gym workout, and deleting a workout takes its unread result out of the inbox | none | none; from the deploy |
| The seven Elite diary rewards have simpler names. Rewards already claimed still count | none | none |
| A new item takes rows and a picture, no Swift. The four Armoury weapons gain descriptions | none; the content file goes to version 4 | none |
| Four lifting outfits multiply what sets earn, and a set by itself pays a quarter of today's XP. New workouts and activities are scored under version 9 ([the design](../superpowers/specs/2026-12-22-gear-engine-design.md)) | none | none; `IRONROAD_GEAR_ENGINE = "false"` is the emergency brake |
| Six surprise bonus weekends a year at 1.5 times the XP | none | `IRONROAD_BONUS_WEEKENDS = "true"`, in `fly.toml` |
| Extra XP for lifting skills that have fallen behind (the neglect bonus), XP for lifts players added to Hevy themselves, and a cap on one set far past your best. All three come with the outfits, and stay if the outfits are switched off | none | `IRONROAD_SCORING_VERSION = "8"`, in `fly.toml` |
| A muscle's page says when it is earning the neglect bonus, and an activity's working shows that bonus apart from the muscle's own level | `v88-activity-graded-levels`, one empty column | none |
| Fight rules v6: five prayers played as cards. A phone that has not updated keeps today's five, and fights are hidden from players | none | none. A server put back closes a v6 fight left open, without a death |
| Every player has an account, starting with the owner's, and keys of a player's own that nothing hands out yet. `list-users` shows only players with an account, and `grant-item` refuses any other id | `v86-accounts`, `v90-sign-in-keys` | `IRONROAD_SIGN_IN`, off; `IRONROAD_SHARED_KEYS`, on. `READ_API_KEY` must be set on the first start: the owner's account is made from it |
| The first session after a week or more away earns double XP, at most once every four weeks. The phone, the Watch, the receipt and the plan say why ([more](comeback-bonus.md)) | none | `IRONROAD_COMEBACK_BONUS = "true"`, in `fly.toml` |
| Whey and creatine drop from workouts and mix into shakes in the bag. Drinking a creatine shake adds 10% to the next lifting XP, and the Log names it. The item log has a place for each of the six items while mixing is on. Until a phone has the new build it can mix a shake but not drink it | none | `IRONROAD_ITEM_MIXING = "true"`, in `fly.toml` |
| Bonus XP Potions, which have dropped since September and did nothing, can be drunk from the bag. One doubles the next lifting XP, though never a workout the comeback bonus already doubles. The XP plan counts a shake or potion that is waiting | none | the same switch |

## On a Mac, before #428 is merged

Done on 23 December. After `e699dfff8` only tests, the release log, this page and the roadmap changed,
so the apps and the server are the ones that were built here.

1. **Both apps build**, and every app target also compiles without `DEBUG`, as the store build does.
2. **Every test that runs inside the apps passes**: 1,113 on the iPhone and 255 on the Watch.
   So do the four screen tests that a release waits for, the 5,535 package tests and the release
   scripts' own tests.
3. **Nine tests had to be put right first.** None of them showed a fault in an app or the server:
   - `ItemLogArtTests` keeps its own list of items without a picture. It still named four outfit
     pieces that have one now.
   - `WatchMasterContractTests` sent the Watch a second Energy snapshot with the same revision and
     another time. The Watch refuses such a pair, as it should, so the test's new layout never
     arrived.
   - `PhoneWorkoutHistoryPolicyTests` compared the Energy card's height at 99 and at 100, where one
     more line of its text wraps at a space. It also looked for Apple, which Vision reads as Aople.
   - `PhoneWorkoutPresentationTests` hid a page's title behind its own navigation bar and then looked
     for it.
   - `GearLedScoringTests`, `RepetitionCapTests` and `ActivityIngestIntegrationTests` compile on Linux
     but not with Xcode's newer Swift.
   - `HevyOutcomeCharacterizationTests`, which only runs on a Mac, compares every value a workout
     stores with a saved copy. The copy lacked the new `graded_levels_json` column, which is empty
     for a lifting workout.
4. **Looked at, in the pictures the tests take:** the loot box sealed, opened and opened before, on wide
   and narrow phones; mixing in the bag; the page of a new find on the iPhone; and, on the Watch, the
   Equipment page and the pages of the Leather Hood and the Ironbound Barbell. They look right.
   **Not looked at before the merge:** the Equipment screen's outfit total, a chest with an outfit
   piece in it, drinking a shake, the bonus weekend banner on Home, and a new find on the Watch.

The tests that tap through the iPhone app run on the branch or after the release, never in front of it
(runbook, "A release in 20 minutes").

## Order

Steps 1 to 4 and 7 were done on 23 December. Step 6, the two diaries, is the one left.

1. The December release is live: server v38 and TestFlight build 3607. Done on 23 December.
2. The economy has been measured with every bonus on together (`qa-economy-balance`). Done on
   23 December: a hard trainee's first level 99 comes after 293 workouts, inside the 260 to 365
   Ollie asked for, so no number changes.
   [What was found](../analysis/2026-12-23-economy-rehearsal.md) holds nothing up here.
3. The Mac's list above is done. Merge #428 with a merge commit, not a squash, so that GitHub closes
   #426 with it. Then follow
   "A release in 20 minutes" in the runbook on the merged commit. The Linux SQLite gate for the three
   migrations is done and isn't repeated: every storage test passes on the server's own SQLite,
   3.37.2 (23 December). Stage `OPERATOR_API_KEY` in section 4: the live checks in section 5 use it.
4. The server goes live before the app is uploaded, as in December; `make update-after-server` waits
   for it. This time the order also decides whether bike rides count: an older server refuses each ride the new app sends, and the phone never sends
   a refused ride again. So once this app build is out, December's server is no way back, whatever
   the rehearsal says. Nor is it once a workout has been scored under version 9: no
   earlier server can replay that player's history. Turn the outfits off instead
   (runbook, section 7).
5. To stop the comeback bonus, or the shakes and potions, turn its switch off. That changes nothing already
   paid. An older server is no way back from either: one from before December's takes the extra off
   again when it works XP out afresh, and December's own has no four-week limit on the comeback
   bonus (runbook, section 7).
6. Publish the new diaries last. Open Achievements once on the new app, so that past rides are sent
   first. Then run `python3 tools/content/content.py publish`, test server first
   ([the order, and how to take the diaries away again](content.md#the-cycling-and-prayer-diaries-rollout-order)).
   Add this line to What's new that day: "Two new diaries, Cycling and Prayer, each with a lamp for
   every tier you finish."
7. Done: What's new has an entry for this release in `Apps/Shared/releases.json`: 31 lines, dated
   24 December and labelled Server v39. No two entries may share a date, and December's went out on
   the 23rd.

## Built and switched off

The server half of each is built. The last column is what still keeps it from players.

| What players get | Switch | Before it goes on |
|---|---|---|
| An email when the server stops | `HEALTH_HEARTBEAT_URL`, a secret | A free account at a heartbeat service (runbook, section 9) |
| Two more visitors, the Drystone Waller and the Gatepost | `LIFTING_VISITORS_ENABLED` | The app that shows them, on the phone first (`it-random-events-ui`, 28 December 2026) |
| Three visitors judged on Apple Health: the Floating Llama, the Stoker and the Withy | `HEALTH_VISITORS_ENABLED` | The app that shows them, on the phone first (`it-visitors-three-pictures`, 29 December 2026) |
| The world, its fights and its shop | hidden by the app outside test builds | The journey screen, drawn creatures and a second region (`go-game-loop`) |
