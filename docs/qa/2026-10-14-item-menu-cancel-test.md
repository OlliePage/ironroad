# Bag item menu Cancel test, 14 October 2026

Node `qa-item-menu-cancel-hittable`. The UI test
`IronroadInventoryNotificationTests.testItemMenuRemainsAvailableInInventoryOnlyGrid`
failed on master at its last line: after Cancel on the Barbell's item menu,
`weapon.isHittable` was false.

## Cause

The test's last check had stopped measuring anything. Until 4 October each bag
slot was one accessibility element (`.accessibilityElement(children: .ignore)`
with a "Slot n, Barbell" label), so the test's query found the whole cell and
the system hit test returned it. The accessibility removal (`dbeb4424`, with the
identifier switch in `74434a7f`) took that away: the query now finds the slot's
artwork view, and the system hit test never returns any element inside the bag.
`isHittable` is therefore false for every bag element, at launch, before the
menu has ever opened.

The three suspected causes were each ruled out by measurement on a private
iPhone 17 Pro simulator (iOS 27.0):

| Suspected cause | Evidence against it |
|---|---|
| Menu dismissal or a leftover layer covering the slot | `isHittable` is already false before the first tap; a real tap on the Barbell after Cancel reopens the menu |
| The assertion racing the dismissal | Still false two seconds after Cancel |
| The Barbell slot moved | Frame `(115.7, 213, 82.3, 56)` identical before and after; screenshot shows it in slot 2 |
| Host load (`uitest-shared-mac-load`) | Fails in 16 s with load average 14; the coin pile, empty slots and the grid are all "not hittable" too |

Bisect point: the unchanged test passes on `dfe677d4` (`dbeb4424^`, just before
the removal) in 10.7 s, and fails on master `039dea92`.

## Fix

Test only; no app change, and no accessibility code restored (Ollie's ruling
of 4 October). After Cancel the test now checks what the old line was meant to
guard: the Barbell is still in its slot, and tapping it again reopens the menu,
which a dismiss layer left over the bag would swallow.

## Runs

| Run | Result |
|---|---|
| Master, unchanged test | failed at line 118 |
| `dbeb4424^`, unchanged test | passed, 10.7 s |
| New test against a deliberately broken app (Cancel leaves an invisible tap-catching layer) | failed at the reopen check, as intended |
| New test, five iterations | 5 passed, 9.0–12.0 s each |
| Whole `IronroadInventoryNotificationTests` file | 7 passed, 0 failed, 79 s |

Command shape: `xcodebuild test -project Ironroad.xcodeproj -scheme Ironroad
-destination "platform=iOS Simulator,id=<own clone>" -derivedDataPath <SSD scratch>
-clonedSourcePackagesDirPath <SSD scratch> -only-testing:IronroadUITests/IronroadInventoryNotificationTests/testItemMenuRemainsAvailableInInventoryOnlyGrid`.
