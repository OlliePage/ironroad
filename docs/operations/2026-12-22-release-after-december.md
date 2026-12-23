# The release after December: what it holds, and what is still switched off

It is one branch, [#428](https://github.com/OlliePage/ironroad/pull/428). That holds everything in
[#426](https://github.com/OlliePage/ironroad/pull/426) after `a2e58c49`, the lifting outfits, bonus
weekends, and the switch-on of the extra XP, the comeback bonus and the creatine shakes that #426
built.
Nothing here has been deployed. It goes out after the
[December release](2026-12-22-joint-release.md) is live on the server and on TestFlight, and Ollie
gives the go-ahead for it separately. Each piece adds its line below in the change that joins it.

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

1. Build both apps. The Xcode project needs no regenerating: no Swift file was added or removed.
   These were changed on Linux after December's build and have never been compiled:
   - iPhone: `FightCardView`, `FightLoadoutStrip`, `FightPixelArt`, `FightPreviewData`,
     `HealthKitDiaryOutingClient`, `PhoneActivityReceiptView`, `PhoneAdventureLogScreen`,
     `PhoneBagItemDetail`, `PhoneBagStore`, `PhoneBonusWeekendBanner`, `PhoneBonusWeekendProof`,
     `PhoneDiaryCelebrationReviewScreen`, `PhoneDiaryCelebrationView`, `PhoneDiaryRewardChestScreen`,
     `PhoneEnergyCard`, `PhoneEquipmentDiscovery`, `PhoneEquipmentScreen`, `PhoneInventoryScreen`,
     `PhoneOutcomeInbox`, `PhoneRootScreen`, `PhoneSealedRewardView`, `PhoneWikiScreen`,
     `PhoneWorkoutOutcomeScreen`, `XPForecastPhoneStore`, `XPForecastSessionScreen`.
   - Watch: `WatchActivityReceiptView`, `WatchEquipmentDiscovery`, `WatchEquipmentScreens`,
     `WatchSkillDetailScreen`, `WatchSkillGridScreen`, `WatchWorkoutHub`, `WatchWorkoutOutcomeScreen`.
   - Both: `EquipmentDiscoveryPresentation`, `PreviewSkillState`, `SkillGridViewModel`,
     `SkillsAPIClient`.
2. Run the iPhone and Watch tests that run inside the apps. Changed or new since December's run:
   `CardioAwardStoreTests`, `CorrectionOutcomeClientTests`, `FightEncounterClientTests`,
   `HealthKitDiaryOutingClientTests`, `PhoneBagMixTests`, `PhoneBagStoreTests`,
   `PhoneCorrectionInboxTests`, `PhoneFightCoordinatorTests`, `PhoneNotificationArchiveTests`,
   `PhoneOutcomeInboxTests`, `PhoneWorkoutPresentationTests`, `WorkoutLogDropTests`,
   `XPForecastPhoneStoreTests`, `WatchBagArtTests`, `WatchEquipmentDiscoveryTests`,
   `WatchOutcomeReducerTests`.
3. Look at these once, on a simulator: the Equipment screen's outfit total, a chest with an outfit
   piece in it, mixing and drinking in the bag, the bonus weekend banner on Home, and a new find on
   the Watch.

The tests that tap through the iPhone app run on the branch or after the release, never in front of it
(runbook, "A release in 20 minutes").

## Order

1. The December release is live, and its checks have passed.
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
7. What's new has an entry for this release at the top of `Apps/Shared/releases.json`: 20 lines, dated
   24 December, the earliest day it can go out. On the day, set its date to that day's and its label
   to the server's number, as December's entry has. The date must be later than December's: a player
   who already has December's notes then sees these as new.

## Built and switched off

The server half of each is built. The last column is what still keeps it from players.

| What players get | Switch | Before it goes on |
|---|---|---|
| An email when the server stops | `HEALTH_HEARTBEAT_URL`, a secret | A free account at a heartbeat service (runbook, section 9) |
| Two more visitors, the Quarryman and the Ironbelly | `LIFTING_VISITORS_ENABLED` | Their final names and paintings, which Ollie approves (`it-random-events-ui`) |
| The world, its fights and its shop | hidden by the app outside test builds | The journey screen, drawn creatures and a second region (`go-game-loop`) |
