# Faults the December test runs turned up — 23 December 2026

Roadmap card `sh-december-test-finds`. The tests that tap through the iPhone app
ran on after the [December release](2026-12-22-october-testflight-reports.md) was
merged and its server deployed. They found two faults in the app, both older than
that release. This page says what was wrong, what changed and what proves it.

## What a player notices

- A lamp now needs a full second's hold whatever the app is doing. If the app froze
  for a moment, a short tap could spend it, on the iPhone and the Watch.
- The forge's bar, the Power level heading, "Add another" on the plan page and
  "Add set" now react all over. A touch beside their words did nothing.

Nothing looks different.

## The lamp

`IronroadLampRitualTests` pressed the lamp for 0.3 seconds, and the lamp was
spent. `LampHoldGate` took the time since the finger went down. A frozen app
draws nothing and hears of no release, so its first frame after the freeze found
a full second gone and spent the lamp before the lift arrived.

The gate now counts only time the app has watched the finger: one frame adds at
most a fifth of a second. A normal hold still takes one second.

A review by reading found that this alone went too far. The long-press gesture
underneath ended with the hold's own second, by a clock that runs on through a
freeze, and then no longer reported a finger that was still down. So a freeze
during a real hold left the lamp unspent however long the player held on. The
gesture now outlasts every hold and only reports the finger. After a freeze the
hold goes on counting, and the lamp is spent a little later.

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
| `LampHoldGateTests` | Freezes of 0.8 to 60 seconds inside a short tap, and holds counted frame by frame | 3 of 9 on the gate as merged |
| `DeadButtonAreaScanTests` | New | On the app as merged: the 18 places. On the lamp's skill tile before its own fix |
| `testSkipBypassesAnInFlightForge`, `testCompactPhoneLayout`, `testAFinishedTodayCanTakeAnotherSession`, `testWeighingALiftRaisesItsXP` | Tap the four controls beside their words | All four on the app as merged |
| `testFullAppScreenTour` | Opens the Wiki tab instead of asking `isHittable` of all five; it already opened the other four | On a copy of the app with a clear layer over the bar that swallows taps: it stops at the first tab |
| `IronroadLampRitualTests` | Two new tests stop the app during a press: a hold through 0.9 seconds still spends the lamp, a tap that ends inside 1.2 seconds does not | To be run |
| `WatchLampRitualUITests` | New: the same two on the Watch, and a short press followed by a full hold. No test had pressed the Watch's lamp before | To be run |
| `IronroadLampRitualTests`, the older ones | Hold for three seconds, or 1.6 where the next step needs the reveal, instead of 1.4 | Not applicable: the hold now needs watched frames, and a busy Mac draws few |

### Tests that asked the wrong question

`isHittable` asks the system whether it finds the element at its own centre. Since
the accessibility removal of 4 October it often finds nothing there, while a tap
works. The [bag's item menu](2026-10-14-item-menu-cancel-test.md) showed it first, on
14 October. It had to go from the tour above, and from these:

| Test | What the app did when it failed | Now |
|---|---|---|
| Four of the seven in `PhonePauseCurtainUITests` | The curtain closed and its placard was up, in the video of each. One of the four went on after the failure, pressed Resume, and the curtain opened | Each presses Resume and waits for the curtain to go. The one whose first Resume fails presses it again, as the message asks, and then it opens |

## What ran

The last runs are still going. This section is filled in before the branch is merged.

## What was not checked

- No finger has touched either fix on a real iPhone or Watch.
- The lamp's freeze was seen once, on a Mac that heat had slowed to a fifth of its
  speed. Whether it has ever happened on a phone is not known.
