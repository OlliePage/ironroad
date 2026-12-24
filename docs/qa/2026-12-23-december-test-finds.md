# Faults the December test runs turned up — 23 December 2026

Roadmap card `sh-december-test-finds`. The tests that tap through the iPhone app
ran on after the [December release](2026-12-22-october-testflight-reports.md) was
merged and its server deployed. They found two faults in the app, and a review of
the fixes found two more. All are older than that release. This page says what was
wrong, what changed and what proves it.

## What a player notices

- A lamp now needs a full second's hold however slow the app is. On an iPhone that
  drew the hold slowly, a short tap could spend a lamp. On the Watch it took a freeze.
- Sliding a finger off "Hold to rub" now cancels the hold. Before, the lamp was spent
  all the same. Rubbing along the button is still a hold.
- With a skill chosen for a lamp, a touch beside "Hold to rub" could switch it to
  another skill. It can't any more.
- The forge's bar, the Power level heading, "Add another" on the plan page and
  "Add set" now react all over. A touch beside their words did nothing.

Nothing looks different.

## The lamp

`IronroadLampRitualTests` pressed the lamp for 0.3 seconds, and the lamp was
spent. It failed so once on the app as merged and twice on a first fix. The
simulator's log shows the same thing each time:

| Run | Finger down | Lifted after | Lamp spent after | App heard of the lift after |
|---|---|---|---|---|
| 08:41, `36d638b0`, the app as merged | 08:41:43.38 | 0.3 s | 1.07 s | 1.15 s |
| 13:55, `92359d6c`, the first fix | 13:55:41.72 | 0.3 s | 1.10 s | 1.20 s |
| 13:55, `92359d6c`, with a freeze ordered at 0.3 s | 13:54:59.77 | 0.6 s | 1.07 s | 2.37 s |

**What was wrong.** On the iPhone each step of the hold changes the glow round the
lamp. The step ran inside a redraw (a `TimelineView` with `onChange` on its date), so
the change started the next redraw within the same one, and that brought the next
step. While a step takes less time than the screen has between two frames, this
stops at once. When steps took longer it went on until the second was up. Until
then the app did nothing else: no still of the video shows the bar moving, the
freeze ordered for 0.3 seconds began only after the lamp was spent, and the lift
waited until then too. SwiftUI says so itself: "onChange(of: Date) action tried to
update multiple times per frame."

**The first fix missed it.** It took the failure for a freeze, and let one frame add at
most a fifth of a second. Each turn of the loop counted as a frame of its own, so
nothing changed on the iPhone. On the Watch, whose steps had changed nothing until
then, the new count changed at every step and brought the loop there as well. That
fix was never released.

**What the app does now.** A task of its own looks at the finger about sixty times a
second and gives the app back its turn after each look, on both devices. A redraw
no longer counts anything. Two parts of the first fix stay, for an app that stands
still for another reason:

- One look adds at most a fifth of a second. Before, the first frame after a freeze
  counted the whole of it.
- The long-press gesture outlasts every hold and only reports the finger. It used to
  end with the hold's own second, by a clock that runs on through a freeze, and then
  a finger still down went unreported. A review found this by reading, and it does not
  show on iOS 27.2 or watchOS 27.0: with this fault put back on 24 December, a hold through
  a freeze still rubbed the lamp in both apps. The longer time does no harm, so it stays.

A normal hold still takes one second.

**Sliding off.** The [design](../superpowers/specs/2026-10-03-lamp-ritual-design.md)
says that dragging off the button cancels the hold. A reviewer could not tell by
reading whether it does, so a test tried it: press for 0.3 seconds, slide 300 points
away and stay down for two seconds. The lamp was spent, on the iPhone and on the
Watch, with the loop above already cured. SwiftUI goes on reporting a long press
whose finger has left the button, and its `maximumDistance` only fails an action
that does nothing here. A drag now watches for the finger and ends the hold once it
is more than 24 points outside the button, 20 on the Watch. The first version of that
went by how far the finger had moved, so rubbing along the button cancelled the hold
as well. Two reviewers found it by reading, a test on each device showed it, and it was
never released. The app as merged spent the lamp in the slide test too
(`36d638b0`), but its log shows that the loop got there first, so that run proves
nothing about sliding. By reading, it notices the finger in the same way.

**The drawer.** Once a skill is chosen, a drawer covers the other rows of skill
tiles. A mask hides them, but a mask does not stop a touch, and the drawer's panel
lets touches through. So a touch on a clear part of the drawer, or just above its
button, chose a skill nobody could see, and the next full hold would have spent the
lamp on it. In the test Chest became Forearms, then Glutes, then Flexibility. Two
reviewers found this by reading. It was so before these fixes wherever a hidden
tile draws something, such as its icon (by reading, not tried), and the tiles'
change below had spread it to the whole tile. An empty layer now covers the hidden
rows, so nothing behind the drawer takes a touch. At first it ended above the home
bar, and a touch there still turned Chest into Core. Now it reaches the edge of the
screen. On an iPhone so short that the chosen row itself lies behind the drawer, the
drawer takes the touches that land on it. That part follows from the layout's sums.

## The controls

Three taps on the forge's bar, at 08:57 to 09:00, did nothing. The bar's size and
paint were put on the button from outside, and SwiftUI takes a tap where a
button's label draws something, or a few points from it. Clear room inside a label
is dead for the same reason. The bar has been built that way since 7 October.

`DeadButtonAreaScanTests` reads the source for both patterns. It found 18 places
in the app as merged. In each, the label now fills what is drawn and claims all
of it with `.contentShape(Rectangle())`. What a tap showed on the app before the
fix:

| Control | Tapped | Before | After |
|---|---|---|---|
| Forge's bar | On the bar, left of its words | Nothing | Forges |
| Power level heading | On the heading, left of its words | Nothing | Opens the guide |
| "Add another", plan page | 55 points in from its outline's side, 24 from the top | Nothing | Opens the routines |
| "Add set", a planned lift | 48 points in from its outline's side, 22 from the top | Nothing | Adds a set |
| Bell, a set's weight box, next session's row on Home | Near a corner | Reacted | Reacts |

The rest were not tapped beside their words before the fix, so nothing here says
that a player would have missed them: the guide's link to the wiki and Home's,
"Mark all as read", "Clear all", the banner's X, a pet's button, "Add to day" in
two places, "XP breakdown", "Remove" and "Update". Some leave too little clear
room to miss, the bell among them: a touch 7 points from an outline still counts,
one 22 points away does not. The commit that made the change says more than that,
and this page is right.

The review found a nineteenth by reading: the lamp's skill tiles, dead in their top
corners. The scan had taken their panel for paint that a tap lands on, but that
panel refuses touches. The tiles now claim all of themselves too.

Four rows of a `List` have the same pattern and are left alone, because a list row
in the default style reacts as a whole. The scan names them.

## The tests

| Test | Change | Seen failing |
|---|---|---|
| `LampHoldGateTests` | Freezes of 0.8 to 60 seconds inside a short tap, holds counted look by look, and where a finger counts as off the button | 3 of the first 9 on the gate as merged, and the tenth on the first version of the slide |
| `DeadButtonAreaScanTests` | New | On the app as merged: the 18 places. On the lamp's skill tile before its own fix |
| `testSkipBypassesAnInFlightForge`, `testCompactPhoneLayout`, `testAFinishedTodayCanTakeAnotherSession`, `testWeighingALiftRaisesItsXP` | Tap the four controls beside their words | All four on the app as merged |
| `testFullAppScreenTour` | Opens the Wiki tab instead of asking `isHittable` of all five; it already opened the other four | On a copy of the app with a clear layer over the bar that swallows taps: it stops at the first tab |
| `IronroadLampRitualTests`, `WatchLampRitualUITests` | `testAShortPressInASlowAppSpendsNothingAndAFullHoldStillDoes`: a debug switch makes each step of the hold take 0.05 seconds to draw, on any Mac | On the first fix with only the switch added (`9bb7db33`), on the iPhone and on the Watch |
| `IronroadLampRitualTests` | Two more stop the app during a press: a hold through 0.9 seconds still spends the lamp, a tap that ends inside 1.2 seconds does not | The tap: on the first fix (`92359d6c`), where the loop spent the lamp. The hold: no. It passed with its fault put back as well, on 24 December |
| `WatchLampRitualUITests` | New, with the same two and a short press followed by a full hold. No test had pressed the Watch's lamp before | Not for the lamp's sake. At `92359d6c` they could not find the button, because the page's own test name covered it, and on the first fix they passed. With the faults put back on 24 December, the tap spent the lamp and the hold passed |
| `testTouchesOnTheDrawerNeverChooseTheSkillHiddenBehindIt` | New: touches four clear places on the lamp's drawer, two of them just beside its button, and one under the home bar | Before their fixes: three of the four (`70e86b7f`), then the one under the home bar |
| `testSlidingOffTheButtonSpendsNothing` | New, on both devices: a finger that slides off the hold after 0.3 seconds and stays down spends nothing, and the next full hold works | Before its fix, on the iPhone (`70e86b7f`) and on the Watch (`af6d3cbb`) |
| `testRubbingAlongTheButtonIsStillAHold` | New, on both devices: a finger that slides along the button and stays down spends the lamp, and one that lifts at once does not | On the first version of the slide, on the iPhone and on the Watch |
| `IronroadLampRitualTests`, the older ones | Hold for three seconds, or 1.6 where the next step needs the reveal, instead of 1.4 | Not applicable: a busy Mac gives the app few looks at the finger |

### Tests that asked the wrong question

`isHittable` asks the system whether it finds the element at its own centre. Since
the accessibility removal of 4 October it often finds nothing there, while a tap
works. The [bag's item menu](2026-10-14-item-menu-cancel-test.md) showed it first, on
14 October. It had to go from the tour above, and from these:

| Test | What the app did when it failed | Now |
|---|---|---|
| Four of the seven in `PhonePauseCurtainUITests` | The curtain closed and its placard was up, in the video of each. One of the four went on after the failure, pressed Resume, and the curtain opened | Each presses Resume and waits for the curtain to go. The one whose first Resume fails presses it again, as the message asks, and then it opens. Six of the seven fail on an app whose Resume does nothing (24 December); the seventh does not press it |

## What ran

On 23 December 2026, on an M4 Mac mini with Xcode 27.3 and the iOS 27.2 and watchOS 27.0 simulators:

| What | At commit | Result |
|---|---|---|
| Package tests, on Linux | `0fdf4dbe` | All 5,035 passed |
| Every test inside the iPhone app | `0fdf4dbe` | 1,094 of 1,096 passed. One needs a practice server and skips itself, and one reads the source files and was checked by hand |
| Every test inside the Watch app | `0fdf4dbe` | All 238 passed |
| Tap tests for the lamp: `IronroadLampRitualTests` and `WatchLampRitualUITests` | `0fdf4dbe` | All 16 passed |
| The four tap tests that touch a control beside its words | `0fdf4dbe` | All 4 passed |
| Four that open the app, connect it, move between its pages and start a fight | `0fdf4dbe` | All 4 passed |
| 71 other tap-through tests of the iPhone app | `1751424d` | 60 passed and 7 skipped themselves. The four curtain tests failed, as told above |

Commits after `0fdf4dbe` change only this page and the roadmap. Since `1751424d` the
app has changed in the lamp, its skill tiles, a debug page and the release log.

Ollie let the TestFlight upload go ahead after these on 23 December 2026. The other
tap-through tests ran after it, and none is left failing. All seven curtain tests
passed, the four repaired ones among them. The totals are on the
[evidence page](2026-12-22-october-testflight-reports.md).

## What was not checked

- No finger has touched these fixes on a real iPhone or Watch.
- The lamp's drawer on a short iPhone, such as the SE. The tests ran on a 402 by 874
  point screen.
- The tests that stop the app during a press do not check that it had stopped while
  the finger was down. On a slow Mac the stop can come later than ordered.
- The lamp's fault was seen on a Mac that heat had slowed to a fifth of its speed,
  and then with the debug switch. Whether it has ever happened on a phone or a Watch
  is not known. It needs a step of the hold to take longer than a frame to draw.
