# Icon shortcuts, part 1: the training lines

> Built in one session by one builder (superpowers:executing-plans). Parts 2 and 3 of the design have plans of their own.

**Goal:** Hold down the icon and the first lines start today's workout, go back to an open one, or set up a race with the last run, row or ride.

**Architecture:** One plain function picks the lines, and another says what a tap opens now. A view modifier on the
root screen gives the lines to iPhone and answers taps. The scene delegate hands each tap to a router.

**Spec:** `docs/superpowers/specs/2027-01-02-icon-shortcuts-design.md`

## Limits

- A line names the day, never "today" or "tomorrow". A tap is checked before it does anything.
- No tap records an outing, replaces an open workout, or spends or stakes anything.
- Signed out, no lines. Nothing of the last account stays.
- No accessibility work. 30 minutes of builds, tests and waiting in all.

## What could bite, and the test that holds it

1. Yesterday's line tapped today: opens Train, starts nothing (`aTapIsChecked`).
2. A line tapped with another workout open: goes back to that one (`somethingOpen`).
3. The app opens cold and the tap comes before the saved list is read: it waits (`TrainShellTests.iconTap`).
4. The list of runs is one behind after a run is saved: it is read again when the Log has a newer entry.
5. Changing account with lines on the icon: they go (`whatToPublish`).

## Tasks

- [x] **1. The lines.** Create `app/sources/Shared/Orchestration/IconShortcuts.swift`, test
  `game/tests/IronroadAppOrchestrationTests/IconShortcutsTests.swift`. Produces `IconShortcut` (title, subtitle, symbol, target),
  `IconShortcuts.lines(home:going:last:now:calendar:)`, `IconShortcuts.opens(_:home:going:now:calendar:)` and
  `IconShortcuts.publish(_:isFirst:)`. Run `swift test --package-path game --filter IconShortcuts`.
- [x] **2. The last one that can be raced.** `RunsToRace.keptRuns(_:scope:)` reads the kept list away from the main thread;
  `RunDesk.canRace(_:)` and `RunDesk.setUpRace(_:from:)` in `TrainRunHost.swift`.
- [x] **3. The icon and the tap.** Create `app/sources/iOS/IconShortcutsHost.swift` (router and modifier). Join it in
  `PadWindow.swift` (cold and warm) and `PhoneRootScreen.swift`. Test in `TrainShellTests`.
- [x] **4. Hand over.** Regenerate the project, one line in What's new, one check by hand on an iPhone 17 Pro simulator,
  and release the roadmap card to `branch`.
