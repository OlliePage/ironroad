# The Watch's bag, the lamp pages and a workout's notification, 24 December 2026

| Out since | Roadmap cards |
|---|---|
| TestFlight build 3608, 23 December 2026 | `sh-watch-inventory-grid`, `it-achievements`, `sh-body-weight-retry`, `sh-lamp-small-faults`, `sh-energy-card-narrow`, `pl-privacy-extension-files` |
| Server v40 and TestFlight build 3609, 25 December 2026. The first two came with the server | `nt-headline-whole-xp`, `nt-cardio-in-headline`, `sh-connection-save-press` |

## What a player notices

**On the Watch**
- Everything in the Inventory opens. Potions, food, fragments and equipment from
  chests did nothing when tapped; now each opens a page with its picture (a plain box
  where none has been drawn yet, as for food), how many you hold, its Examine text and,
  for equipment, what wearing it does. The coin pouch opens the page with your Kinetics.
- A lamp you have used up, or a piece you have put on, leaves its space there as soon as
  the Watch has read the bag. A lamp rubbed on the Watch, or a found piece put on there,
  stayed, looking just like one you still hold, until you next opened the Inventory on
  the iPhone.
- Equipment shows all you wear. It knew only the Barbell, so a full set of armour
  read "Nothing equipped" in every other slot. Rings and amulets, which the eight
  spaces round the character have no place for, are listed under "Also worn".
- The Inventory says that it is reading until everything has come in once, and says when
  it could not read the bag or your equipment. It said nothing either way. An item's page
  says the item is gone only when the server has answered without it since the page was
  opened, and the Equipment page says when the bag could not be read.
- These pages only show. An equipment page says that the iPhone is the place to change
  what you wear.
- A lamp's page stays on the skill you turned to. New XP could put another skill on
  the card while you looked away, and the next hold rubbed the lamp on that one.
- After Check result, the cards show the level the lamp took you to.
- A lamp opened while another is still being rubbed shows the rub under way: that
  lamp, its skill and its XP. It used to show its own, as if those were being rubbed.
- "Use another lamp" comes after every reward while you hold more. It stayed away when
  the page had been opened again during the rub, or when reading the bag failed just
  then. On another lamp's page the button now says which lamp it leads to.
- "Try again", on a page opened while the lamp was being rubbed, goes back to the skill
  that was chosen for it. On another lamp's page it says which lamp it leads to.

**On the iPhone**
- The Achievements list shows a total over every diary, a Reward tag on each diary
  with a finished tier to claim, and the last three tasks finished. Each of those
  opens its diary.
- When the server refuses a body weight, the Body weight page offers "Retry" and
  "Discard pending attempt". Each now does only what it says. A touch on either
  pressed both, so Retry threw the reading away instead of sending it again.
- A skill near 99 may not be able to take all the lamps you chose. The lamp's page now
  says how many it can take, and its button rests. It used to fill up and stay full.
  With the number picked first, the skill's own tile was dead; it now opens.
- "Use another lamp" comes back with the chosen skill's row on show, not the first row.
- The handle at the top of the lamp's drawer works: a tap or a pull down goes back to
  the skills. On an iPhone as short as the SE it is the only way back to them: Done
  closes the lamp's page.
- A skill that a lamp takes to 99 no longer shows "Level 100" at the end of its bar.
- With Display Zoom on, an iPhone can be as narrow as 320 points. Home's Energy card now
  keeps 100 on one line there. It showed 10 with a 0 below, and WORKOUTS as WORKOUT and S.
- The pop-up behind your Power level keeps each skill's name on one line. On every iPhone
  it broke Conditioning into Conditionin and g beside a figure of five digits.

**Since the release of 25 December 2026**
- A workout's notification, and the sentence at the top of its result, count the run, ride or
  row that came with it: "56,719 XP earned from Evening session (11,525 from Rowing). Current
  stats updated. Forged 14 Kinetics (2 from Rowing)." They left it out, though the Log's line
  for the workout adds it.
- A workout of nothing but a row says what the row earned. The notification said "No XP was
  awarded", the iPhone's page "No skill XP was awarded" and the Watch "+0 workout XP".
- If Apple Health sent the row first, it was paid and announced then and has a line of its own
  in the Log. The workout's sentence leaves it out. A workout of nothing else says "Apple
  Health had already sent the rowing in Evening session, so nothing is counted twice", with
  no second alert.
- The sentence no longer ends "Forged 0 Kinetics."
- The figure is rounded as the pages round it. It could be one less: 16,434 above 16,435.
- When Settings, Connection refuses to save, the reason stands right above the Save button.
  It went in under the address, out of sight while a key was being typed, so the page only
  seemed to jump and the press looked lost.

Results already stored keep the sentence they have.

**For the App Store only**
- The skills widget and the level-up notification's own page each say why they use saved
  settings. Apple asks that of every bundle whose code can use them. They use none
  themselves, but a Release build links the whole shared package into them, and two of its
  types do. TestFlight took builds without the two files; a review for the App Store may
  not.

## How it was

| Place | Before | Cause |
|---|---|---|
| A stack in the Watch's Inventory | A tap did nothing, unless it was a lamp | The tap looked for an equipment record, which only the Barbell has |
| The coin pouch there | A tap did nothing | The same |
| A lamp used up, or a found piece put on, from the Watch | Kept its space there | The Watch waited for the iPhone's Inventory page to take it away. The bag it reads itself says so sooner |
| The Watch's Equipment page | Seven of eight slots always empty | It read the Barbell's record only. The bag, which the Watch reads already, says what is worn from it |
| The Watch's Inventory while it reads, or offline | Spaces with nothing said | The page did not ask how its reads went |
| The Achievements list | It did not say which diary had a reward to claim | Never built |
| Body weight, after a refused reading | A touch on one of the two buttons pressed both | They share one row of a list. SwiftUI gives such a row's touch to every button in it that has the default style |
| The Watch's lamp page after new XP | The card named another skill | It kept the crown's place, not the skill. Skills the lamp would take up a level come first, so new XP moves the others along |
| The same page after Check result | The card offered a level already reached | Only a first rub read the levels again |
| A lamp opened during a rub | The wrong lamp and skill | The page showed its own instead of the rub's |
| The Watch's reward on a page opened during the rub, or after a failed read | No "Use another lamp", for good | The page that had sent the lamp noted once whether the count was fresh. No other page heard of it, and nothing looked again |
| "Try again" on a Watch page opened during the rub | Led to another skill or another lamp | A rub that came to nothing was forgotten at once, so the page fell back on its own |
| The iPhone's result at 99 | "Level 100" at the end of the bar | The caption was always the next level |
| The iPhone's lamp drawer near 99 | A full button that did nothing | Nothing said that the lamps do not fit |
| A skill near 99 with the number picked first | A tile that did nothing | The tile rested unless every chosen lamp fits |
| The iPhone's lamp page after "Use another lamp" | Another skill's row above the drawer | The page scrolls when the choice changes, and here it had not changed |
| The drawer's handle | Drawn, but dead | Never connected |
| The Energy card on a 320-point phone | Its figure and a word broken | Two columns of text shared the width evenly, and half was less than the figure needs |
| A workout's notification | One XP less than its page, when the part after the point was over a half | The server writes the sentence once and rounded down. October's audit gave every page one way to round, to the nearest, and left out what the server writes |
| The same, for a workout with a run, ride or row in it | Only the sets' XP, or "No XP was awarded" | Each activity is paid under an id of its own. The Log adds it to the workout's row; the sentence was written from the workout's own award alone |
| The result of a workout of one row | "No skill XP was awarded", "+0 workout XP", and no notice in the app | The same: the stored result holds the workout's own award, and must, because the history checks it against the sets |
| Save on the Connection page | A press that was refused looked lost | The reason was a row under the address since 6 September, above what is on screen when a key is typed |
| The pop-up behind the Power level | A long name broken | It is 264 points wide everywhere, and a name got what the figures left: 78.5 points for one of 80 |

## The tests

| Test | What it holds | Seen failing |
|---|---|---|
| `WatchInventoryCapacityTests`, `everythingHeldOpens` | Each kind of thing held opens its own page. An empty space and equipment not read yet open nothing; a clue scroll has a link of its own | Yes, with the old fault put back |
| `WatchInventoryCapacityTests`, `saysHowItsReadsWent` | What the Inventory says until each of its three reads is in, and when one has failed | Yes, with the old fault put back |
| `WatchInventoryCapacityTests`, `goneStacksLeaveTheirSpaces` | A used-up or worn stack leaves its space, the others stay put, and a saved copy takes nothing away | Yes, with the old fault put back |
| `WatchInventorySyncTests`, `aNewLayoutIsNotJudgedByAnOlderBagRead` | What the iPhone has just given a space stays until the bag has been read after that | Yes, with the old fault put back |
| `WatchBagReadTests`, `onlyAnAnswerSinceCanSayGone` | Only an answer asked for since a page opened can tell it that something is gone: not an older one, a saved copy, a read cut short or a failed one | Yes, with the old fault put back |
| `WatchWornPiecesTests` | Worn pieces from both reads, those without a space beside the character, "not received" until both reads are in, the mace only with the Barbell, the bag's own failure | Yes, with the old fault put back |
| `DiariesPresentationTests` | The tag, the total, the last three in order | Yes, with the old fault put back |
| `testTheListShowsItsTotalAWaitingRewardAndWhatWasFinishedLast` | The total, a tag and a finished task on the screen, and that the task opens its diary | Yes: the diary with a reward to claim had no tag |
| `testRetryKeepsARefusedReadingAndOnlyDiscardRemovesIt` | Retry sends once and keeps the reading; Discard removes it and sends nothing | Yes: Retry did not send the reading again |
| `LampRitualCopyTests`, `placeFollowsTheSkill` | Where a skill is after new XP brings another to the front | Yes, with the old fault put back |
| `WatchLampRitualStoreTests`, `rubOnShow` and `rubOnShowAfterAFailure` | Which lamp and skill a rub is for, while it is under way and after it came to nothing | Yes, with the old fault put back |
| `WatchLampRitualStoreTests`, `clockPutBack` | When the clock is put back, the time the last rub settled comes back with it, so a page opened after that does not wait | Yes, with the old fault put back |
| `LampRitualCopyTests`, `nextLevelCaption` and `watchUse` | No level comes after 99; the button names the lamp it leads to | Yes, with the old fault put back |
| `WatchBagReadTests`, `saysWhenItsReadBegan` | A read counts from the moment it was asked for. One cut short, and a saved copy, do not count | Yes, with the old fault put back |
| `WatchLampRitualStoreTests`, `settledAt` | When a rub settled, however it ended | Yes, with the old fault put back |
| `testTheCardKeepsItsSkillWhenNewXPBringsAnotherForward` | The Watch's card after new XP | Yes: the card named another skill |
| `testAfterCheckResultTheNextCardShowsTheLevelReached` | The Watch's next card after Check result | Yes: the lamp just used was still counted |
| `testALampOpenedDuringARubShowsTheRubUnderWay` | Another lamp's page during a rub: the lamp, the skill and the XP | Yes: the page named another skill |
| `testALampOpenedAgainDuringItsRubOffersTheNextOne` | The same lamp's page opened again, and the button after the reward | Yes: two were left, and the page offered neither |
| `testARewardOnAnotherLampsPageNamesTheLampItOffers` | Where the button leads on another lamp's page | Yes: the page did not lead to its own lamp |
| `testTryAgainOnAPageOpenedDuringTheRubKeepsItsSkill` | Where "Try again" leads on the same lamp's page opened again | Yes: the card named another skill |
| `testAFailedRubOnAnotherLampsPageNamesBothLamps` | The lamp in the title and the one on the button | Yes: the title named a lamp that was not rubbed |
| `testTheNextLampIsOfferedOnlyOnceTheBagHasBeenReadAgain` | No "Use another lamp" while the count on show is from before the rub | Yes: the page offered a lamp that it had not counted |
| `testANumberPickedFirstStillSaysHowManyLampsFit` | The skill's tile opens all the same | Yes: nothing on the page said how many fit |
| `testASkillThatCannotTakeTheLampsSaysSoAndItsButtonRests` | The iPhone's drawer near 99, and that a number that fits still works | Yes: no word on how many fit, a button that took the press, and "Level 100" |
| `testTheDrawersHandleGoesBackToTheSkills` | A tap on the handle, and a pull | Yes: a tap left the drawer open. The test stops there, so the pull was not tried |
| `testResultOffersRubAnotherWhichReturnsToTheChooserAtQuantityOne` | Now also that the chosen skill's row is on show | No: on a busy Mac the reveal had ended before the test's tap, so it stopped earlier. The next test shows this fault |
| `testUseAnotherLampComesBackToARowFurtherDown` | The same for the last row, which the page has not made yet when it comes back | Yes: another skill's row was on show |
| `testEnergyCardBreaksNoFigureAndNoWordOnTheNarrowestPhone` | 100/100 and WORKOUTS are each read whole in a picture of the card at its width on a 320-point iPhone | Yes, with the old fault put back |
| `testPowerGuideBreaksNoSkillsName` | "Conditioning" is read whole in the pop-up's picture | Yes, with the old fault put back |
| `WorkoutOutcomePresentationTests`, `sameFigureAsThePages` | The sentences about a workout, one level and a loot box have the figure their pages show, in today's wording and in the first one | Yes: 16,434 where the page has 16,435 |
| `WorkoutOutcomePresentationTests`, `activitiesInside` | What each sentence says about the activities inside, and that it names two kinds and counts more | Yes |
| `WorkoutOutcomePresentationTests`, `activitiesSentBefore` | What a workout of nothing but an announced row says, that it raises no alert, and that a level it brings still does | Yes |
| `WorkoutOutcomePresentationTests`, `kineticsFromActivities` | How much of the Kinetics came from a row, and that a workout which forged none does not speak of it | Yes |
| `ActivityIngestIntegrationTests`, `noticeCountsTheActivityInside` | The sentence has the XP of the workout's line in the Log, and the Kinetics of the whole workout; with a reading that takes a quarter off and with muscle memory, and without; with and without a level | Yes: "No XP was awarded for Workout" beside a line of 11,525 |
| `ActivityIngestIntegrationTests`, `noticeLeavesOutAnAnnouncedRow` | On the live policy, a row that Apple Health sent first is not counted again: beside sets that earned XP, beside sets that earned none, alone, and while the Log asks whether it is the same row. Only alone does it raise no alert | Yes: 56,719 in the sentence beside 45,194 in the Log |
| `testAWorkoutOfOneRowIsNotSaidToHaveEarnedNothing` | The iPhone's page shows the sentence and no empty list | Yes: the page read "No skill XP was awarded" |
| `WatchOutcomeFactsTests`, `rowOnlyWorkout` | The Watch's page, and that its tap says something was earned | Yes: "+0 workout XP" |
| `CelebrationPresentationTests`, `workoutXPCountsAnActivityInside` | The small notice in the app | Yes: no notice at all |
| `testARefusedSaveSaysWhyBesideTheButton` | The reason is on screen after one press, without scrolling, and Save is still in reach | Yes: with the keyboard up, the reason was not on the page |
| `PrivacyManifestScanTests`, `eachBundleSaysWhy` | Every app and extension has a reason for each of Apple's listed interfaces that its own code or the linked package uses | Yes: it named both extensions |

The four tests of a hold or a tap during a freeze now check that the app froze while the
finger was down. Before, they would have passed with the freeze broken. With December's faults
put back in both apps, the tap spent the lamp, so that test catches its fault. The hold through
a freeze still rubbed the lamp, on the iPhone and on the Watch, so that test has not been seen
failing. The fault it is there for, that the system stops reporting a press after the gesture's
own second, came from a review and does not show on iOS 27.2 or watchOS 27.0. The longer time
does no harm, so it stays.

Tests that pass no longer leave pictures of a failure, most of them called "Failed
interaction": six tear-downs asked a question whose answer is no until the run has ended.

Since the accessibility removal of 4 October the system can say that a thing in plain view
takes no touch ([how it was found](2026-10-14-item-menu-cancel-test.md)). So three checks in
`IronroadUISmokeTests.swift` that something cannot be touched now ask whether it is there at
all, or where it is, and `testItemMenuRemainsAvailableInInventoryOnlyGrid` presses Examine,
Cancel and Drop in the menu and looks at what each one does. With Examine made to do nothing
it fails, as it should.

Thirteen tap-through tests need a practice server, a helper on the Mac or a switch, so nothing
runs them between releases. Five of them were run after December's release: a workout sent, a
workout removed, the notifications, a lost fight and a new best. Each stopped on something the app
had changed between 13 September and 15 October, and none of those stops was a fault in it. They
have been brought up to date with the app, and a failure in one no longer hangs the run. The other
eight have not been tried. [The lessons page](../lessons-learned.md#the-phone-acceptance-runner-rots-whenever-settings-moves)
lists what they had missed.

The lost fight stopped again after that, and for a while looked like a fault of its own. The
test had left part of the old address in its field, so Save refused the new one, and the page put
the reason where nobody could see it. The test now reads each field back.

Two tests raced a clock on a busy Mac. `testSmallToastTapOpensFullCanonicalReceipt` had two
seconds to press a message that leaves by itself; the test now asks for a minute. The Watch's
tests that open a page during a rub now say themselves when the iPhone answers.

## What ran

| What | Commit | Result |
|---|---|---|
| The whole package, with every scan of the sources | `ef0f8572e` | 5,563 tests, all passed |
| The iPhone app's own tests | `ef0f8572e`, `f53227404` | 1,124 tests, all passed |
| Taps on the iPhone: the lamp page five times, the Achievements list, a refused body weight, a routine without weights, and a field in Settings | `ef0f8572e` | 9 tests, all passed. Six of them had never run on a finished app before, though the pages they guard are in build 3608 |
| The Watch app's own tests | `f538ed22a` | 259 tests, all passed |
| Every test that taps through the Watch app | `3d0938968` | 15 of 20 passed. The other five refuse a Watch of this size |
| With a practice server | `23a890c0f` | A workout sent to the phone, the upload of Energy readings and a new best passed |

The app's code is the same in all of these commits but the last.

**Still to run, after the release.** Ollie asked on 25 December 2026 for the merge and the release first, and the
runbook keeps the long screen-test run out of a release's way:

- every test that taps through the iPhone app, 168 of them. Those for the changes in this
  branch have passed; the rest are there to show that nothing else broke
- with a practice server: a lost fight, which has never passed, and a workout removed and the
  notifications, which passed on December's app and have not on this branch
- five of the Watch's tap-through tests. They accept only a 40 or 45 mm Watch, and the one here is
  larger

## What was not checked

- Nothing here was tried on a real Watch or iPhone. The Watch's pages were looked at
  in pictures that the tests draw; scrolling and tapping them by hand was not done.
- That a lamp tapped before its count was read turns into the page that rubs it once
  the count arrives was read in the code, not tested: it needs a tap within a moment.
- The lamp's drawer on an iPhone as short as the SE. The tests run on a 402 by 874 point
  screen; that the handle's touches keep clear of the number chips there is worked out
  from the layout.
- Left as they are, because each is rare: a second finger that changes the number of
  lamps or presses Done during a hold, and a workout's result that arrives in the middle
  of one and opens over the Watch's lamp. Also left: a hold let go after about 0.8 of its
  second can still rub the lamp if the app stalls at that moment.
