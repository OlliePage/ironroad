# Ironroad — handover

## Playtesting, 31 December 2026

Start with [one workout](playtesting.md) and the [app guide](../app/README.md).
The version 74 receipt names `abd42e3c2`. Check `meta.release` in
[the tree](roadmap/tech-tree.json) for later builds. TestFlight controls installation.
[The server configuration](../game/deploy/fly.toml) allows Apple sign-in and disables shared
keys. The welcome opens on a new install. Find account controls under Settings → Connectors.

The [previous front page](https://github.com/OlliePage/ironroad/blob/156bdf09d/README.md)
covered version 70.2. These are the changes recorded since then.

| Release receipt | What to check in playtesting |
|---|---|
| [Version 71](https://github.com/OlliePage/ironroad/commit/7671cca91) | Look for the recording app and best lift in history, equipped kit in the large widget, the rival in Friends and races, and machine connections in Train. |
| [Version 72](https://github.com/OlliePage/ironroad/commit/54044fbd7) | Follow one rival from an offer through the workout to the verdict after forging. Check free visits separately. |
| [Version 73](https://github.com/OlliePage/ironroad/commit/4fd4054e8) | When a row qualifies, check that the lost gauntlets come back once. |
| [Version 73.1](https://github.com/OlliePage/ironroad/commit/81355e725) | Check that Rook remembers an improved lift between sets. |
| [Version 74](https://github.com/OlliePage/ironroad/commit/48c0eafa6) | Check the keepsakes from visitor wins and the private scorebook. A rest day should leave the Knot alone. |

The [new pictures](images/playtest) use Debug sample data on an iPhone 17 Pro,
11-inch iPad Pro and 46 mm Apple Watch Series 11. The app and game at
`a923c7897` match version 74. The subsequent [dialogue change](product/rook-soul.md)
in `5cff0767a` lets Rook recall old matches and the Knot across visits.
It came after this playtest build.

For the rules behind those checks, read
[the integrated rival flow](operations/2026-12-31-rook-unified.md),
[workout wagers](operations/2026-12-31-rook-positive-ev.md) and
[visits, keepsakes and the scorebook](product/2026-12-31-rook-visitors.md).
Keep a free visitor challenge separate from practice and a paid match.
The [28 December Train handover](handover/2026-12-28-train/README.md) and
the entries below describe their own dates, including earlier sign-in and rollout limits.

**A SHORT TARGET MAY BE FINISHED LATE, 2026-12-29 (`pr-late-finish-conditioning`).** A row set for ten minutes showed five
Conditioning levels at 9:55 and lost them all at 10:16, because anything over 600 seconds is Endurance. From scoring version
11, a time that was set stands for a workout up to 60 seconds longer (`ActivityScoring.Rules.lateFinishSeconds`). Rules a later change must keep:
- **Only which skill is trained changes.** The XP goes by what was really done, and no target, or one over ten minutes, is as it was.
- **The app sends the time beside the outing** (`X-Ironroad-Target` on `POST /activities/health`), because the track that also says
  it comes after the outing is paid. The server keeps it in `activity_record.planned_seconds`, so every later re-pricing uses it.
- **Preview and server share the rule** through `ActivityEvidence.plannedSeconds`. Never work it out in a second place.
- **What is stamped 6 to 10 keeps its XP.** Ollie chose the 60 seconds on 29 December 2026; another figure is a new version.

**ONE VERSION NUMBER, 2026-12-29 (`pl-one-version`).** Ollie saw three numbers for one release: 0.2.0 in TestFlight, a
build number, and "Server v60" in What's new. Now it is version 60 in all of them. Rules in "One version number" in
`AGENTS.md`; the sum is in `tools/scripts/release_version.py`.

**SIGN IN WITH APPLE ON EVERY DEVICE, 2026-12-28 (`pl-sign-in-every-device`).** Ollie: "I just want to be able to
sign in with Apple, and it just works", and the Watch is to be "a first-class citizen". `IRONROAD_SIGN_IN` is `owner`
in `game/deploy/fly.toml`. Rules a later change must keep:
- **One sign-in for each kind of device** (`SignInDevice`), side by side. A new iPhone still ends the old iPhone's,
  and nothing else. Each device's notices go with its own sign-in (`device_push_registration.sign_in_id`).
- **An app that does not say what it is counts as an iPhone.** That is every build before this one, on an iPad too.
- **Apple's button stands first in Settings › Connection.** Setup codes, addresses and keys are under Developer settings.
- **A Watch follows its iPhone's connection while there is one, and its own sign-in when there is none**
  (`WatchConnectionOwnershipModel`, `WatchSignIn`). It never gets the iPhone's full key: its sign-in gives a Watch key
  of its own, which stands beside the one the iPhone asks for. "Watch can make changes" off ends both.
- **The Watch is a second screen in a row or a ride** (`sh-train-watch-second-screen`, 29 December): the river fills it,
  with the heart rate and the ghost over it, and night with the wrist down. The iPhone also tells it by WatchConnectivity
  (`BesideWire`) when Apple's shared session carries nothing, which happened on 29 December. The boards `WatchRow` and
  `WatchRide` are superseded by [the design](superpowers/specs/2026-12-29-watch-second-screen-design.md).
- **A Watch that is signed in by itself takes nothing from an iPhone that somebody else plays on**, its connection
  included (`sh-watch-own-settings`, 29 December). A message is whoever's connection is in it. A workout in hand on the
  iPhone has no connection in it, so it carries a mark (`BesideState.player`). Add nothing to the pair's link that goes
  round `isForThisPlayer`. Sound alone is the pair's: the Watch has no switch for it. The test world counts as
  somebody else, so a Watch signed in here does not follow its iPhone there until it signs out.
- The Health switches, Sound and notification permission are still each device's own, because Apple asks on each one.

**THE WELCOME OPENS ON A NEW INSTALL, 2026-12-28 (`sh-first-run-on`).** Ollie: whatever is merged is switched on. A new
iPhone or iPad opens on the welcome and signs in with Apple in it. Rules a later change must keep:
- **A device that has ever been connected never sees it.** `PhoneFirstRunHost.opensOnLaunch(on:)` asks what is saved, not
  whether it works, and a saved connection that cannot be read is left for a later launch to judge.
- **Nobody is left at a door that does not open.** While `IRONROAD_SIGN_IN` is `owner`, a stranger gets the two words, and
  anybody the server turns away goes to Settings, Connection, with the reason and the setup code field open.
- **That field comes alone** (`SettingsForm.showsSetupCode`, `sh-connection-setup`, 29 December): no choice of server, no
  address and no keys. Those are Developer settings' own.
- **"I have a setup code"** stands under Apple's button and under "Ollie let me in", and goes to the same place. It was
  not on the approved drawings: it was added that night, in the style of "I don't have Hevy Pro".
- **`testANewInstallOpensOnTheWelcome` opens the app with no launch argument**, on a simulator as new. Every other screen
  test gives an argument, which skips the welcome. `tools/scripts/app_check.py` empties its own simulator for it; anywhere else
  it is skipped unless `TEST_RUNNER_NEW_PHONE=1` says that somebody has.
- **A weight is asked for only when the server has said it holds none** (`hasNoneRecorded`), never because it could not be
  asked: the ruler's starting weight must not get into somebody's real history.

**HOW FAST SKILLS FADE IS A CHOICE, 2026-12-27 (`pr-fading-speed`).** Ollie wanted fading he could
see and choose the speed of. Settings has Easy (two weeks), Normal (one week, where everyone starts)
and Hard (one week, twice as fast, three levels deeper). Rules a later change must keep
([design](superpowers/specs/2026-12-27-fading-redesign-design.md)):
- **A speed is dated** (`decay_speed`). Days before it keep the rules they had, so no change of speed
  works out an old day again or gives XP back.
- **From the first speed on, a skill fades from the XP it holds**, muscle memory included. The older
  sum was drawn from the best level and left a skill already below it standing still.
- **`dropsAt` is a fact, not a forecast**: when the skill next loses a level if nothing changes. A skill
  is fading when `decayStartsAt` is past and it has a `dropsAt` or is below its best.
- An account with no `decay_speed` row keeps the old rules. Only tests and old histories have none.

**A FADING SKILL SHOWS RUST, 2026-12-27 (`sh-fading-look`).** `SkillFading` in `IronroadCore` decides
once for every screen: plain rust at a skill's best, one crack from one level lost, heavy cracks from
four, and a strip with the day when the next drop is two days away or less. `skillGround` in
`app/sources/Shared/FadingMarks.swift` draws it on Skills, the skill page, the widgets and the Watch. To see it
on a Watch simulator: `--watch-master-proof skills --watch-proof-fading`.

**HOME SAYS WHAT IS FADING, 2026-12-27 (`sh-fading-home`).** `HomeFadingPanel` lists the fading skills and up
to four of the player's own workouts, and marks what the picked one would hold. `GET /forecast/holding` answers
which skills each routine and recent workout pays, from its exercises and how long they last, never from its name.
`laterDropsAt` on `/skills` lists every later drop, which a skill's own page draws. A START button on the panel
waits for the TRAIN tab (`sh-train-host`). The screenshot shortcut `--ironroad-open=skills/chest` fills a skill's
history with samples; open the page by hand to see the real "Last trained" day.

**NOTICES SAY WHAT A WORKOUT SAVED, 2026-12-27 (`nt-fading-notices`).** `FadingNoticeProvider` words a notice as it is
sent, from the day's standing, and sends it as it was queued if that cannot be worked out. The queued words stay as
they were, because the apps make a stored weekly warning's words again and refuse any others. `GET /outcomes/:eventID/saved`
gives a result what its workout saved, worked out from the history and never stored. It is a route of its own because
older apps refuse a field they do not know. Look at it: `--ironroad-open=result/3/loot/saved/timed` on iPhone and iPad,
and `--watch-master-proof skills --watch-proof-fading` on the Watch.

**TRAIN ARRIVES IN PLAYABLE PARTS, 2026-12-27 (`pl-train-playable-releases`).** Ollie: "Let's try and
deliver a slice at a time so that the user can benefit from incremental test flight upgrades… rather than it being
waterfall where nothing is released until the very end". So the smallest part they can use goes to TestFlight as soon as
it is ready, on for the owner, with a short note of what to try. What they find is mended before anything new, and
building carries on meanwhile. The list of releases and the seven rules are under "Releases" in
[the programme](superpowers/plans/2026-12-27-train-0-programme.md). Testing no longer waits for slice 17.

**A LIFT IS LOGGED IN IRONROAD, 2026-12-28 (`sh-train-log-iphone`).** The first look (Server v49, build 3620) showed
TRAIN to the owner without logging. From the build after it, START opens a workout that is logged, kept, saved and paid, on
iPhone and iPad, still for the owner only. The app has two switches in `LiveWorkoutStore.swift`: `TrainBuild.isReady` (the tab)
and `TrainBuild.canLog` (logging), both true. With `canLog` false START opens nothing and nothing may be kept, sent or
paid, and no permission asked for: `TrainClientTests` and `LiveWorkoutStoreTests` hold that, and whatever adds one of those
asks `LiveWorkoutStore.canLog` first. `IronroadJourneyTests/testALiftFromStartToPaid` plays a workout against a practice server
("Play a whole workout" in [the QA rig](operations/qa-rig.md)): the XP on the finish must be what the server paid.

**ONE COMMAND RUNS THE JOURNEYS, 2026-12-28 (`qa-practice-server-command`).** The tests that need a practice server skip
themselves in every other run, so they went stale unseen. `python3 tools/qa/check_train.py journeys` runs those whose code the
branch changed, with a server, a player and a Simulator each, and says in one line what failed and where. A new test that calls
`PracticeServer()` gets a row in `tools/qa/journeys.py`.

**EVERY WORKOUT COUNTS, 2026-12-28 (`sh-train-any-exercise`, server half `in-train-sources`).** Settings › Every workout counts
(it was "Workouts from Health") shows the latest four workouts from every app and a switch each for Apple Health and Hevy.
The rules of a source that is off, which a later change must keep:
- **What the player has, they keep.** The Log, its XP and the routines are untouched; the page only dims those rows.
- **A Hevy workout that finished while Hevy was off never comes in**, then or after it is on again. One that finished before
  still counts, however late it arrives. `HevySwitch.wasOn(at:)` is the one judge, by when the workout ended.
- **An edit or a deletion made in Hevy while it was off does nothing here.**
- The server keeps the switch (`hevy_source_change`) and each workout it left out (`hevy_workout_left_out`), so the search for
  missed workouts neither brings one back nor calls it missing. The Apple Health switch is still each device's own, and turning it on reads the
  last 14 days again; what was already counted is not paid twice.
- **What Ironroad saved to Apple Health itself** (a lift, a run) is never paid from there or asked about: `HealthWorkoutMapping` leaves it out on every device.
- `GET` and `PUT /workout-sources` are for every player, but only the owner's Hevy is read, so only the owner sees its switch.

**A WORKOUT KEPT ON THE DEVICE, 2026-12-27 (`sh-train-set-table`).**
`LiveWorkoutStore.change` is the one way a workout is changed: it works out the XP, writes the draft, then moves
what is on screen, so a closed app loses nothing. The files are in Application Support, `Ironroad/Train`, a folder
for each player (`LiveWorkoutFiles`), and are left out of backups, but for a copy of each finished workout nobody has
sent (`ToSend`, a run's until its track is sent too): a new iPhone filled from a backup sends it, and the server knows it by its ID. A draft of a newer app or of a sort this app
does not know is never overwritten, a damaged one is put aside, and one that will not open yet is never taken for none.
START opens `LiveWorkoutScreen`, one tree for iPhone and iPad; what it says is worked out by
`LiveWorkoutPresentation`, which has no screen. `SetHitMotion` is the XP on its way, as a function of the seconds
since the tap: the live screen and `--ironroad-train-moment <ms>` both draw from it, so a photograph is the real thing.
`--ironroad-train-state <board>` opens every board (`TrainBoards`; names in `design/contract/train/contract.json`).
`LiveWorkoutStore.followRest` is the one place the rest's alert is set, moved and taken away. Finish opens
`FinishWorkoutScreen`; Save hands the workout to `WorkoutOutbox`, which has it on disk before the draft goes, and sends it.
A set's strip and START NOW take no tap for 0.4 s after they appear (`TapsOnceStill`), because the next one comes up
under the finger that logged the last. The sets that follow a weight are those that held it when its panel opened, not
those it passes on the way. An exercise opened by hand keeps its place in front of its superset until a set is logged.

**A LIFT LOGGED IN IRONROAD, 2026-12-27 (`in-train-log`).** The server can take a lifting
workout made in the app. `IRONROAD_TRAIN_PARTS` in `game/deploy/fly.toml` says which parts of Train are on. It has
named `lift` since the first look. Every part that is on is for everybody who has been
let in (`sh-train-friends`, `TrainService.parts(for:)`). Rules a later change must keep:
- **The bytes are kept as they were sent** (`logged_workout`), and the ID is the app's own,
  so sending a workout again is the same workout. A changed one under the same ID is refused.
- **One way in.** A lift from here goes through the claim, the scorer and the commit that
  Hevy's use (`WebhookIngestService.submitLogged`). Never add a second route to XP.
- **Each player's lifts are scored on a queue of their own** (`OthersLifts`), by their own weight, bests
  and totals. The owner's queue is for the owner and their Hevy, and `BODY_MASS_KG` is the owner's weight alone.
  Whoever has not said what they weigh keeps their lift, and is paid within five minutes of saying so.
- **One workout pays once.** Two lifts that share half the shorter one's time are the same
  one (`LoggedWorkouts.sameWorkout`). Hevy's copy of ours is marked and pays nothing, and
  it is a copy only when ours holds at least half as many sets (`isCopy`). Ours,
  sent when Hevy's or another device's is there already, is refused with the name of the one
  in the Log, and the player may keep both.
- **Nothing is written to Hevy**, and Hevy is never asked for a workout whose ID begins `ironroad-`.
- **The phone's number is the scorer's**: `GET /train/figures` gives the forecast's own
  figures (`XPForecastService+Train.swift`). Do not work a set's XP out in a second way.

**WHAT THE WATCH MAY DO, 2026-12-26 (`sh-watch-first`).** Ollie asked for a Watch that
works with the iPhone left at home. It now has a narrow key of its own, opens boxes, rubs
lamps, changes gear, answers "Same activity?" and sends the outings it finds in Apple
Health. Rules a later change must keep
([the key](superpowers/specs/2026-12-26-watch-key-design.md),
[the first release](superpowers/specs/2026-12-26-watch-first-release-design.md)):
- The full app-write key never reaches the Watch. A route is shut to the Watch's key
  unless its own line in `PlayerRoutes` opens it, and a test holds the whole list.
- One outing pays once, whichever device sends it: `sameOuting` matches by activity,
  times and distance. Do not match on the Health ID alone.
- On the Watch, only a request's **first** send can be proved unsent. Anything sent
  before stays saved under its own ID until the server settles it.
- "Not known" from the iPhone is never "off". A Watch told that "Recorded workouts" is
  off forgets the outings it has kept.
- Live since [Server v42 and build 3611](operations/2026-12-27-watch-by-itself-release.md),
  27 December. Nobody has tried it on a real Watch yet: [the evening with the iPhone switched
  off](superpowers/plans/2026-12-26-watch-phone-off-test-evening.md) does that.

**THREE HEALTH VISITORS ARE BUILT AND PAINTED, 2026-12-29 (`it-random-events-health`).** The Floating Llama,
the Stoker and the Withy (id `willow`) have their paintings and wait behind `HEALTH_VISITORS_ENABLED` for the app that shows them. `RandomEventVisitorNames` holds
every visitor's name, one line each. The phone judges by `RandomEventHealthProof` and the server judges again from its own
record (`provesMinutes`); both take an outing's skill from `RandomEventOuting.mainSkill`, so they cannot disagree. The
phone answers for each visitor by the setting it judges them from, and only for those `GET /events` names in
`healthVisitors`, so an older server is never asked. The Roadwarden keeps his own switch, table and answer. How to switch
them on: runbook, section 7. The Watch's Challenges page shows whoever is here, from `RandomEventGlance`.

**ONE PLAYER, TWO DEVICES, 2026-12-27 (`pl-two-devices`).** Ollie: an iPad "should work in
complementary as well as substitution". No device is the main one, and nobody is asked
to choose. Live since Server v41 and build 3610, that day. Rules a later change must keep:
- **Energy has one keeper**, the device whose reading the server stored last
  (`RecoveryEnergyKeeping`). The others show its figure and send nothing. One takes over
  at once if Apple Health has shown it a night the keeper lacks, or after 8 quiet hours.
  A build from before this rule waits 36.
- **A new install never starts at 100** for a player who already has Energy. It says "—"
  until the server has answered.
- **Standard nights count until Apple Health shows the first real one**, so an iPad with
  no sleep data does not drain. After that real nights count, and standard ones come back
  when none has ended for 36 hours (`en-standard-nights-return`, not released yet). A real
  night that turns up late takes the standard one's place.
- **Two copies of one outing pay once, and the fuller one decides the pay**
  (`raiseToFullerReading`). Pay a player has seen never goes down.
- **Only a tap sends the Roadwarden away.** A device that was never asked says nothing.
- The server goes out before the app. After a rollback to v40 or older, first make the
  "which device keeps a player's Energy" check in the runbook. `POST /activities/health` answers 409, not 503, for an outing another account
  has, or the app would send it for ever.
- Signing in on an iPad leaves the iPhone signed in (`pl-sign-in-every-device`, 28 December).

**BUILD PLANS FOR WHAT COMES NEXT, 2026-12-25.** Eighteen plans, none built yet, are in
`docs/superpowers/plans/2026-12-22-next-features/`: sign-in, friends, each player's
own Hevy key, the shop, won pets, the Whetstone, later regions, wild creatures,
visitors and copying workouts to the dev server. Its README gives the order and
what to check first. Each plan is linked from its roadmap card.

**A RELEASE TAKES 20 MINUTES AT MOST, 2026-12-23 (`pl-release-20-minutes`).**
Ollie: "That's Insane that it takes 2hrs to release a hobby project with 1 user.
That needs reducing to no more than 20 minutes". The path is "A release in 20
minutes" in `docs/operations/production-runbook.md`: two commands side by side.
- The full set of tests never stands in front of a release. The app's unit tests that protect a
  player's history or would stop a broken app do, with three screen tests (`tools/scripts/app_check.py`);
  the rest is `make -C tools app-check-full`, at most once a day in the background (28 December 2026). A new test
  that draws a page to read its words or its sizes says so in its first line (`ReleaseCheck.leavesOut`,
  or `.notBeforeARelease` on a `@Test`), and a release leaves it out.
- The server's rehearsal compiles nothing. The release image migrates the copy of
  the live data itself, and Fly builds that image while the copy is fetched.
- `make -C tools update-after-server` builds and tests the app at the same time, and sends
  it to Apple only once the server is live.
- **Reached on 27 December 2026:** 19 minutes 18 seconds from the start to the phone,
  with every test run and the server live after 13
  (`docs/operations/2026-12-27-ipad-and-two-devices-release.md`). Two days earlier it
  took 36. Less than a minute is to spare, and the runbook has the figures. The one
  after it took 33, with another project building on the same Mac.

**VERSION 8'S RULES GO LIVE INSIDE VERSION 9, WITH THE OUTFITS, 2026-12-23
(`pr-neglect-bonus-on`; built in `pr-hold-jump`, `in-custom-templates` and
`pr-comeback-neglect`).** Version 8 is version 7 with three more rules, and version 9
is version 8 with the outfits' pay. A server that counts outfits therefore applies
all three to new Hevy workouts and to new Apple Health activities. On 22 December
Ollie approved the join with the first two switched on, for the release after
December's; the third comes with them, because a version is one set of rules:
- a muscle more than ten levels behind earns at the lifting average's rate
  (`NeglectBonus`). Its skill page says so while the bonus would pay, and an
  activity's working shows the bonus apart from the muscle's own level;
- the exercises a player made in Hevy can earn XP;
- one set counts as at most 30 repetitions (a 90-second hold), or as many as the
  best ever already predicted at that load, whichever is more
  (`LiftingXP.countedRepetitions`). A warm-up counts as at most 30. Working sets
  in an exercise with no history are not limited. Under version 7 a 300-second
  hold after a best of 30 seconds pays 25,351.5 XP before the level bonus; under
  version 8 it pays 5,166.9, and under version 9 a quarter of that.

Two settings decide the version of new work:
- `IRONROAD_GEAR_ENGINE`, on unless it says false, gives version 9 to workouts and
  activities alike.
- `IRONROAD_SCORING_VERSION` is what new Hevy workouts fall back to with outfits off:
  8 in `game/deploy/fly.toml`, 7 if unset, and anything else refuses to boot. So switching the
  outfits off keeps the three rules.

Known behaviour:
- A workout keeps the version it was first scored under, through edits and
  replays, whichever way the settings move.
- The best still records the whole set, so going past the limit pays nothing more
  that day and less in the sessions after it. After a 30-second hold, three holds
  of 90 seconds bring the four sessions to 10,323 XP before the level bonus; one
  of 300 and two of 90 bring them to 7,116. Those are version 8's figures; version
  9 pays a quarter of each. Ollie was given them on 22 December. After the first
  workout stamped 8 or 9, a change needs a new version. The other choice is in the
  holds design (`docs/superpowers/specs/2026-09-14-timed-holds-design.md`, "Update,
  22 December 2026").
- An app build from before this release, December's included, does not know version
  9 and shows 0 XP in the what-if editor. From this release on, a build that does
  not know the server's version says "Update the app to try changes here." So the
  server goes first and the app build follows the same day.
- With outfits off, Apple Health activities are scored under the version the phone
  sends, 7, so they earn no neglect bonus. An outing in both Hevy and Apple Health
  then keeps the version of whichever record arrived first. The forecast follows
  the same rule.
- The way back is `IRONROAD_GEAR_ENGINE=false` on the same image, never the December
  server image: it does not know version 9, and its version 8 does not limit
  repetitions (runbook, section 7).

Numbering: 8 and 9 are both taken. 10 is the next free number.

**CYCLING AND PRAYER DIARIES BUILT, WAITING FOR A PUBLISH, 2026-12-22 (`it-diaries-cycling-prayer`).**
The 33 tasks written down on 28 September are in `game/content/ironroad-content.sqlite`,
with a lamp for every tier. Players see neither diary until the list is published,
and the order matters: server, then app build, then `content.py publish`
(`docs/operations/content.md`, *The Cycling and Prayer diaries: rollout order*).
An older server refuses a ride and the phone never sends it again, so once the
app build is out the server does not go back.
- Rides come from Apple Health and from Hevy's Cycling, Recumbent Bike and
  Spinning. An indoor ride ticks "Log a ride." and nothing else: its distance and
  climb are dropped in `DiaryOutingEvidence.init`. When Health marks a ride as
  indoor, every other copy of it is read as indoor too
  (`DiaryOutings.markingIndoorCopies`), and the achievement sheet's examples
  follow the same rule. Only Health's mark does this, and only where it covers at
  least half of that copy's riding time; a ride logged without a time is given the
  least time its distance could have taken. Until the phone has sent the marked
  copy, Hevy's can tick a distance task, and the tick goes when it arrives. A ride
  averaging over 60 km/h does not count.
- Mindful time needs nothing from the phone. `DiaryOutings.mindfulSitting` turns
  each Prayer award back into minutes with the award's `formula_version`. Never
  use `scoring_version`, which a rescore rewrites. Past a day's first hour these
  are credited minutes, so a later sitting reads shorter than it was. A mindful
  award is answered first, and the diaries are judged behind it in the background.
- The diaries round minutes and hours down, so a goal set in minutes or hours
  never reads as met while it is open. Pace, climb and total distance still round
  to the nearest.
- One judging pass sends each diary at most one lock-screen notice, for the
  highest tier it finished. Every tier's reward stays claimable.
- Conditioning, the third diary in `docs/product/2026-09-28-diary-rebalance.md`,
  is not built.

**THE SEVEN ELITE DIARY REWARDS HAVE PLAINER NAMES, 2026-12-22 (`it-diary-reward-names`).**
Barbell Vest, Twin Bell Gloves, Chalk Cape, Marathon Leggings, Mountain Hood, Sea
Glass Necklace and Lotus Ring. Only `item.name` changed; the ids still spell the
old names. A claim stored earlier keeps the old name in its row and still counts,
because claims are read by id. Claude chose the names for Ollie, who can change
any of them (D40).

**THE SEVEN TESTFLIGHT REPORTS OF OCTOBER, 2026-12-22 (`claude/tf-october-reports`).**
All seven open reports are fixed. What is deployed and uploaded is at the top of
[the joint release page](operations/2026-12-22-joint-release.md). The full
account, with the cause of each, is in
[the plan](superpowers/plans/2026-12-22-tf-october-reports.md). Rules a
later change must keep:
- **Deploy the server before the phone build.** Every field this work added is
  optional, but the XP forecast's day rule, the Log rosette, the achievement
  examples and the receipt's figures all come from the server. The phone build
  also sends two things an older server refuses (step 3 of
  [the release page](operations/2026-12-22-joint-release.md#order)).
- **A field added to a workout outcome needs an opt-in header.** Installed
  builds refuse any key they do not know, and one refused result empties the
  whole list. Pet wins, bonus weekends and comebacks now go only to an app that sends
  `X-Ironroad-Outcome-Extras: 1`; add the next field inside the same guard
  (`WorkoutOutcomePayload.omitExtrasFromEncoding`) and to `StrictWorkoutOutcome`.
- **"Before" never holds the activity's own XP.** `totalsWithoutActivity` gives
  settlement its first reading however late it runs. Results stored flat before
  this are put right when read, never in the table, so a figure on screen can
  differ from its row.
- **A deleted activity did not happen.** `activityIsDeletedSQL` is the one rule,
  used by scoring, matching, settling, achievements and the yoga and Pilates
  allowance. A Hevy row that was joined to it counts on its own from then on,
  with no second reward roll. Kinetics already forged and rewards already opened
  stand.
- **An activity's chest is written by the replay, from the rolls it stored when it
  settled**, exactly as a Hevy workout's is. Until this change the replay passed
  every activity by, so nothing a run, ride or swim won from the session table or
  the gear table was ever paid. `v87-activity-chests` pays those once, from the
  same stored rolls. Backpay stores no rolls and still brings no chest.
- **A chest is offered on the Log entry its activity is listed under.** For one
  kept inside a Hevy workout that is the workout's row, which `GET /drops` names
  in `parentWorkoutID`; it is still opened by the activity's own id. A receipt
  says a loot box is waiting (`findsSealed`) and names nothing in it until it is
  open.
- **A chest never expires, so its entry stays in the Log until it is opened.**
  `GET /workouts` answers the newest 50 entries and any older one with a chest
  still shut; `GET /drops` leaves opened chests out before shut ones.
- **Only qualifying sets are ever shown for an achievement.** `DiaryGuide`
  works each example out from the rules that tick the task, and
  `DiaryGuideTests` asks the judge about every built-in task.
- **A day on the forecast is done once a gym workout has finished on it and
  nothing is still ahead on it.** A plan added, or moved to that day, after that
  workout is still ahead, and the day then shows what was earned and what is to
  come. A later change to a plan's sets does not put it ahead again. Nudges keep
  their old rule.

**HEALTH OUTINGS PAID, 2026-12-22 (`in-health-outings-paid`).**
Three faults had been live since the iPhone began sending activities on
2 October.

1. The server refused nearly half of the outings that had no pause, because
   dates cross the wire to the millisecond and active time in full. The iPhone
   then dropped them for good. `HealthActivities.validate` now accepts active
   time up to one second past the window and trims it to the window. The new
   app also never sends more than the times beside it, so an older server
   takes its outings too.
2. With no maximum heart rate the iPhone sent nothing, and a Watch workout
   read before its heart rate was paid half for good. `HealthActivityAdapter`
   (`app/sources/Shared/Orchestration`) now decides: a maximum is needed only when
   heart rate is the measure, and a Watch workout known by its length alone
   waits up to an hour.
3. No outing could finish the Roadwarden's errand: outings are filed as
   `health-<uuid>` and the iPhone looked only for `derived-<uuid>`.
   `RandomEventHealthProof.claimID` now turns one into the other, and the
   server checks the outing's own start against his arrival.

Known behaviour:
- Outings already refused go back once each (`HealthActivitySecondTry`), and
  keep that try while Health shows nothing.
- An outing with an open "Same activity?" question is asked about again at
  each refresh, so it can finish the errand once answered, even after he has
  left. Until then his card shows the distance covered.
- A Health result made a day or more after the session ended is finished in
  full, but sends no push and shows no banner on the iPhone. It waits unread
  in the inbox, and `GET /outcomes` hands it over after newer results, so it
  never hides one. At the next launch one such result opens by itself, two or
  three raise the usual workout updates banner, and four or more open the
  inbox. The day is `WorkoutOutcomeNotices.lifeSeconds`, the life a workout
  push already has. This is an exception to Ollie's decision B of 22 September
  (the same notification whatever app recorded it): a Hevy workout that arrives
  late is still announced. Decided for Ollie as D39.
- The extra sports were left out, because an anchor reset or turning the
  connection off and on would score old workouts.

**Deploy the server before an app with this goes out.** It can go out alone. The
XP no longer depends on the order, but the limit on pushes does: against an
older server the app brings a burst of notices for old outings (218 pushes for
twenty outings on two devices in a test).

**THE REHEARSAL TRIES THE WAY BACK, 2026-12-22 (`pl-rehearsal-rollback`).**
After the release image has started twice on a copy of the snapshot, the boot
check starts the image production runs today on a copy of the result, offline
and with the same settings. A passing `predeploy` then says whether going back
is PROVEN (with the exact command, which is only ever printed), does NOT WORK
or was NOT TESTED. For the last two it names the snapshot to count on: the
newest one `predeploy` saw before the deploy. `report` says the same; give it
the `--label` of the rehearsal you deployed. The answer is saved under
`bootcheck.previous_image` and never stops a deploy. PROVEN is final. A failed
or missing answer is tried again each time `bootcheck` runs, on a fresh copy,
because the fault can be the Mac's. Section 7 of the production runbook says
what PROVEN does not show. The runbook also no longer names v10 as the live
release, lists the migrations by hand, builds a fresh image at deploy or says
to keep push off. Its first real run was rehearsal `rel1223` on 23 December
2026: going back to v37 is PROVEN. The release image also applies
the migrations itself now, in the boot check, so the rehearsal compiles nothing
on the Mac. `--local-build` still does it the old way first.

**WORN GEAR IS REMEMBERED FROM v83 ON, 2026-12-22 (`fi-worn-gear-record`).**
Every change to what a traveller wears adds a dated row to `worn_gear_record`,
in the transaction that made the change, so that a former self can one day wear
the right gear. Migration `v83-worn-gear-record` writes the first row for each
account that wears something. `readWornGear(at:in:for:)` in
`SQLiteWornGearRecord.swift` gives the set worn at a date. Nothing calls it yet,
and players see nothing.

- Anything new that changes `bag_item` or `equipment_drop` must go through
  `bagWear`, `bagAdjust` or `SQLiteEquipmentStore`. If it can't, it must call
  `recordWornGear` itself and have its file named in `SQLiteWornGearRecordTests`,
  which reads `Sources` and fails until then. The test does not check new SQL
  inside `SQLiteFightStore.swift` or `SQLiteEquipmentStore.swift`, so a new
  writer there needs its own `recordWornGear` call.
- A spell on an older server leaves a gap, because that server adds no rows.
  Once the newer one is back, the gap ends at the latest when the player next
  chooses what to wear or uses something from the bag. Do not fill it by hand.
- Outside such a gap, no row by a date after v83 ran means that nothing was worn
  then. For a date before v83 ran, no row means that nobody knows. **v83 ran on
  the live server at 07:53:40 UTC on 23 December 2026, with Server v38.**

**COMEBACK BONUS BUILT, 2026-12-22 (`pr-comeback-neglect`); switched on the next day,
below.** The first session back after seven days or more without one can now pay
double. Gym sessions and recorded activities count as training; mindful
minutes don't (Ollie's answer 5,
`docs/product/2026-12-22-owner-answers.md`). `Comeback` in Core holds the
rule. Migration `v82-comeback-source` records what each session earned once,
when it is first scored, with both ends of the gap it was judged on, so
neither the switch nor a later edit reprices anything or reopens a gap that
has paid. `IRONROAD_COMEBACK_BONUS` defaults to false.
The forecast counts the bonus when it is on, and the QA server reads the same
switch.

Known behaviour:
- The first session to reach the server takes the double, however short.
- A gym workout that scores nothing takes it too.
- A run uploaded late does not undo a double already paid.
- Exactly seven days counts as a gap.
- A workout whose date is corrected keeps its double, and no stretch of rest
  pays twice: a later gap is measured from the end of the last one that paid.
- An award that an older app build scored itself ends a gap but is never
  doubled, because it says when the session ended and not when it began.
- A deleted session did not happen, whatever recorded it: its XP goes back, so
  it neither ends a gap nor holds one as paid.

What a doubled session says: "Comeback bonus" and "2× XP", in the strip a bonus
weekend uses, and under it when both paid. The phone shows it on the result, in
the Log, on the workout's page and on an activity's receipt; the Watch on the
result, the workout's page and the receipt. The Watch's result and workout page
now name a bonus weekend too. An activity's sum has a line for it
(`comebackMultiplier` in `ActivityXPBasisPayload`); an app without that field
hides the sum. A planned session that would be doubled says "Includes a comeback
bonus, 2× XP." The picker shows each session's own XP, so two ticks no longer
count the double twice, and the saved plan adds it once. Beside a return already
saved, a later row in the picker can read up to 11 per cent low until it is saved.
`SessionBonus` in Core is the one list of these lines. The iPhone and Watch files
were written without Xcode: build both apps and run their tests before relying on
them. One native test is still to write, in `PhoneOutcomeInboxTests`: two results
that differ only in `comeback` must not share a small-XP notice.

The extra XP counts as earned, as a bonus weekend's does, so pets and the neglect
bonus count it (D47). After the first double a change would move figures people
have seen.

Before switching it on (`docs/operations/comeback-bonus.md` has the steps):
- The live server, and the builds on Ollie's iPhone and Watch, must all have
  those lines. An older build still gets the result, without a word about the
  bonus, and shows no sum for a doubled run, ride or swim.
- After the first double, no server from before `v82-comeback-source` may run:
  it would pay that session once.

**GEAR ENGINE ON BY DEFAULT, 2026-12-22 (`it-lifting-outfits`).** Option B
(decision 40, EP15, EP16) has been live since Server v39, 23 December 2026: lifting sets pay
a quarter of today's XP with a smaller level bonus, four real outfits (Leather,
Ironbound, Plate, Blackiron) multiply it by up to 7, and each workout rolls once
for a piece. Ollie chose both that it ships switched on and that existing players
start with nothing on. Runs, rides and rows pay leg, back and core skills at the
same quarter rate. A lost fight takes outfit pieces like anything else since
29 December 2026 (`fi-death`); fights are still closed. Deploy the server
and release the app build on the same day. To stop it, set
`IRONROAD_GEAR_ENGINE=false`; do not put an older server back once it has scored a
workout, because that server refuses version 9. `ironroad-server rescore --to 9`
is refused, because it would cut every older workout to a quarter. See
[the design](superpowers/specs/2026-12-22-gear-engine-design.md).

**THE COMEBACK BONUS AND CREATINE SHAKES ARE ON, 2026-12-23 (`pr-comeback-shakes-on`).**
Both went live in Server v39 with the outfits and bonus weekends, because the app
build in that release was what they were waiting for. Claude made the call, on Ollie's
rule that something built and switched off is forgotten.
`game/deploy/fly.toml` holds both switches, `IRONROAD_COMEBACK_BONUS` and
`IRONROAD_ITEM_MIXING`, and the code still defaults to off.
- The comeback bonus pays at most once every four weeks (`Comeback.minimumWait`),
  counted between the starts of two doubled sessions, either way round, so a late
  arrival keeps its distance too. Change it before the first double or not at all:
  scoring, the forecast and the economy check all ask `Comeback.earned`.
- An app from before this release is safe with both. It ignores a waiting shake,
  already knows the ingredients, and is sent the comeback line only if it asks
  (`X-Ironroad-Outcome-Extras`). It can mix a shake but has no Drink button.
- To stop either, set its switch to `"false"` (runbook, section 7).

**BONUS WEEKENDS ON, 2026-12-22 (`pr-bonus-weekends-on`).** Ollie gave the word, so
`game/deploy/fly.toml` runs the six surprise weekends a year built in October: 1.5 times the XP
for workouts and activities, on top of a worn outfit. They went live in Server v39
with the gear engine, after the December release, which keeps a bonus weekend
out of results sent to apps that cannot read one. To stop them, set
`IRONROAD_BONUS_WEEKENDS=false`.

**NO SETTLEMENT WINDOW, 2026-10-15 (`in-activity-instant-settle`).** Ollie
answered owner question 10: an activity settles the moment it is recorded,
not six hours later. His first Watch ride under the old default logged its XP
at 13:55 but held its push, Kinetics forge and drops until about 20:00, which
he called a very bad experience: the player checks for rewards straight after
a workout. `ActivitySettlement.windowSeconds` is now 0 and `settleActivity`
no longer reads `settle_after`; only a Hevy workout's pending Energy outcome
still holds settlement, and the five-minute sweep releases those. Owner
decision 2 (identical loot whichever app reports first) is dropped. Ollie
does not record the same session in both apps; a matching record that does
arrive later still links and re-prices XP while the loot stands (D5), and a
real duplicate is deleted from the Adventure Log. A Hevy-first activity
therefore never brings the Roadwarden, who needs a Health record at
settlement.

**ROUNDED-V4 SOURCE PRESERVATION, 2026-10-15 (`ch-rounded-v4-source-preservation`).**
The accepted lower-muscle source from PR #52 is now stored with its exact
33-file evidence package and archival author dependencies. This preserves
source-shape acceptance; it does not adopt the historical runtime body or
complete `ch-muscle-growth`. Production channels/identity, mixed poses,
garments and live-camera acceptance remain open. See
[the receipt](operations/2026-10-15-rounded-v4-source-preservation.md).

**WORKOUT CALCULATION RECEIPTS AND DATAGRIP AUDIT, 2026-10-06 (`da-workout-audit`).**
Branch `codex/da-workout-audit` adds v72 immutable original-calculation evidence
and a private account-scoped SQLite analyst exporter. The audit catalogues all
98 application tables after v72; the first reporting mart covers workouts,
activities, Energy and history, with other domains metadata-only. Full native
gate: 3,798 tests passed; exporter: 12 tests passed. The new ownership index
exposed a forecast scan-order assumption, repaired with explicit chronology.
See [analyst guide](analytics/README.md), [audit](analytics/schema-audit.md)
and [qualification](analytics/qualification.md). No production deployment
of v72 is claimed. The supplied local analyst extract uses a pre-activation
snapshot and therefore has no new calculation receipts yet.

**ENERGY ENABLED IN PRODUCTION, 2026-10-06 (`en-multiplier-on`, Task 14).**
Server v30 runs the exact rehearsed v71 image with `energyEvidence`; runtime
and `/sync` readbacks confirmed it at 07:42 BST. Levels stayed unchanged,
pending outcomes/challenges were zero and both Energy health signals pass.
Existing six unscored-workout and one dead-letter-push alerts remain.
Ollie's “merged, turn it on” waived the shadow-count and final-phone/day
waiting gates; backup, exact-image rehearsal and live checks all passed.
TestFlight 3580 uploaded from merged master; Apple processing is pending. First natural-workout
receipt/card/log acceptance and physical installation are not yet observed.
See [activation receipt](operations/2026-10-06-energy-activation-release.md)
for exact source/image, evidence, rollback and retained resources.

**ENERGY MONITORING AND RUNBOOK, 2026-10-05 (`en-multiplier-on`, Task 13).**
`/health/report` now includes account-scoped `energySnapshotStale` (recent
scores within 72 hours; snapshot `asOf` age warns at 72 hours, critical at
seven days, missing reading critical) and `energyProvisionalScores` (original
cached-era provisional scores in seven days, warn one/critical five, retained
after correction). *(Since 27 December 2026 a reading turns critical at 14 days,
and five provisional scores only when no reading has come for 14 days.)*
No recent scores leaves snapshot freshness `ok`/null.
The sweep pass alert is `Could not run Energy checks`, with fixed error
classes only; row failures also alert. The production runbook covers these
signals, shadow-line interpretation and the three rollback levers. Task 13
did not enable or deploy Energy; Task 14 above supersedes its neutral-policy
status. Full-suite qualification and isolated rehearsal are complete. The
controller retains phone release and first natural-workout acceptance follow-up.

**TRAVELLER REFERENCE PACK, 2026-10-04 (`ch-traveller-reference-pack`).**
The [stored design artefact](../design/character/reference-pack/2026-10-04/README.md)
contains R01–R09, a portable gallery, original inputs, exact prompts, hashes
and rejected iterations. A is the slender level-1 identity; B has no assigned
level. Ollie's correction requires plain steel and believable weapon weight.
R08's grounded two-handed pose is a candidate response, with prop proportions
still to settle. R09 awaits level-50 selection; R10–R12 have prompts only.
Use the pack for refinement, with its written corrections taking precedence;
no new model, runtime or image-specific acceptance is claimed.

**XP FORECAST, NUDGES AND THE WATCH CARD, 2026-10-04 (`pr-xp-forecast-nudges`,
branch `claude/xp-forecast-nudges`, stacked on `claude/xp-forecast-screens`).
Board 8.** `game/sources/IronroadCore/XPForecastNudges.swift` holds the rules and
wording: the week ahead (Sunday 19:00), a training day (07:30, or an hour
before an earlier session, never before 06:00), a slipped session (08:00 the
next day, same week only, not when today has its own session) and the Power
day (17:00 for a session from 18:00, otherwise in place of the training-day
nudge), plus `XPForecastWatchTodayModel`. `XPForecastNudgeService` asks
`XPForecastNudgePlanner` every five minutes; each nudge is due for two hours
from its send time, recorded once per kind and local day in
`xp_forecast_nudge` (`v67-xp-forecast-nudges`) and queued as a `planNudge`
outbox kind with a `plan_nudge` APNs payload (`nudge`, `day`, `planID`).
Off unless `IRONROAD_XP_FORECAST_NUDGES` and `IRONROAD_XP_FORECAST` are both
on; pushes only with `PUSH_ENABLED`; rides the level-ups switch because the
preference set rejects a seventh key. The server has no Energy tier, so
nudges assume Normal; the time zone is the one the player last planned in.
A tap opens Home's forecast on the named week, day and screen
(`PhoneForecastNudgeRouter`, `XPForecastPhoneStore.open`); on Watch it opens
`WatchForecastTodayScreen`. Like the screens, the app code awaits its first
Xcode build.

**XP FORECAST, IPHONE SCREENS, 2026-10-04 (`pr-xp-forecast-screens`, branch
`claude/xp-forecast-screens`, stacked on `claude/xp-forecast-api`). Written
on Linux without Xcode: the SwiftUI has not been compiled yet.** Behind
`XPForecastFeature` (launch argument `--ironroad-xp-forecast` or the
`ironroad.xpForecastEnabled` default; the server also needs
`IRONROAD_XP_FORECAST=true`). The screens are in `app/sources/iOS/XPForecast/`: the
Home block (`XPForecastHomeBlock`, between Your progress and Energy; Your
progress changes once a plan exists and drops the routes' caption and wiki
link while the flag is on), Plan your week with the routine picker, routine
detail, the first-save reveal, plan against rest, the XP breakdown, set by
set (what-ifs re-scored on the phone by `WorkoutScoring.calculate` from the
forecast's scoring context) and the Month view. Their logic is in
`game/sources/IronroadCore/XPForecastPresentation.swift` and the phone store
`XPForecastPhoneStore`, both compiled and tested on Linux. **Next step, on a
Mac:** build the Ironroad scheme and fix any compile errors in
`app/sources/iOS/XPForecast/*.swift`, then run
`-only-testing:IronroadUITests/IronroadJourneyTests/testPlanningAWeek`; it plans
a week on the server-free demo (`--ironroad-xp-forecast-demo=new|start|mid|missed`,
payloads in `app/sources/iOS/XPForecast/DemoFixtures/` computed by
`XPForecastDemoFixtureTests`).
Compare them with the canvas, adjust, then release the node. Notifications
(board 8) are `pr-xp-forecast-nudges`, not started.

**XP FORECAST, SERVER API, 2026-10-04 (`pr-xp-forecast-api`, branch
`claude/xp-forecast-api`, stacked on `claude/xp-forecast-engine`).** Off by
default: every `/forecast` route answers 503 until `IRONROAD_XP_FORECAST=true`.
`XPForecastService` (`game/sources/IronroadServer/XPForecastService.swift`) serves
`GET /forecast` (a period's plan beside no training, its sessions with set
rows and an on-phone scoring context, done days as actuals, the next Power
level and the next round Power milestone), `GET /forecast/routines` (the
cached library with per-routine estimates for a day), `POST
/forecast/routines/refresh` (write key; a failed read keeps the last complete
library and names the problem), `GET /forecast/routines/{id}`, `GET
/forecast/plans/{id}/routine`, and plan create, update (reschedule,
overrides, deliberate source refresh) and delete. `SQLiteXPForecastStore`
writes only `xp_forecast_plan` and `xp_forecast_library` (migration
`v66-xp-forecast`); `XPForecastServiceTests` proves every other table is
unchanged after browsing, refreshing, forecasting and planning, and that a
planned session credits what ingest credits for the same workout. The cached
library is tied to the Hevy key by a non-reversible tag, so a new
connection never sees the old library. The phone sends today's Energy tier
as a labelled assumption; nothing is written for it.

**XP FORECAST, ENGINE AND ROUTINE READS, 2026-10-04 (`pr-xp-forecast`,
branch `claude/xp-forecast-engine`, stacked on PR #290).** The planner's
maths and its Hevy input exist; nothing a player sees has changed yet.
`game/sources/IronroadCore/XPForecast.swift` forecasts planned sessions by
appending them to a copy of the player's replayed `Projection.Accumulator`,
so lifting, the level multiplier, muscle memory, Atrophy, the Energy
multiplier and Kinetics all come from the code that scores real workouts;
when `pr-presession-best` changes set scoring the forecast follows. It
returns both scenarios (the plan, and no training to the same instant), each
session's levels, Power, credited XP and set rows, the first session that
raises Power, repeats to each next level and the date a repeated plan
reaches a Power milestone. `XPForecastCalendar.swift` holds the week and
month rules for the screens. `game/sources/HevyKit/HevyRoutines.swift` reads
routines and folders with strict pages (an unreadable page throws, so a
partial fetch never reads as an empty library) and
`RoutinePlanAdapter.swift` turns a routine into a planned session through
`WorkoutAdapter` and `HevyActivityAdapter`, so refused work is "not
estimated" with ingest's own reason. Rep ranges count from the bottom.
Still to build, each its own designed node: `pr-xp-forecast-api` (server
library cache, saved plans, the forecast endpoint), `pr-xp-forecast-screens`
(needs Xcode) and `pr-xp-forecast-nudges`. The routine fixtures follow the
documented schema; no live Hevy routine payload has been checked yet.

**LIFTING SETS SCORE AGAINST THE PRE-SESSION BEST, 2026-10-04 (`pr-presession-best`).**
`ScoringVersion.v7` is v6 with `LiftingXP.Constants.scoresAgainstPreSessionBest`
on: in an exercise with history, every working set is scored against the
rolling best as it stood before the session (21-day hold, monthly decay,
floor), intensity capped at 1, so more reps or weight on any set never
lowers XP. A new best is recorded at once and is the yardstick from the next
session; an exercise with no history keeps the session's own best. Warm-ups
and failure are unchanged. `current` is v7, so the phone stamps derived awards
v7: deploy the server before installing a phone build. Workouts stamped v1-v6
replay unchanged (decision 5); whether to re-score them is Ollie's call, with
the measured options in the PR. The XP forecast must call
`LiftingXP.calculate`/`WorkoutScoring.calculate`, which are pure.

**ACTIVITY SCORING, STAGE 5 — RECEIPTS AND THE CORRECTION TOOL, 2026-09-28.**
A player tapping any activity now sees how it was worked out: method,
whether it was measured or estimated, the XP each skill was credited, which
apps recorded it, every revision (linked, confirmed same, separated,
corrected), any pending "Same activity?" question, and its finds once
settled. A Hevy row's receipt sits inside that workout's own Adventure Log
entry, under the exercise that recorded it — only an activity with no Hevy
record gets an entry of its own (owner decision 6, 27 Sep). The skill
history names and opens the parent workout for a Hevy-held activity rather
than showing it as a separate entry. The Watch shows the same credited
figures and, for a pending question, `ActivityReceiptCopy.questionWaitingOnWatch`'s
"Counted once. Answer Same activity? on your iPhone." with no answer
buttons — Task 3's review-focus item 3. (Since `sh-watch-first`,
December 2026, the Watch has the two buttons itself and that line is gone.)

Two review findings from PR #187 were fixed on this branch first (both
"acceptable while off", due before the flag goes on): **finding 5**, a
Hevy-held activity's equipment-pilot win reached the bag but sent no
discovery push — fixed, and along the way this fix's own test uncovered a
second, worse defect the "reaches the bag" half depended on:
`readEquipmentDiscovery`/`list` required a `game_event` row a Hevy-held
activity's own id never gets, so every *real* win on that path threw
`corruptStoredDiscovery` and rolled back the whole settlement, not merely
the push — both fixed together
(`game/sources/IronroadPersistence/SQLiteEquipmentDiscoveryStore.swift`).
**Finding 10**, a repeated Separate answer returned a different
`activityIDs` shape than the first answer — fixed by capturing the left-
behind pending activity's id on the revision row itself (migration
`v64-activity-revision-related-id`, renumbered from `v63` after the master
merge below), since `activity_record.activity_id` is
overwritten by the first answer and cannot be read back on a retry.

`ironroad-server activity-correction preview`/`apply` is built and tested
(not yet run against production — that is Ollie's own step, per
`docs/operations/production-runbook.md`'s new §12 "Activity scoring
rollout"): a previewed, digest-checked, idempotent, one-row correction for
the 19 September incident row, planned to run with operation id
`activity-correction-2026-09-19-row`. It reads only stored `workout_log`/
`workout_exercise`/`workout_set` rows — no Hevy fetch — and settles waived
(owner decision, Loot 2: backpay is XP only, no drops/pets/clue
scrolls/Kinetics/notices).

**Independent review of PR #228 (28 Sep) found the code safe to merge but
not safe to switch on**, and all of it is now fixed on this branch. Three
blockers: (1) the correction tool built its body-mass resolver from the raw
configured constant instead of `SQLiteBodyMassProvider`'s dated wrapper (the
same one `rescore` and the live server get via `SQLiteStoreSet`), so its
replay regraded unrelated later bodyweight workouts at today's configured
mass — fixed in `game/sources/ironroad-server/Entrypoint.swift`; preview also
now runs the real mutation in a savepoint it always rolls back, so
`creditedXPBySkill` is the correction's real historical figure and a new
`knockOnXPBySkill` discloses every other workout's own level-multiplier
drift the backpay causes (real and expected under replay-based backpay, not
a bug — previously invisible to the operator). (2) The Adventure Log listed
every Hevy-held activity twice, once as its own row and once folded into
its parent Hevy workout — `recentWorkouts` now excludes any activity- award
with a Hevy touch (founding/linked/pending/separated), and a still-pending
Hevy row's receipt and question now surface under their own exercise too.
(3) The runbook's first rollback lever (`ACTIVITY_SCORING_ENABLED = "false"`
alone) crash-loops a v6-stamped image against PR #187's own
`activityScoringVersionAheadOfFlag` guard — step 7 now says plainly that
redeploying whichever image was live before this deploy is the only safe
lever, not a fixed release number (reworded again in the re-review below,
which found the runbook had drifted back to naming "Fly v21"). Five
should-fix items also landed: Energy-aware, user-scoped credited-XP reads
in receipts and the list; the correction's idempotency keyed to its stored
operation (migration `v65-activity-correction-operation`, renumbered from
`v64` after the master merge below), refusing a
repeat that names a different target; `settleActivity`'s waived result is
now required, never silently ignored; and the four tests the review named
"cannot fail" were strengthened or rewritten to actually exercise what they
claimed to cover.

**Switched on.** `ScoringVersion.current` is `.v6` and `game/deploy/fly.toml` sets
`ACTIVITY_SCORING_ENABLED = "true"` (the code's own env-var default stays
`false`, for any deploy that doesn't set it explicitly); the flip landed as
its own revertable commit at the tip of the PR #228 work
(`9fe1d3bf`, after an earlier attempt at `f0225c43` was reverted at
`eac3780e` for not yet having the review fixes below). The rollback floor is
unchanged from stage 4: an image older than `v59-activity-awards` cannot
read an `activity` row once any exists, and must never be deployed once one
does.

**Re-review of PR #228 (28 Sep) found six more issues, all now fixed on this
branch.** Blocker: a Hevy row that links to or waits on a Health-started
activity dropped that activity's receipt on the phone and Watch — the
header counted the XP, the row and any pending "Same activity?" question
didn't, because the receipt lookup matched only Hevy-shaped activity ids.
Fixed by carrying the Hevy exercise index on the wire payload itself
(`ActivityReceiptPayload.hevyExerciseIndex`, computed server-side from the
record's own `source_workout_id`), so lookup no longer depends on the
activity id's shape (`app/sources/Shared/ActivityReceiptLookup.swift`,
`game/sources/IronroadPersistence/SQLiteActivityReceipts.swift`). Deleting a
Hevy workout after switch-on left its cardio activity's XP in the skill
totals but hidden from every Adventure Log row — per plan decision D4
(Hevy edits/deletions stay detection-only), the fix keeps the XP and
restores the activity's own row once its only Hevy touch's parent workout
is soft-deleted (`SQLiteActivityReceipts.swift`,
`SQLiteWorkoutHistoryStore.swift`). The correction CLI's body-mass wiring
in `game/sources/ironroad-server/Entrypoint.swift` — deliberately untested, per
`game/Package.swift`'s own comment on that thin executable target — is now
covered by extracting `SQLiteActivityCorrectionStore.datedBodyMassResolver`
into the tested library. `operationTargetMismatch`, `settlementNotWaived`,
and a repeat `apply` returning the figures stored at the first apply all
gained tests. The rollback step now names redeploying whichever image was
live before this deploy, not a Fly release number that would go stale.

Merging master (PR #240, `nt-diary-notices`) after these fixes renumbered
this stage's two migrations from `v63`/`v64` to `v64-activity-revision-related-id`/
`v65-activity-correction-operation`, since master's `v63-diary-tier-push`
took the `v63` slot first; no rehearsal had applied the old names, so the
rename was safe. A new migration-ledger test proves a database already at
`v63-diary-tier-push` upgrades cleanly through both
(`game/tests/IronroadPersistenceTests/MigrationLedgerTests.swift`).

Plan: `docs/superpowers/plans/2026-09-27-activity-stage5-receipts-and-switch-on.md`.
Independent review: PR #228 (28 Sep).

**ACTIVITY SCORING, STAGE 4 — PRE-MERGE FIXES, 2026-09-28.** A re-review of
the fixes below (verdict: safe to merge with the flag off after one more
change) found the new `v60RebuildsProjectionRunWithoutBreakingForeignKeys`
test could not fail on a Mac: a plain `DatabaseQueue` uses Apple's system
SQLite, whose `legacy_alter_table` default doesn't rewrite a renamed table's
foreign keys, so it passed against the *old, broken* rename-first v60 order
too. Fixed by forcing `PRAGMA legacy_alter_table = OFF` in the test's own
`Configuration.prepareDatabase`, reproducing production's Linux libsqlite3
behaviour on every platform. Proved it: reverted v60 to the old order
locally (never committed), reran — `SQLite error 19: FOREIGN KEY constraint
violation - from correction_event(user_id, projection_run_id) to
projection_run_v34(user_id, id)` — restored the fix, reran — passes. Also:
`resolveActivity` and `linkRecord` lost their own `{ _, _, _ in nil }`
body-mass-resolver default (the same blocker-2 trap, left open for the next
caller even though every production caller already passed a real one); and
the settlement sweep now orders its due list by `settle_after` (not
`activity_id`), so an unrelated backlog can never starve a genuinely overdue
activity out of the 500-row cap, and rethrows `CancellationError` instead of
logging and continuing past a graceful shutdown mid-sweep.

**ACTIVITY SCORING, STAGE 4 — INDEPENDENT REVIEW FIXES, 2026-09-28.** PR #187's
independent review found 2 blockers and 6 should-fix issues; all fixed on this
branch. **Blocker 1** (mattered even while the flag stays off): v60's
`projection_run` rebuild renamed the *live* table before creating the
replacement, and on SQLite 3.26+ with `legacy_alter_table=0` (production's
Linux libsqlite3 — Apple's system SQLite defaults the other way, which is why
the macOS suite never caught it) a rename under `PRAGMA foreign_keys = OFF`
(this migration's own `.deferred`) rewrites every child table's
`REFERENCES projection_run` clause to the renamed name; the following
`DROP TABLE` then left `body_mass_reading` and `correction_event` referencing
a table that no longer existed, so a real deploy's `foreign_key_check` would
fail and crash-loop at boot. Fixed by creating the replacement table under its
own name, copying, dropping the *old* table, then renaming the new one into
place — v34's own order for the same kind of rebuild. Reproduced the failure
and the fix directly against Python's non-Apple SQLite (3.53.4,
`legacy_alter_table=0`); a new migration-ledger test
(`v60RebuildsProjectionRunWithoutBreakingForeignKeys`) migrates a database
with real rows in every affected table through v59–v61 and asserts no
dangling foreign key and no leftover temporary table name.

**Blocker 2** (mattered once the flag is on): `settleActivity`,
`answerActivityQuestion` and both activity stores used `performReplay`'s
default body-mass resolver (`{ _, _, _ in nil }`), but replay resolves body
mass for *every* non-frozen workout ever scored, not only those after its own
anchor — so any account with real lifting history threw `bodyMassRequired`
the instant an activity settled or answered a question, and a Hevy commit
that tried to settle one lost the *whole workout's* XP, lifting included. All
four now require the caller's dated resolver explicitly (no default); new
end-to-end tests in `ActivityIngestIntegrationTests.swift`, through the real
`ScoringWorkoutProcessor`/`SQLiteHealthActivityStore`/`SQLiteActivityAnswerStore`/
`SQLiteActivitySettlementStore` with genuine lifting history in the database
and production's `immediateNeutral` Energy policy, cover the sweep settling,
a Hevy commit settling an activity inline, a Health submission completing
one, and a "Same activity?" answer.

**Should-fix, all six:** the Roadwarden's proof now compares against the
Health record's own `occurred_at` (not the activity's, which is the founding
Hevy workout's and never moves) and accepts a `separated` record, matching
what settlement itself pays; the Hevy commit's settlement now reads
`ROADWARDEN_ENABLED` (`randomEventsEnabled`), not `LIFTING_VISITORS_ENABLED`,
so the Roadwarden's arrival no longer depends on whichever source happened to
arrive first; a Hevy-held activity's equipment-pilot win is now finalised
into the bag directly (`finalizeEquipmentDiscoveries`) since it opens no
outcome of its own to do that automatically; the settlement sweep now settles
each due activity in its own transaction, logging and continuing past a
single failure, capped at 500 activities per pass, instead of holding the
whole backlog in one writer transaction; the v60 upgrade test above; and the
"every Energy read site" agreement test now calls the real `legacyPeakXP`
(extracted from `legacyDecayPlan`) instead of restating its SQL.

**Minor findings:** fixed — a duplicate Health submission for a still-pending
record now reports `baseXP: []` like its first response, instead of the
target activity's real base XP; the ingest skip copy for an activity row no
longer presumes "its own" before identity resolves it; the phone's
`cyclingPower` HealthKit permission is now gated on
`ScoringVersion.current.activity != nil`, so it is not asked while the
feature is off; the heart-rate score's plausibility bound now uses the
session's elapsed time (matching the phone's own segment-derived figure),
not just active time; `ServerComposition.build` now fails fast at boot if
`ScoringVersion.current.activity` is non-nil while `ACTIVITY_SCORING_ENABLED`
is false (untestable directly today, since `ScoringVersion.current` is
presently hardcoded to `.v5`, but inert and ready).

**Before the flag goes on** (re-review of a6f363bb, 28 Sep 2026 — both are
deliberately left for stage 5, since neither is reachable while
`ACTIVITY_SCORING_ENABLED` defaults false and nothing else calls either
path):
- **Finding 5 residual:** a Hevy-held activity's equipment-pilot win is now
  finalised into the bag (`finalizeEquipmentDiscoveries`), but the finaliser
  skips `queueEquipmentDiscoveryPush` — the push notification
  `SQLiteWorkoutOutcomeFinalizer.swift:315` sends for every other discovery.
  The player would get the item with no notification telling them so.
- **Finding 10:** a repeated Separate answer's `activityIDs` still differs in
  shape from the first response (one id vs. two, contradicting
  `ActivityAnswerReceiptPayload`'s own doc comment). Fixing it needs the
  original pending activity id persisted somewhere retrievable after the
  record moves to its own new activity — a schema question, not a one-line
  fix.

**ACTIVITY SCORING, STAGE 4 — 2026-09-27.** A Hevy row and a Health workout
that are the same effort now settle as one activity, one award, whichever
app's record arrives first. `ActivityMatching.decide`
(`game/sources/IronroadCore/ActivityMatching.swift`) is the pure D4 rule: same
`ActivityType`, the Health window inside the enclosing Hevy window widened
by a five-minute grace (owner decision, 27 Sep), and — when at least one of
distance or active duration is present on both sides and every present
figure agrees within 5 per cent — a *sure* link; otherwise, if timing and
type still match, a *doubtful* one that asks "Same activity?" and pays
nothing until answered. The richer record pays: power beats distance beats
heart rate beats duration-only, ties going to Health (owner decision 5).
`resolveActivity` and `linkRecord`
(`game/sources/IronroadPersistence/SQLiteActivityIdentity.swift`) found, link or
hold a newcomer pending inside the ingest's own write transaction; a link
re-prices the activity under its originally stamped rules version and
writes an audited `activity_revision` row even when the figure does not
change, so the receipt can name both sources. D5 holds: a revision moves
XP only — Kinetics, drops, pets and the Energy debit, once forged, never
move again (`reconcileKinetics` now skips every `activity-` id).

Loot (owner decision 2) is the hard part that isn't Task 3/4: nothing is
rolled at founding or at a link. Each activity **settles once**
(`game/sources/IronroadPersistence/SQLiteActivitySettlement.swift`,
`settleActivity`/`settleDueActivities`) — when it holds a paying record
from both sources with no record still pending, or six hours after it
began [ASSUMPTION — owner question 10, the settlement window is not yet
confirmed; the default lives as the one named constant
`ActivitySettlement.windowSeconds`] — and its drops, pets, clue scroll,
Kinetics forge and possible Roadwarden arrival are drawn from a stream
seeded only by the sorted ids of its settled records, so two arrival
orders that reach the same set produce byte-identical loot. Settlement
never runs while its Hevy workout's Energy outcome is still pending. A
Hevy-held activity opens no outcome of its own (owner decision 6; it will
show inside its workout's entry from stage 5). "Same activity?" answers
(`answerActivityQuestion`, same file) are final: *Same* links exactly as a
sure match would and is idempotent; *Separate* founds the doubtful
record's own activity (link state `separated`, which pays precisely as
`founding`/`linked` do — settlement's own paying-state check had to learn
this the hard way, see `docs/retros/`) and never settles either side
immediately, since a split answer leaves both single-source.

**ACTIVITY SCORING, STAGE 4 FINISHED — 2026-09-28.** The two items the first
stage-4 pass flagged as not built are now wired: `POST
/activities/questions/:recordID/answer` (`SQLiteActivityAnswerStore`,
`ActivityAnswerStore` in `game/sources/IronroadServer/Stores.swift`,
`WebhookRouter.swift`) answers "Same activity?" behind
`ACTIVITY_SCORING_ENABLED`, and `ActivitySettlementService`
(`game/sources/IronroadServer/ActivitySettlementService.swift`) sweeps due
activities every `ACTIVITY_SETTLEMENT_INTERVAL_SECONDS` (default 300, 0
disables), built only while `activityScoringEnabled` is also true. Both
reuse the persistence layer (`answerActivityQuestion`,
`settleDueActivities`) that was already complete and tested.

Addendum Task A3 (owner decision 1) also landed: a Hevy-founded activity's
`activity.energy_workout_id` names its founding workout, migration
`v61-activity-energy` (renumbered from the addendum's own `v58`, since this
branch's stage-4 migrations moved to `v59`/`v60` across two merges with
master — see the migration's own comment). `DerivedAwardEntry` gained
`energyMultiplier`, so `Projection.apply(derivedAward:)` credits a
Hevy-founded activity at its workout's terminal Energy tier — nil (pending)
credits zero and no Move Points, exactly as a pending workout does — and a
Health-founded activity stays at the neutral 1. `kineticsEligibleXP` resolves
the same indirection before forging.

**Strategist follow-up, same day: every credited-XP read site now agrees.**
Owner decision 1 binds every place that joins a workout's Energy outcome to
its XP rows, not only `SQLiteSkillXPStore.totals`. The join condition is now
one shared function, `activityAwareEnergyOutcomeJoinSQL(eventAlias:)`
(`game/sources/IronroadPersistence/SQLiteActivityAwards.swift`), used everywhere
such a join exists, so the sites cannot drift back apart. Audited every
`recovery_energy_xp_outcome` reference in `game/sources/IronroadPersistence`:
- **Fixed** (previously read a Hevy-founded activity as the neutral
  multiplier regardless of its workout's real tier): `SQLiteStores.swift`
  `readTotals` (`SQLiteSkillXPStore.totals`, two joins); `SQLiteSkillLedgerStore.swift`
  `readAwards` (the skill ledger detail — a pending activity's row was
  wrongly showing as credited, since no direct match reads as "not pending");
  `SQLiteSkillDecayStore.swift`'s legacy pre-projection evaluator
  (`legacyDecayPlan`'s peak-XP query — the path an account with no
  `workout_scoring_input`/`derived_award` row still takes); `SQLiteDecayDigestStore.swift`'s
  matching legacy fallback (`readLegacyDigestTotals`, two joins);
  `SQLiteWorkoutHistoryStore.swift` `readWorkoutAttributions` (a workout
  list/detail item's own attribution); `SQLiteJourneyStore.swift` `readAwards`
  (Move Points — a Hevy-founded activity previously earned none at all,
  resolved or not, since its own id never matched a workout debit or the
  legacy `derived_award` table either).
- **Already correct, no change**: the modern Projection-replay path for
  decay and the digest (`evaluateProjectedDecay`/`readProjectionStream`,
  used whenever any workout or derived award has ever been recorded) —
  already went through `apply(derivedAward:)`'s own `energyMultiplier`.
- **Not applicable** (verified, no code change needed): the equipment
  drop/discard/list gates, the session-drop open/list gates and the skill
  pet ownership gate (`SQLiteEquipmentStore.swift`,
  `SQLiteSessionDropStore.swift`, `SQLiteSkillPetStore.swift`) — each only
  checks a binary "pending or not" status on rows that `settleActivity`
  itself never writes until the activity's Energy is already resolved, so
  the join's absence of a match was always going to read as "terminal"
  correctly; the skill pet peak-XP curve (`earnedXPEventSumFromSQL`) — never
  Energy-adjusted for any workout, activities included, by pre-existing
  design; every read in `SQLiteRecoveryEnergyXPStore.swift` and the
  `SQLiteWorkoutOutcomeFinalizer.swift`/`SQLiteRecoveryEnergyWorkoutDebitStore.swift`
  writes — these operate on a real Hevy workout's own id only, never an
  activity's; `SQLiteWorkoutHistoryStore.swift`'s set-level attribution
  (`readExercises`) and `SQLiteMonitoringStore.swift`'s pending-outcome
  count — no `workout_set_xp` row or credited-total concept involved.
  Task A4 (the workout list's own cross-workout total addition) has not
  been built on this branch at all, so there is no live "workout list
  total" computation yet to agree or disagree.
- Deliberately unchanged: Health-founded activities and legacy derived
  awards still contribute nothing to Move Points (`SQLiteJourneyStore`'s own
  `derived_award` special-case only recognises the real table, which
  activities were never written into) — that is today's existing
  behaviour for anything with no Energy debit, not something owner decision
  1 speaks to, and this pass did not extend it.

Pinned by `everyEnergyReadSiteCreditsTheSameFigureForAHevyFoundedActivity`
(`game/tests/IronroadPersistenceTests/SQLiteActivityAwardTests.swift`): seeds a
Hevy-founded activity resolved at 3/4 alongside one still pending, and
asserts `SQLiteSkillXPStore.totals`, the skill ledger, Atrophy's legacy
evaluator and the decay digest's snapshot all credit the identical figure —
the resolved activity's share, nothing from the pending one.

Also finished: `roadwardenArrivesAtSettlementWhicheverOrder`
(`game/tests/IronroadPersistenceTests/ActivitySettlementTests.swift`), moved from
stage 3 as the stage-4 plan named it. Writing it surfaced a real bug in
`settleActivity`: the Roadwarden's proof id was built from the paying Health
record's own `recordID` (e.g. `"derived-health-a"`) rather than its
`sourceWorkoutID` — the Health workout's own UUID the phone's
`RandomEventHealthProof` already sends (`"derived-<uuid>"`, stage 3 Task 4).
Fixed in `SQLiteActivitySettlement.swift`.

Still switched off exactly as stages 2–3 left it: `ScoringVersion.current`
stays `.v5`, `ACTIVITY_SCORING_ENABLED` still defaults false, the settlement
sweep and the answer route are both gated behind it too, and v1–v5 replay is
unchanged (existing golden tests still pass byte-identical).
Plan: `docs/superpowers/plans/2026-09-27-activity-stage4-activity-identity.md`,
addendum: `docs/superpowers/plans/2026-09-27-activity-owner-decisions-addendum.md`.

**ACTIVITY SCORING, STAGE 3 — 2026-09-27.** `POST /activities/health`
scores a Health workout summary (D6: type, start, end, active duration,
distance, average power, the phone's own scoring method, the Health workout
UUID and a source revision, plus one heart-rate-derived figure — never a
heart-rate series — only for the heart-rate method) with the same
`ActivityScoring.score` a Hevy row uses, founding an activity award. It
rolls no one-off reward at founding (drops, pets, clue scrolls, Kinetics,
the equipment pilot roll, the Roadwarden's arrival, the workout outcome):
stage 4's settlement rolls those once, from order-free inputs, so the loot
is the same whichever app's record arrives first (owner decision 2, 27 Sep
2026). Two independent switches keep it off: the server answers 503 unless
`ACTIVITY_SCORING_ENABLED` is true (default false), and the phone only ever
calls the route when `ScoringVersion.current.activity != nil` — still v5,
so both switches are off in production today. Stage 4 must land before
stage 5 turns either one on. Plan:
`docs/superpowers/plans/2026-09-27-activity-stage3-health-workouts.md`.

**ACTIVITY SCORING, STAGE 2 — 2026-09-27.** Hevy cardio exercises (rowing,
running, walking, hiking, swimming, cycling, elliptical, stairs, HIIT, skipping,
yoga, Pilates, plus 14 previously-unmapped templates now scored as general
cardio per the owner's 27 Sep answer; table in
`game/sources/HevyKit/HevyActivityAdapter.swift`) found their own activity award
inside the Hevy score commit, but only under a scoring version with activity
rules. `ScoringVersion.current` is still v5, so live ingest is unchanged.
Replay grades stored base XP and never re-scores evidence. One owner
question (Energy tier multiplier for a Hevy-founded activity) is flagged
open rather than implemented — see the plan's owner-answers note and this
session's report; it needs a cross-cutting change to eight persistence
files that currently key Energy's read-time projection off a workout's own
id, not an activity's founding-record id.
Plan: `docs/superpowers/plans/2026-09-27-activity-stage2-hevy-rows.md`.

**ARMOURY GALLERY — 2026-09-24.** Thirty outfit illustrations now match the
simplified pilot and are published in the phone gallery, with originals and
small-size comparisons. They remain candidates; no new runtime items were
activated. Ollie requested a token-saving stop after pushing the work and
handover. Read [the handover](art/2026-09-24-armoury-pilot-style-handover.md)
for evidence, the open-PR stopping point and the next integration steps.

> **Current visual authority (2026-09-08):** `docs/art/visual-standard.md`
> and `design/style/approved-visuals.json` record the approved character/fight
> look and Closer map framing. `docs/product/2026-09-08-intent-only-combat.md`
> makes intent-only binding. These supersede conflicting presentation guidance
> below, not mesh/generator schemas or combat balance. Read them before visual
> work; run `python3 tools/art/validate_art.py` before handing it off.
> **Fight reference cleanup (2026-09-24):** use only `design/style/fight.png`
> and manifest-approved sources: traveller bottom-left, opponent further away
> towards the upper-right. Superseded and rejected scenes are retired; do not
> restore them from old branches or use runtime proof captures as design targets.

**ACTIVITY SCORING, STAGE 1 — 2026-09-22.** `IronroadCore` now carries the
signed-off activity rules as `ActivityScoring` and scoring version 6, which
is registered but not current: nothing ingests under it until stage 5 of
`docs/superpowers/plans/2026-09-22-activity-scoring-stage1-shared-scorer.md`
switches it on. `ActivityScoringMatchesSignOffTests` fails if Core ever
drifts from `tools/qa/calibration/activity-scoring/report.md`.

**OLLIE'S 24 SEPTEMBER ANSWERS RECORDED — 2026-09-24.** Ollie answered a consolidated question
list across decay warnings, achievement diaries, random events, personal records, items and
pending art reviews, and skipped the rest for later. The durable record, with his own words
quoted, what each answer changes and which branch is building it, is
[`docs/product/2026-09-24-owner-answers.md`](product/2026-09-24-owner-answers.md); the
still-open Armoury-stats-draft call and the reversal letting monsters and bosses drop XP gear are
also folded into `docs/product/2026-09-23-item-concepts-and-drop-table.md`'s "Decisions for
Ollie" section. Nothing in this entry is built here — read the record for where each answer's
work actually lands, and read it before re-asking any of its "Postponed" questions.

**WORLD GENERATOR IN SWIFT — 2026-09-22.** `game/sources/IronroadCore/World/` is a
port of the Python reference world generator (`tools/world`), so the app can
build a region from its seed and levels on device. It reproduces the three
golden regions byte for byte and all 630 regions of the parity sweep
(`design/assets/world/parity/1.0.0/`, regenerated by `tools/world/parity_sweep.py`),
including the ones the reference refuses. Change the reference, rerun the
sweep, and the Swift suite tells you whether the port still agrees. The sweep
found that the reference refused about one region in two hundred (no place left
for an event node). Ollie chose a retry: since 2026-09-22 a refused attempt is
rebuilt under a derived seed (contract §4.8 step 25, W-GEN-02), in both Python
and Swift, and every region that already worked is byte-identical. Nothing on
the phone uses the port yet. Read [the port record](world/2026-09-22-generator-swift-port.md).
The composer, which decides what stands along the roads and what is in view,
followed on 2026-12-22 under the same rule, with its own sweep
(`tools/world/composer_sweep.py`): [its record](world/2026-12-22-composer-swift-port.md).

**POWER AND WORKOUT REWARDS — 2026-09-19.** Ollie approved a 70/30 Power
headline: seven primary skills (Chest, Back, Quads, Hamstrings, Glutes, Endurance,
Conditioning) and eight ancillary (Shoulders, Biceps, Triceps, Forearms, Calves,
Core, Flexibility, Prayer). Average within each group, combine, then round once.
His total-280 profile is Power 21; the workout shows 19 → 21. This replaces the
initial equal-mean draft. Phone and Watch Skills retain their original ungrouped layout and tile order;
Ollie explicitly rejected visible Primary/Ancillary sections. The next-level guide,
recap, complications and future notices use the weighted maths.
`codex/power-forge-feedback` also implements whole-number receipt XP, skill reward
cards with optional recorded details, and the approved three-strike forge: XP
forms a realistic molten lump, then the hammer forms a puck, blank and stamped
coin. The finished pose holds for the player. Combat v1 keeps its existing
weighted input; XP, Kinetics and decay are unchanged. Stable `fitness` identifiers
and frozen historical notification copy stay compatible. Complication formula
version 2 prevents old headline-only readings appearing under the new formula.
See [the amendment](product/2026-09-19-power-and-workout-rewards.md) and
[qualification](../design/reviews/2026-09-19-power-forge-feedback/README.md).
Fly v11 is deployed from merged revision `553cb806` after snapshot-backed
migration and exact-image Linux startup checks. The iPhone is installed and
verified on 0.1.0 (1713); Watch installation/verification remains blocked by a
locked device and developer-tunnel timeouts. See [the release receipt](operations/2026-09-19-power-forge-release.md)
for current rollout status and the pre-existing monitoring caveat.

Paste this, or point Claude at it: *"Read docs/handover.md, docs/lessons-learned.md
and docs/ironroad-app-spec.md, then continue."*

**`docs/lessons-learned.md` is not optional reading.** It records what this
project has already got wrong — merges that looked clean and were not, a
migration that passed every test and crash-looped in production, secrets that
staged empty without failing. Every entry cost real time once. Add to it when
something bites you.

You are continuing work on **Ironroad**: a personal iOS + watchOS app that turns
logged training into RuneScape-style skill levels. Single user, no accounts, no
sharing, not shipping to the App Store.

**MIGRATION REHEARSAL PORTABILITY — 2026-09-23.** [PR #145](https://github.com/OlliePage/ironroad/pull/145), branch
`Codex/migration-rehearsal-portability`, node `qa-migration-rehearsal-portability`,
repairs explicit external build/cache paths, compiler module-map discovery,
closed-WAL validation and fail-closed migration execution. The snapshot caller
forwards the new required work directory; `tools/scripts/rehearse_sqlite.py` prompts
for paths safely. Local evidence: 13 command tests, 7 caller tests, 6 ledger
tests, 22 database tests, and a synthetic v40-to-v43 upgrade plus repeat with
all seeded records unchanged. Independent review has no remaining findings.
Proved on the laptop the same evening (Swift 6.4, local disk): SwiftPM is pinned
to its native build system, since Swift Build writes no build plan; four
non-`Sendable` `Row` reads in master's tests, which stopped every laptop
rehearsal, now read `SQLiteTestRowSnapshot` values; and a synthetic v40
upgrade to the latest migration, plus a closed-WAL repeat, passed. The `Row`
fix is [PR #159](https://github.com/OlliePage/ironroad/pull/159)'s (node
`qa-test-row-sendable`): this branch carries byte-identical copies of its two
test files, so either PR can merge first and the other still merges cleanly. The laptop command was
`python3 tools/scripts/snapshot_rehearsal.py all --build-work-root "$PWD/.git/snapshot-rehearsal-build"`,
run from `~/Developer/ironroad` (since 23 December the build needs `--local-build`). Its local checks refuse a missing SSD before
anything is created on Fly.
The 24 September SSD follow-up removes the snapshot caller’s obsolete space-in-path
restriction and repairs its closed-WAL reads. It passes 35 Python checks and
real v40-to-v49 migration/repeat checks with all five seeded tables unchanged;
the real caller also reads the closed-WAL ledger. Cleanup guidance now protects
other release attempts. After merging master at `f8bc9af0`, all 2,618 Swift tests
and both generic iPhone/Watch simulator compile gates pass; the real rehearsal
also passes again through v49. Local implementation and verification are complete.
The morning SSD rename follow-up at `1f9edb4f` updates its guards to
`/Volumes/2TB_SSD_Storage` and repeats all 2,618 Swift tests plus both native
compile gates successfully; 29 helper/caller checks and the real storage
preflight pass. PR #172 carries the general path defaults.
An unchanged nightly session should select the next ready unclaimed roadmap item.
Review/merge the PR, then obtain separate authorization for production snapshot
qualification; no deployment or physical-device acceptance is implied. Read the
[record and storage receipt](operations/2026-09-23-migration-rehearsal-portability.md).

**WEEKLY DECAY DIGEST — 2026-09-22.** [PR #114](https://github.com/OlliePage/ironroad/pull/114)
(`Codex/weekly-decay-digest`, node `nt-decay-warnings`) adds counted 48-hour
level-drop forecasts, durable weekly throttling, scoped inbox detail and shared
outbox delivery, plus live skill-tile risk markers from fresh canonical forecasts
that clear after mutations and never restore from cache. Emission stays off by
default (`DECAY_DIGEST_ENABLED=false`). The Xcode laptop closed the Apple holds.
Its first iOS build found a test compile error, now fixed. iPhone and Watch
unit tests pass on iOS/watchOS 26.5; the Watch canonical-arrival hook is covered
by mutation-checked tests. A Simulator acceptance proves the tile marker, its
VoiceOver wording and pause retirement against a QA rig. Five iPhone UI tests fail
identically on master and are tracked separately. Deploying still needs the
runbook's v41 migration rehearsal, and enabling the flag needs compatible
physical clients; read the
[implementation and qualification record](operations/2026-09-16-weekly-decay-digest.md)
before deploying or enabling.

**ROADWARDEN NATIVE COMPLETION — 2026-09-24.** The original native slice merged in PR #101. `Codex/roadwarden-completion` integrates the tactile visual-finish art, four distinct lamp grades, sRGB icon exports, right-hand staff continuity, bounded cloth/left-wave/parallax motion, illustrated casket opening and an isolated native walkthrough. `ROADWARDEN_ENABLED` is now explicit in production and QA configuration, still false by default and independent of the lifting flag. Native and portable qualification evidence and the remaining physical-device/release gates are in [the current review](../design/reviews/2026-09-24-roadwarden-native/README.md). The old unavailable-Xcode note is historical; no production activation is implied. Remaining visitors require their own phone/Health/Watch work and reconciliation of the still-unselected replacement names in PR #168.

**RANDOM EVENTS — 2026-09-14.** Ollie asked for old-school RuneScape-style
random events: a visitor themed on a skill sets a fitness challenge scaled to
the player's real level and pays lamps or cosmetics. The design is
[the amendment](product/2026-09-14-random-events.md); the pure rules,
ladders, copy and six catalogue cosmetics are built and tested in
`IronroadCore` under `it-random-events` (PR #93, merged). The Quarryman and
the Ironbelly are drawn, judged and paid on the server behind
`LIFTING_VISITORS_ENABLED` (see "Server side, 2026-09-23" below); the flag
stays off, so nothing shows on a device beyond what Roadwarden native adds.
**Ollie accepted the design on 2026-09-24, with two changes** (`it-visitor-rework`,
PR #168): a visitor that departs unfinished now says a short farewell instead
of vanishing silently, and the Quarryman's total-weight goal — "dumb and hard
to deliberately do" — is replaced by `strength_goal`, one working set of a
target weight for a target rep count. Every other number stands as published;
one design question stays open in the amendment (whether the strength-goal
ratio should vary per skill against `StrengthStandardsRegistry` rather than
use one generic curve), and the five placeholder visitor names are renamed,
with new art, in a later batch on `it-random-events-ui`. Three follow-up
nodes are filed as designed: `it-random-events-server` (merged, see below),
`it-random-events-health` and `it-random-events-ui`.
Ollie's presentation steer is recorded in the amendment: an arrival plays like
a short *Dave the Diver* cutscene, then the visit sits as a static notice board
on a backdrop themed to the skill. He also decided that **clue scrolls live in
the bag**, as in OSRS, one slot, opened on tap; the Quests panel becomes the
visitor's board. See [the clue-scroll amendment](product/2026-09-14-clue-scrolls-in-the-bag.md);
`it-quests-ui` is re-briefed by it and nothing on the server changes yet.
**Server side, 2026-09-23 (`it-random-events-server`):** the Quarryman and the
Ironbelly are drawn, judged and paid inside the Hevy score commit, with an
arrival push (category `IRONROAD_VISITOR_ARRIVAL_V1`, migration v49), all behind
`LIFTING_VISITORS_ENABLED`; see [the plan](superpowers/plans/2026-09-23-it-random-events-server.md).
Ollie decided on 2026-09-23: "keep random events off if it cant be shown". The
flag stays off until `it-random-events-ui` ships and the phone can show lifting
visitors; do not enable it before then. Since `it-random-events-guard` the
visitor step runs in its own savepoint, so a visit the server cannot read is
logged and skipped and the workout still scores.

**TIMED HOLDS — 2026-09-14.** Ollie's 41-second plank scored nothing because the
adapter skipped every Hevy `duration` template before reading a set; that was
MVP scope, never a formula decision. Scoring version 3 scores a hold as a
bodyweight set whose repetitions are its seconds divided by three (load is body
mass; everything downstream unchanged). Plank, side and reverse plank, hollow
rock, L-sit, dead hang and wall sit score; cardio-, full-body- and
other-tagged `duration` templates still map to no skill and stay unscored;
distance and step work stays cardio's. v1 and v2 replays are untouched. Read the
[design](superpowers/specs/2026-09-14-timed-holds-design.md), which carries
the worked numbers and the rejected options. The September 14 session was
ingested under v2 with its planks dropped from the stored scoring input, so no
replay can recover them from the database. After the server is deployed, first
check that every stored row is stamped 2 (`SELECT DISTINCT scoring_version FROM
workout_log;` and the same for `derived_award`, on a snapshot); a `1` anywhere
means the global rescore would strip that workout's Move Points
(`SQLiteJourneyStore` keeps legacy Move Points only for rows still stamped 1),
so stop and route it through the runbook's snapshot and rehearsal gates instead.
If only `2` appears, run `ironroad-server rescore --to 3 --operation
timed-holds-v3` (restamps and replays; nothing changes for a v2-stamped workout,
because v3 equals v2 for every stored input) and then edit the session in Hevy
(a note is enough) so reconciliation re-ingests it under v3. All three steps
are Ollie's, under the runbook's production-mutation rules. The captured
`full-body-a` fixture now reaches total level 168 at 80 kg (was 151), pinned in
`CapturedFixtureTotalLevelTests` and the iOS acceptance test.

**IRONROAD MIGRATION — 2026-09-13.** The project now lives at
`~/Developer/ironroad`; all 35 checkouts and existing working edits were preserved.
The repository scrub merged in PR #90. After explicit approval, the isolated
pre-cutover cloud app was permanently removed at 22:18 UTC; its independently
verified local database backup remains. Current production data and identities
are unchanged. Read the [migration checklist](operations/ironroad-rename-completion.md)
and [retirement receipt](operations/2026-09-13-legacy-deployment-retirement.md).
Codex project reopening and a fresh unlocked-device version check remain separate.

**LEVEL-UP NOTIFICATION FEEDBACK — 2026-09-14.** Ollie rejected the aggregate
"46 levels gained!" push and in-app card as noise, rejected the paged black
level-up dialog, and asked for a Fitness (combat) level congratulations. PR #92
(`nt-level-up-feedback`): the server never sends the aggregate push beside
per-skill notices (a forged Kinetics balance no longer reinstates it), Fitness
joins the per-subject notice pipeline through `LevelUpSubject` and migration
**v38-fitness-level-notices** (a notice-table rebuild; F1 moves to v39+), the
phone receipt opens complete with a FITNESS LEVEL tile and no headline card,
and tray rows name final levels instead of counting them. Read the
[amendment](product/2026-09-14-level-up-notification-feedback.md) and the
[verification record](../design/reviews/2026-09-14-level-up-feedback/README.md):
package, native, Release and Linux gates pass, v38 was rehearsed on Linux SQLite
against the 13 September production copy, and the real-workout phone acceptance
passed once its runner was retargeted at the grouped Settings. **Not deployed:**
deploy the server first (v38 must be live; take the runbook §2 snapshot and §3
rehearsal), then `make -C tools update`.

**BANDS ON HEART-RATE RESERVE — 2026-09-15.** PR #100 on
`claude/vibrant-wright-vjn826` implements decisions 38 and 39 as scoring v4.
The reserve scale is `(rate − resting) / (maximum − resting)`, with band edges
30/60/70/80/90%, payments 2/3/4/5/6 points per minute and Conditioning from
band two; walks and hikes always credit Endurance. The phone submits base XP
at **35 per point**, and the server applies `P` at the credited skill's level.
Versions 1–3 retain their historical tables and multipliers. Health supplies
the fortnight median resting rate; a manual figure takes precedence and an
assumed 60 is labelled when Health has none. Stored explanations retain the
shipped median JSON key, with an explicit scale for new awards.

The laptop continuation fixes removal of a manual resting rate during a Health
read failure: the removed value no longer silently survives as a cache and
changes the next workout's skill/XP. Regression tests reproduce the failure;
genuine cached Health values still survive temporary read failures. Remaining
Swift concurrency errors in notification and Recovery Energy tests use the
existing immutable database snapshots. Roadwarden's native test uses the same
explicit Reduce Motion override pattern as the other phone presentation tests.

`CardioV4ProgressionTests` now runs the actual scorer and Core projection from
zero XP on declared weekly schedules: five hours of band-two riding reaches
Conditioning 99 in 1.01 years; five hours of band-one walking reaches Endurance
99 in 1.52 years; three 30-minute mixed rides at 90 points each reaches
Conditioning 99 in 3.37 years; two ten-minute band-two rides takes 15.14 years
(v2: 83.32). These are fixed schedules with no absences, equipment or bonus
rewards, not population forecasts. The E0 calibration executable remains pinned
to v2. See [qualification and exact assumptions](operations/2026-09-15-pr100-qualification.md)
for current platform results and the earlier machine's retained evidence.

**Storage on this laptop:** Ollie explicitly authorised local storage on
15 September; the external-SSD rule applies to his other machine. This task's
logs/results are under `.git/pr100-laptop/`, builds use the existing branch
checkout and explicit local Xcode paths. Roadmap tooling accepts an explicit
`IRONROAD_ROADMAP_SCRATCH_ROOT`; without it the SSD validation remains intact.
**Deploy order:** server v4 support first, then a phone submitting v4 awards.
No historical rescore is part of this change.

**CARDIO FROM APPLE HEALTH — 2026-09-14.** Ollie's Watch-recorded indoor cycle
on 14 September earned nothing because no code read recorded workouts from
Health: `pr-cardio` was still at the designed stage. `claude/vibrant-wright-vjn826`
builds it. `CardioXP.sessionXP` now follows decision 16 (heart-rate minutes
inside a recorded workout are the method; kilocalories are the fallback only
when a workout has no heart-rate reading, never a `max`), and the new
`CardioWorkoutScoring` in `IronroadCore` turns bounded samples into one
`DerivedAwardRequest` per workout (id `derived-<Health UUID>`, `occurredAt` the
workout's end, 50 a point under v2, median split, walks and hikes always
endurance). On the phone `HealthKitWorkoutClient` (anchored workout query since
activation, heart-rate query bounded strictly by each workout, trailing-year
maximum as a statistics query, age formula as fallback, background delivery)
feeds `CardioAwardStore` (protected per-scope document, byte-stable outbox,
`POST /awards/derived` with the app-write key), with a "Workouts from Health"
toggle (now the Apple Health switch in "Every workout counts") under Settings › Your preferences and the Adventure Log naming a derived
award as recorded in Health. Read the [S5 plan](superpowers/plans/2026-09-07-cardio-on-device.md)
for the design; Tasks 1 and 6 of it are what this branch delivers, without the
ascent deletion (Task 1's) or the modality map, migration and widened route
(Tasks 2 to 4, `pr-cardio-attribution`). **Verified on a Mac, 14 to 15
September.** `./tools/scripts/test.sh` passed with 2,127 tests in 244 suites, the
five cardio suites among them, and `xcodebuild test` on the Ironroad scheme
against an iPhone 17 Pro simulator passed on a clean bundle re-run:
IronroadTests 75 XCTest cases and 306 swift-testing tests, 0 failures;
IronroadUITests 36 tests, 5 skipped, 0 failures. The one failure seen on the
way was an unrelated timing flake, `PhoneCorrectionPresentationTests.testCorrectionOnlyInboxRendersItsCanonicalRow`
(a fixed sleep), which then passed three runs out of three in isolation.
`tools/scripts/regenerate-project.sh` regenerated `app/Ironroad.xcodeproj`, changing only
the ids of the four hand-registered cardio files (commit `9542a818`).
[PR #94](https://github.com/OlliePage/ironroad/pull/94) merged on 14 September
at 22:56 UTC (merge commit `aaa9ef86`). `make -C tools update-phone` installed 0.1.0
(1426) on the iPhone, which had to be unlocked for the install; the "app
updated" push it sends afterwards failed with exit 1 and is a separate
follow-up. Ollie turned on Settings › Your preferences › Workouts from Health
and the phone posted two derived awards to production:
`derived-bb0a6491-0246-4b4d-b015-ade0a42362a8`, "Interval effort", 1,292.46 XP
for the 14 September indoor cycle (Conditioning is now level 10), and
`derived-fed84a0e-6002-4523-89ca-4c3d42b2bc12`, "Steady-state effort", 165 XP
for a 4 September workout. `pr-cardio` is `live` on master (roadmap commit
`ab7f9a32`). **The first live award read a band low.** Ollie saw about 1,000 XP
for ten hard minutes that Fitness had placed in higher zones. The cause is the
bands' denominator: the first build took Health's single highest heart-rate
reading of the year, which a sensor spike sets. `pr-cardio-maximum-heart-rate`
(this branch) replaces it with the highest rate *held* for thirty seconds
inside a recorded workout, adds a hand-set maximum under Settings › Workouts
from Health, and shows the figure in use plus the last award's minutes,
points, median and minutes per band. That award stands: there is no correction
route for a derived award, so a wrong denominator can only be put right for
later workouts. **Open with Ollie:** whether ten hard cardio minutes at 50 a
point (1,500 to 2,000 XP to one skill, flat, no `P`) is worth enough beside a
lifting set that carries `P` at his level — decision 28 pinned the career arcs
rather than the per-session feel, and only he can move that rate, give cardio
`P`, or switch the bands to heart-rate reserve — which he did on 15 September; see the paragraph above. The Watch's own live figure
(`sh-watch-live-cardio`) is untouched. **Gates on this branch, 15 September:** the
Mac mini session that finished it has no full Xcode (only the command-line
tools), so `./tools/scripts/test.sh` ran and passed (2,140 tests in 245 suites,
the six new `CardioMaximumHeartRateTests` among them, and the test that pins
1,517.50 XP against a held 190 beside 1,011.67 against a 205 spike), but
`CardioAwardStoreTests` and the Settings › Workouts from Health check on a
phone are still owed to the Mac that carries Xcode, as PR #94's were: run
them with the next `make -C tools update`, and read the maximum shown there with its
source before trusting the next ride's band.

**SELECTED DEVICE UPDATES — 2026-09-13.** `make -C tools update-watch` and
`make -C tools update-phone` update one device; `make -C tools update` still selects both. The flag
form requires Make's separator: `make -C tools update -- --watch`. The updater validates
the selected device's eligibility in every embedded profile. Build 1318's Watch
failure was the new complication extension using an old wildcard profile without
the Watch UDID, separate from earlier CoreDevice connection failures. Read the
[diagnosis and TestFlight research](operations/2026-09-13-watch-update-reliability.md).
Physical qualification for this correction is recorded there when completed.

**WATCH COMPLICATION ART — 2026-09-13.** The Watch is independently verified at
**0.1.0 (1363)**, source `c358f3e1bdd9`, after PR #86 and a successful
`make -C tools update-watch`. Apple accepted the version-update notice. Kinetics now fills
the circular slot with a minted coin carrying the balance; its tinted/Always On
engraving preserves the rim and number in alpha. Fitness and Energy use larger
weapon/boot artwork and values without repeated names. Native Watch tests (91),
shared Swift tests (2,099) and both Release compile gates pass. Physical appearance
on Ollie’s tinted face still needs his review; do not treat native exports or a
verified install as visual acceptance. The `sh-complication-art` node is merged,
with deployment recorded separately. Read the [art release record](operations/2026-09-13-watch-complication-art-release.md)
and [native-size gallery](../design/reviews/2026-09-13-watch-complication-art/index.html).

Build 1341 had fixed the earlier Energy/Kinetics placeholders with bounded source
bitmaps and renewed Watch-eligible signing. Ollie confirmed the values, then
rejected its three-row presentation and opaque coin silhouette. That history is
in the [functional release record](operations/2026-09-13-watch-complication-release.md).

**APP UPDATES — 2026-09-13.** Run `make -C tools update` from the project root
(`~/Developer/ironroad`); the build checkout is managed internally. It installs
merged master on the physical iPhone and Watch with simple `[INFO]` progress
through both verified results. Raw logs are saved and recent command output is
shown on errors; long commands report activity every 20 seconds. `make -C tools update-background`
explicitly detaches; `make -C tools update-status` shows its receipt and `make -C tools update-check`
compares installed builds with current master.
Both Settings screens now include version/source identity. Read the
[app update guide](operations/app-updates.md) before changing the updater or
using its managed checkout. This is separate from Fly deployment and preserves
the existing app data and connection setup. Qualification evidence is recorded
with the `pl-device-updater` roadmap node.
Ollie explicitly rejected automatic launches during updates: install and verify
silently, then send a separate native version-update push to each verified
device. Never restore the old `devicectl process launch` step. Update notices are
distinct from workout notifications and use existing physical registrations.

For the **avatar** (the character contract, its pipeline and the road to the
production character) read `docs/character/avatar-handover.md` instead; it has
its own reading order, dragons and next items.

**NATIVE WIKI REVIEW — 2026-09-13.** The approved ninth Wiki tab, compact
A — Dark Panel Fitness guide and small centred Skills Total level footer are
implemented on `codex/fitness-wiki-native`. Native review feedback adds inline
next-level routes beside Home Fitness, clearer links to all skill routes, and
a grouped Settings overview with consistent detail navigation and no cog dot.
Equipment's native screen is
unchanged and has no Fitness entry; Watch navigation is unchanged. Ollie asked
to review actual app renders before proceeding: use the [native XCTest screenshot
gallery and qualification record](../design/reviews/2026-09-13-fitness-wiki-native/README.md),
not the earlier HTML mockups. The captures use an isolated sample character.
PR #88 is merged. Both physical devices are installed and independently verified
at **0.1.0 (1382)**, source `d7c41eb664a74`; Apple accepted both update notices.
The temporary coin samples are removed, leaving the real Kinetics stack and its
saved slot. See the [release evidence](operations/2026-09-13-fitness-wiki-release.md).

**WATCH COMPLICATIONS — 2026-09-13.** The first WidgetKit extension offers Fitness,
Energy and Kinetics in circular, rectangular, inline and corner slots. Read
[the complication amendment](product/2026-09-13-watch-complications.md) for
data ownership and setup. Open Ironroad once after installing, then add a
complication through the watch face's Edit screen. The Watch retains its original
private Keychain group and shares only a read configuration and small display
snapshot with the extension. The separate skill/total/lowest picker followed on
September 23 as a fourth, configurable Skills complication (see the amendment's
Skills section). [Verification](../design/reviews/2026-09-13-watch-complications/README.md) distinguishes
native builds and renders from manual watch-face acceptance.

`docs/ironroad-app-spec.md` is the authority on mechanics, formulas
and constants. `design/` holds the Claude Design bundle and is the authority on
appearance. Where they disagree, the spec wins on behaviour and the design wins
on appearance. Read both before writing anything. They are current — do not go
looking for newer versions.

**UPCOMING PHONE SHELL — 2026-09-10.** The text-free closed gate and slim
connected navigation frame are prepared on `codex/phone-gate-release` under
`sh-phone-gate-release`. The release root shows the gate; Map returns to it,
with no old chart or encounter entry. Other panels retain normal behavior.
The border stops at the upper/lower tab rows; safe areas stay plain. Read
[the implementation and simulator evidence](../design/reviews/2026-09-10-phone-gate/README.md).
This is a PR-stage app change, not a device install or a Kinetics implementation.

**PHONE FEEDBACK — 2026-09-13.** `codex/phone-feedback` implements player-paced
forging, native workout exclusion, compact skill history, the Inventory coin
pouch, stable panels and a Watch-style resource island. Map is now visibly
locked while the gate is closed. Read the [fourteen-item amendment](product/2026-09-13-phone-feedback.md)
and [verification captures](../design/reviews/2026-09-13-phone-feedback/README.md).
PR #74 is merged and the compatible DELETE route is live in **Fly v10**.
The physical iPhone is installed and independently verified at **0.1.0 (1232)**,
source `e9662b225e32`, including the heart's transparent appearance on the island.
The Watch update remains pending after Apple connection-service failures; its
last verified build is 1212. Production skills, XP, equipment and Kinetics are
unchanged. See the [release record](operations/2026-09-13-phone-feedback-release.md).

**INVENTORY AND NOTIFICATIONS — 2026-09-13.** Ollie approved the redesigned
28-slot bag, six coin/pouch stages (first pouch at 16, full at 60, overflowing at
250), and the persistent top-right notification panel reached only from Home
and Log. Native implementation merged in PR #76.
Equipped items leave the bag; phone drag/swap positions persist and mirror to
Watch as a read-only arrangement. The phone retains received notifications
until explicit clear; delivery acknowledgements no longer delete tray history.
See the [amendment](product/2026-09-13-inventory-notifications.md) and
[native verification](../design/reviews/2026-09-13-inventory-notifications/README.md).
Both iPhone and Watch are installed and independently verified at **0.1.0 (1268)**,
source `4c8169ea4f43`, after Ollie's own `make -C tools update` completed. Apple accepted
both update notices. This resolves the earlier Watch connection blocker. No backend
deployment or progress mutation was needed. See the [release record](operations/2026-09-13-inventory-notifications-release.md).

**INVENTORY TOUCH FOLLOW-UP — 2026-09-13.**
`codex/inventory-touch-review` implements direct finger dragging without
pull-to-refresh, Skills reset on tab re-entry, enlarged phone coin art and six
temporary review stacks. The overflowing pouch fits without cropping. All 2,099
portable tests, 373 native unit/presentation tests and four UI scenarios pass.
Physical thumb/finger and artwork acceptance remains Ollie's review after install.
See the [verification and final capture](../design/reviews/2026-09-13-inventory-touch/README.md).
Ollie coordinates Colima cleanup; this session only inspected it and deleted nothing.

**KINETICS RATE LOCKED — 2026-09-10.** The accepted design is **4,000 eligible
workout XP per Kinetic**, pooled across skills, with skill XP retained and
partial forge progress carried forward. Add earning/banking and the forge
celebration to the tighter workout loop. Read
[the conversion contract](product/2026-09-10-kinetics-forging.md).
Calibration must use this fixed rate, not the concept art's illustrative 100 XP.
Runtime implementation merged in PR #70 and the backend is live as Fly v9: durable fixed-rate forging, phone celebration and Watch balance/reward. See [the release record](operations/2026-09-10-kinetics-release.md) for deployment evidence. Both physical apps were installed and independently verified on September 11 at **0.1.0 (1212)**, source `767858a73585f`, through `make -C tools update` and `make -C tools update-check`. Apple accepted both version-update notices. See [the device release record](operations/2026-09-11-kinetics-device-release.md).

**NEXT PROGRESSION WORK — 2026-09-10.** Ollie approved lower early XP with
substantial equipment-led growth, genuinely random workout loot (including
gear → more XP → better future loot), skill equip requirements and no forced
upgrades/pet guarantees. Regular fights and bosses also drop loot later;
direct combat XP remains excluded. Their XP gear is the lifting outfits, once for
each creature a walk meets (built 28 December 2026 behind the closed fights; the
odds wait for Ollie: `docs/superpowers/specs/2026-12-28-fight-gear-design.md`).
A new personal best should earn an XP bump; the supported Hevy API exposes no
documented record marker, so the planned fallback needs a separate historical
records baseline. Exact new numbers have not been selected.

Read the [mechanics amendment](product/2026-09-10-equipment-led-progression-and-loot.md),
[programme/punch cards](superpowers/plans/2026-09-10-equipment-led-progression.md),
[E0 calibration work order](superpowers/plans/2026-09-10-progression-calibration.md)
and [personal-record investigation](product/2026-09-10-personal-record-xp-bonus.md).
The [context handover](operations/2026-09-10-progression-context-handover.md)
contains the original restart task and preserved live evidence. **E0 is now
implemented on `Codex/progression-calibration` (15 September);** consult the
[calibration delivery record](analysis/2026-09-15-progression-calibration.md)
for measured results; the [PR #96 merge review](analysis/2026-09-15-pr96-merge-review.md)
records the storage-blocked platform gates. The approved
[visual extension](analysis/2026-09-15-calibration-visual-report.md) adds browser
curves and has 2,205 passing macOS tests plus two identical 448-career runs. No new
runtime mechanics, PB bonus, deployment or device update has been made.
Keep existing progress and the released scoring versions intact; review the E0 results
before selecting the E1 runtime contract.

---

> **CURRENT RELEASE — 2026-09-09, after physical registration.** [PR #60](https://github.com/OlliePage/ironroad/pull/60)
> merged at `8beeed06a5633fb9f04a7d16ee879241bbc3bc8d`. Fly release **v8** is now
> live on `ironroad.fly.dev`, using the same Machine `7811d23eb2e278` and encrypted
> `ironroad_data` volume `vol_re1edo289g9k26l4`; `/data/ironroad.sqlite` remains
> canonical. The deployed image is
> `registry.fly.io/ironroad@sha256:d8052b90e00ec1b74ac3c7f494cb7262e2b5fbaf34f5338ab80f519c6a0de1ba`.
> Its health check passes, `WORKOUT_XP_FINALIZATION_POLICY=immediateNeutral`,
> `IRONROAD_IMPORT_INTERVAL_SECONDS=300`, and `PUSH_ENABLED=true` are verified in
> `/tmp/ironroad-physical-rollout/fly-push-enabled.json`. Qualified runtime inputs
> remain `9fd66fa`: macOS and pinned Linux each pass **2,080 tests / 238 suites**,
> zero failures/skips. Physical iPhone and Watch apps are **installed**; Ollie confirms the phone is
> fully connected to Prod after normal setup-code/Paste/Done entry. Automatic
> Hevy recovery completed at 21:42 UTC: September 4 is recorded once and total
> level is **126** (from 15), with one canonical result and nine level-up notices.
> The live read/auth and stable copied-database checks pass. The physical
> notification packaging defect is fixed at `3450c2c`; corrected apps are installed
> and both devices have enabled sandbox registrations with their own exact topics.
> Watch needed no manual credential entry. Delivery is enabled in live v8. A fresh
> September 9 Hevy test awarded XP once (total 126 → 150), produced three skill
> notices with six accepted APNs deliveries, and Ollie confirmed notifications on
> both physical devices. Hevy deletion then restored total 126 through normal
> reconciliation. The saved zero-weight sets were correctly skipped; the high
> gain came from recorded 32 kg rows and bodyweight failure sets. See the
> [live push and scoring investigation](operations/2026-09-09-real-workout-push-proof.md).
> The test arrived through periodic discovery, so the Hevy-origin webhook remains
> unproved, alongside phone-away Watch use and detailed physical interaction checks.
> The pre-deploy level-15/empty-history audit
> is historical, not a post-deploy result. Hevy's subscription success does not
> prove delivery. Its Authorization field must match Ironroad's complete deployed
> literal header; the local `.env` value is not that authority. All client setup
> belongs on iPhone and transfers automatically to Watch. See the current
> [release record](operations/2026-09-09-workout-slice-release.md).
> The September 3 empty-database cutover and untouched pre-cutover app remain
> historical context; no old-app retirement or production reset is implied.

---

## Multi-user seams

**W1 workout XP policy (PR #55 merged 2026-09-09; included in live v7).**
`WORKOUT_XP_FINALIZATION_POLICY` accepts `energyEvidence` (unchanged default) or
`immediateNeutral`. Both server composition roots pass it to the score store;
v33 persists it per workout. Immediate scores commit neutral 1/1 Energy and
their readable outcome in the score transaction, without a phone request.
Old pending evidence rows keep their challenge/deadline and timeout worker;
terminal results never change on a mode switch. The wire status stays
`neutralUnavailable`. Newly finalised receipts include stored muscle memory
and use Stats' decayed totals; Energy payloads and set history keep their trace
XP contract. W1 takes v33, S1 repairs take v34, import recovery takes v35, per-skill
notifications take v36, Kinetics takes v37, the Fitness notice rebuild takes v38 and F1 starts at v39. The v23–v32 reservations remain unchanged, including S2 v25. Read
the [W1 work order](superpowers/plans/2026-09-08-immediate-workout-outcomes.md)
for its original verification checkpoints. S1/S2 and the remaining first-slice
implementation merged in PR #60; v7 now selects immediate neutral outcomes.
Actual import/readback evidence remains in the release record.

**W2 workout inbox (PR #56, 2026-09-09; original checkpoint).** The phone persists
rendered/seen retry intent per connection, rejects superseded requests and queues
canonical results without replacing the visible celebration. A new accepted
outcome refreshes Stats in the existing root; the stored View levels action
preserves an already-open Stats panel. That checkpoint's signed Simulator
acceptance sent a real fixture through the local QA server, tapped Skip/View levels, matched total
level 15 → 96 and confirmed the server receipt. See the
[W2 work order](superpowers/plans/2026-09-08-reliable-phone-outcome-inbox.md)
for regression evidence and the
[punch cards](superpowers/plans/2026-09-08-workout-only-punch-cards.md)
for W3's reliable workout services and later scoring/import/release work. The
September 9 single-app correction below supersedes its alternate root. Physical
VoiceOver traversal remains W8 operator evidence. The backend is now live in v7;
the final phone and Watch builds are installed; physical behavior remains
recorded separately in the release record.

Rows, stores and routes are scoped by a `UserID`. Every player's route is
registered through `PlayerRoutes` (`game/sources/IronroadServer/PlayerRoutes.swift`),
which asks `CallerIdentifying` once who is calling and hands the route a
`Caller`. Add a new route with `players.get`, `.post`, `.put` or `.delete` and
the scope of its key; it cannot check a key itself or pick an account.
`ServerCallers` answers. A key that begins `irk1_` belongs to one player's
sign-in (`SQLiteSignInStore`). `IRONROAD_SIGN_IN` says whose sign-ins work:
nobody's, the owner's, or everybody's who has been let in. Every other key is a shared one
(`SharedKeyCallers`), which belongs to the deployment rather than a person, so it
always says `owner`. A route that replays a player's whole history passes
`cost: .replay`, which has a lower limit.
`SingleOwnerUserResolver` now speaks only for the server's own Hevy, the health
heartbeat, and who comes first in background work (`EveryPlayer`). Everybody
else's Hevy is read by `HevyPlayersService`, and the lifts they log are scored by
`OthersLifts`. Section 6 of `docs/superpowers/specs/2026-12-22-sign-in-design.md` lists
every place that assumed one player, and what became of it. Migration `v9-user-scoping`
added `user_id` to every user-owned table.

Two mechanical checks keep the seam honest, and both now pass:

```sh
# Each hit is one of these, and a new one has to be too:
# - who owns the server: making the owner's account as it starts, naming it in
#   account-list, refusing to close, erase or delete it, IRONROAD_SIGN_IN=owner,
#   and the commands, which act on the owner without --user;
# - the owner's Hevy, whose key is a setting and not a row: HevyConnections,
#   the workout sources, the routines, the exercise cache, the made-up exercises
#   (SQLiteLiftRecordsStore, PlayerExerciseTemplates) and its history;
# - BODY_MASS_KG, which is the owner's weight and nobody else's;
# - nobody's as a player: the health report, reconciliation and the operator's
#   summary (WebhookRouter), and the test server's replay (QAProjectionRoutes);
# - two in TrainService: a server with no queue for the others refuses their
#   lifts, and only the owner is asked for the runs of years ago until the
#   privacy policy says so;
# - the v9 backfill, comments, and the defaults of tests and in-memory stores.
grep -rn "\.owner\b" game/sources/ --include="*.swift" \
    | grep -v CurrentUser.swift | grep -v UserID.swift

# Exactly four files: SQLiteContentStore.swift, shared by design, and
# SQLiteMedals.swift, SQLiteStoreSet.swift and
# SQLiteProgressionNotificationOutbox.swift, which hold no queries at all.
grep -L "user_id" game/sources/IronroadPersistence/SQLite*.swift
```

`WorkoutEnergyXPTimeoutStore` and `NotificationOutbox.claimDue`/`.complete`
are deliberately unscoped - both are background sweeps that must finalise or
drain every account's due work, not one account's. `claimDue` still names its
leases per row (`delivery_id`), so two workers never double-claim regardless
of whose delivery it is, and each delivery it produces still targets only its
own user's devices (below).

**The five notification stores are now scoped.** Migration v10 was authored
on a branch cut before the seams existed. Its seven tables carried `user_id`
from the start - that was fixed in the migration itself, before it ran
anywhere, because schema is the expensive half to change later - but five
stores queried them without a `user_id` predicate and relied on the column
default:

    SQLiteGameEventStore
    SQLiteNotificationOutbox
    SQLiteNotificationPreferenceStore
    SQLiteDevicePushRegistrationStore
    SQLiteWorkoutOutcomeFinalizer

Every statement against those tables now names `user_id`, including the two
places that were a genuine leak rather than a merely theoretical one: the
finalizer computed a workout's before/after skill totals by summing
`xp_event` across every account, and its push-delivery creation loop queried
every enabled device across every account rather than only the workout's own
owner. `notification_preference` was the one that would have broken outright
rather than merely leaked - its primary key was literally
`CHECK (singleton_id = 1)`, so two people could not each hold preferences. Its
key is now `(user_id, singleton_id)`. `device_push_registration` keeps its
existing primary key of `(installation_id, platform)` rather than widening it
to include `user_id` - installation identifiers are per-device UUIDs the app
generates, so two different accounts colliding on one is not a realistic
event, and closing it for real would need a migration this seam does not
carry; every query against the table still names `user_id` so a caller can
never read or disable another account's registration by asserting a
different identity for the same install.

Two write paths upstream of these five stores never stamped `user_id` at
all and relied on the column default, which made the five stores' own
scoping moot in practice: `writePendingWorkoutEventShell` (in
`SQLiteStores.swift`, the `game_event` pending-row insert) and
`writeRecoveryEnergyWorkoutDebit` (in
`SQLiteRecoveryEnergyWorkoutDebitStore.swift`, the
`recovery_energy_workout_debit` and `recovery_energy_xp_outcome` inserts).
Both already receive the committing `UserID` as a parameter and thread it
everywhere else they write; only these two inserts had been missed. Fixed
alongside the five, since without them every workout's `game_event` and
Energy rows were always `owner`'s regardless of who actually did it. The
history writer now also stamps `user_id` on `workout_log`,
`workout_exercise`, `workout_set` and `workout_set_xp`. The September 15
`pl-workout-history-scoping` work closes the remaining read-side gaps:
exercise counts, aggregate/set XP, skill-ledger metadata and Energy joins
all use the requesting account. Skill totals also scope the Energy joins
for earned XP and muscle memory. The database still has globally unique
workout IDs; this does not add authentication or a composite-key migration.
See [the account-isolation evidence](operations/2026-09-15-workout-history-scoping.md).

**Accounts are decided (decision 26) and designed** in
`docs/superpowers/specs/2026-12-22-sign-in-design.md`. Its steps 1 to 14 and 18
to 20 are built, and sign-in is still off on the live server: `PlayerRoutes` asks who is calling on every
player's route, and `OPERATOR_API_KEY` opens the health report, the
reconciliation list and `GET /operator/summary`, which the release checks use.
So is step 5, checking Apple's signed note, in `SignInTickets.swift`,
`ApplePublicKeys.swift` and `AppleNoteCheck.swift` in `game/sources/IronroadServer`.
Steps 3 and 4 came with nothing for a player to see.
Migration `v86-accounts` adds `account` and `join_request`. The running server
makes the `owner` row as it starts, from `READ_API_KEY`, and refuses to start if
it has neither (section 7 of the production runbook). `ironroad-server
account-list` shows who plays and who is waiting. `list-users` shows only players
who have an account, and `grant-item` refuses any other id. `v90-sign-in-keys`
adds `sign_in` and `access_key`, for keys of a player's own (`SQLiteSignInStore`),
with limits for each player (`PlayerRequestLimiter`) and a daily pass that ends
what has run out (`AccountUpkeepService`). `IRONROAD_SIGN_IN` is `off` and
`IRONROAD_SHARED_KEYS` is `true` by default, so nothing hands out a key.
Step 6 is the routes, in `SignInRoutes.swift`, with the call to Apple in
`game/sources/AppleSignInKit`; they answer 503 until sign-in is on. Step 7 is the
commands that let people in (`SQLiteAccountCommands`), Ollie's script for them,
`tools/scripts/player_accounts.py`, and [how to use
it](operations/player-accounts.md). Step 8 is the test server:
a stand-in for Apple (`StandInApple`) signs in made-up people there and nowhere
else, both programs offer the account commands (`AccountCommandRunner`), and
`TwoPlayersTests` plays two people through the whole server. It has been live
there since 27 December 2026; [how to use it](operations/dev-server.md#playing-as-somebody-made-up).
Step 9 names each player's files on the phone by a tag that survives a change of
keys (`AccountTag`). Step 12 switches off all of a player's devices at every
sign-in and at every end of one (`SQLiteSignInStore.end`), and a token or a phone
that changes hands stops getting the last player's notices. Step 18 keeps the
owner's weight, made-up exercises and Hevy routines from other players, and
refuses a Health sample that another player has sent (`anotherPlayerSent`).
Step 19 does the timed work for every open account (`EveryPlayer`).

Steps 10, 11, 13, 14 and 16 are the app. Apple's button is first in Settings › Connection,
and signs in to the real server unless Developer settings picks the test world
(`app/sources/iOS/SignIn`, over `SignInExchange`). A player's own keys are never
shown, and signing in forgets the shared keys for that server, those inside the
build too. Signing out empties the iPhone and its Watch at once; the server is told
then or when the app next opens (`OwedSignOut`). A personal key the server refuses
stops every request and deletes nothing (`signInHasEnded`). **Every new request to
our server goes through `URLSession.serverData`**, which is how the app hears of it.
Step 20 makes the health report the worst of every open account
(`MonitoringEvaluator.worst`) and gives `rescore`, `reattribute`,
`activity-correction` and `energy-reprice` a `--user`. Step 21, a different person
on the same iPhone, clears what the last one left (`PlayerTraces`), and step 15 moves
Ollie over. Steps 22 to 25 let a player delete their own account in Settings › Connection
(`AccountDeletion` on the server, `PhoneSignIn.deleteAccount` in the app); the owner is
never offered it. **A new table with a player's rows is erased by that button too**, by
its line in `AccountTableManifest`. Step 17, retiring the shared keys, is prepared and
waits for the day Ollie picks: `IRONROAD_SHARED_KEYS` in `game/deploy/fly.toml` and
[the runbook](operations/production-runbook.md#retiring-the-three-shared-keys).

**Everybody with an account sees everybody else** by name, total level and the
fifteen levels, and nothing else ([decision](product/2026-12-28-friends-everybody.md),
`sh-friends`, `sh-leaderboard`). There is no switch, code or invitation:
`SQLiteFriendStore.everybody(in:)` is the whole rule, and the name is the
player's own (`player_name`, v103), never the owner's label. Anything more in
`GET /friends` fails `TwoPlayersEveryRouteTests`. Authentication, per-user
Hevy keys, webhook routing by secret, push tokens per user, deletion and a
privacy policy are the nodes `pl-auth`, `pl-hevy-per-user`, `sh-friends`,
`sh-leaderboard`, `pl-privacy-policy`, `pl-data-deletion`. `CallerIdentifying` stays the only place that decides who a request is from.

**An operator can export or erase one account** (`pl-data-deletion`).
`ironroad-server account-export` and `account-erase` are run by hand on the
server machine. Nothing in the app or over HTTP reaches them (the app's own
button is steps 22 to 25 above), and neither has been run on production. **Every migration that adds a table must add one line
to `AccountTableManifest.tables`, and one that adds a column to a shared or
special table must name it on that table's line**: `AccountTableManifestTests`
fails until it does, and both commands refuse to run. An erase happens at once
and copies made by hand go within 30 days (D7), someone who comes back starts
again (D8), and Ollie runs both commands (D9). Assistants may run release rehearsals on a copy of the live database (Ollie, 29 December 2026): see the [decisions made for
Ollie](product/2026-12-22-decisions-made-for-ollie.md). What disconnecting
Hevy does without an erase is still Ollie's to decide. After restoring a
backup, every erase made since has to be repeated. See [the
runbook](operations/account-data.md).

**Each account's use of the server is counted** (`pl-account-usage`): `UsageMeter` shares the process's own
processor time out between the accounts it is working for. Every player's route is counted by `PlayerRoutes`. **A
new background job for a player must run inside `meter.job(for:)`**, or its cost falls to the server itself.
`account-usage` prints a month.

**The privacy audit and draft policy are written** (`pl-privacy-policy`):
`docs/product/2026-12-22-privacy-audit.md` and
`docs/product/2026-12-22-privacy-policy.md`. Any change that reads, sends,
keeps or logs something new about a person updates both, and the
`PrivacyInfo.xcprivacy` of each app it touches. The policy is not published:
Ollie gave the name and contact address on 27 December; the page still needs hosting. Correcting or deleting one
kind of information, which it promises, still has to be built.

---

## Workout-to-level first slice (2026-09-08; single-app correction September 9)

Ollie asked to save the workout-to-level plan on master and start reviewed subagent
implementation. `docs/product/2026-09-08-workout-only-first-slice.md` is the scoped
contract: immediate neutral Energy for new workouts when selected,
the same durable progress for the full game later, and a complete loop inside
the existing Ironroad app. Ollie explicitly rejected an alternate app/mode.
The September 9 Watch amendment below extends the original phone-first scope.
The programme and punch cards are under `docs/superpowers/plans/2026-09-08-workout-only-*`.
W1 and W2 are merged, with their original proof recorded above. PR #60 merged
the remaining implementation at `8beeed06`: scoped Stats/history caches
and refresh, missed-Hevy discovery, repaired versioned
scoring/replay, dated mass and manual Settings entry, and neutral correction
messages on phone/Watch. The seven original S1 findings and their repairs are
archived in `2026-09-08-s1-review-repair.md`; no competing scoring fold was added.
The [W7 work order](superpowers/plans/2026-09-09-workout-slice-integration.md)
is the integration work order; the
[release record](operations/2026-09-09-workout-slice-release.md) carries the
latest evidence. Final `9fd66fa` macOS and pinned Linux gates each pass **2,080
tests / 238 suites**, zero failures/skips; the accepted formula's real-fold tests
run as regressions and pacing calibration is deferred. The latest phone follow-up
passes **34 focused controls** and one configured HTTPS acceptance on `9fd66fa`:
separate per-skill banners, captured workout import, Stats 15 → 151, manual
82.4 kg, canonical navigation/seen, saved-result reopening and a deletion
correction back to 15. The earlier Watch parity gate passes 72 tests / 6 suites,
with 62 affected iPhone/Shared tests / 6 suites passing. Final signed Simulator
Release and physical phone/embedded Watch products pass signature, entitlement,
version and resource audits. Build and Simulator proof does not establish a
physical install. Fly v7 is live and both physical products are now installed;
automatic Watch adoption and actual Hevy recovery/readback remain pending in the
release record.

**Single-app correction (2026-09-09):** Ollie clarified that the workout loop
is an agile increment within Ironroad. Remove the alternate Workouts root and
Workouts/Journey picker. Preserve the accepted top/bottom stone rails, pillars,
retained panels and game/gear/Energy access. The existing `PhoneRootScreen` now
consumes one `PhoneWorkoutRefreshCoordinator`; Home, Skills, Adventure Log and
Settings share its scoped data. Retain all saved progress, body mass, source
recovery, notifications and connection services for the full game. Read the
[single-app work order](superpowers/plans/2026-09-09-unified-phone-workout-loop.md)
for current evidence. Its initial `11f2fa7` checkpoint passed **115 affected phone
checks** (94 hosted/model and 21 native), with zero failures/skips, plus 12 QA runner
controls; the later `9fd66fa` follow-up and configured case are recorded above.
Actual native phone captures are in `design/demos/unified-phone-workout-loop`. Older W3 instructions to construct
an isolated shell are historical and must not be reintroduced.

**Notification amendment (2026-09-09):** Ollie now requires the OSRS-style art on
Watch, phone banners/inbox and push notifications, sized for each surface. Read
`docs/superpowers/plans/2026-09-09-level-up-notification-channels.md`. Each raised skill now has one congratulations at its final recorded level, even
for a large jump; different skills have separate notices and stable delivery IDs.
Notification cards contain only the icon and message and use ordinary dismissal,
with no Continue/Skip/page footer. The phone foreground banner dismisses one skill
at a time; the Watch app scrolls separate cards above the full receipt. The full
phone workout detail retains its own Continue/Skip navigation. Native notification
scenes/extensions and the integrated Simulator acceptance are included in
[merged PR #60](https://github.com/OlliePage/ironroad/pull/60). The APNs key has been
provided and deployed with push disabled. Both physical apps are installed, but
registrations, key scope
and actual delivery still need proof. The live v8 server enables delivery after both registrations pass; no
notification is called delivered from a Simulator capture.

**Independent Watch amendment (2026-09-09):** the Watch must be useful without
an iPhone connection during ordinary use. Direct server reads for
Workouts/Stats/results, scoped offline state and no-push result recovery are
implemented under `sh-watch-independent-workouts`. Earlier native 40 mm proof
loaded Stats 151, real workout detail, canonical congratulations, unseen 1 → 0
and retained state after relaunch with the companion shut down. Those earlier
captures used manual Watch setup; that setup policy is superseded below.

**Latest iPhone configuration and Watch parity correction (2026-09-09):**
Ollie explicitly requires all connection entry on iPhone, automatically synced
to Watch. `sh-watch-phone-parity` replaces the previous local-versus-optional-
companion choice. The Watch retains a securely saved connection for independent
direct reads, but iPhone saves, changes and clears become authoritative when
delivered. Only endpoint/read/notification-write credentials belong on Watch;
app-write, Hevy and provider secrets remain excluded. (Since 26 December 2026 the
Watch also has a narrow key of its own; see the top of this page.) No Watch setup code, URL
field, key entry or opt-in transfer button remains. Settings reports automatic
sync and offers a supplemental retry. Read the
[parity work order](superpowers/plans/2026-09-09-watch-phone-parity.md)
for current qualification and limits; prior ownership tests and screenshots
are historical evidence, not the current interaction contract.

**Watch style amendment (2026-09-09):** `sh-watch-workout-style` brings the native
Connection, Workouts, source status, history and Results screens into a charcoal
and bronze treatment with bundled pixel art. The earlier brown material pass
is superseded. Semantic body text and native controls keep their scaling and behavior. The
[style work order](superpowers/plans/2026-09-09-watch-workout-style.md)
distinguishes actual small-Watch captures from component sizing exports; this
does not establish physical Watch installation or APNs delivery.

**Accepted native Watch master (2026-09-09, PR #62):** Ollie approved
the revised HTML master and asked to build it. `codex/watch-native-master` adds
dark gold level-ups and notification cards, equipment-matched illustrated stills,
a slim four-resource island, 28-space owned-equipment Inventory, connection-focused
Settings, character Home and real quest/recovery/skill/history surfaces. This
supersedes parchment on Watch while preserving canonical notice ownership and the
settled pannable launcher. Read the
[native implementation record](product/2026-09-09-watch-native-implementation.md)
and [58 native captures](../design/reviews/2026-09-09-watch-native-master/index.html).
The new read-authenticated `/watch/character` endpoint returns unknown current HP
while a fight is open. No deployment or account writes happened. Equipment changes
the still, but training-driven body growth remains open. Ollie accepted the corrected
native gallery as “good enough, lets continue” (AD-018); complete Today/week XP
and physical Watch acceptance are not claimed. Quests now read
the existing authoritative clue payload; the separate phone battle Bag stays on
iPhone. This does not change the phone's own visual treatment. PR #61's explicit
APNs bundle metadata is retained in this integration. Current native acceptance
and post-integration evidence live beside the gallery.

**Watch physical acceptance follow-up (2026-09-09):** the designs and tracker
are preserved on `master`; use the [permanent Watch design entry point](../design/concepts/watch/README.md).
The accepted normal build is installed on the phone and Watch Ultra. A missing
Watch test-host framework search path was repaired in `app/project.yml`; all **77
tests / 7 suites now pass on the physical Ultra**. Actual post-install Watch
reads and a fresh companion exchange are recorded in the
[physical acceptance record](operations/2026-09-09-watch-visual-device-acceptance.md).
Manual taps/Crown, physical accessibility and phone-away checks remain explicit
operator gates. The new character/HP endpoint still needs compatible server
deployment. Do not replace those boundaries with the older blanket claim that
physical Watch tests cannot run.

**Context reset / resume order:** pause after merging this qualified follow-up.
Start from fetched `master`, then read the Watch design entry point, completion
tracker and physical acceptance record linked above. Refresh Fly's actual release
and deploy the compatible server under the production runbook before claiming
the new HP read works (the live route currently returns 404). Finish the remaining
operator checks without inferring success from unit tests. The next feature is
the complete dated XP contract that unlocks both Today and weekly summaries;
body growth and wider inventory stacks remain separate. The next-unlock lookup
is built (22 December 2026): `NextWearable` in Core and the "Next to wear"
panel on the Watch skill page, which still needs a look on the Watch itself.
When the shop or the world opens, add its gear to
`NextWearable.obtainable`: no test fails if that is forgotten, and the panel
would simply say nothing about it.
Do not reopen AD-018 or rebuild the existing screens as if they were missing.

**Preserve the slotted Watch launcher:** Ollie's September 9 correction confirms
the regular hexagon mould from `320a2e5` remains the accepted geometry. The
workout home briefly bypassed it with four separate buttons; that is a regression,
not a new accepted design. The latest parity correction removes the unapproved
Journey tab and its second launcher. The honeycomb uses the phone's actual
non-game destinations: Home, Skills, Adventure Log, Quests, Inventory, Worn
Equipment and Settings. Results and Energy extend the grid above and below;
cells do not shrink. Home shows the actual total skill level. A floating centre
control appears after panning. **September 13 correction:** Ollie chose smaller
launcher text to preserve this design. The root launcher caps Dynamic Type at
`.xLarge`, retaining the honeycomb and compact resource island even when the
system text size is larger. Destination screens retain the system text size.
The [restoration record](operations/2026-09-13-watch-design-restoration.md)
traces the existing worktrees and records current verification. Inventory/equipment use recorded server ownership and worn state;
Quests shares the phone's current locked availability. Map movement, spending
Move Points, battles and their Bag remain on iPhone. The hub still owns direct
reads, scoped caches and receipt recovery. Use the concepts for materials,
not to replace the settled slotted geometry again.

The accepted formula's generalist simulation reaches level 80 at 1.4247 years,
outside the old 1.1±0.15-year estimate; 99 is 4.5616 years. **Ollie decided on
September 9 to keep the formula and defer pacing calibration; the old estimate
must not block this slice.** The historical failed runs remain recorded. Both
real-fold tests now protect the accepted formula's recorded outputs, with no
production constant change or skipped execution. See the
[decision record](operations/2026-09-09-xp-calibration-deferred.md).
Ollie also authorised final verification, PR completion, Fly deployment, real
Hevy ingestion, physical iPhone/Watch updates and real push checks.
Fly v7 now selects immediate neutral outcomes and five-minute discovery; its
actual import and device results belong in the release record. Push remained off
in the initial v7 release. After both signed registrations passed, v8 enabled
delivery; fresh-workout transport/visual proof is still separate.
Prayer/cardio and game rendering remain outside this useful workout loop. Watch
and APNs are tracked explicitly by the amendments. No production reset is
authorised.
Migration reservations are W1 v33, S1 repair v34, W6 import recovery v35, per-skill
notifications v36, and the unstarted accounts range v37+. S2 retains v25; no applied identifier is rewritten.

---

## The grill decisions (2026-09-06)

`docs/product/2026-09-06-grill-session-decisions.md` is binding and
`docs/superpowers/plans/2026-09-06-grill-session-pivots.md` is the plan. Read
both before touching scoring, fights, the world, the character or
onboarding. In one line each: the speech rule replaces the no-coaching rule;
multipliers stack multiplicatively; lamps never merge; XP is a projection
with a version stamp per workout; setXP gains a strength term; everyone
starts at level 1 with a prologue and one backfilled session; prayer is 136
XP per credited minute; regions tier behind bosses; encounters stay open;
Flee is an endurance gamble; the character is painterly, follows current
level, and renders live in RealityKit with the bake kept for stills; total
level leads Home; architecture lands before one deploy. Cardio reads
recorded workouts only and attributes to muscle groups at 50 XP a point;
damage comes from the weapon's lifting skills and hit points from lifting
and body mass; scrolls never expire; the collection log is a curated
movement table; coins are deleted and Move Points are the currency; decay
warnings are a weekly digest; corrections are a second notification; the
Watch shows live cardio XP (since 28 December 2026 with a live badge and three
taps on the wrist, still silent); friends see the grid and are ranked on total
level. The earn rate is a five-year max with `P` to ten; cardio is 50 a
point, flat, pinned to lifting by a test; prayer and flexibility take `P`
and decay steeply; the five prayers change kind and timing, never a number;
the catalogue becomes a sixty-to-seventy-piece ladder and reforging is cut;
the generator reads ninety days; the world may explain itself afterwards;
body mass is a seven-day average; fights shunt and creatures are two
drawings; the character has two treatments on one geometry; the anti-cheat
frame is withdrawn.

---

## QA rig

A second server, `ironroad-qa-server`, and a CLI, `ironroad-qa`, exist
alongside production — full detail in `docs/operations/qa-rig.md`.
`ironroad-qa-server` is composed from the same `SQLiteStoreSet`/`ServerComposition`
wiring `ironroad-server` uses, so the two server entrypoints cannot drift;
`ironroad-qa` itself links neither library, talking to the server only over
its HTTPS API. `ironroad-qa-server` overrides exactly three things: the
clock (`QAClock`, a persisted offset every store and route already reads
through), the two Hevy closures (a fixture stash on disk stands in for
`HevyClient`), and seven authenticated `/dev/*` routes. The CLI captures real
workouts from the owner's own Hevy account, replays them through the real
webhook, drives the clock, resets the rig to a fresh install, and pushes a
hand-written notification into the Simulator.

Two mechanical checks keep the isolation honest:

```sh
# Nothing in the rig can construct a Hevy client or name the real host.
grep -rnE "HevyClient\(|api\.hevyapp\.com" game/sources/IronroadQA game/sources/ironroad-qa-server

# The production router serves no /dev route, because ironroad-server never
# links the target that defines them.
./tools/scripts/test.sh --filter ProductionRouterDevRoutesTests
```

Fixtures under `tools/qa/fixtures/` (other than `README.md`) are the owner's own
captured training sessions, committed on purpose - never authored by an
implementer. `tools/qa/data/` and `tools/qa/certs/` are gitignored and must never appear
in `git status --porcelain`.

No state poke, Fly QA app, second app target or generic state-writing route
exists, and none is reintroduced without a design of its own - each was
rejected in `docs/superpowers/plans/2026-09-02-qa-rig-design.md` for a
stated reason. Production's own push-notification delivery
(`PushDeliveryService`, `APNsPushProvider`) has landed since that design was
written, which is why `NOTIFICATION_WRITE_API_KEY` is now a credential the
QA server's own configuration check requires - but the QA server builds no
push-delivery worker of its own, and `ironroad-qa push` still only wraps
`xcrun simctl push` with a hand-written payload.

The standing rule: each new mechanic ships with whatever QA affordance it
needs decided when the mechanic is designed, not retrofitted afterwards. A
mechanic that arrives without that paragraph is not finished.

---

## Fights, monsters and loot

**What exists.** One pure fight engine in `IronroadCore`, at rules `v6`:
`FightHand.cards` derives a fixed hand from the worn weapon, the character's
defence and armour, the unlocked prayers and the bag; `FightState` steps one
`FightPlay` at a time (a card, End Turn or Run, and a prayer switch in a fight
from before v6) on Stamina and Chi, with Block and stagger; `FightEngine.run`
folds a play list into a `FightLog` whose fingerprint the server checks.
`SpeciesRegistry`, `ItemCatalog` and `PrayerRegistry` are the content; every
number the fight uses is a named `CombatRules` field or a registry constant.
Persistence adds
four tables (`fight`, `bag_item`, `fight_drop`, `pile_item`; the `choices_json`
column keeps its v11 name and holds the plays). Routes: `POST /fights` opens
with a server-issued seed, `POST /fights/:id/plays` replays and pays out (the
renamed submit route; a v1 row answers `410 fight_rules_retired`), `GET /bag`,
`PUT /bag/worn/:slot`, `GET /pile`, `POST /pile/recover`, `GET /fights/records`,
and for open encounters `GET /fights/open` and `GET /fights/preview/:speciesID`.
The QA server's one fight affordance is `POST /dev/fights/replay`. The map has
the `den` node kind with a species. The app has typed client methods for all
of it, and the fight screen under `app/sources/iOS/Fight`: the encounter card, the
fight drawn in the map well with the top tile row folded and the Map tile
become Bag, the Bag tile's panel of food and potion cards, and the three
endings. `FightSession` (`app/sources/Shared/Orchestration`) derives every row the
screen draws and is tested under `swift test`; views hold no fight logic.

**Deliberately absent.** Gathering nodes; the shop; the walk to the pile;
species and item art (pixel placeholders in `FightPixelArt` until the
rendering amendment); the bestiary's screen and the species card as a
destination (what they say is worked out, see "The bestiary" below); per-row
taking of spoils, which the server's accept-time crediting makes cosmetic
until a later plan.

**Three standing rules.** A fight reads no session, day or Energy (`FightInput`
carries no `Date` and no balance; `FightPropertyTests.restDayPlayer` holds it).
No ledger-side item drops from a fight, and fighting never writes XP; a win may
leave a lifting outfit piece, which raises later workouts. No state
pokes: replay is the only dev route, and there is no kill, grant or drop-table
override.

**Two words.** The fleeing button reads **FLEE**, because *run* is a banned
display word; the mechanic keeps the name Run in code, the log and the spec.
The fight bar is **Stamina**, never Energy, because Energy is the sleep and
recovery balance the fight is walled off from. Flee is an endurance gamble
against the species' pursuit rating with a free enemy turn on failure and a
Stamina cost (decision 10a); damage reads the weapon's named lifting skills
and hit points read lifting and body mass (decisions 18 and 19). Unbuilt:
`fi-flee`, `fi-hit-points`.

**An open fight is kept play by play (`fi-open-fight-kept`, 2026-12-29).** The
phone sends the whole list of plays after each one (`PUT /fights/:id/turns`).
The server (`SQLiteFightStore.keepPlays`, v118) keeps what goes on from what it
holds, once and in order, and answers with its own list; where the two part its
own stands, and the phone gives its up. Tickets carry the plays, so any device
or a fresh install goes on where the fight was. Plays made with no signal wait
on the phone and go with the next. The end is refused `412 turns_missing` until
every play is kept, so the server must be released before the app. What is eaten
or drunk leaves the bag with its play. A fight open seven days after it was
opened is lost in full as of that moment (`loseFightLeftOpen`, asked by every
route that reads the road, the bag or a fight), and `GET /journey` carries it as
`lostFight` until the next walk, so its ending is shown. One opened before v118
has no such day.

**Open encounters (decision 10, `fi-open-encounter`, 2026-09-23).** A fight
is a server-side encounter that stays open until a win, a death or a Flee,
one at a time. `SQLiteFightStore.open` refuses a second inside its write
transaction and a unique partial index on `fight` backs it; `POST /fights`
answers `409 encounter_open` to a client sending `X-Ironroad-Encounters: 1`
and hands a client without it (every build before this one) the open ticket
instead, so an older phone is never stranded. `GET /fights/open` returns
the ticket exactly as issued. Since rules v6 both hand a fight only to a phone
that can play its rules, and answer any other `400 rules_unsupported`: another
of the player's phones may have opened it. The phone then says to update the
app (`FightNeedsNewerApp`). Builds before v6 show their words for a refused
Energy XP claim there instead, and leave `X-Ironroad-Fight-Rules` off the open
read, so a phone that names nothing is taken to play up to v5. The phone checks
the open fight on every den tap and shows
the open encounter's card (RESUME, LATER) whichever den was tapped; a fresh
card reads the seedless `GET /fights/preview/:speciesID`, so WALK ON writes
nothing and FIGHT issues the seed. Resuming goes on at the last play made
(see the next paragraph). Rows left open before the rule were closed by v45 as
abandoned (`abandoned_reason = 'pre_encounter_rule'`), and an encounter
under retired rules closes as `rules_retired` at the next open; neither is a
death or a compendium count, and a late submission answers
`410 fight_abandoned`. An open row that no longer decodes or names a species
the registry knows closes the same way (`unreadable`), so a renamed species
cannot lock fights out. The shop will not sell food or potions the open
encounter's bag snapshot counts on (`409 shop_refuses`, reason
`held_for_open_fight`); surplus still sells. **Deploy the server before
installing a phone build from this change:** the new phone reads the preview
route on every den tap, and an older server answers 404 there. The plan's
assumptions are in `docs/superpowers/plans/2026-09-23-fi-open-encounter.md`.

**A lost answer (`qa-session-recovery`, 2026-12-22).** `fight.result_json`
(v81) keeps what the server answered when it accepted a fight, written in the
same transaction as the spoils or the pile. The same plays and fingerprint
again answer 200 with that answer, byte for byte, and change nothing. The
check stands before the retired-rules one, so a rules change between the two
tries does not lose the result. Anything different, and any fight submitted
before v81, is still `409 fight_already_submitted`. The bag inside a repeated
answer is the bag as it stood at the first one: read `GET /bag` for the
current one. Any field added to `FightResultPayload` later must be optional,
or stored answers stop reading and the retry goes back to 409.
`LostAnswerRetryTests` sends seven requests (walk, fight, loot, wear, pile,
lamp, mix) three times each, the last after a restart. It pins three answers
that say less the second time. A repeated walk answers `409 wrong_ordinal`,
and what a chest or event on it gave is not named again (the server repeats an
orchard's finds through `recentGathers`, but no screen shows them yet).
Repeated loot has no new-item marks, so the phone skips the celebration. A
repeated pile recovery answers an empty pile. The phone holds a finished,
unanswered fight only in memory, so closing the app before the retry still
loses the ending, though never the bag.

**A beaten boss stays dead (`fi-bosses`, 2026-12-22).** One win over a boss
ends it for that player in that region, and one kill reveals everything about
it (`Compendium.build`); every other creature still takes five. Nothing new is
stored. `fightBossDefeated` reads the win from `fight` and its region from the
walk log: the last walk made by the time the fight was opened.
`SQLiteFightStore.open` refuses inside its write transaction, and `POST
/fights` answers `410 boss_defeated`, not 409, because installed phones read
every 409 there as an open encounter to resume. An encounter already open is
still handed back first and can be finished. `GET /journey` and a spend's
answer carry an optional `bossDefeated` from the same function, so the two
cannot disagree. `Journey.Constants.regionBosses` names each region's boss,
pinned to the map by `WorldMapRegionTests.journeyMirrorsTheBoss`.
`WorldMapNode.speciesToFight(bossDefeated:)` is the one place that decides
whether a node offers a fight, for a walk, a lost answer, a tap and whether the
stop is a button at all. The opened map says "Boss beaten". The phone reads the
journey again when a fight ends, when its answer is lost and when its card
closes, and answers the 410 with "You have already beaten this boss." Not
built: a beaten look for the boss's marker. The Lowlands campfire stays two legs from the boss (D14). QA
affordance: the QA server runs the real routes, so beating the Anvil there
closes it, and `ironroad-qa reset` stands it up again. Proved by
`SQLiteBeatenBossTests`, `LostAnswerRetryTests`, `JourneyWalkTests`,
`JourneyChartTests` and `FightPayloadsTests`.

**Fight rules v3: damage from the weapon's lifting skills (decision 18,
`fi-damage-skills`, 2026-09-23).** Each attack scales by the mean of the
lifting skills `DamageSkills` names for it: a maul back and shoulders, a blade
forearms and triceps, Punch chest and triceps, Kick quads and glutes (A6).
Every other weapon's pair is an assumption in that one table, reasoned in
`docs/superpowers/plans/2026-09-23-fi-damage-skills.md`. The figures are
snapshotted per attack card at open (`CombatStatistics.maxHitByAttack`), so a
table edit changes new fights only. `CombatRules.v3` is frozen beside v2, and
a fight given no rules runs under the version its input names, so every v2
log still replays byte for byte (golden `ce361afe81335e0c`; v3 golden
`7d1e8d5178f586b7`). The phone names the newest rules it can play in
`X-Ironroad-Fight-Rules` on `POST /fights`, the preview and, since v6, the read
of an open fight; the server opens the newest it supports at or below that, and
v2 for a build that sends no header, so the installed phone keeps playing until
it updates. The encounter
card's MAX HIT is now the true ceiling of your best attack against the
creature (`MaxHit.playerCeiling`); it counts the creature's weakness and its
resistances only once the trait line shows them (aura sight, below), so the
number gives neither away.

**Fight rules v6: five prayers played as cards (decision 31,
`fi-prayer-effects`, 2026-12-22).** Stone Skin, Iron Grip, Second Wind,
Quickening and Temper replace the five switches. Each is a card after Catch
Breath, paid for in Chi when it is played; nothing drains, and none changes a
number. Their levels, Chi and limits are one table, `PrayerRegistry`: Claude's
choices for Ollie (D46), frozen with v6, so different figures need a v7.
`FightState.prayerRefusal` alone says whether a prayer can be played, and the
engine, the hand and the row of seals all ask it. Iron Grip reads
`CombatStatistics.highestLifting`, snapshotted at open and absent below v6.
`heaviestEvery` counts enemy turns, so a Quickening puts a heavy move off and
never skips it. v2 to v5 keep the older switches: two recorded v5 fights light
all five (goldens `320d2b4fbfa69a3e` and `627e62d815e2251f`), and 7,200 random
fights under v2 to v5 gave the same bytes from the engine before and after. The
v6 golden, `54781b18ebf539fa`, plays all five. An installed phone names v5 and
keeps its switches until it updates, and a fight it left open resumes under v5
in the new app. Rolling the server back closes an open v6 fight as
`rules_retired`, without a death, when the next fight opens; a phone that was in
the middle of one is told that nothing was recorded (`FightNotRecorded`). On the
fight screen only a lock label may name a skill, so the card's kind and the row of
seals both say Chi. The tell line says what a Stone Skin or a Quickening did before it shows the next tell, which
the intent panel carries as well (`FightCopy.tellLine`). A Chi cost wears the
halo, a gold star, because `PlayerTypographyScanTests` lets in no new system
symbol. Measured on all eighteen creatures at Prayer 99, bare-handed, the new
five bring the first winning level forward by 9.3 on average and the old five by
9.1, and neither by more than 16. That is the best of some thirty ways of using
them for each creature. QA affordance: the replay route, with an input under
rules 6. `FightCardView`, `FightPixelArt`, `FightLoadoutStrip`,
`FightPreviewData` and `SkillsAPIClient` (`openEncounter`, `FightNeedsNewerApp`)
were edited on Linux and still need an Xcode build and a look: the hand can now
hold ten cards. Proved by `PrayerEffectTests`, `FightPropertyTests`,
`FightEngineTests`, `FightSessionTests`, `SQLiteFightStoreTests` and
`FightRouteTests`.

**Aura sight (`fi-aura-sight`).** A high enough Prayer level shows what fights
would otherwise have to teach: a creature's weakness from Prayer 40, its
resistances from 60 and what a pending move means from 80. `AuraSight` in
`IronroadCore` holds the three levels and joins them with the compendium's
`RevealState`; whichever shows more wins, so nothing earned is ever hidden. It
reads the current Prayer level as snapshotted in the fight's
`CombatStatistics`, the field Chi, the unlocked prayers and Protect Item
already use, so decay can take it away but never part-way through a fight. It
answers yes or no only and cannot carry a damage figure. `FightSession.sight`
drives the trait line and the intent panel, the encounter card applies the same
rule, and both write the trait line through `FightCopy.traitText`. The card's
darkened silhouette and the compendium still follow fights alone. The Book of
the Dead's twenty extra levels have an input (`bonusLevels`, 0 today) and no
item yet; when it lands, pass them in both `FightSession` and
`FightEncounterCard`. QA affordance: the preview in `FightEncounterCard.swift`
shows an unmet creature at Prayer 39, 40, 60 and 80.
The rule is proved by `AuraSightTests`, `MaxHitTests`, `FightSessionTests` and
`FightCopyTests`.

**The bestiary (`fi-compendium`).** `BestiaryPresentation` in
`app/sources/Shared/Orchestration` turns `GET /fights/records` into what the bestiary
shows, from that answer alone and never from `SpeciesRegistry`. A creature is a
bare silhouette until it is met. Its card then gives its name, kind, tier,
trait line, hit points, accuracy, defence, Max Hit, moves by name and record; a
win adds the drops seen; knowing everything adds each move's Max Hit and
warning, and every drop with its quantity and rate. "?" always means not known
yet. The card follows the `revealState` sent, never the counts. A move's Max
Hit waits for the last state in the app as well as on the server
(`CombatRules.moveMaxHitRevealState`), so showing it sooner means changing
both. The server lists the bosses first and the rest by tier, which would show
which silhouettes are bosses, so the book gives each creature a fixed place of
its own, from a hash of its id (`BestiaryPresentation.place(of:)`). An answer
is refused whole if it lists a creature twice, if a card does not match its
state, or if a drop could not happen: a chance outside 1 to 1,000 in a
thousand, or a quantity below one or back to front. So once phones have the
screen, they must be updated before the server sends warnings or drop tables
any sooner, or loosens those limits. `BestiaryPresentationTests` proves all
this, with a leak test that builds every creature at every step.
There is no screen yet. It belongs in the Log's Collections tab beside Item
collection and Pets, hidden while the world is closed, and can be drawn from
`BestiaryPresentation.preview`. Keep three things when drawing it: a slot with
no card does not open and says nothing; the slots stay in the order they come,
with no sorting, heading or gap to set bosses apart; and an id or a drawing's
key is never written out, because both name the creature.

**Calibration.** Every number lives in `CombatRules` or a registry, and the
golden fingerprint in `FightEngineTests` moves whenever one of them does; a
commit that moves it must say which number changed and why. A `twoRoutes` or
`playGap` failure is answered by content tuning, never by an engine change.

**The fight screen's Xcode gates, run on the Mac (2026-09-06).** Tasks 8
to 11 of `docs/superpowers/plans/2026-09-04-fight-hand-and-screen.md` landed
from Linux (PR #11) with nothing built or run on a simulator. The four gates
that session owed were then run here, on Xcode 26.6, in its order:

1. **Builds.** The `Ironroad` scheme in Release with the embedded Watch app,
   and `IronroadWatch` for watchOS, both built. `tools/scripts/regenerate-project.sh
   --check` reproduces the committed project from any folder name: XcodeGen
   names the package group after the checkout's folder, and the script restores
   the committed name and id, so the two-line drift every worktree used to
   produce is gone. (This also clears the build gate owed from c66df5b.)
2. **Tests.** `./tools/scripts/test.sh` first; then on the iPhone 17 Pro simulator
   35 unit tests and 8 UI tests, including `testDemoFightShowsTheHandAndSwapsMapForBag`
   and the new `testTappingTheDenUnderTheAvatarReachesTheFight`; on the Apple
   Watch Series 11 (46mm) simulator, 12 unit tests. All passed.
3. **The fight, played from the phone** (Task 10 Step 7) against the QA rig, by a
   script that `check_train.py journeys` has since replaced: `IronroadFightAcceptanceTests`
   points Settings at `https://localhost:8443`, launches on the moor den's leg,
   taps the den, plays attack-or-breathe to the ending, then opens a second
   fight to flee. On a fresh rig (total level 15) the ledger was **knocked
   out**: fight 1, fingerprint `4f0df8438a4f98ad`, KEPT and LEFT WHERE YOU FELL
   shown, the bag empty so nothing to keep. After sixty replays of
   `full-body-a` (total level 418) it **won**: fight 3, fingerprint
   `f5c2dc8992c4fc22`, SPOILS shown, 5 coins credited to `/bag`. Both endings
   passed the server's replay, which is the fingerprint proof. **Flight** stayed
   locked on both ledgers and is engine-tested only: the escape statistic is
   the cardio level, the moor bandit's threshold is 5, and no fixture moves
   cardio until HealthKit XP exists (`pr-cardio`).
4. **A defect the phone found.** The avatar marker is drawn over the node it
   stands on, which is the only node that can be fought, and it swallowed every
   tap: no den could be fought on a real phone. Fixed with
   `.allowsHitTesting(false)` on the marker in `WorldMapView`, guarded by the
   den-tap smoke test.

`fi-e2e` is released to `merged` with this commit as its evidence.

**The avatar line landed (2026-09-06).** `avatar-p1-texcoords-wip` (84 commits,
264 files: both contracts, the character pipeline and its assets, the bake,
the Swift determinism port, the atlas loader and bundled demo bakes, the art
pipeline contract, the world tools) was merged into master on the Mac
following `docs/superpowers/plans/2026-09-05-avatar-branch-merge-rehearsal.md`
exactly: the same four conflicts, resolved as that record says, the
`app/project.yml` excludes fix applied, and `project.pbxproj` regenerated with
`tools/scripts/regenerate-project.sh` rather than merged. Gates on the merged tree,
all green: the Swift suite (1,787 tests in 199 suites), the Release iOS build
with the embedded Watch app, 78 iPhone unit and 8 UI tests, 12 Watch unit
tests, `tools/world` (273) and `tools/character/tests_bake` (153). The
character module suite under `IRONROAD_FAST=1` is 602 pass, 14 skip and
**five failures** (`test_chest_width_growth_band`, `test_growth_bands[L-case0]`
and `[L-case1]`, `test_camp_reach_poses_do_not_self_intersect`,
`test_T_ANM_07` at `sit_down`); the same five fail identically on a pristine
checkout of the branch's last commit `bc07af2`, the abandoned anatomical
re-sculpt that AD-009 superseded, so they pre-date the merge and are filed
as `ch-body-resculpt-wip`: revert that WIP's body changes or finish them,
then rebuild the manifests. The style anchor (`ch-style-anchor`) still gates
every real body; landing the branch stopped it rotting, nothing more.
`worktree-fights-and-loot-wip` is superseded and PR #9 is closed by this
merge; the four avatar branches can be deleted once their worktrees are
released.

Before touching anything: FLEE stays FLEE on the button and Run in code, log
and spec. Enemy art is looked up by species name and falls back to a pixel
silhouette, so a missing asset is not a bug. `PhoneFightCoordinator` disables
every illegal play, so a play error is a tap race, not a state fault. The Bag
destination sits at the end of `ShellDestination` and stays there. The WIP
branch's error-envelope change (43fec3e) breaks Energy retry semantics and was
not folded in; leave it. The spec amendment naming `POST /dev/fights/replay` as
the QA affordance is superseded by `ironroad-qa fight replay <fixture>` (see
`docs/operations/qa-rig.md`). The four `claude/*` branches of 2026-09-05 are
merged and can be deleted.

---

## Items

**Session drops on the server (`it-drop-table`).** Every scored workout rolls
the spec's session loot table — cosmetic fragments, the Bonus XP potion and
four lamp grades — exactly where and how the
Ironbound Barbell and skill pets are rolled: `ScoringWorkoutProcessor` draws
one `dropRoll()` unit roll per `SessionDropTable.default.entries` (seven),
plus one more for the fragment-set pick, after the Barbell's and every pet's
own roll, all against the same unmodified `baseWorkoutXP`. A win is written
append-only to a new `session_drop` row (migration `v17-session-drop`) in the
same SQLite transaction as the award, after the pet rows; it stays unopened
and invisible until the workout's Energy outcome is terminal, matching the
Barbell and pet visibility rule exactly. `GET /drops` (read key) lists every
workout that rolled at least one drop, newest first, plus a `fragmentSets`
projection over opened fragments in the bag; `POST /drops/{workoutID}/open`
(app-write key) credits one bundle to the bag and stamps it opened, in one
transaction, sharing `SQLiteFightStore`'s own bag-credit helper (now a free
function, `bagAdjust`) rather than a second implementation of it — which also
means there is no 28-slot cap on this path, because there was never one on
the fight payout path either; the "28-slot iPhone Inventory" language in
docs/technical-guide.md's *Equipment and the first workout drop* section is a client
display detail, not a server-side limit.
All nine new items (`ItemCatalog.all`) are ledger-side: never a fight drop
table entry, never a `FightHand` card (an explicit `!ledgerSide` guard was
added to the hand's potion case as defence in depth, not pinned by a test
that exercises it — every ledger-side item's nil `potion` effect already
excludes it today, so the test instead proves both halves of that: no item in
`ItemCatalog.all.filter(\.ledgerSide)` yields a card, and none of them
carries a non-nil `potion`, the condition that keeps the guard redundant for
now), and ordinary bag content everywhere else, including death and pile
rot, where a lamp's zero sell price makes it the first thing lost.

**The drop table has versions (`it-potions`, 2026-12-22).** The Preservation
potion stopped dropping. Its row stays in `SessionDropTable.default` with no
chance, because each row takes its roll by position.
`session_drop_roll.table_version` (migration v84) records the table a workout
was rolled on, and every replay judges its unopened loot by that one, so new
odds never change a stored workout. To change a rate, write a new table with
the next number; never edit one that has shipped, and never add, remove or
move a row. The item log leaves the potion out until the player has found one
(`log_when_found`
is 1 on its row in the content file), so code that looks for a slot there must
treat a missing one as not yet found.

**Ingredient drops and drinking (`it-mixing`, `it-potions`, 2026-12-22).**
Behind `IRONROAD_ITEM_MIXING`, which defaults to false and which `game/deploy/fly.toml` turns
on from the release after December's (`pr-comeback-shakes-on`). With it on, Whey Shake and Lump of Whey drop 1 in 15 and Creatine
Salts 1 in 40 for a full-size session, as `gear_drop` rows with stored rolls,
so moving the switch changes no stored workout. `POST /bag/drink`
(`SQLiteItemDrinkStore`) takes a Creatine Shake, a Thick Creatine Shake or a Bonus
XP Potion and leaves one boost waiting. The next newly scored workout with lifting XP
earns 10% more lifting XP, or double for the potion; the factor is written once in
`item_drink_source` and every replay repeats it. The player reads "Your next lifting XP
is 10% higher." or "is doubled." Use those words wherever the boost is described: rowing
and running pay muscles too and never use it. No workout is doubled twice: a potion waits
for one the comeback bonus is not already doubling (`WorkoutDrinkPayload.isUsed`, which
the server, the plan and the economy check all ask). On the phone, `BagDrinkPresentation` (in
`BagInventoryProjection.swift`) decides the Drink row, the strip under the bag's grid and what each answer means. `waitingDrinks` in
the bag, sent only while the switch is on, says a boost waits; `drinks` on the Log's
row and page says which workout used it and at what factor. Never add it to
`WorkoutOutcomePayload`: installed apps refuse that whole list over one unknown key.
The dev server reads the same switch. The phone's files are not compiled yet.
The economy check found shakes add 0.3% to a player's
lifting XP and potions 10% (`docs/analysis/2026-12-23-economy-rehearsal.md`). To go back to a server older than this, switch mixing off
first: that server can drink a shake but never says one waits. The XP plan gives a
waiting drink to the planned session that will use it (`XPForecast.drinkSessionID`),
and the picker leaves it out, as it does a comeback bonus. The phone reads the plan
again when what is worn or a waiting drink changes
(`PhoneBagStore.onPayChanged`). While mixing is on, the item log has a place for
everything it takes or makes, and counts a mixed shake from the mix's own receipt
(`item_mix_operation`). The rules are in `docs/superpowers/specs/2026-10-05-it-mixing.md`.

**A new item takes rows and a picture (`it-self-serve-catalogue`, 2026-12-22).**
That took the content file to version 4 (version 5, 28 December 2026, adds
`rest_fact`, the facts read on the rest road; see `docs/operations/content.md`). `item` now also holds `damage_skills`,
`log_group`, `log_when_found`, `examine` and `rarity`, which used to be four lists
in Swift. `ItemCatalog.allDetails` decodes the compiled content once, and
`DamageSkills`, `ItemLogCatalogue`, `ItemExamine` and `OpenedDropCelebration` all
read from it. The new fields stay off `ItemDefinition`, because every Equipment
Pilot find is stored with a copy of one. A blank `rarity` means that nobody has
recorded one. It is not the same as common, and nothing may guess it.
`ironroad-content check` refuses a forgotten cell, a missing picture, gear that
workouts drop but that is also on sale ("found, not bought"), and most of the
weapon and armour rows that the item tests would refuse. It also compares the file
with the compiled copy, and refuses an item whose row or `log_group` has gone,
because players' bags and logs hold it by id. `--never-shipped <item id>` lets go
of one that no release has had. **When two branches have both changed the content
file,** keep one side's file and take the other side's compiled copy, then run the
check: it names each item the join lost. The steps are in
`docs/operations/content.md`, with a rollback that brings back the diary tables
alone; do not copy a whole older file over this one. Fight and gathering loot stay
in Swift, because the phone works out a fight's loot itself.

**Assumptions the next session may want to revisit, per the plan.** Every one
of the fourteen numbers in `SessionDropTable.default` (Decision 2): the
rarity words and the "quality scales with XP" shape are the spec's, the rates
and the 1,250-XP cap point are not. `FragmentSets.fragmentsToUnlock == 5`
(Decision 4): the spec says only "collect enough of a set". Lamp and potion
`sellPrice` of 0 (Decision 4): "a lamp is XP, not coins".

**Xcode note.** `ItemKind` gained `.lamp` and `.fragment`. Grepping
`app/sources/Shared` and `app/sources/iOS` for an exhaustive `switch` over `ItemKind` at the
time this was built found none — `FightHand.cards`'s own switch already falls
through a `default: continue` for unhandled kinds — so nothing there needed a
new case, and nothing here could be compiled or proven on this Linux session
regardless. If a future switch over `ItemKind` is added under `app/sources/iOS`, it
cannot be exhaustive without the two new cases, and cannot be built on this
toolchain — treat it the same as every other Xcode-gated change in this file.

**Clue scrolls (`it-quests`).** A scored session may also drop a clue scroll:
a generated micro-challenge with no expiry (decision 20), drawn from one more unit
roll after the session table's own, judged automatically against every later
scored workout's trace inside that workout's own score commit, and rewarded
through the same `session_drop` bundle the ordinary session table pays into —
the spec's casket, opened the same way. `ClueScrollGenerator.generate` is
deterministic (`SeededStream(seed: FNV1a64.hash(user), name:
"clue:<sourceRef>")`), so a retried ingest reproduces the identical scroll,
and `UNIQUE (user_id, source, source_ref)` (migration `v21-clue-scroll`) makes
a second write a no-op regardless. All four templates —`sets_on_skill`,
`untrained_skills`, `volume_on_skill`, `sessions_since_issue` — are judgeable
from `workout_set`, `workout_set_xp` and `workout_log` alone; the spec's own
hike example ("a hike with 400m of ascent") needs HealthKit and cardio XP,
neither of which exists yet, so it stays out of scope until then. `GET
/quests` is the Quests tab's only read: active and completed
scrolls, with progress computed live from the trace rather than frozen at
whatever it was worth the last time a workout happened to be judged against
it. `sessions_since_issue`'s own progress (both live, at read time, and at
judge time) counts any earned `xp_award` row in the window, including a
zero-XP session — it is a session count, not an XP count, so a session that
earned nothing still counts toward it.

`it-scroll-rules` implements decision 20: one open at a time, in its own
container outside the bag, with no expiry or perished state. (On 2026-09-14
Ollie moved the scroll into the bag as an item opened on tap, a phone-side
change briefed on `it-quests-ui`; the server's container is unchanged so far.) Migration v29
preserves all existing rows and earned rewards; old incomplete scrolls become
live again, and accounts above the new cap keep every scroll. It follows the
already-merged v33 registration so both v22 and W1 databases upgrade. Canonical
legacy condition text also loses the expiry promise. Recovered workouts dated
before issuance cannot complete a newer scroll. See the
[queue audit](roadmap/2026-09-09-active-work-audit.md) for review and gates.

**Random events (`it-random-events`, rules only).** `RandomEvents.swift` in
`IronroadCore` holds the six visitors, nine challenge templates, the eleven
level ladders, deterministic arrival and generation
(`SeededStream(seed: FNV1a64.hash(user), name: "event:<sourceRef>")`, one
arrival draw then the theme draws, so a retried ingest reproduces the visit),
the lamp-grade and cosmetic draws, `RandomEventSession.from(workout:)` (one
effort per scored set, so a group challenge never double-counts a set that
feeds two skills) and `RandomEventJudge`. A generator call takes the judging
paths the caller has, so the server can offer the two lifting visitors before
the phone can judge the four Health ones. Copy registers under `randomEvents`
(quest tier) and `randomEventVisitors` (strict tier, since names and arrival
lines reach notifications). No store, route, arrival draw in the score
commit, push or screen exists yet; see the amendment's implementation road.

**Assumptions the next session may want to revisit, per the plan.** Every
number on `ClueScrollRules` (Decision 1–2): the odds shape and cap point
mirror the drop table's own, the ranges and multipliers are new and untested
against real play — now code-configured in exactly one place
(`ServerSettings.clueScrollRules`, fixer pass M2+M3), validated in
`ServerComposition.build` and threaded into both `SQLiteStoreSet`'s stores
and `ScoringWorkoutProcessor` so the roll's own chance and the store's
cap/generation can never diverge; no environment variable exists for it yet.
`ClueScrollRules.maximumActiveScrolls == 1` is decision 20, not an assumption;
it gates new issuance, never cancels existing scrolls. `rewardFragments == 2` fragments of a set
chosen by the scroll's own stream (Decision 4): cosmetic, the spec only says
a casket. An incomplete scroll remains live indefinitely; eligible workouts
are dated at or after issuance. Judging existing scrolls before issuing a new one from the
same commit (so a scroll can never complete itself) remains this
implementer's reading of the plan, not literal plan text. The reward write's
`roll = 0, chance = 1` pair (Decision 4 asked for "1.0 and 1.0", which
`session_drop`'s own `roll < 1` CHECK constraint cannot admit) is a
resolution of that conflict, not the plan's literal figures — flag it if a
later session tightens `session_drop`'s constraints further.
`ScoringWorkoutProcessor` decides a clue-scroll roll's win/loss itself,
against the unmodified `baseWorkoutXP` already in scope, and passes the
persistence layer the roll and the chance it beat only when it won (both
`nil` on a loss) — the persistence layer re-validates that pair (roll finite
in `[0, 1)`, chance finite in `(0, 1]`, roll strictly beneath chance, fixer
pass M4) before the transaction opens, the same pattern every session-drop
entry already gets, and persists both on the issued row (`roll`, `chance`
columns) for audit.

**No push in this plan (Decision 8).** Level-ups reach the phone through the
versioned, immutable workout outcome content; "a completed clue scroll
pushes like a level-up" needs a new content version and a phone-side
presentation change, both left to whoever next touches outcome content. The
Quests tab itself — reading `GET /quests`, showing condition text and
countable progress, and a casket-opening flow for a completed
scroll — is unbuilt; nothing here touches `app/sources/`.

**Seam for the event node (Decision 7) — wired.** `SQLiteClueScrollStore
.grant(db:user:at:source:sourceRef:)` is `static`, so `wd-nodes` (or any
future caller) can issue a scroll inside its own transaction via a closure,
without either plan importing the other's types. It applies the same
`maximumActiveScrolls` cap a session win does. `SQLiteStoreSet` now passes
the real closure to `SQLiteJourneyStore`'s `grantClueScroll` seam, sharing
its own `clueScrollRules` with `workoutScores` and `clueScrolls`, so an event
node's roll and a session's roll both read the identical rules; the fallback
to a lamp when the seam declines (capped, or nothing eligible) is unchanged.

---

## Move Points and the journey

**What exists.** `Journey` in `IronroadCore` is a pure, dependency-free
projection, following `RecoveryEnergy`'s precedent: `movePoints(...)` converts
a session's base XP (before the level multiplier `P`, after the Energy
multiplier) into Move Points at `JourneyConstants.xpPerMovePoint` (default
1,000), and
`balance(awards:spends:)` folds every finalised award and every append-only
spend into a balance. The position is `standing(in:spends:rests:knockOuts:)`:
the world contract's left fold (8.3) over one region's walks, campfire rests
and knock-outs. A walk puts the traveller on its `to_leg`; a knock-out puts
them at the last campfire rested at, or at leg 0. A campfire passed on a walk
counts as reached, even if a fight met earlier on that walk is then lost
([D15](product/2026-12-22-decisions-made-for-ollie.md)). Knock-outs are
read from `fight` (`outcome = 'knocked_out'`, `submitted_at`). That table
records no region, so `SQLiteJourneyStore.readKnockOuts` counts them all for
the current one: a second region needs a region column on `fight` first.
Only time orders walks against knock-outs, so each is stamped after the other's
latest: `spend` at least a millisecond past the last knock-out, and
`SQLiteFightStore.submit` no earlier than the last walk. A
workout whose Energy outcome is still `pending` produces no award at all — not
a zero-valued one — which is how the terminal-only rule is enforced. The only
new persisted state is `journey_spend` (migration `v13-journey-spend-log`,
`UNIQUE (user_id, ordinal)`, so a retried request is idempotent); Move Points
themselves are never stored, only recomputed live from each workout's base
award (`workout_base_award`; a version 1 workout with none falls back to its
XP events) joined to its current `recovery_energy_xp_outcome`. Routes: `GET /journey`
(`{balance, position, regionID, spendable}`) and `POST /journey/spend`
(`{regionID, toLeg, ordinal}`,
answering `409` on an insufficient balance or a wrong ordinal, `400` on an
unknown region). The body may also carry `fromLeg`, the leg the phone priced
the walk from. A knock-out moves the traveller without using an ordinal, so
when `fromLeg` is not where they stand the answer is `409 wrong_ordinal`,
nothing is written, and the phone reads the journey again. A phone that does
not send it pays from wherever the traveller stands, as before. **Deploy the
server before installing a phone build that sends it:** an older server answers
`400` to the extra key, and the phone then says "That walk can't be taken from
here. Nothing was spent." `JourneyConstants.movePointsPerLeg`
(default 1) and `regionLegCounts` (one entry, `lowlands`) are both named,
configurable fields, per the plan's constant rule.

**The phone (`wd-journey-phone`, 2026-09-23).** The map stands the avatar on
the leg `GET /journey` reports, which now also carries `lastSpendOrdinal` and
`movePointsPerLeg`. Tapping a revealed node ahead asks "Walk to …?" with the
legs and Move Points; the spend goes out under one past the server's last
ordinal, and an unanswered spend's ordinal is kept in `UserDefaults` and
reused until a read shows it landed, so a lost answer can never pay twice.
The avatar then steps through every node walked through, in leg order: a den,
or a boss not yet beaten, opens its encounter card (no seed until Fight), every
other outcome shows a notice, and the walk carries on after each. Too few Move Points, or a
negative balance, is a refusal with no walk. `IRONROAD_DEMO_LEG` is retired;
UI tests without a journey server launch with
`--ironroad-demo-journey-leg=<n>`, a DEBUG-only local journey that records
nothing. The map itself is still reached only in a DEBUG
`--ironroad-demo-world` launch. The decisions live in
`app/sources/Shared/Orchestration/JourneyWalk.swift` and are tested by
`JourneyWalkTests`.

**The phone after a knock-out (`wd-region-lifecycle`, 2026-12-22).** Every walk
goes out with the leg its card was priced from, and the journey is read again
when a fight ends or its result gets no answer (`PhoneJourneyWalkBridge` in
`app/sources/iOS/PhoneRootScreen.swift`).
A knock-out ends the walk it interrupted, the traveller is simply at the
campfire rather than seen sliding back, and the fight's last screen says where
that is, how many legs were lost and what they cost to walk again. The chart
keeps every stop once reached (`furthestLeg` on `GET /journey`), and says which
of them are closed for good.

**A finished region (`wd-region-tiers`, `wd-region-lifecycle`, 2026-12-29).**
All of it is behind `IRONROAD_REGION_TIERS`, which is off. Beating the boss at
the end of the road opens the next region, made from the player's fifteen
levels, and closes the last one: no walk goes back, a knock-out wakes at the new
entrance, and a pile still lying on the old road is lost. The pile's card says so
beforehand. `GET /journey` lists the finished regions in `archive`, and describes
the new one in `region`. The rows are in `journey_region`
(`SQLiteJourneyRegions.swift`) and never replay.
Each says what it kept of the player's (`lost`): every pile left there, and what
rotted before a pile was picked up. The chart turns over to that page
(`FinishedRegionsView`) once there is a finished region.

**The 3D road draws the region it is sent (`wd-any-region-road`, 2026-12-29).**
`GET /journey/region` hands on the document in `journey_region.document_json`, or
`WorldRegion.lowlands`' own, and `regionDocument` on `GET /journey` names it by
seed, generator version and SHA-256. The phone keeps the newest under
`Ironroad/Regions/` (`RegionDocumentFiles`), reads it back with
`WorldRegion(document:)`, and lays the road from that in the Lowlands as anywhere
(`VistaDoor`). A document that would be drawn differently from how it was made is
refused, so a change to the road sampler needs a new generator version.
Still needed before the switch goes on: a new region has no painted chart, so its
road and stops are drawn on bare paper (`wd-region-charts`).

**The route map (`wd-route-map`, 2026-12-29).** The chart lies folded at the edge
of the 3D road (`JourneyChartFolded`) and opens from nowhere else; the Map tab
goes to the world. `RouteChart` (IronroadCore) decides what is shown and
`JourneyChart` fills it from `GET /journey`; `RouteChartPage` lays the road, the
names and the locks; the phone draws them. A place says what it is and how far.
A shut short cut says what it asks and what the player has. Where a short cut is
open, both ways are offered with their prices, and `JourneyWalkPlanner.decide`
takes the chosen one (`taking:`). Two optional fields of `GET /journey` are read
from what is already stored, with no migration: `stopRecords`, the knock-outs and
wins at each den and the boss (a flight is neither), and `goneRoundLegs`, the
stops short cuts passed by.

**Forks (`wd-route-forks`, 2026-12-29).** The regions a beaten boss opens divide
at up to two places (`docs/world/world-contract.md`, 3.2). `region.forks` on
`GET /journey` has both ways of an undecided fork; `region.stops` has the first
of them until one is taken, and then the one that was. `POST /journey/spend`
takes `ways`, the first stop of the way at each open fork it goes into, and
answers `invalidLeg` for one left out, closed or not reached. The ids are kept on
the walk's own row (v120), and `SQLiteJourneyRegions.road` works the road out
from the walks, so everything that reads a road finds only the way taken. The
harder way's numbers are `HarderWay`: three times the encounters, and three times
what a win leaves (`SQLiteFightStore.roadFinds`). Changing either also changes
what a walk already on record met there, since encounters are rolled again and not
stored. `GET /journey/region` still has the whole document, both ways with it: it
is what the 3D road is laid from. There a fork is only ever decided on the chart.

**The next region is made aside (`wd-region-made-aside`, 2026-12-29).** A win is
saved by itself and answered at once. The region it earned is made by the next
request that asks about the road (`openNextRegion` in `WebhookRouter`), and the app
sends one while the ending is still up. It is made outside any database write, with a
turn for other requests after each seed, and stored in a second short write that
checks again (`SQLiteJourneyRegions.openNext`). One is made at a time for each player,
and others who ask wait for that one. If the server stops in between, the next look
at the road makes it, or the next start, which goes through the players beside the
server's own work. It is made from the ninety days before the win, however late that
is, so it comes out the same.

**Deliberately absent.** Cardio sessions contribute nothing until cardio XP
exists — `workout_set_xp` today holds only lifting sets. Shortcuts (a leg
gated behind a skill level) and wild encounters on the walk (`WildEncounter`
already takes a spend ordinal; nothing yet calls it from a route) are both
unbuilt; the spend log's ordinal is exactly the stream `WildEncounter.roll`
expects, so wiring an encounter roll into `POST /journey/spend` is additive
when it lands.

**Node behaviours (`wd-nodes`).** Arriving at a node does something on the
server, inside the same write transaction as the spend that got there,
recorded append-only to `journey_node_event` (migration
`v20-journey-node-event`) and reported in the spend's response. Decision 2:
arrival is every leg a spend walks through — `position+1 … toLeg`, in order
(`Journey.arrivals(from:to:)`) — not only the leg landed on
(**Assumption**: the avatar walks the road, so a multi-leg spend never
tunnels past a campfire). `Journey.Constants.regionNodeKinds` is the
server's own mirror of `WorldMapRegion.lowlands`'s node kinds
(`JourneyNodeKind`, a `String` enum with `WorldMapNode.Kind`'s raw values),
pinned against it by `WorldMapRegionTests.journeyMirrorsTheNodeKinds` beside
the existing `journeyMirrorsTheLegCount`. A campfire records a `rest` and
becomes the respawn point — the leg of the latest one — and repeats on every
pass; a treasure node credits one guaranteed item from `TreasureTable
.default` (**Assumption**: `lamp_standard` 400, `lamp_greater` 150,
`lamp_radiant` 50, `stew` 200, `pie` 200 per mille), once per `(user, region,
leg)`; an event node pays a lamp at `JourneyNodeRules.eventLampPerMille`
(**500**, **Assumption**) graded by `TreasureTable.lampWeights`, or
otherwise a clue scroll through `SQLiteJourneyStore.init`'s optional
`grantClueScroll` closure seam (Decision 5: a closure, not a shared type, so
this plan never references the sibling clue-scroll plan's own types —
now wired: `SQLiteStoreSet` passes the real closure, calling
`SQLiteClueScrollStore.grant(source: .event, ...)` with its own shared
`clueScrollRules`) — falling back to a lamp whenever that seam is absent or
returns nil (capped, or nothing eligible for the account's history), so an
event node always pays (**Assumption**) — also once per `(user, region,
leg)`; a merchant node
records a `visit` and the response says `shop: true` (`GET /shop` is the
merchant itself); waypoints, dens and bosses record nothing. A partial
unique index on `journey_node_event (user_id, region_id, leg, kind) WHERE
kind IN ('treasure', 'event')` makes the once-only rule a database
constraint, never only a check in the store's own code. `JourneyStatePayload`
gains `respawnLeg` (nil until a campfire has been rested at) and `nodeKind`
for the current position; `POST /journey/spend`'s success shape
(`JourneySpendResponsePayload` — every field the old `JourneyStatePayload`
shape carried is kept, under the same names) gains `arrivals: [{leg, kind,
outcome}]`, where `outcome` is `{rest: true}`, `{item: {itemID, quantity}}`,
`{clueScroll: ref}`, `{shop: true}` or absent, and a repeated treasure or
event arrival reports `{alreadyClaimed: true}` instead of rolling again.
Every new field is optional on the wire, so the phone's decoder — not yet
wired to either route — is unaffected either way. **A knock-out uses the respawn point** (`wd-region-lifecycle`, first piece):
the next `GET /journey` and `POST /journey/spend` start from `respawnLeg`, or
from leg 0 before any rest. Winning and fleeing move nobody; a flight leaves
the character at the node.

**Gathering nodes (`fi-gathering`).** A second new node kind, `gather`,
following `wd-nodes`'s own shape: `WorldMapNode.Kind` and `JourneyNodeKind`
both gain it, `WorldMapNode` gains `gatherTableID` (the `speciesID`/den
precedent — required for a gather, nil otherwise, checked by `validate()`'s
new `gatherWithoutTable`), and the lowlands' leg 4 (`crossing`) and leg 10
(`causeway`) — previously plain waypoints — each carry one
(**Assumption**: two of the three original waypoints, leaving the gate and
the scarp as plain road; positions and ids unchanged so the plate art still
fits). `GatherTables.all` in `IronroadCore` is the registry: four tables
(**Assumption**, every weight and quantity; items are existing catalogue
content, nothing new authored) — `orchard` (bread, pie, stew), `spring`
(Stoneskin Draught, Hawkeye Tonic, stew), `herb_patch` (Strength Draught,
Hawkeye Tonic, bread) and `warren` (stew, pie, Tattered Cape) — of which only
`orchard` (`crossing`) and `spring` (`causeway`) are reachable in the
lowlands today; `herb_patch` and `warren` are authored ahead of a future
region or generator placement (`wd-generator-swift`, out of scope here). A
gather rolls `DropRoll`'s way — every entry independently at its own rate,
quantity drawn in its own range, never coins — over `SeededStream(seed:
FNV1a64.hash(user.rawValue.utf8), name: "gather:<region>:<leg>", ordinals:
[spendOrdinal])`: the design's (region seed, node id, arrival ordinal), the
user id standing in for the region seed the server does not yet hold (the
treasure node's own precedent), and the leg number standing in for
`WorldMapNode`'s own string id, since `SQLiteJourneyStore` never holds that.
A roll that yields nothing is still a recorded gather — "the patch was bare"
— with an empty item list, never a missing row. **One gather per arrival**:
migration `v22-journey-gather` adds `journey_gather` (`user_id, region_id,
leg, table_id, spend_ordinal, items_json, occurred_at`), append-only, with
`UNIQUE (user_id, region_id, leg, spend_ordinal)` — a later arrival at the
same leg is a later spend with a later ordinal, so it gathers again (the
design's "leaving and coming back"), while the exact same spend can never be
replayed into a second roll. `SQLiteJourneyStore.spend` runs the gather
inside its existing write transaction beside every other node behaviour,
credited to the bag with the shared `bagAdjust`, and rolled back with the
spend on any later failure. No gather table entry is ever ledger-side or
pays coins, pinned the same shape as the species-drop-table test
(`GatherTablesTests.disjointFromLedger`). The arrival outcome adds one more
shape to `JourneyArrivalOutcomePayload`: `{gather: {tableID, items:
[{itemID, quantity}]}}`, optional on the wire like every other outcome
field. **Xcode note**: `app/sources/iOS/WorldMap/WorldMapNodeMarker.swift`'s
exhaustive node-glyph switch gained `case .gather: "leaf.fill"` by text edit
only — this Linux session cannot compile `app/sources/iOS`, so it was not built or
proven here, the same as every other Xcode-gated change in this file (see
*Items*' own Xcode note on `ItemKind`, above).

---

## Derived awards

**Derived awards.** `POST /awards/derived` (`APP_WRITE_API_KEY`) lets the
phone submit XP it computed on-device from Health data for the four
HealthKit skills — endurance, conditioning, flexibility, prayer — so it
joins the append-only ledger the same way a scored Hevy workout does, per
the spec's "Any future HealthKit-sourced XP follows the same pattern:
compute on-device, retain raw Health data on-device, and submit an
idempotent derived award to the server." No raw Health sample ever reaches
the server. A derived award is recorded as a session: the existing
`xp_award` marker, a `workout_log` row titled from a small
(`DerivedAwardSources`) registry, and one `earned` `xp_event` row, via the
same `writeAward`/`claimAward` helpers the score commit uses — so `/skills`
totals, the Adventure Log, Atrophy's grace and muscle memory are all already
correct for it with no new code of theirs. The one new state is migration
`v15-derived-awards`'s `derived_award` table, which exists solely to answer
whether a retried `POST` (idempotent on the client's `awardID`, prefixed
`derived-` so it can never collide with a Hevy workout id) repeats an
identical body (`200`, `"duplicate": true`) or a changed one (`409
derived_award_conflict` — also the answer to a cross-account id collision,
never a retryable `503`). `DerivedAwards.validate` in `IronroadCore` is the
one gate: registry membership, a lifting skill is never accepted (lifting XP
is server-side only), `xp` finite and bounded, and `occurredAt` no more than
a few minutes in the future. `awardID` is matched with `\A…\z` anchors, not
`^…$` — ICU's `$` accepts a trailing line terminator, which `\A…\z` does not
— and `DerivedAwards.isDerivedAwardID` (the same `derived-` prefix constant)
is the one thing `SQLiteWorkoutHistoryStore` and `SQLiteSkillLedgerStore` are
allowed to infer from an id: it is what lets their reconciliation checks
bypass a derived award's deliberately traceless shape while still throwing
on a Hevy workout that has lost its trace to corruption.

**Assumptions**, each a deliberate call rather than something the spec
settled: zero XP is accepted and recorded — a session that earned nothing
still resets Atrophy's grace for that skill; Energy is not debited
server-side for a derived award, on the view that the phone's own Energy
ledger already debits itself for a HealthKit session and that is its
business, not the server's; and the 100,000 XP per-award cap, sized against
a full day of mindful minutes at the prayer formula's 60 XP/min (86,400).

*Deliberately absent.* The phone's own HealthKit XP computation — the
on-device formulas themselves land with `pr-cardio` and `pr-flex-prayer`,
which this route unblocks but does not implement. Move Points: a derived
award carries no `workout_set_xp` set trace by design, so the map does not
move for it, consistent with "cardio sessions until cardio XP exists"
above. Outcomes and push: no outcome shell is written for a derived award,
so no level-up push follows it either — the spec's "those skills won't push
instantly."

---

## Accepted native tab panels — 2026-09-08

Ollie accepted the full-height translucent tab concept and its parchment Map.
`docs/product/2026-09-08-native-tab-overlays.md` records the native behaviour,
scope and verification. The Map tab opens the chart; the uncovered journey has
no selected tab. Settings shares the connected panel host. Skills and Inventory
fill the well, and all panels retract into their source tab over 450 ms. Keep
retained navigation, real item state, the chart's reveal rules and the fight's
Map-to-Bag substitution when extending these surfaces. `sh-tab-overlays` tracks
native integration separately from the accepted concept artefact.

---

## The iPad

The design is `docs/superpowers/specs/2026-12-26-ipad-native-design.md`, with the drawings beside it in
`design/concepts/ipad/` and the research in `2026-12-26-ipad-native-notes/`. An iPad does everything an iPhone
does and needs no iPhone (Ollie, 26 December 2026). It is one app and one target. Build 3610, 27 December 2026, was
the first made for it.

- **The width decides the layout, not the device.** From 700 points wide the shell is an iPad's: a rail of tabs, and
  each page in panes side by side. Below 690 it is the iPhone's. `ShellLayout` holds the rule, `PhoneRootScreen` picks
  the page, and the iPad's pages are in `app/sources/iOS/Pad/`. For what to call the machine, use `DeviceWords`.
- **What is open outlives the layout.** Turning the iPad or narrowing its window lays a page out afresh, so anything
  opened, chosen or half typed is kept in `ShellPlace` and never in a view's own state. The two layouts read one path.
- **Pages stay alive while hidden.** A page takes keys only through `padPageKeys`, which lets go when another page or
  a card is in front. Command-R belongs to the menu; a page adds its own reads with `padRefreshes`.
- **Two devices, one player.** The rules for Energy, Health duplicates, the forge and rewards are in
  `two-devices.md` in the notes. Read it before anything that pays, counts or celebrates.
- **To see one page,** start a DEBUG build with `--ironroad-ui-smoke --ironroad-open=<page>/<part>`, such as
  `log/lifts` or `settings/body-mass/sample`. Each `*Place.swift` lists its words. Without `--ironroad-ui-smoke` a
  local build that embeds connection details talks to the real server.

## How to work

- **Ask before architectural decisions that aren't in the spec.** Propose options
  with tradeoffs rather than picking one and moving on.
- **The formulas are load-bearing** and calibrated against research (detraining
  rates, MyZone bands, the RuneScape XP curve). Implement them as written. If one
  produces obviously wrong output, say so rather than adjusting the constant.
  This has already happened once — see Prayer, below.
- **Every constant is a guess Ollie will want to tune.** Make them configurable,
  not inlined.
- **Small, reviewable commits.**
- **UK English** in user-facing copy.
- **Test heavily**, especially the XP engines.
- **Any player-visible change adds a line to the release log in the same PR.** See
  `AGENTS.md`, "Release log (What's new)".

---

## The MVP workstreams

Two original task-by-task implementation plans exist. Both workstreams are committed:
the server/scoring foundation is `b11cc38` and the live iPhone/Watch read path
and design surface is `e163c3d`. The server is deployed; keep the plans as the
acceptance trail and use the remaining setup notes below for external steps.

1. `docs/superpowers/plans/2026-09-01-mvp-server-ingest.md` — Hevy webhook
   through to persisted XP, plus the levels endpoint the app reads. Ten tasks.
2. `docs/superpowers/plans/2026-09-01-mvp-app-read-path.md` — the phone and
   watch grids showing real levels. Five tasks.

Task 0 was run against the real account. Its exact exercise-type counts and API
shape findings are recorded below and pinned in tests.

Everything outside those two plans — decay, the broader drop table, lamps,
pets, quests, diaries, the collection log, HealthKit-fed cardio, active-workout
Live Activities and widgets — is deliberately outside the original MVP. One
server-authoritative weapon/drop vertical slice and the completed-workout
notification workstream are now present locally.

Completed-workout notifications have an approved, implemented product and
architecture trail:

- `docs/superpowers/plans/2026-09-02-live-workout-outcomes-design.md`
- `docs/superpowers/plans/2026-09-02-live-workout-notifications.md`
- `docs/superpowers/plans/2026-09-02-live-workout-notifications-energy-rebase.md`

The twelve-task implementation is committed on
`codex/live-workout-notifications`. Both iPhone-attested and deadline-neutral
Energy terminalisation freeze final XP, level transitions, unseen receipt,
stored copy and per-registration delivery intents in one transaction. Delivery
then runs from a recoverable outbox independently of ingest. iPhone and Watch
own separate permissions/tokens and fetch canonical outcomes by event ID;
iPhone also has the OSRS-style stone banner, server-backed inbox and level-up
reveal. Every Phase 1 outcome remains `reward: null`; broader loot/pets stay
later work despite the Ironbound Barbell vertical slice.

This is **code-complete, not operationally deployed**. Task 12 Steps 4–6—the
Fly migration, Apple/APNs setup on normally signed physical devices, and one
real closed-app Hevy workout—remain `OPERATOR TODO`. Follow
`docs/operations/push-notifications.md`; do not describe notifications as live
until those steps pass.

Energy and sleep recovery have a separate approved product/design trail and a
locally implemented plan:

- `docs/product/2026-09-02-energy-and-sleep-recovery.md`
- `docs/superpowers/plans/2026-09-02-energy-sleep-recovery-design.md`
- `docs/superpowers/plans/2026-09-02-energy-sleep-recovery.md`

That baseline is committed into the notification branch but has not been
deployed to Fly. A signed isolated Simulator run proved real HealthKit
`sleepAnalysis` read/anchor/deletion reconciliation against an Apple Health
sample, in addition to the automated and generic build gates. Physical-iPhone
background delivery and paired-Watch convergence remain open; do not describe
the feature as production-live until those separate steps pass and deployment
is authorised.

Two ways the phone could lose the Sleep recovery setting are closed in code. A
missing or damaged Energy file still restarts at 100 but keeps that account's
last on/off tap, and the Settings switch holds a tap until it is saved
(`SleepRecoverySettingPolicy`); if the save fails, the words say which way it
is still set. The saved choice is used only where iOS has already asked for
sleep access on that phone, so a new phone, even one set up from a backup,
starts with Sleep recovery off and counts standard nights until the player
switches it on once. Someone whose setting is already off after the October
update must also switch it on once more, because the app can't tell a wrong off
from a chosen one. Still open: what happened on the tester's phone, and an
install-over-install check on a real phone.

---

## Wave two, in flight

The original `s1-projection` checkpoint and its `codex/scoring-replay-repairs`
continuation are preserved; their reviewed S1 work merged in PR #60. Do not
restart either as a second S1.
`n1-digest` is paused after its reviewed pure fold. G6's scroll half has now been
reviewed and completed during queue cleanup; its separate movement-table half
has not started. The current branch/status inventory is
`docs/roadmap/2026-09-09-active-work-audit.md`. The historical record is
`docs/superpowers/2026-09-08-wave-two-handover.md`: it names
the branches, unreviewed ranges and then-open Move Points question at that
checkpoint. Those historical S1 blockers are superseded by PR #60.

## Repo state

The current release is PR #60 / Fly v7, with **2,080 tests / 238 suites passing
on each of macOS and pinned Linux at `9fd66fa`**. Read the release record above
for signed Apple, exact-image and remaining physical evidence. The following
paragraph records the **September 5 historical checkpoint**, not current tool
availability or qualification.

**1775 Swift tests passed across 198 suites** (Linux toolchain, `./tools/scripts/test.sh`,
2026-09-05), plus 35 iPhone unit tests, seven iPhone UI smoke tests, and 12
Watch unit tests — the Apple-side counts are unchanged from the last Xcode
run recorded below and were not re-run in this Linux session. The
generated-project check, both full simulator schemes, both generic Apple
compile gates, and the release server build pass, also as last recorded on
Xcode. Docker is not installed on this workstation, so the local image-build
gate is recorded as unavailable below. A cloud Linux session can still run
the same gate through the container recipe under "The Linux gate with no
toolchain on the host" in Running it. **Hosted CI is off by decision**
(`.github/workflows/ci.yml` runs on manual dispatch only): Actions minutes
cost money on a private repository and this hobby project must cost nothing
(Ollie, 2026-09-06), so the push/pull_request triggers are off and the file is
reference material, not a gate. `./tools/scripts/test.sh` on the
game/deploy/Dockerfile's pinned Swift 6.2.4 toolchain is the Linux gate a contributor
actually runs. On four cores its 5,483 tests take about two minutes
(2026-12-23). If that creeps back to five, look at `game/tests/QuietSQLite` first.

A crash there ("Bad pointer dereference") just after adding a stored property to a
shared struct is probably a stale build, not a bug: the incremental build can leave
test objects two modules away with the old memory layout. Delete `Ironroad*.build` and
`Modules/Ironroad*` under `.build/<platform>/debug`, then build again (seen and fixed
that way on 2026-12-23).

### Branch prune — 2026-09-06

Thirty of the thirty-one remote branches that were already merged into `master` were
deleted (Ollie authorised the prune in session). The one merged branch kept is
`fix-settings-placeholder`, because a live worktree still holds it; deleting the remote
would pull the push target out from under another session.

One branch was **not** merged and was deleted anyway, deliberately, after this record was
written:

- **`worktree-fights-and-loot-wip`** — superseded. Its single commit, "WIP rescued from an
  abandoned worktree: surface the server's error envelope", touched
  `app/sources/Shared/SkillsAPIClient.swift` and `app/sources/iOS/RecoveryEnergyStore.swift` to surface
  the server's error envelope in the phone client. That change alters Energy retry
  semantics — the client would stop treating an enveloped failure as retryable — and the
  fight-hand plan settled the surface differently. The work is not wanted in that shape.
  Nothing else on the branch was unique to it.

A branch's cost rises with its age: an unmerged branch is a claim about work someone
intends to finish, and thirty stale ones make that claim meaningless. If any of the above
is needed again, it is recoverable from the reflog on the machine that pushed it, and the
superseded commit's content is described here in full.

### Completed-workout notification verification — 2026-09-03

Task 12's automated results, run from
`codex/live-workout-notifications`, are (this table's own count is a
historical quote of that run's literal output — formerly the whole-package
figure, now superseded by the 1775-tests-in-198-suites count recorded above):

| Gate | Result |
|---|---|
| `swift test` | PASS — `Test run with 1060 tests in 126 suites passed after 0.827 seconds.` |
| `xcodegen generate` plus generated-project diff | PASS — project generated; `git diff --exit-code -- app/Ironroad.xcodeproj` returned 0 |
| Full iPhone 17 Pro scheme | PASS — 35 unit tests in 4 suites and 1 UI smoke test; `** TEST SUCCEEDED **` |
| Full Apple Watch Series 11 (46mm) scheme | PASS — 12 tests in 2 suites; `** TEST SUCCEEDED **` |
| Generic iOS Simulator, unsigned | PASS — `** BUILD SUCCEEDED **`; only the expected no-AppIntents metadata warning |
| Generic watchOS Simulator, unsigned | PASS — `** BUILD SUCCEEDED **` |
| Release `ironroad-server` | PASS — `Build of product 'ironroad-server' complete! (11.90s)` |
| Local Docker image | NOT RUN — `docker build -t ironroad-server:local .` returned 127 because `docker` and all checked alternate runtimes are absent |
| Shell/diff checks | PASS — verifier `bash -n`, `git diff --check`, and generated-project diff; `shellcheck` is not installed |

The verification script also passed all 14 health, response-contract and
three-scope auth checks against a disposable local v9 server. Its malformed
validation requests changed no preference, registration, receipt, delivery or
APNs state. No credential value was printed.

Three independent read-only reviews covered persistence, server/APNs and both
Apple clients. Their final safety dispositions are:

| Scenario | Result and evidence |
|---|---|
| Initial score fails at event shell | PASS — `testEventShellFailureRollsBackEntireInitialScore` leaves no award, base XP, history, best, Energy, equipment or event row; exact retry succeeds once |
| Initial score succeeds | PASS — `testInitialScoreCommitsPendingShellWithoutOutcomeReceiptOrDelivery` proves one pending shell and no public child/delivery |
| Terminal write fails after Energy update | PASS — every `SQLiteTerminalOutcomeFailpoint` restores pending Energy/shell and leaves no partial public row |
| Complete evidence and timeout race | PASS — `testPhoneTimeoutRaceHasOneTerminalOutcome` produces one Energy winner, outcome, presentation and receipt |
| Crash after terminal commit/before APNs | PASS — pending delivery and frozen joined copy survive database reopen; retry does not rescore or regenerate copy |
| APNs accepts then server crashes | PASS — expired leases reclaim with the same event/APNs/collapse IDs; stale completion loses, and both clients deduplicate by event ID |
| APNs is unavailable | PASS — `testAPNsOutageCannotFailCommittedIngest` preserves successful ingest/XP, while the committed outcome remains independently readable |
| Same Hevy webhook/Energy submission repeats | PASS — the production scoring integration proves one award, event, Energy outcome, presentation and receipt plus one delivery for each platform registration |
| Content catalogue is replaced | PASS — stored outcomes and retry copy retain content v1 while the injected replacement affects only future outcomes |
| Both device tokens exist | PASS — same installation UUID/revision produces distinct iOS and watchOS rows/topics sharing one event and frozen copy |
| Watch configuration is transferred | PASS — the encoded profile contains URL, read key and notification-write key, with no app-write key or APNs token |
| Token rotates during a lease | PASS — `testOld410CannotDisableNewTokenRevision` keeps the replacement revision enabled |
| User denies permission | PASS — no repeat prompt; the updated iPhone test still fetches unseen outcomes, and progression remains server-side |
| App is foreground | PASS — delegates suppress the system banner and the inbox queues one event-ID-deduplicated stone banner |
| Push metadata is malformed | PASS — iPhone and Watch open the safe inbox fallback with no injected route, haptic or acknowledgement |
| Payload exceeds 4,096 bytes | PASS — provider rejects before transport with a fixed redacted classification; permanent outbox results become dead letters |
| Logs are inspected | PASS — token, request, response and APNs configuration descriptions redact sentinels; production push logs contain only event/delivery IDs and fixed classifications |
| Reduce Motion is on | PASS — iPhone and Watch expose final facts immediately with no staged reveal |
| Phase boundary is searched | PASS — no active-workout ActivityKit, workout HealthKit session, device Hevy polling, reward claim/reveal or background-push code exists; the pre-existing iPhone-only sleep-to-Energy HealthKit reader remains intentionally unchanged |

The v8-to-v9 migration test uses populated pending and terminal Energy rows and
proves exact GRDB `DatabaseValue` equality for every scoped pre-v9 XP, workout
history, Energy and equipment field. It also pins all seven tables' column
metadata, PKs, FKs, defaults, nullability, checks, unique/index definitions and
production-shaped unseen/outbox query plans. At this September 3 checkpoint,
v9 was not deployed and the declared baseline was v8, so the corrected
per-platform delivery constraint belonged in v9. Applied migrations are now
immutable; this historical note is not permission to edit one.

External evidence is deliberately absent: no Fly release/migration was made,
no Apple App ID/profile or APNs secret was changed, no physical device/OS pair
was used, no real notification event/delivery state or before/after level was
recorded, and no screenshots were captured. Task 12 Steps 4–6 remain
**OPERATOR TODO**. The delivery-only emergency rollback is:

```sh
printf 'PUSH_ENABLED=false\n' | fly secrets import --app ironroad
```

It pauses new and queued push delivery without rolling back v9, XP, Energy,
events, copy, receipts, registrations or preferences.

The canonical GitHub remote is the private repository
`git@github.com:OlliePage/ironroad.git`. The local primary branch is named
`master` (there is no separate `main`) and tracks `origin/master` after the
2026-09-02 consolidation.

| Target | Status |
|---|---|
| `IronroadCore` | `Skill` (15, fixed grid order), XP maths, shared wire payloads, dependency-free Recovery Energy ledger/sleep reconciliation, and strict terminal workout outcome/content contracts. Shared server + app, no dependencies. |
| `HevyKit` | Models, client, live exercise-type mapping, muscle attribution and the fail-closed workout adapter. Server only — the server holds the Hevy key. |
| `IronroadServer` | Authenticated webhook ingest, durable recovery, scoring processor, scoped app auth, outcome/preference/registration APIs, Energy finalisation/deadline service, push outbox worker and redacted APNs adapter boundary. |
| `IronroadPersistence` | GRDB-backed SQLite ingest ledger; atomic base-XP/history/Energy pending shells and terminal outcome/content/receipt/delivery writes; revisioned preferences/registrations; recoverable push leases. |
| `ironroad-server` | Thin deployable executable wiring scoring, terminalisation, APIs and the optional lifecycle-managed APNs worker. |
| `app/sources/` | Live iPhone + Watch skill/log/Energy surfaces, optional iPhone-only HealthKit sleep, protected settings/notification installations, bounded WatchConnectivity, push routing, outcome reveals, inbox/badges and foreground stone banner. |

Both generic app-target builds succeed for iOS and watchOS Simulator. Xcode may
emit a benign AppIntents metadata message because the targets do not use
AppIntents; do not report that as an application compile failure.

The current Energy rules start at 100. Workout formula v1 is
`clamp(8, 35, 8 + round(durationMinutes / 5))` with a 15-point invalid-duration
fallback; complete three-hour intervals request one passive point. Sleep can
request up to 24 duration points at eight hours plus four continuity points.
A 60-minute workout costs 20; 7h42 asleep plus 18m awake requests 27, and at
least 90 minutes of exact automatic Deep sleep adds a separate rounded +3 in
that fixture. All visible changes report the amount actually applied after the
`0...100` clamp.

Workout-XP formula v1 reads the complete balance immediately before valid
`startedAt`: exactly 100 is Fresh legs `1.10x`; 30–99 is normal `1.00x`; 10–29
is Low Energy `0.75x`; and 0–9 is Exhausted `0.25x`. The debit applies after
the snapshot, so the first workout from 100 naturally consumes the bonus.
Energy never blocks ingest. Incomplete evidence cannot produce a tiredness
penalty: it stays pending until the server-clock deadline, then freezes neutral
at `1.00x`.

The server is authoritative only for immutable workout debit intents, written
inside the scoring transaction and read by insertion cursor. The iPhone owns
the combined event-sourced balance and keeps raw/minimal HealthKit samples and
the anchored-query cursor locally. Apple Watch receives only a validated,
revisioned snapshot with at most 20 privacy-bounded history rows; sleep/Deep
durations stay on iPhone. Sleep is opt-in,
read-only, and never a skill, XP source, streak, requirement or second balance;
missing sleep data has no penalty and passive restoration remains active. An
explicit sleep opt-out makes the non-sleep ledger authoritative; when enabled,
sleep evidence older than 20 hours at workout start is incomplete and can only
receive the neutral server fallback.

**Superseded 2026-09-03** (per `docs/operations/production-runbook.md` §0):
the description below is a 2026-09-02 snapshot of the app while it still
used the pre-cutover encrypted volume and a scored `totalLevel: 96`. The
cutover on 2026-09-03 replaced that volume with `ironroad_data` and started
the database empty by deliberate decision — the old data was disposable R&D,
not migrated. The later September 9 pre-deploy check found total level 15;
current post-v7 readback belongs in the release record. Kept below as the
historical record of the pre-cutover check, not as the current state.

The pre-cutover production server was live in `lhr`. It was configured as one
always-on `shared-cpu-1x` 256 MB
machine (`auto_stop_machines = "off"`, `min_machines_running = 1`) with an
encrypted 1 GB pre-cutover volume mounted at `/data`. A live check on
2026-09-02 returned `/health` 200, unauthenticated `/skills` and
`/skills/biceps/ledger` 401, and an authorised fifteen-skill payload at
`totalLevel: 96`. The authorised Biceps ledger returned the one real 784.22 XP
award with `activeEffects: []`; like `/workouts`, it correctly marked that
pre-history-migration workout summary-only. A real Hevy workout ID posted to the
production webhook returned 200 and moved `totalLevel` from 15 to **96**;
automatic delivery from Hevy's developer webhook was not proven until the
outstanding manual subscription step below is completed.

That production description predates the Energy and notification migrations.
The local Energy/outcome/push tables and routes have not been deployed, and no
production Energy endpoint, notification endpoint, APNs registration or v9
database has been verified.

**`LevelCurve` is verified** against all ten rows of the spec's cumulative XP
table, exactly. Level 92 lands at 0.49999 of the way to 99, so the halfway
property holds. Treat it as trustworthy.

**`CardioXP` is verified** against the spec's four-row worked example — both
paths and the awarded figure for all four sessions, plus the derived claims
(hard 45-minute session in the 8–10k band; per hour it pays 3.4× a flat walk).

### The webhook receiver, in one paragraph

The app never pulls workouts from Hevy. Hevy sends a workout ID to the server's
webhook, the server fetches the workout details from Hevy, and the app reads only
the scored result from `/skills`, `/skills/{skill}/ledger` and the authenticated
`/workouts` read path. Once Energy is terminal, clients read the frozen public
result from `/outcomes`; they never poll Hevy or derive XP from notification
copy.
`WebhookIngestService` authenticates first,
then parses, then claims, then acknowledges, then works. Each step is where it is
because append-only XP gives no second chance: authenticating first keeps an
unauthenticated caller away from the parser, ledger and archive; claiming
*before* the 200 closes the window where a Hevy retry arriving mid-work would
score twice. Measured acknowledgement latency is 0.8 ms against Hevy's 5 s
budget. Verified end to end against the real binary, including a genuine 401
from Hevy on a bad key.

### Reconciliation

The webhook is the only path that ever scores a workout; this is not a second
one. `WorkoutReconciliationService` periodically pages Hevy's
`/v1/workouts/events` fallback (`in-reconcile`) and records, append-only, every
edit or delete Hevy reports after Ironroad scored a workout and every workout
Hevy has that Ironroad never heard of at all — a missed webhook. **It changes
no XP.** `xp_award`, `xp_event`, `workout_log` and every projection over them
are written and read exactly as before this workstream; the only new tables
are `workout_revision` and `reconciliation_cursor`. What to do about a genuine
edit — append a correction, ignore it, ask — is a product decision for Ollie,
not one this pass makes on its own; it turns "we cannot know if it matters"
into a list at `GET /reconciliation` he can read. A Hevy error during a pass,
or an events page that cannot be read in full (`HevyWorkoutEventsPage`), is
logged and the cursor stays put; it never stops the service, exactly as a
transient ledger fault never stops `FailedWorkoutRetryService` or
`SkillDecayService`, whose shape this service borrows.

### Still outside MVP

1. **Decay** — per-skill grace periods, half-lives and floors, evaluated
   nightly by `SkillDecayService` as an append-only `skill_decay_event` log
   beside the earned history (`v12-skill-decay`); `SkillTotals`/`SkillPayload`
   now carry `decayed` and `peakLevel`, `GET /skills` reflects both, and
   `docs/operations/qa-rig.md` has the recipe. **Pause** — the spec's manual
   toggle capped at four weeks a year — remains outside this: it needs a
   settings surface and a product answer on how the cap's year boundary
   behaves, neither of which this workstream had grounds to invent.
2. **Muscle memory.** The spec's one sentence — "XP earned toward a level
   you've previously held pays 2× until you're back at peak" — is built as a
   bonus appended beside the session's earned XP, never as a rewrite of it.
   The rule is pure and dependency-free in
   `game/sources/IronroadCore/MuscleMemory.swift`: `MuscleMemory.Rules.multiplier`
   (default 2, validated finite and at least 1; exactly 1 switches the
   mechanic off) is the only number. For a skill whose total (earned + granted
   + earlier bonuses − decayed) sits below the XP threshold of its `peakLevel`
   — the level earned + granted alone reaches, ignoring decay, which `/skills`
   already reports — the session's base XP counts `multiplier` times until the
   total reaches that threshold, and the extra is written as the bonus. So a
   skill that fell from 50 to 45 climbs back to 50 on half the base XP, and
   the mechanic is silent once the total is at or above the threshold. The
   bonus never moves `peakLevel`, because peak reads earned + granted only;
   that is what stops the bonus ratcheting its own threshold upwards.
   Persistence follows the `v12-skill-decay` precedent exactly: migration
   `v14-muscle-memory` (after `v13-journey-spend-log`) adds an append-only
   `muscle_memory_event` log (`user_id`, `skill`, `workout_id`, `xp_bonus >=
   0`, `occurred_at`, `UNIQUE (user_id, workout_id, skill)`) beside
   `xp_event`, whose CHECK of two kinds is untouched, so earned stays honest
   (the neglect bonus and the pet curve read earned only, spec lines 680–688)
   and deleting every `muscle_memory_event` row restores every level to what
   earned, granted and decay alone say. The bonus is computed and written
   inside the same SQLite transaction as the workout's earned XP, in
   `SQLiteWorkoutScoreStore.commit` after the award marker is claimed, so a
   retried webhook can never write it twice and the totals read inside that
   transaction cannot race the nightly decay evaluation. `SkillTotals` gains a
   `muscleMemory` field (`total = earned + granted + muscleMemory − decayed`);
   the `/skills` payload is unchanged, since `total`, `level`, `decayed` and
   `peakLevel` already carry what the grid needs. Bonus rows are summed under
   the same Recovery Energy projection as `xp_event` rows, joined by
   `workout_id`, so Energy and muscle memory compose multiplicatively — the
   same way the spec composes Energy with the level multiplier `P`.
   `docs/operations/qa-rig.md` ("Regaining it") has the proof recipe.
   *Deliberately absent, each for a reason:* the **comeback bonus** was
   left out here and has since been built and switched on
   (`IRONROAD_COMEBACK_BONUS`, migration `v82-comeback-source`); decision 2
   settled that it stacks with muscle memory; the **neglect bonus** was left
   out here too and has since been built in scoring version 8 (`NeglectBonus`,
   applied by `WorkoutScoring.grade`), and version 9 carries it; the
   outcome finaliser's level transition (`readEffectiveSkillTotals` in
   `SQLiteWorkoutOutcomeFinalizer.swift`) reads `xp_event` only, exactly as it
   already does for decay, so a level-up notification and the grid can
   disagree by the bonus just as they can by decay; the in-memory
   `InMemorySkillXPStore` the route tests use has no muscle memory; and there
   is no phone UI for it.
3. **Comeback/neglect bonuses, bonus weekends** — decision 2 settled the
   stacking. Bonus weekends and the comeback bonus are on in `game/deploy/fly.toml`
   (`IRONROAD_BONUS_WEEKENDS`, `IRONROAD_COMEBACK_BONUS`).
   The neglect bonus is built in scoring version 8 and goes live with version 9,
   the gear engine, which is built on it. Release the app the same day as the
   server: one that does not know version 9 shows 0 XP in the forecast's what-if
   editor.
4. **HealthKit reads for XP** — cardio is live (see *Cardio from Apple
   Health* at the top; the maximum-heart-rate follow-up is on
   `claude/vibrant-wright-vjn826`); mindfulness and flexibility remain
   unimplemented. Sleep read/reconciliation exists locally only for Energy;
   it never feeds XP and still needs signed physical-device validation.
5. Quests, diaries → widgets and complication last. The bag has its
   fight-time slice, the collection log its server read
   (`GET /collection-log`, under "Collection log on the server" below) and
   skill pets theirs (`GET /pets`, under "Skill pets on the server" below);
   the collection log's phone screen and the pet complication are still
   unbuilt. The pet card grid and active pet followed on September 23
   (`it-pets`, "Pets on the phone" below).
6. **Daily step XP.** Deliberately skipped: the spec marks it optional and gives
   no steps-to-energy conversion, so implementing it means inventing the one
   number that decides whether it stays inside its 2,000 XP/day cap.

---

## Settled — do not relitigate

- **XP is a projection of the raw workout stream.** Every workout carries the
  scoring version that scored it; a correction in Hevy replays the projection
  under the stamped versions, so a constant tuned today touches only later
  sessions. Levels may roll back after a correction, with a notification
  naming the cause. Nothing is ever taken from training that actually happened.
- **The earn rate is a five-year max.** Base 250, `P` to ten, cardio 50 a
  point flat, prayer 136 a minute with `P` and a steep decay (decisions 27 to
  30).
- **Lifting XP is computed server-side**, triggered by Hevy's completed-workout
  webhook. After Recovery Energy terminalises the result, a level-up push can
  arrive with the app closed. There is no active-workout tracking or Hevy poll.
  **There is no sync button anywhere in the app.**
- **HealthKit XP is computed on-device**, because Health data can't leave the
  phone. Cardio, flexibility and prayer catch up when the app or a background
  task runs. This asymmetry is intended, not a bug.
- **Webhook ingest is idempotent on workout ID.** Hevy expects HTTP 200 within
  5 seconds and resends otherwise: acknowledge immediately, process async.
- **Fail loudly.** If Hevy is down or the key expired, surface it. Silent failure
  means levels quietly stop moving and it goes unnoticed for a fortnight.
- **Skills cap at 99.** Nothing beyond is in scope.
- **The speech rule.** No screen names a training action: no exercise, load,
  rep count, frequency or session. The world may state requirements about
  itself; the user draws the inference. One surface goes further because the
  TestFlight report of 20 October 2026 asked for it: the sheet an open
  achievement opens may show an exercise, weight, sets and reps that would
  earn it. It still never says when or how often.
- **Swift end to end, one artifact, Hummingbird 2, hosted on Fly.io.** Because XP
  is append-only, any drift between two implementations of the level curve or the
  decay maths is permanently baked into training history. One language removes
  that risk — the shared maths lives in `IronroadCore`, compiled into both.
  Cloudflare Workers was considered and rejected: Swift can't run there, so it
  would have meant a second artifact or a second implementation of the maths.

---

## Still open — flag these, don't pick

Ollie's to decide. If you hit one, stop and ask.

Closed on 2026-09-06 by `docs/product/2026-09-06-grill-session-decisions.md`:
multiplier stacking (multiplicative, uncapped, weekends 1.5× and never above
2×), lamp stacking (never merge), endurance-versus-conditioning (unchanged),
onboarding (level 1, one backfilled session, a prologue; total level leads
Home and the widget, fitness level a headline on the character and fight
screens). The aerobic-efficiency card was removed from scope on 2026-09-28
(see `ironroad-app-spec.md#headline-numbers`). Still open: the
flexibility rate; the endurance level at which Flee unlocks; the exact
weekend figure under 2×; re-basing the drop cap; re-pricing tiered terrain
against the 10× Move Point span.

---

## Decided while building

**Energy and muscle memory compose multiplicatively.** Decided by Ollie on
2026-09-05. The muscle-memory bonus rows in `muscle_memory_event` are summed
under the same Recovery Energy projection as the session's `xp_event` rows,
joined on `workout_id`, so a session scored at 0.75× Energy pays 0.75× of its
doubled XP too, and a pending outcome hides the bonus as it hides the
session. This is the same composition the spec gives Energy with the level
multiplier `P`: multipliers on a session's XP multiply. The additive
alternative (bonus computed on base XP and then added un-scaled) was
considered and rejected because it would let a bonus outrun the session it
belongs to. Open decision #1 (bonus weekend × lamps) is a different question
about *stacked events* and stays open.

**Canonical store: SQLite on a Fly volume — for the MVP.** Chosen over CloudKit
because the server needs the per-exercise rolling e1RM *at ingest time, in the
gym*, before any device has synced, and because a durable ingest ledger is
needed regardless. It is scoped to the MVP rather than settled forever: every
store sits behind a protocol in `IronroadServer` with the GRDB implementation
isolated in `IronroadPersistence`, so moving to CloudKit later touches one
target. Revisit once the watch needs data the phone has not fetched.

**Bodyweight exercises are scored against a configured body mass.** Hevy sends
`weight_kg: null` for pull-ups and dips, so `I = weight / e1RM_best` has no
numerator. Body mass arrives as `BODY_MASS_KG`, not from HealthKit, which keeps
Health data off the server path. Weighted variants add the logged weight,
assisted variants subtract it, and assistance at or beyond body mass is
unscorable rather than zero — a zero load scores nothing while looking
successful, and a negative one raised to a fractional power is NaN. The cost is
that a stale body mass silently mis-scores; revisit if it needs to track a real
trend.

**A fifteenth skill: forearms.** Hevy exposes 20 muscle groups. Four (`lats`,
`upper_back`, `traps`, `lower_back`) collapse
into `back`. Of the six with no home, `forearms` became its own skill; the rest
score nothing rather than being folded somewhere on a hunch. `cardio` is
deliberately unmapped — endurance and conditioning are HealthKit's alone.

Consequences, both asserted in tests so they can't be forgotten:

- Maximum total level is **1,485**.
- `fitness` weights `min(lifting levels)`, so forearms can drag it. It accrues
  from secondary attribution on pulling work rather than sitting at level 1.

The UI now draws all fifteen tiles, so design and code agree. Unattributable
groups are surfaced per-ingest via `Attribution.unmapped` rather than dropped
silently, so the decision can be revisited on evidence.

The iPhone and Watch grids share the supplied artwork in
`app/sources/Shared/SkillIcons.xcassets`; `app/sources/Shared/SkillAssets.md` records the
one-to-one source mapping and `tools/scripts/extract-skill-logos.swift` regenerates
the transparent, label-free assets. The screenshot composite at
`design/SKILL LOGOS/Screenshot 2026-09-01 at 22.39.30.png` is the cell-lattice
reference, not the authority for the three later revised concepts: Forearms is
the fist/forearm, Endurance the winged shoe and Conditioning the ECG heart.

The iPhone navigation is a game frame rather than a conventional bottom tab
bar. Skills, Quests, Inventory and Equipment form the upper rail; Home,
Adventure Log and Settings form the lower rail; continuous stone pillars bound
the active destination. Seven full-colour navigation illustrations derived
from `design/research/navigation_bar.png` are named `NavSkills`, `NavQuests`,
`NavInventory`, `NavEquipment`, `NavHome`, `NavLog` and `NavSettings` in the
shared asset catalogue. The larger native buttons keep text visible, use the
labels `EQUIPMENT` and `SETTINGS`, and put connection state in a small status
dot rather than replacing the Settings label.

The iPhone Home screen shows Total/Fitness level, recent skill progress and the
latest workout. The Skills footer is a live Adventurer card and links directly
to Worn Equipment. The neutral avatar is implemented as a permanent base plus
transparent equipment and future pet layers. The first server-backed exception
to the otherwise-empty Inventory and Worn Equipment is the unique common
Ironbound Barbell. Its XP-scaled roll is committed atomically with a workout
score, hidden until that workout's Energy result becomes terminal, and
surfaced by `GET /equipment`. The iPhone-only write key equips it in the weapon
socket; the remaining 27 bag slots and ten sockets stay empty rather than
inventing state.

**Collection log on the server.** `GET /collection-log` exists: read key,
nothing written, 503 when the server is composed without the store. It is a
projection rather than a table of its own. The pure builder
`CollectionLog.build` in IronroadCore reads the exercise template cache
(`exercise_template`, refreshed wholesale from Hevy's library during ingest)
and the immutable workout trace (`workout_log`, `workout_exercise`,
`workout_set`, scoped by `user_id`) through `SQLiteCollectionLogStore` in
IronroadPersistence, behind the `CollectionLogStore` protocol in
IronroadServer's `Stores.swift`. Every library template is a slot under the
lifting skill its Hevy `muscleGroup` maps to, with an `other` group only for
templates that map to no skill; custom templates are excluded and counted as
`customTemplatesExcluded`; templates seen in workouts but absent from the
cache have no slot; and until the first ingest refreshes the cache the route
answers 200 with `total` 0 rather than touching the Hevy key. Each entry
reports distinct `sessions`, an Epley `bestEstimatedOneRepMaxKilograms` (same
divisor as scoring, `LiftingXP.Constants.epleyRepetitionDivisor`),
`lifetimeVolumeKilograms`, `firstLoggedAt` and a `tier`. The one constant is
`CollectionLogConstants.tierSessionThresholds`, default 1, 10, 100 — the
spec's "logged once, 10 sessions, 100 sessions". *Deliberately absent:* the
phone screen (`it-collection-log`, Xcode-gated); the weigh-in consistency
entry the spec lists under Weigh-ins, because no weigh-in data exists on the
server; and any "mark complete" affordance, which the spec forbids.

**Strength standards on the server.** `GET /strength-standards` exists: read
key, nothing written, 503 when the server is composed without the store. Like
the collection log, it is a projection rather than a table of its own — the
pure evaluator `StrengthStandards.evaluate` in IronroadCore reads the
exercise template cache and the immutable workout trace through
`SQLiteStrengthStandardsStore` in IronroadPersistence, behind the
`StrengthStandardsStore` protocol in IronroadServer's `Stores.swift`. The five
standards (bodyweight bench, bodyweight overhead press, 1.5× squat, 2×
deadlift, ten strict pull-ups) are registry data in
`StrengthStandardsRegistry` — a title/type/muscle-group matcher over the
cached template, in the style of `ScoringWorkoutProcessor`'s Barbell matcher —
so a mismatched template is fixed by editing an entry, never the engine. A
ratio standard needs a real working set (`repetitions >=
StrengthStandardsConstants.minimumRepetitions`, default 2): a single's e1RM is
its weight, and the spec forbids rewarding an attempted max single. Every
standard, including the pull-up rep count, also needs the set's Hevy type to
be in `StrengthStandardsConstants.qualifyingSetTypes` (default `normal`,
`dropset`, `failure` — the same three kinds `LiftingXP.calculate`'s
`workingSets` filter scores), so a warm-up or an unrecognised type never
qualifies. Body mass is
looked up by the date of the qualifying set through the new
`BodyMassProviding` protocol, never by today's, so a later change to the
configured mass cannot re-judge history; `ConfiguredBodyMass` wraps
`ServerConfiguration.bodyMassKilograms(for:)`, the only source that exists
until weigh-ins land, and reports no reading (rather than a fabricated one)
when the configured figure is not finite or not positive. `SQLiteStoreSet.init`
gained a `bodyMass: any BodyMassProviding` parameter defaulting to
`UnknownBodyMass` — "no body mass known for any date", never a fabricated 0kg
reading — so only the two composition roots that actually serve the route
(`ironroad-server` and `ironroad-qa-server`'s `Entrypoint.swift`) needed to
pass the real one. Each standard reports `achieved` (the lift happened)
alongside a narrower `awarded` (`achieved && verified`): the spec's "still
shown, not awarded" for a standard hit against a stale or future-dated
measured mass, and `StrengthStandardsPayload.awarded` counts the narrower set
the same way `achieved` counts the wider one. *Three assumptions for Ollie:*
a configured body mass has no measurement date and
is always treated as current (`verified: true`), so changing
`BODY_MASS_KG` does re-evaluate every standard's history in practice, because
the server has no record of when the previous figure applied — this ends once
weigh-ins exist; the pull-up matcher's "must not contain chin" excludes
chin-ups even though the spec says only "pull-ups"; and a standard first
achieved against a stale measured mass stays `awarded: false` forever, even
after a later weigh-in makes the mass current again, because `achievedAt`
never moves — whether it should become awardable retroactively once the
reading behind it is fresh is left open. *Deliberately absent:*
weigh-ins and the weigh-in consistency entry (no weigh-in data reaches the
server; `BodyMassProviding` is where it will); the phone screen; and any XP,
drop or cosmetic reward for reaching a standard, which the spec gives none of
here.

**Skill pets on the server.** `GET /pets` exists: read key, nothing written,
503 when the server was composed without the store, same shape as
`/collection-log` and `/strength-standards`. Every scored session rolls, for
each skill it earned XP in, for that skill's pet, with the spec's odds over the
skill's **peak earned XP**. Since 28 December 2026 that is `SkillPetRules.v2`:
`1 − e^(−(b − a) / X)` for one session's move from `a` to `b`, where `X` is the
level-99 total. It is the same at every level and never certain (EP2). Until then
v1 climbed to certainty at level 99; pets found under it stay, and no session is
rolled again. The roll is one more draw from the
same injected `dropRoll` the Ironbound Barbell uses, one per skill with base
earned XP in the session, in `Skill.allCases` order, after the Barbell's own
roll — so a test scripts every roll and production stays uniformly random. A
win is committed inside `SQLiteWorkoutScoreStore.commit`'s existing write
transaction, after the workout history row the pet's foreign key needs;
`UNIQUE (user, skill)` makes "never rolled again" a constraint, and no route,
store method or migration ever deletes or updates a `skill_pet` row once
inserted. Visibility follows the Barbell exactly: a pet whose source
workout's Energy outcome is still pending is owned (the row exists) but is
not listed by `GET /pets` until that outcome is terminal, so the reveal is
one moment with the outcome's XP. *Two assumptions for Ollie, both named in
the implementation plan:* the curve reads **base earned XP, not
Energy-multiplied** — rolling on the pre-Energy figure is what lets the roll
be atomic with the award at ingest, while the Energy outcome is still
pending, and the spec's "the pet curve reads earned XP only" is what makes
this the natural reading; and pets are **pending-hidden like the Barbell**
rather than revealed immediately, which is not spelled out for pets
specifically but keeps one reveal rule across every server-authoritative
drop. **The cost of the first assumption:** the level a skill shows is computed
from Energy-projected XP, while the odds read the raw, pre-Energy ledger sum, so
a player who always trains tired has a slightly better chance than their level
suggests, and one always on fresh legs a slightly worse one. Rolling at Energy
finalisation instead was rejected in the plan because it would split one
session's rewards across two transactions and two moments.
*Deliberately absent:* the watch/phone complication; any reveal
in the outcome payload — `reward` stays `null`, exactly as it does for the
Barbell; and the wider drop table the spec describes alongside pets —
cosmetic fragments, potions, clue scrolls, lamps — none of which this plan
touches.

**Pets on the phone (September 23, `it-pets`).** Inventory has two tabs, **Bag**
and **Pets**. Pets reads `GET /pets` (default JSON dates, as the route writes) and
shows a collected count and fifteen bordered cards in grid order: found pets in
gold, pets not yet found as silhouettes with the server's cumulative chance,
rounded down ("15% by now", "Under 1% by now"). A found pet opens a card with
**Show on the Skills screen**; the active pet then sits beside Power level at the
top of Skills. The choice is stored on the iPhone per server scope (standard user
defaults; there is no app group) and never reaches the server. Skill tiles now
show their existing pet marker, and say "pet obtained" to VoiceOver, from the real
read instead of a hard-coded `false`, only for the account the pets were read for.
*Placeholders, for Ollie:* every pet is "<Skill> pet" and its art is the skill's
own icon with the pet glyph, labelled as placeholder art on screen, because the
spec wants each pet to be its own creature and no names or drawings exist yet
(open question 5 of the live-outcomes design). *Still to do:* the active pet on
the Watch complication (the choice lives on the phone and would need syncing), on
the Worn Equipment avatar's PET slot, and the reveal moment. Pure rules and copy
live in `app/sources/Shared/Orchestration/PetCollection.swift`; the plan is
`docs/superpowers/plans/2026-09-23-it-pets.md`.

The iPhone Skill Detail reads `GET /skills/{skill}/ledger` when it opens. Its
Active Boosts & Buffs panel renders only server-authoritative effects. An
equipped Ironbound Barbell appears on Chest and adds 5% only to immutable set
trace XP from standard weighted-repetition Chest templates containing
`barbell`; other skills report base XP. Lamps, bonus weekends and pet
attributes remain unimplemented.

The XP Ledger summary card opens a newest-first history for that skill. New
earned awards are itemised by their original exercise occurrence and show how
many sets contributed. The response is bounded by awards rather than rendered
rows, so one workout trace is never cut in half; `hasMore` makes it explicit
when older XP remains included in the balance. Each detailed earned exercise is
a second drill-down: the app lazily reads `GET /workouts/{workoutID}`, matches
the original exercise index, and shows every recorded set in source order with
its raw metrics, scored state/reason, and exact selected-skill XP. It never uses
the set's all-skill `totalXP` as though it belonged to one skill. The displayed
set XP is reconciled to the exercise ledger row before it is shown. The shared
resolver also verifies workout/exercise identity, attribution shape and the
invariant that unscored sets contain no XP. Changing server/key discards the
old Skills navigation stack, so an old ledger row cannot be resolved in a new
account. Legacy and granted entries never borrow or invent a set trace.

The Watch launcher uses one thumb-pannable 2–3–2 honeycomb rather than
horizontal paging: Inventory, Quests, Skills, Adventure Log, Equipment and
Settings surround the avatar-and-total-level centre. All seven cells use the
same 61-point (40 mm) or 78-point (46 mm) regular point-top hexagon. The grid
starts centred on Home inside a native two-axis `ScrollView`; the title and
status strip remain fixed while every outer cell can be panned to the viewport
centre. A named Home scroll anchor is reapplied whenever the launcher appears
and after its initial zero-size layout pass, so a prior inspection/pan cannot
be mistaken for the launch position. `HoneycombMould` fixes the regular
`sqrt(3):2` bounding ratio and places
neighbours one tile width apart on exact face normals. This creates twelve
complete shared seams—six centre-to-ring and six ring-to-ring—with no wedge
between mismatched edge lengths. Per-cell exterior shadows are deliberately
absent so drawing order cannot make coincident paths look separated. The shared
mould is covered by `HoneycombMouldTests`, including equal cell dimensions,
equal edges, both endpoints of all twelve joins, deliberate viewport overflow,
pan reachability, status-strip clearance and watchOS's transient zero-size
layout pass. Exact hexagonal hit regions remain at least 44 points across. The
centre is the Home target, includes an overall-level
completion rail across the defined level 1...99 range for all fifteen skills,
and opens a Watch-sized version of the iPhone Home projection: Total/Fitness
level, the latest workout's real per-skill gains (or strongest skills when there
is no attributable gain), and the latest workout summary. Launcher badges are
state previews, not invented notifications: locked systems show a lock, Skills
shows the loaded trained-skill count, Adventure Log shows the number of recent
rows returned after loading, and Settings shows connection state. The compact
status strip shows Fitness level, total XP, the iPhone-owned Energy projection
and connection state; unavailable skill values render as dashes rather than the
level-one seed. `design/research/watch-interface.png` is the visual reference
for the dark bronze treatment, but its combat-style figures remain concept art
rather than a claim that those systems are implemented. Both Adventure Logs
drill from workout to exercise to set to the exact skill XP captured during
ingest; the current production workout predates that trace and therefore
remains summary-only.

**Settings is intentionally escapable.** It edits a local draft, offers Cancel,
allows swipe dismissal, and applies Done only after HTTPS/key validation and a
successful secure save. An unchanged key is a successful no-op rather than a
new Keychain write. The earlier trapped sheet came from installing a
`CODE_SIGNING_ALLOWED=NO` verification build: iOS correctly denied that unsigned
artifact Keychain access. A normally signed Simulator build has been manually
proved through save, dismissal, process termination and live-data relaunch.
There is no app unit-test target for this behaviour yet; never use an unsigned
compile-gate artifact as the runnable Keychain demo.

**Secondary muscle groups pay 33% each, not 33% shared.** A bench press tagged
triceps + shoulders pays 100% + 33% + 33% = 166% of the set's XP. The exposure:
the rate depends on how many secondaries Hevy tags, which is outside our control.
Both shares are tunable via `MuscleGroupAttribution.Constants`.

**Workout drill-down is the immutable ingest trace, never a reconstruction.**
`LiftingXP.calculate` emits each set's per-skill result in the same pass as the
workout award, preserving the rolling-best denominator, warm-up cap and failure
multiplier exactly. SQLite migration `v2-workout-history` adds normalised
workout, exercise-occurrence, set and set-XP tables; production commits those
rows in the same transaction as `xp_event` and rolling bests. Repeated uses of
one template remain separate display occurrences while sharing the correct
template-keyed rolling best. The read-key-protected `GET /workouts` and
`GET /workouts/{id}` routes never return raw Hevy responses or credentials.

The migration is additive. Awards ingested before it have trustworthy workout
and per-skill totals but no trustworthy historical set split. They return
`detailsAvailable: false`, no invented exercises, and a clear summary-only
message. Exact drill-down begins with the next successfully scored webhook; do
not backfill it by re-scoring append-only history.
The same rule applies in the per-skill ledger: pre-trace earned awards remain
visible as `SUMMARY ONLY` rows, while granted XP remains an explicit aggregate
award; neither is given an invented exercise title or set split.

**Unrecognised set types become marked, unscored rows.** Hevy's response schema
declares no enum, so a new label can arrive at any time. It scores nothing, stays
in the workout, and carries its raw label and position so the UI can mark that
row and say *"Unrecognised set type 'cluster'. This set hasn't been scored."*
Scoring it as normal would write permanent XP on a guess; throwing would lose an
otherwise good session over one unfamiliar label. It is also excluded from the
rolling e1RM — a heavy unknown set setting the denominator would quietly depress
every other set in the session, which is the wider error.

**An unparseable webhook body is answered 200, not 4xx.** Hevy would otherwise
resend a shape the server has already proved it cannot read, forever. The raw
body is archived instead, so the session is recoverable by replay. An unreachable
ledger *is* answered 503, because there a retry is exactly what should happen.
This is a judgement call, not from the spec.

**The raw-body archive keeps an allowlist of headers, never a denylist.** It is
written to disk and the authorization header is the only thing protecting a
public endpoint; a denylist fails open the moment a header is renamed.

Superseded by decision 22 (`wd-move-point-economy`): coins go, Move Points in
thousandths are the currency, the pile is priced in them.

**Retired 24 Sep 2026, see `it-coins-removed`**: Ollie, "just remove coins
from the game now ... we use kinetics here." `POST /shop/sell` and
`/shop/buy` now refuse every request with `409 shop_closed`;
`SQLiteFightStore.submit` stops crediting a win's coins to the bag or to
`fight_drop`; a `v54-coins-retired` migration deletes existing coin
balances without conversion. What follows describes the shop as it was
built and behaved before that change; see the roadmap node and
`docs/superpowers/plans/2026-09-24-it-coins-removed.md` for what replaced
it, and `wd-move-point-economy` for the still-open work of pricing the shop
in Kinetics.

**Coins and the shop on the server.** `GET /shop`, `POST /shop/sell` and
`POST /shop/buy` exist: read/app-write keys, 503 when the server is composed
without the store. Stock is a pure function of the user and the day
(`ShopStock.stock(userSeed:day:rules:)` in `IronroadCore`): every non-ledger-side
`food` and `potion` is always stocked, unlimited quantity, plus
`ShopRules.rotatingGearCount` (default 3, **Assumption**) distinct weapons and
armour drawn without replacement from a `SeededStream` keyed on the user and
the day (`ShopRules.rotationSeconds`, default 86,400 — **Assumption**: a visit
is a UTC day until `wd-nodes` makes the merchant a place you arrive at). No
equip-level ceiling on stock — the equip requirement is the gate, as the
fights design says. Selling pays `sellPrice × quantity`; buying costs
`sellPrice × ShopRules.buyPriceMultiplier × quantity` (default multiplier 4,
**Assumption**: the sell-for-a-quarter convention that makes selling a sink
rather than a swap). A bag item may be sold unless it is coins, worn
(`worn_slot IS NULL`), or ledger-side — the Ironbound Barbell is unique and
never re-rolls, and lamps, fragments and the ledger potions are XP-shaped,
not coin-shaped (**Assumption**). Every sell or buy is one SQLite transaction
against `bag_item` and the new append-only `shop_transaction` audit table
(migration `v18-shop-transaction`), reusing `bagAdjust`
(`SQLiteFightStore.swift`) for the credit or debit rather than a second
definition of a bag mutation; `UNIQUE (user_id, transaction_id)` makes a
retried request idempotent (`200`, `"duplicate": true` on an identical
replay, `409 shop_transaction_conflict` on a changed one), and a transaction
id is unique per user, not global — unlike the derived-award precedent,
which chose global to catch cross-account collisions, a collision here is
harmless because every query is already keyed by user. Buying applies no
capacity limit: `SQLiteFightStore.submit` applies none when it credits a
fight's drops, so the shop follows that same precedent exactly rather than
inventing a 28-slot rule neither store enforces yet. `ShopRules.rotatingGearCount`,
`.rotationSeconds` and `.buyPriceMultiplier` are configurable in production via
`IRONROAD_SHOP_ROTATING_GEAR_COUNT`, `IRONROAD_SHOP_ROTATION_SECONDS` and
`IRONROAD_SHOP_BUY_PRICE_MULTIPLIER` (`ServerConfiguration`, validated by
`ShopRules.validate()` at `ServerComposition.build`). `bag_item` rows are
keyed by user and item, not by individual unit, so wearing one copy of an
item marks the whole stack worn — a second bought copy is unsellable until
the worn one is taken off, a pre-existing model limit the shop is merely the
first feature to reach. Reforging is
**deferred** to `wd-reforge` — gear carries no modifiers to reroll yet
(`ItemDefinition` has none) — so the shop's one advertised service stays
unbuilt until that lands. *Deliberately absent:* the phone screen; any
notion of a "visit" beyond the UTC-day rotation; and reforging itself.

**Platform monitoring.** `GET /health/report` (`pl-monitoring`) evaluates
eleven signals against named thresholds
(`game/sources/IronroadServer/Monitoring.swift`'s `MonitoringThresholds`), a silent
Hevy feed first among them, and answers `503` when the worst of them is
`critical`. `docs/operations/production-runbook.md` §9 says what each one means.
A store error itself makes the report `critical` with the error's kind noted
on every signal, never a crash and never a bare `500`. Every number here is
an **Assumption** except the two filesystem percentages (70%/85%), which are
the runbook's own: **5**/**10** days of webhook silence, **1**/**5** failed
or stale-in-flight ingests, **1**/**10** overdue Energy outcomes,
**2×**/**4×** the configured reconciliation interval, **1**/**3** still-
unscored workouts, **1**/**5** dead-letter pushes in **7** days, and
**1,000**/**5,000** archived files. Thresholds are code-configured
(`ServerSettings.monitoringThresholds`), not an environment variable —
**Assumption**: these numbers are a file, not a deployment flag, the same
reasoning `clueScrollRules` already uses. `deadLetterPushes` and the two
filesystem signals are deliberately unscoped, like
`NotificationOutbox.claimDue`/`.complete` above: the outbox and the volume
are both deployment-wide, not per-account; `overdueEnergy` is the opposite
case worth naming — it is user-scoped even though the sweep it watches
(`RecoveryEnergyXPTimeoutService`/`WorkoutEnergyXPTimeoutStore.finalizeExpired`)
is deliberately deployment-wide, exactly like the `WorkoutEnergyXPTimeoutStore`
entry above. This plan adds no migration and changes no XP row: the
report only reads, apart from the empty write below.

A first fixer pass corrected four measurements that had drifted from what
the runbook actually needed. `webhookSilence` now reads
`MAX(ingest.since)` restricted to `state = 'completed'` (H1): `since` is
rewritten by every state transition, including the retry sweep's own
reclaim every five minutes, so an unrestricted `MAX` let one permanently
failing workout pin this signal at "seconds ago" forever, hiding a Hevy feed
that had actually gone silent. `unscoredWorkouts` now counts revisions that
are still unscored right now — no matching `xp_award` row — rather than ones
merely observed unscored inside a 14-day window (H2): `observed_at` is
written once and never refreshed, so the old window let a permanently
unscored workout age out to `ok` while still unscored, the one failure this
signal exists to catch. `overdueEnergy`'s window comparison is now `<=`
rather than `<` (L7), the same inclusive convention every other window
filter here already used. `reconciliationStale` now falls back to the
process's own start time (`reconciliationReferenceAt`, supplied by
`Entrypoint` beside the interval) when no pass has ever completed, so a
reconciliation subsystem that has never once succeeded does not read `ok`
indefinitely — and reports "not configured" whenever
`WorkoutReconciliationService` itself was not actually built (store, fetch
closure and a positive interval, all three), never merely from the store's
own interval setting, so the two can never disagree. The two filesystem
signals are now optional end to end: a deployment that supplies neither
closure reports `ok`/null, "Not measured in this deployment."; a closure
that throws marks only its own signal `critical` with the error in `note`,
never the whole report.

**The report goes green, and an email when the server stops** (`pl-alerting`,
December 2026). `/health/report` had answered `503` since September for six
workouts from before the Hevy connection, which are never brought in. Three
rules changed, with no migration:

- `unscoredWorkouts` counts workouts, not revisions, and leaves out those from
  before the account's `workout_import_state.connected_at` (saved before it, or
  ended before it according to `lift_history_workout`), except the one brought in
  at the connection and any the import has queued. The signal's note says how many.
- `deadLetterPushes` counts `invalid_token` failures once per registration
  (platform, installation and `registration_revision`), so replacing a phone is
  one failure, while a phone Apple refuses again after every new registration
  counts each time. All else counts singly.
- `webhookSilence` stops at `warn` from ten days while reconciliation is fresh
  and no workout is unscored, failing or stuck. A pass dated in the future proves
  nothing.

The report starts with an empty write, so it is `critical` too while something
else holds the database locked. It does not see a disk that has stopped saving.

`HealthHeartbeatService` calls `HEALTH_HEARTBEAT_URL` every five minutes unless
the report is `critical`, waiting five minutes first, and an outside service
emails when the calls stop. `MonitoringReportBuilder` makes the report for both
the route and the heartbeat, so they always agree and share one warn gate. The
address is a secret and lives only inside the closure `Entrypoint` passes in,
because ServiceLifecycle logs every service's stored values at debug level. That
closure has its own HTTP client, because the shared one would reuse a connection
left idle for five minutes. It follows no redirects, because a wrong address
would then look like a call that got through. An impossible port, or a host that
is only brackets, is refused at start, because calling one crashes the server.
**Off until the address is set** (runbook §9).

---

## Operational resilience and known gaps

**Acknowledged ingest retries without waiting for a restart.** Failed and
in-flight workout IDs live in SQLite. Every five minutes a Hummingbird-managed
service atomically moves only `failed` rows back to `inFlight` and schedules
them oldest-first. It never uses age to take an in-flight row from a live
worker. Before the HTTP listener opens, the separate startup path can safely
force-reclaim both failed and in-flight rows because the previous process is
known to be gone. If the XP transaction landed just before a crash, its
duplicate award marker repairs the ledger to completed instead of appending
again. The retry service stops before the background runner drains on graceful
shutdown, so no producer can enqueue work behind the drain.

**Reconciliation is a fallback, not a guarantee.** See *Ingest* → *Reconciliation*
above: `WorkoutReconciliationService` pages Hevy's events feed and surfaces drift
at `GET /reconciliation`, but it changes no XP — deciding what to do about a
genuine edit is still Ollie's, not this pass's.

---

## Hevy API — hard-won details

These cost real time to establish. Don't rediscover them.

- Auth is an **`api-key` header**, not a bearer token. Requires Hevy Pro.
- **Weight is always kilograms.** There is no units field anywhere in the API.
- `reps`, `distance_meters`, `duration_seconds` are **integers in requests but
  numbers in responses**. Read models use `Double`.
- **`superset_id` is the real response key.** Confirmed against the live account.
  `HevyExercise` also accepts the older plural `supersets_id` spelling so saved
  fixtures and legacy payloads keep decoding, but new encoding uses the singular.
- **`muscle_group` / `other_muscles` on write**, `primary_muscle_group` /
  `secondary_muscle_groups` on read.
- `primary_muscle_group` is a bare **string**, `secondary_muscle_groups` a
  **string array**. Neither references the `MuscleGroup` enum, so don't decode
  them as a closed enum.
- Response `type` fields declare **no enum**. A closed Swift enum crashes the
  moment Hevy ships a new set type — hence the lenient `unknown(String)` cases.
- Exercise-template types were checked against the live account on 2026-09-01:
  `weight_reps` (292), `reps_only` (112), `duration` (24),
  `distance_duration` (14), `bodyweight_weighted` (10),
  `short_distance_weight` (5), `bodyweight_assisted` (5),
  `steps_duration` (1), and `floors_duration` (1). The tempting reversed names
  `weighted_bodyweight` and `assisted_bodyweight` are not real values and remain
  unrecognised rather than being guessed.
- The account has **13 custom templates**: eight `reps_only` and five
  `weight_reps`. Up to scoring version 7 the adapter reports and skips them.
  Versions 8 and 9 score them through the authored table,
  where all 13 have a row: seven earn XP and the six stretches and warm-ups
  earn none. A custom with no row has not been reviewed, so under those versions only
  its loaded work scores: Hevy's type is weight and reps or weighted bodyweight,
  its main muscle has a skill, and the set carries a weight above zero. The rest
  is skipped with a reason of its own until it gets a row
  (`docs/operations/content.md`). A template that does not say whether it is
  custom is skipped under every version. Customs never reach the collection log,
  the diaries, the strength standards or the Barbell's boost. In the lift records
  a custom normally has a line of its own, but one that shares its name with
  exactly one Hevy lift, equipment aside, counts in that lift's record.
- **Almost nothing is marked required by Hevy's schema.** Wire fields remain
  optional for forward-compatible decoding, but the scoring boundary rejects a
  missing/mismatched ID, absent exercises, or invalid timestamps before any
  append-only XP is committed.
- `exercise_templates` allows **pageSize 100**; every other list endpoint caps at
  10.
- **Webhook payload is `{"workoutId": "..."}`** at top level. Confirmed from the
  Hevy developer settings page, and fixtured in `ConfirmedPayloadTests`.
- **Hevy sends an authorization header you configure** alongside the webhook URL,
  verbatim on every delivery. It must be verified — the receiver is a public
  endpoint whose payload is a bare workout ID, and append-only XP means forged
  ingest is permanent.
- **There are no webhook endpoints in the public API.** The official docs list 22
  operations, none webhook-related. Subscribe manually at
  `hevy.com/settings?developer`. Community tools that do it programmatically are
  hitting an undocumented path — don't copy them.
- The widely mirrored community OpenAPI document omits webhooks entirely. Don't
  treat it as complete.
- **`/v1/workouts/events`'s ordering is not established anywhere** — nothing in
  the docs or the live account says the feed is oldest-first — so
  `WorkoutReconciliationService` deliberately advances its cursor without
  assuming any order: see `runOnePass`'s cursor rule.

---

## Running it

```sh
swift build --package-path game
swift test --package-path game
xcodebuild -project app/Ironroad.xcodeproj -scheme Ironroad \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project app/Ironroad.xcodeproj -scheme IronroadWatch \
  -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

Current baseline: 1775 Swift tests in 198 suites (Linux, `./tools/scripts/test.sh`,
2026-09-05), 35 iPhone unit tests plus seven iPhone UI smoke tests, 12 Watch
unit tests, and both generic simulator builds — the Apple-side figures are
carried over from the last Xcode run recorded above, not re-run here.
`CODE_SIGNING_ALLOWED=NO` is a compile gate only. Install a normally signed
Simulator/device build whenever testing Keychain or WatchConnectivity, and a
normally signed physical build when testing APNs entitlements/delivery.

Swift 6.1 or later, with Xcode installed. `./tools/scripts/test.sh` is a fallback for
machines with only the Command Line Tools, where swift-testing ships incomplete
(`_Testing_Foundation.framework` has a binary but no `.swiftmodule`) and every
test file fails with `no such module '_Testing_Foundation'`. It detects that
case, works around it, and passes straight through when Xcode is present — so it
is safe anywhere, and worth using on CI.

Toolchains as of 28 September 2026: the M5 Mac mini updated itself to Xcode
27.0 (27A266a, Swift 6.4) at 17:45 that day, matching the laptop, with the iOS
and watchOS 27.0 simulators alongside the older 26.5 ones. The Fly image stays
on the game/deploy/Dockerfile's digest-pinned Swift 6.2.4 and is not affected by a Mac
update. Swift 6.4 enforces GRDB's rule that a database `Row` may not cross an
`await`, which 6.3 let through: a test that reads rows asynchronously must
return `SQLiteTestRowSnapshot` values (or plain values it has already pulled
out of the row), never `Row` itself. One test written on 6.3 on 27 September
broke the whole persistence test build on 6.4 until it was converted.

The app targets need the iOS platform SDK, which Xcode does not install by
default: `xcodebuild -downloadPlatform iOS`.

The character, world and art Python suites are not part of `swift test` and
ran only by hand until now; `tools/scripts/test-python.sh` gates them locally
(`qa-python-toolchain`, hosted CI stays off by decision):

```sh
./tools/scripts/test-python.sh        # character, bake, world, art -- ~7 min with IRONROAD_FAST=1
./tools/scripts/test.sh --python      # the Swift suite, then the line above
```

It creates `.venv` (gitignored) on first run from a Python 3.11 interpreter
(`python3.11` on `PATH`, else uv's managed 3.11 -- never whatever `python3`
resolves to, because the contracts pin 3.11 and every golden manifest's
fingerprint covers it; a `.venv` made on another Python is rebuilt), and
installs the pinned
`tools/character/requirements.txt` and `tools/world/requirements.txt` into
it -- only touching the network when the venv is new or a requirements
file's content changed since the last install (a checksum stamp at
`.venv/.requirements-stamp` tracks that), so a repeat run with nothing
changed stays offline; each suite runs from inside its own directory
because `tools/character/tests` and `tools/world/tests` both define a
`tests` package. Plain `./tools/scripts/test.sh` is unchanged -- `--python` is
opt in. `--full` on `tools/scripts/test-python.sh`, or on `tools/scripts/test.sh`
combined with `--python` (`--full` alone has nothing to run it against, so
`tools/scripts/test.sh` drops it with a note), additionally runs the character
conformance suite (`test_conformance.py`, `test_validate_smoke.py`), about
30 minutes.

On this Mac (2026-09-06, Blender installed), the default invocation reports:
character 544 passed / 4 failed / 13 skipped, bake 153 passed, world 273
passed, art 20 passed (Blender's headless test runs rather than skipping
when Blender is present; `docs/art/handover.md`'s own count, not the stale
one in the superseded `avatar-handover.md`) -- final line `python gate: 990
passed, 4 failed`, exit 1; that line and every per-suite count share stdout,
so a failure is never split across streams from what actually failed. The
four character failures
are the already-filed `ch-body-resculpt-wip` (open) -- an abandoned WIP
body re-sculpt merged without review on 2026-09-05 -- not a Card P
regression; the gate exits non-zero until that node is resolved, which is
exactly the "a merged branch can rot unnoticed" case this gate exists to
catch. Proven by breaking `test_W_REG_01_node_kinds` in
`tools/world/tests/test_foundations.py` locally: the gate failed on the
world suite too, and the edit was reverted (`git diff` clean) once seen.

Running the receiver:

```sh
HEVY_API_KEY=… \
HEVY_WEBHOOK_SECRET='Bearer …' \
BODY_MASS_KG=… \
READ_API_KEY=… \
APP_WRITE_API_KEY=… \
NOTIFICATION_WRITE_API_KEY=… \
swift run ironroad-server
```

All six are required and the server refuses to boot without them. The webhook,
read, app-write and notification-write credentials must all be distinct; the
three app credentials are strong values of at least 32 characters.
`ALLOW_WEAK_WEBHOOK_SECRET=1` overrides only the webhook check locally.
`ENERGY_XP_GRACE_PERIOD_SECONDS` defaults to 86,400 and accepts
60...604,800. `PUSH_ENABLED` defaults to false. See README for the full
variable table.

### The Linux gate with no toolchain on the host

The Linux gate is `./tools/scripts/test.sh` on the game/deploy/Dockerfile's pinned Swift 6.2.4,
and it can be run from a machine that has none of the tooling installed. This
was proven on 2026-09-05 in a Claude Code cloud session (Ubuntu 24.04 x86_64,
four cores, 15 GB RAM) that had no Swift, no `xcodebuild`, and a Docker client
with no daemon running. The previous day's Linux session had a toolchain at
`/opt/swiftroot/usr/bin`; this one did not, so do not assume one is there.

The obvious routes are closed. The environment's egress proxy refuses (HTTP 403
on CONNECT) download.swift.org, Docker Hub's blob CDN
(production.cloudfront.docker.com), nixos.org, dl.fedoraproject.org and
quay.io, so neither the official tarball nor `docker pull swift:6.2.4-jammy`
works. The proxy only tunnels HTTPS, so plain-HTTP apt sources fail with 405.
What the policy does allow is Google's mirror of Docker Hub, and the daemon can
be started by hand:

```sh
setsid nohup dockerd >/tmp/dockerd.log 2>&1 </dev/null & disown
until docker info >/dev/null 2>&1; do sleep 1; done
docker pull mirror.gcr.io/library/swift:6.2.4-jammy
```

That is the image the game/deploy/Dockerfile pins, so the gate is the same one CI's Linux
job runs. Start a persistent container with the repository mounted, host
networking (so it can reach the proxy at 127.0.0.1:39281), the proxy variables
passed through, and the proxy's CA bundle mounted where `update-ca-certificates`
will pick it up:

```sh
docker run -d --name ironroad-swift --network host -v "$PWD":/build -w /build \
  -v /root/.ccr/ca-bundle.crt:/usr/local/share/ca-certificates/ccr.crt:ro \
  -e HTTPS_PROXY -e https_proxy -e HTTP_PROXY -e http_proxy -e NO_PROXY -e no_proxy \
  -e SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt \
  -e GIT_SSL_CAINFO=/etc/ssl/certs/ca-certificates.crt \
  mirror.gcr.io/library/swift:6.2.4-jammy sleep infinity
docker exec ironroad-swift update-ca-certificates
docker exec ironroad-swift sed -i 's#http://#https://#g' /etc/apt/sources.list
docker exec ironroad-swift apt-get update
docker exec ironroad-swift apt-get install -y --no-install-recommends libsqlite3-dev
docker exec ironroad-swift ./tools/scripts/test.sh -j 3
```

The apt step switches the image's sources to HTTPS for the same 405 reason and
installs the SQLite headers GRDB needs, which the base image lacks; the
game/deploy/Dockerfile's build stage installs the same package. The first run resolved the
packages through the proxy, compiled everything and finished with the count
this handover records — "Test run with 1269 tests in 159 suites passed" on
master 3d1b3d1 — in roughly six minutes end to end on that machine, including
the image pull. `.build/` lands in the repository directory and is gitignored,
so later runs are incremental.

Four caveats. The container runs as root, so anything it creates in the
checkout is root-owned. The daemon dies with the session and must be started
again next time. `curl` is absent from the image. And nothing Apple-side is
provable here: the Xcode gates in `.github/workflows/ci.yml` remain owed to a
Mac exactly as before.

---

## Production and remaining setup

- **The supplied Hevy API key is intentionally stored in local `.env`.** The
  user explicitly chose to keep using it. `.env` is ignored, mode `600`, and
  the key is not present in tracked source. It is also installed as an encrypted
  Fly secret; do not copy it into source or app settings.
- **Real Hevy verification was run on 2026-09-01.** Its exercise-type,
  custom-template and `superset_id` findings are recorded in the API notes
  above and pinned in tests. Re-run `./tools/scripts/verify-hevy.sh` after a material
  Hevy schema change; it reads `HEVY_API_KEY` from the environment and never
  prints it.
- **The pre-Energy production build was live under this description as of
  2026-09-02.** The pre-cutover app was configured in London with one
  always-on 256 MB machine, the encrypted 1 GB pre-cutover volume, and
  `BODY_MASS_KG=109`. **Superseded 2026-09-03**: the runbook's cutover
  replaced that volume with `ironroad_data` and started the database empty;
  see the current release banner above. September 9 preflight confirmed the
  required deployed secret names, including distinct `APP_WRITE_API_KEY` and
  `NOTIFICATION_WRITE_API_KEY`; do not rotate them merely to install the client.
- **Verify the existing Hevy subscription.** Ollie reports the correct URL,
  `https://ironroad.fly.dev/webhooks/hevy`, and a successful subscription. The
  complete deployed `HEVY_WEBHOOK_SECRET` is the literal Authorization header,
  including its existing `Bearer ` prefix; do not add or strip it. The local
  development `.env` token does not match Ironroad and must not be copied into
  Hevy. Subscription success is not delivery proof. Use the implemented bounded
  bootstrap/discovery and authenticated readback before considering any recovery
  mutation; the public API has no subscription-creation endpoint.
- **Physical apps installed; finish configuration proof.** Set the server URL to
  `https://ironroad.fly.dev` and enter the read, app-write and notification-write
  credentials in normal iPhone Settings in the signed build. WatchConnectivity
  automatically transfers only the server URL, read key and notification-write
  key; Watch has no manual credential-entry flow.
- **WatchConnectivity still needs a paired physical-device check.** Immediate
  and durable transfer paths compile, but simulator builds cannot prove
  delivery between physical devices.
- **The notification backend is live with delivery enabled.** Fly v8 has
  `PUSH_ENABLED=true`. The APNs key is deployed and both corrected physical apps
  have enabled sandbox registrations. Actual provider/topic authorization and
  a real closed-app device delivery remain unproved. Use
  `docs/operations/push-notifications.md`. Active-workout Live
  Activities for lifting — intentionally unimplemented; the Watch shows live
  cardio XP during a Watch-recorded workout (decision 25).
