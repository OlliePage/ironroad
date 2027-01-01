# A check on the race by heart rate: version 76.1, 1 January 2027

**Version 76.1 is build 3693, on TestFlight since 10:49 on 1 January 2027**, made from `e3fffba3d` on the M5 Mac mini.
It took 24 minutes from the start. **The server did not change:** it stays on version 76.

## What is new

- **Nothing that a player can see (861).** The race by heart rate on a gym bike and its finish are in the app, and no page offers them.
- **A hidden page** opens with the link `ironroad://heart-races`. It races the player's last ten gym bike rides in Apple Health against each other, to
  see whether rides that felt equal come out as ties. It keeps and sends nothing.

## Authority

Ollie, 1 January 2027: "Yes", asked whether to merge pull request 861 and send it to TestFlight.

## Checks

- The release's own tests passed: the package tests, and the app tests for iPhone and Watch.
- The scans of the code passed on the branch before the merge.
- Apple finished with the build, and accepted the notice to the iPhone.

**Not checked:**

- The race, or the hidden page with rides in it, on a real iPhone. In a simulator with no heart data the page opens and says so.

## The full run afterwards

`make -C tools app-check-full` ended the same day with three failures in 2,755 tests, none of them from this release's change and none that a player can meet:

- `testTheBagTheKitAndALamp` and `testEveryPageOpensTurnsAndTakesADrag`: the demo bag changed the settings each time the root page was made, which
  made the root page again, about 35 times a second. Set up once, both pass. The app without the demo is at rest.
- `testInspectRecordsThenOpenWorkoutChest` on iPad: it looks for a button that only an iPhone has. It passes on iPhone, and is now left out on iPad.
