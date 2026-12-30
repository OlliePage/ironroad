# One more rep on Push A

The review starts with the app as it stands. Follow the same practice workout through Train, Finish, the chest, Home and the Log. In a Debug build the second pass adds `--ironroad-appraisal` to selected isolated screens. No live sign-in, payment, Bluetooth connection or device synchronisation is required. The review does not change what ships.

## A 52-minute workout, in moments

The names below are values of the existing `--ironroad-train-state` launch argument. These are independent snapshots. Treat the judgement about what should come first as a question for the two players.

| Moment | Practice screen | What to compare |
| --- | --- | --- |
| Train | Choice with `--ironroad-open=train`, then RoutinePage | Push A has 16 working sets and a forecast of 12,627 XP. |
| Warm up | Main with `--ironroad-warmup`, then RestRoadMid with the same argument | 60 kg for five was an earlier best. The second pass connects that to the warm-up. The timer still reads 1:36 and 80 kg is next. |
| Lift | Main, Hit, SetsAllDone | Nine reps beat eight. Leave the rep buttons and timer alone. |
| Save | Save, FinishNoSignal, FinishWaiting | Can the player tell whether the workout is on the phone, received or already scored? |
| Result | RushDoneRecords | 80 kg for nine leads. Skills and records opens the usual breakdown. Tap the chest or use `--ironroad-open-practice-chest` to show a fixed Lesser Lamp. |
| Return | Choice with `--ironroad-open=home` | The same set links to the latest Push A. LogRowWaiting, LogRowIronroad and LogDetailIronroad show how to find the workout later. |
| iPad | PadPlan, then PadRestTall with `--ironroad-warmup` | Add `--ironroad-link-needed` to PadPlan for first setup. Both connection states are illustrations. |
| Watch | WatchSet, WatchRest, WatchSave, waiting, WatchSaved | Add `--ironroad-weight-needed` to waiting for the separate body weight case. |
| Friends | `--ironroad-ui-smoke` with LogRowIronroad and `--ironroad-open=skills/friends/player` | Compare the two closest shared levels. The overall standings stay as they are. |

## Before taking a design further

- Use actual history for the same exercise, weight and reps, a completed warm-up and a verified earlier best. Preserve the player's note. The sample copy is specific to this practice record.
- Take status from the saved workout and server receipt. Prove a retry after relaunch credits one workout, including when another player has since signed in. Do not grant rewards from an estimate.
- Check the iPad and Watch together on hardware. Verify the link before showing it, then break it during rest and recover one recording. Test missing weight separately.
- The Home comparison uses an existing practice account without future atrophy dates. It cannot establish how crowded a returning player's page will be with those dates present.
- Cross-device loss notices still rely on local state. A side-by-side comparison of the notice and the intended destination is a navigation proposal. It does not establish that acknowledgements sync.

The iPhone 17, iPad Pro 11-inch and 46 mm Watch Series 11 simulator examples were visually checked on 30 December. The art validator passed. Keep full-resolution review captures out of the repository.
