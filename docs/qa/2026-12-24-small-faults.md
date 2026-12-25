# Small faults noted during December's two releases, 24 December 2026

Cards: `sh-small-faults-releases` and, for the size of the app, `pl-smaller-app`. While the two releases of 23 December 2026 were built,
tested and read through, 24 small things were written down. Each was then looked up in the
code by one reader and checked by another. This page says what became of all 24. None of
them is new in builds 3607 or 3608.

## What a player notices

**On both**
- A result whose loot box or clue casket has been opened shows it open, says "Its loot box
  is open." and offers "View inventory". On the iPhone it went back to a sealed chest, "A loot
  box is waiting." and "Continue" as soon as the page was opened again. The Watch said "Sealed.
  Open it on your iPhone." for good. It now lists what was in the box.
- While the box is shut, the Watch's button says "View the log", which is what it opens. It
  said "Open loot", and only the iPhone can do that.

**On the iPhone**
- The app takes up 42 MB less than build 3608, which has 207. Two folders that only developer builds use were in every
  released app: the picture sheets of an old figure and the files of the planner's demo.
- Reset, Skip, Cancel, Retry, "Try again", Done, Finish, "More items" and "Load older
  history" take a touch anywhere in their row. Only the word itself did.
- A chest whose opening failed, and which turns out to have been opened after all, is drawn
  open under the word "Opened". It was drawn shut.
- Reset, on a planned exercise, goes back to the routine's own sets. It went back to the
  sets as the page had found them, with the changes of an earlier visit still in them, and
  showed the routine's only once the page had been opened again.
- A planned routine that has changed in Hevy since has an "Update" button beside the line
  that says so. There was no way to take the change in but to remove the session and add it
  again. The session's page says "WORKING IT OUT..." until its forecast has been read again. If
  the routine has been deleted in Hevy meanwhile, Update says so.
- A planned swim, run or ride that comes from a Hevy routine is ticked off when only Apple
  Health recorded it. It stayed "still to do" until the day ended. A planned repeat of an
  earlier swim was ticked off already.
- An item that is newer than the app shows its name in words, "Moon Draught". It showed
  "moon_draught" on the iPhone.
- The Inventory draws an item that has not been read yet faintly in its square. The square
  looked empty, although the line under the grid counted it. It happened to a clue scroll and
  the Barbell, for a moment after the app started, or until the server could be reached.
- The Barbell's own page words its bonus as the Equipment page does: "CHEST +5% ON BARBELL
  LIFTS". The old line was typed into the page, figure and all. The Watch's page says the same
  now, "Chest +5% on barbell lifts"; it had a third wording.

**On the Watch**
- The page of a creatine shake or a Bonus XP Potion says "Drink it in Ironroad on iPhone." It
  said what drinking it does and had no button for it. The other shakes and potions do nothing
  when drunk, and say nothing.
- A clue's reward that is newer than the app has a capital letter in its name.

**For whoever looks after the server**
- Its log says when a device asks about its push registration, with what the server holds
  for it, and when a device registers. Never the token. It logged neither, so nobody could
  tell whether the check of an update had worked.

## How it was

| What | Cause |
|---|---|
| Room round a button that took no touch | A height or padding put on the button, outside its label, keeps the room, but SwiftUI gives a touch to what the label draws. A scan of the sources already looked for lines drawn that way. It now looks for both as well, and found 22 places |
| The result's box sealed again | The result says "sealed" for good. Only the page that had opened the box remembered it, and the Watch never read the server's list of boxes |
| The size of the app | Both folders were added whole, for the demos and the tests of developer builds, and nothing left them out of a release. The app even read a 3.3 MB description of the old figure's pictures at every start |
| Reset | The visit knew the sets it had found and not the routine's. The server now sends the routine's own sets for an exercise that the plan has changed |
| Update | The button existed on a page that no plan ever led to |
| The swim from a Hevy routine | The rule asked whether the plan repeats a past session of that activity, and a routine is no past session |
| The item's id | Seventeen places each had a way of their own to name an unknown item. There is one now |
| The empty square | A place in the bag is kept until a good reading says that the item has gone, but was only drawn from a reading |
| The Watch's shake | Never written |

What Update does with set changes: they stay with an exercise that still has as many sets of
the same types, warm-ups included, wherever it now stands in the routine, and are dropped for
any other. A plan names a set by its place, so an exercise put in front of another used to
hand it the other's weights. The server moves the changes it has itself, whatever the phone
sends with Update, so Update pressed again after its answer was lost does no harm. The phone
offers no set of the session to change until it has read the session again.

## The tests

Each was seen failing before its fix, for the reason it was written, unless the last column says
otherwise.

| Test | What it holds | Seen failing |
|---|---|---|
| `DeadButtonAreaScanTests` | No button keeps room for a finger outside its label | Yes: 21 places |
| `testResetTakesATouchBesideItsWord` | A touch 100 points beside the word presses Reset | Yes: the ninth repetition stayed |
| `SealedRewardRevealTests`, `aBoxOpenedSomewhereElseIsOpenOnItsResultToo` | Open once the Log's listing says so, and not while this page is opening it | Yes |
| `WorkoutOutcomeSealedRewardTests`, `wordsOnceOpened` | The words for a box and a casket, with XP and without, in today's wording and the first one | Yes |
| `earlierWordsOnceOpened`, `otherWordsOnceOpened` | Only the box's own sentence changes, also in a result of an earlier server and with Kinetics after it; a result that leads with a level keeps its words | The first: yes. The second holds what must stay |
| `testAResultKnowsThatItsBoxWasOpenedElsewhere` | The page itself, opened again from the bell | Yes: "A loot box is waiting." and "Continue" |
| `testAChestFoundOpenAfterAFailedTapIsDrawnOpen` | The drawing of a chest that turns out to be open after its opening failed | Yes, with the old fault put back: 7.4% of the picture differed, where 2% is allowed |
| `boxOpenedOnTheIPhone`, `levelUpWithAnOpenBox`, `openBoxShowsItsItems` | The Watch: its words, its button, what was in an open box, and nothing named while it is shut | Yes, with the old fault put back |
| `testAResultShowsWhatWasInItsOpenedBoxAndLeadsToTheInventory` | The Watch's page itself, from the list to the Inventory | Yes, with the old fault put back: the page never listed what was in the box |
| `test_a_release_leaves_out_what_only_developer_builds_use` | The project's setting, and that the upload refuses an app with either folder | Yes: both halves, one after the other |
| `XPForecastServiceTests`, `routineSetsForReset` | The server sends the routine's sets where the plan has changed them, and nothing otherwise | Yes |
| `routineUpdatedMeanwhile`, `exerciseIsGone` | A visit to an exercise goes on with its new place after an Update, and ends if the exercise has gone | Yes, with both faults put back |
| `XPForecastSetEditTests`, `resetGoesBackToTheRoutine`, `lateFiguresThenReset`, `opensRightAfterASave` | What Reset goes back to: after an earlier visit, with figures that come in late, and on a page opened before a save has been worked out | The first two: yes. The third: yes, with the fault put back |
| `testAPageOpenedRightAfterAResetShowsTheRoutinesSets` | The page itself | Yes: 85 kg where the routine has 60 |
| `XPForecastServiceTests`, `updateKeepsChangesWithTheirSets` | Which changes stay when the routine has a warm-up more, another order, an exercise less or twice | Yes |
| `testItsCardOffersToTakeTheChangesIn`, `testUpdateTakesARoutinesChangesIn` | The button: there when the routine has changed, gone once pressed | The first: yes. The second: yes, with the old fault put back |
| `updateUnderWay`, `updateBehindAnotherWeek`, `updateWithNoAnswer`, `updateTurnedDown`, `testItsPageOffersNoSetsWhileTheChangesAreTakenIn` | No set of the session can be changed until it has been read again, on whatever week the player is; the server's refusal says that the routine has gone | Yes, with the old fault put back |
| `exercisesReadOnce` | A forecast asks Hevy for its exercises once | Yes, with the second reading put back |
| `refreshReadsThePlans` | After Refresh in the list of routines, a plan that is behind says so | Yes: the plans were not read again |
| `XPForecastServiceTests`, `healthSettlesARoutineOfItsActivity` | A swim settles a routine of a swim; not one with a lift in it, another activity, or general cardio | Yes |
| `ItemCatalogTests`, `names` | The name of an unknown item | Yes |
| `CatalogueFactScanTests` | No page names an item or words a boost by itself | Yes |
| `ClueScrollBagTests`, `whatMayStillBeHeld`; `InventoryArrangementTests`, `unreadItemsHaveAPicture` | What may still be held, and its picture. An opened casket leaves its square at once | Yes |
| `WatchWornPiecesTests`, `bagItemFacts` | The Watch's line, only where there is something to drink | Yes, with the old fault put back |
| `DevicePushRouteTests`, `registrationsAreLogged` | Both lines, and that no token is in either | Yes |
| `DiaryCopyTests`, `everyLineIsRegistered` | Every one of the 88 lines of the diaries is in the register that the wording rules read | Yes: four were not |
| `RoutineTitleCaseScanTests` | The Barbell's line in capitals has a limit of two lines, like every such title | Yes |

Three tests were mended rather than written:

- `testABagCasketOpensSealedInsideTheInventoryAndAsksOnlyWhenTapped` asked whether the bag's
  square "can be touched". The answer has been no for everything in the bag since a layer was
  laid over it, chest or not. It now touches an item under the open chest, and touches it again
  once the chest has gone. It fails, as it should, when the bag under the chest takes touches.
- `testWeighingALiftRaisesItsXP` never looked at the XP. It does now.
  It fails, as it should, when a weight brings no XP.
- The lamp's two picture tests held the lamp for 1.5 seconds. A hold takes one second of
  watching, and a slow Mac needs more. They hold for three.

The iPhone's test of items without a picture had a copy of the package's list, and the
guide for new items said to change both. It now reads the list itself.
It fails, as it should, when an item without a picture is not on that list.

## Left as they are

| What | Why |
|---|---|
| The result page's figure is called "Workout XP", and leaves out a run, ride or row in the workout | The heading is named in the [product page](../product/2026-09-19-power-and-workout-rewards.md). Whether the figure should count the row is a question for Ollie |
| Names broken over two lines at 320 points: the notifications list, the SKILLS GROWN cards, a row of the Wiki, the SKILL page of a workout | Only the smallest iPhones or Display Zoom |
| A workout's result that arrives in the middle of a hold on the Watch opens over the lamp | Known, with a fix, and rare: it needs a workout to be scored within that second |
| The server's `/shop` answers, although no shop is open | On purpose, until questions 34 to 36 are answered |
| A chest opened through a server older than the app | Nothing to do now: there is one server |
| A page scrolls a little to bring "Continue" into view; the keyboard is measured while no field is open | Both looked up, and neither is a fault |
| One command that runs the thirteen tests which need a practice server | A piece of work of its own |
| A planned session's page can go on saying "WORKING IT OUT..." when the session leaves the forecast (done, removed, or its day over) in the moment after Update was pressed on it | Found by the review of the release, on 25 December. Going back clears it and nothing is lost. To be fixed in the next build: `XPForecastPhoneStore.isUpdating` waits for a session that no forecast holds any more |

## What ran

| What | Commit | Result |
|---|---|---|
| The whole package, with every scan of the sources | `ef0f8572e` | 5,563 tests, all passed |
| The iPhone app's own tests | `ef0f8572e`, `f53227404` | 1,124 tests, all passed |
| Taps on the iPhone: Reset, Update, the XP a weight brings, and the casket in the bag | `f538ed22a` | 4 tests, all passed |
| The Watch app's own tests | `f538ed22a` | 259 tests, all passed |
| Every test that taps through the Watch app | `3d0938968` | 15 of 20 passed. The other five refuse a Watch of this size |
| A release build of the iPhone app | `f538ed22a` | Built, without the two folders |

The new test of the chest failed twice before it was right, and the app was right both times. The
light in an open chest moves, so two pictures of it differ a little. And the page fades from the shut
chest to the open one: on a fast Mac the picture was taken halfway.

The app's code is the same in all of these commits.

**Still to run, after the release.** Ollie asked on 25 December 2026 for the merge and the release first, and the
runbook keeps the long screen-test run out of a release's way:

- every test that taps through the iPhone app, 168 of them. Those for the changes in this
  branch have passed; the rest are there to show that nothing else broke
- with a practice server: a lost fight, which has never passed, and a workout removed and the
  notifications, which passed on December's app and have not on this branch
- five of the Watch's tap-through tests. They accept only a 40 or 45 mm Watch, and the one here is
  larger

## What was not checked

- Nothing here was tried on a real iPhone or Watch.
- Update was pressed in the app's planner demo, and the server's part was tested in the
  package. The two have not met.
- The faint picture of an item that has not been read yet was not looked at on the screen.
- The size is that of the app sent to Apple: 206.7 MB as build 3608 and 164.9 MB as build 3609, which
  has neither folder and lacks nothing else. The build was not started here before it
  went out: the code copes without both folders, and a test holds that for the
  pictures. What a phone downloads was not compared.
