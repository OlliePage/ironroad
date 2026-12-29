# Capture runbook: the 42 photographs still wanted

Written 29 December 2026 for `claude/qa-train-agreed-2`. Each is one screen of `contract.json`, with a line that no photograph has answered yet.
Two blocks, one build and one run each. If that branch is already joined, one build of the join serves both blocks.

Every screen but two opens by one launch argument, `--ironroad-train-state <State>`, with nothing else: no server, no account, no taps.
`tools/design/train_contract.py capture` does it, a clean install before each. **It empties the app, so use simulators whose Ironroad nobody keeps.**

## Before either block

1. Check the commit out in a worktree of its own and build the DEBUG app and Watch app from it, with your own build folder.
2. Simulators, on iOS 27: an iPhone 17 Pro, an iPad Pro 11-inch for the pages on its side, the same upright (it may be the same one, turned back), an iPad mini
   upright, and a 46 mm Watch. Install the build on each: `xcrun simctl install <udid> <Ironroad.app>`.
3. `simctl` cannot turn an iPad. Boot it, then leave it on its side with:
   `TEST_RUNNER_IRONROAD_TURN=1 xcodebuild test-without-building … -only-testing:IronroadUITests/IronroadTrainTests/testTurnAnIPadOnItsSide`
4. From the root of that worktree, in zsh, with the simulators' own IDs:

```
PHONE=<udid> PAD=<udid> UPRIGHT=<udid> MINI=<udid> WATCH=<udid>
OUT=<scratch>/pl-train-tonight/photos-$(git rev-parse --short=9 HEAD); mkdir -p $OUT; git rev-parse --short=9 HEAD > $OUT/COMMIT.txt
shoot() { python3 tools/design/train_contract.py capture --udid $1 --device $2 --slice $3 --wait 7 --out $OUT --only ${@:4} }
```

`PAD` and `UPRIGHT` may be one simulator: take all of `ipad` first, turn it back with
`-only-testing:IronroadUITests/IronroadTrainTests/testLiftingStaysInsideThePage`, which ends upright, then `ipad-upright`.

## Block 1: `c34e4e720` or later, 30 photographs

```
shoot $PHONE   iphone       3  RestNoLine RestRoadMid
shoot $PHONE   iphone       5  Choice
shoot $PHONE   iphone       6  RunPick
shoot $PHONE   iphone       7  Run RunBehind PickRun
shoot $PHONE   iphone       15 Ride RideBehind RideLevel RidePause RidePlain RidePick
shoot $PHONE   iphone       18 MedalPick MedalTwo MedalNear MedalNone
shoot $PAD     ipad         3  PadRestStart PadRestMid PadRestEnd PadRestReady
shoot $PAD     ipad         6  PadRunPlain
shoot $UPRIGHT ipad-upright 1  PadTrainPortrait
shoot $UPRIGHT ipad-upright 3  PadRestTall
shoot $UPRIGHT ipad-upright 6  PadRunTall
shoot $UPRIGHT ipad-upright 12 PadRunTallHeart
shoot $UPRIGHT ipad-upright 21 PadDoneListedTall
shoot $MINI    ipad-mini    21 PadDoneListedNarrow
shoot $WATCH   watch        23 MedalWatch MedalWatchWon
```

| Screens | What the picture has to show |
|---|---|
| `RestNoLine`, `RestRoadMid`, `PadRest…` (5) | The heart rate, and its colour |
| `Choice` | The title whole, clear of the list's round corners |
| `RunPick`, `MedalPick`, `MedalTwo`, `MedalNear`, `MedalNone` | Rows 4 apart, and the medals whole over START |
| `Run`, `RunBehind`, `PickRun` | The paces 4:55, 5:32 and 5:54, and the heart at its size |
| `Ride`, `RidePause`, `RidePlain` | "62 in 0.7 km", 93 Rpm while held, and 13.9 no larger than drawn |
| `RideBehind`, `RideLevel` | The ghost as a marker at the edge, and not on the road |
| `RidePick` | Silver with 28.9 and 12 Dec |
| `PadTrainPortrait` | The rosette whole over the 9, and Swap beside Finish |
| `PadRunPlain`, `PadRunTall`, `PadRunTallHeart`, `PadDoneListed…` (2), `MedalWatch`, `MedalWatchWon` | All of it: nobody has compared them, but for the title of the first |

## Block 2: only from a build with `claude/qa-train-agreed-2` in it, 12 photographs

```
shoot $PHONE iphone 6  RunDoneRun RunDoneWalk
shoot $PHONE iphone 15 MachineWho
shoot $PAD   ipad   15 PadMachineWho
shoot $PAD   ipad   16 PadRunMap PadRideMap PadRowMap PadRunGhost
shoot $PAD   ipad   22 MedalPad
shoot $WATCH watch  13 WatchRunKinetics
```

The two in a narrow window come from a test, on the iPhone simulator, because `simctl` cannot make an iPad's window narrow. `<folder>` must be on the Mac's own disk;
copy the two files into `$OUT` afterwards:

```
TEST_RUNNER_TRAIN_PHOTOS=<folder> xcodebuild test-without-building … -only-testing:IronroadTests/RestRoadScreenTests
```

It writes `PadRunNarrow.png` and `PadRunNarrowHeart.png`, and other pictures that are not wanted here.

| Screens | What the picture has to show |
|---|---|
| `RunDoneRun`, `RunDoneWalk` | The map of the finished run at the top. If the drawn road is still there, wait longer (`--wait 12`) |
| `MachineWho`, `PadMachineWho` | The question up, with its two answers |
| `PadRunMap`, `PadRideMap`, `PadRowMap`, `PadRunGhost` | The five heart bars 84 high beside the map; a mountain's name clear of its number |
| `MedalPad` | Nobody under the corner map, and you a little left of the middle |
| `WatchRunKinetics` | The light round the edge |
| `PadRunNarrow`, `PadRunNarrowHeart` | The iPhone's column, nothing cut |

## After

- Look at the folder once: 30 files and `COMMIT.txt` after block 1, 12 more after block 2. A black or half-risen screen is taken again with `--only <State> --wait 12`.
- Whoever judges them records with `train_contract.py record`, as `README.md` here says. `KinForge`, `KinForged` and `KinShort` need no new photograph: they are in `photos-d91b908ca`.
