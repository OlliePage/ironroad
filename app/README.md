# Ironroad on iPhone, iPad and Apple Watch

[Play your first workout](../docs/playtesting.md) · [Run a private copy](../docs/setup.md) · [Server and game rules](../docs/technical-guide.md)

On a fresh iPhone or iPad, **BEGIN** opens the welcome. The first few taps
demonstrate a lift, a drop and recovery. Sign in with Apple to keep progress.
**Settings → Connectors** is where you manage your account, Hevy, Apple Health
and Watch. The TestFlight service uses individual accounts. It won't take a
shared setup code.

## Find your way around

| Open | Try |
|---|---|
| Home | Check Energy, fading skills and your plan for the week. |
| Train | Start with Push, Pull or Legs, pick your own routine or repeat a past session. Log sets, rest, finish and save. Try a timed stretch or an outing. |
| Skills | Tap a skill for its history or **Combat** for your traveller. If you have kit on, tap **Hide gear** to see the same pose without it. |
| Friends | Tap a player to see their levels. Open **Gear** to switch between **Avatar** and **Equipment**. Tap a slot to see what’s in it. Only you see your rival. |
| Log | Open a saved workout to check the sets, XP and personal bests. Look in Collections for pets and visitor keepsakes. |
| Challenges | Read a visitor's terms. A free challenge, a practice match and a wager have different rewards. |
| Inventory | Inspect a drop, use a lamp, change kit or repair worn gear with Kinetics. |
| Map | The gate is closed during this playtest. The route drawn during a run is a separate map. |

## Run a screen in Xcode

Open [Ironroad.xcodeproj](Ironroad.xcodeproj) in Xcode 26 or later. The
**Ironroad** scheme runs on iPhone and iPad (deployment target 18).
**IronroadWatch** runs on watchOS 11 or later. Install both simulator platforms.
The live outing recorder on iPhone and iPad requires system version 26 or later.

For sample data without an account, edit the scheme's **Run → Arguments** in
Debug. Enable one row at a time. Enter each option and each value as a separate argument.
Keep options containing `=` together. Clear them again before testing a real sign-in.

| Scheme | Launch arguments | What opens |
|---|---|---|
| Ironroad | `--ironroad-open=welcome` | Welcome tour |
| Ironroad on iPhone | `--ironroad-train-state TrainRoutines` and `--ironroad-open=skills` | Populated skill grid |
| Ironroad | `--ironroad-train-state TrainRoutines` | Routine chooser |
| Ironroad | `--ironroad-train-state Main` | A bench session in progress |
| Ironroad on iPad | `--ironroad-train-state PadRestStart` and `--ironroad-rook-rest` | Rest during a match |
| IronroadWatch | `--ironroad-train-state WatchSet` | Set entry on the wrist |

The [phone and iPad fixtures](sources/iOS/Train/TrainFixture.swift) and
[Watch fixtures](sources/watchOS/Train/WatchTrainPractice.swift) hold sample
figures and clocks for inspection. For saving and reading back a workout, use
[stage 2 of setup](../docs/setup.md#stage-2-the-app-in-the-simulator).

## One row on two screens

<p align="center">
  <img src="../docs/images/playtest/pad-race.jpg" width="43%" alt="iPad recording a 5,000 m row with Rook three metres ahead">
  <img src="../docs/images/playtest/watch-race.png" width="32%" alt="The Watch view of the river at 3,458 m">
</p>

The iPad owns the clock, distance and save. The Watch can control the row
and show the gaps. These are separate simulator samples of the same point
in a race. For a hardware check, follow the [pairing guide](../docs/operations/2026-12-30-rook-river.md)
and confirm a single saved row after reconnecting.

## Follow a workout in the source

- [First run](sources/iOS/FirstRun/PhoneFirstRunHost.swift) decides whether to
  show the welcome. [Connectors](sources/iOS/ConnectorPages.swift) routes later
  changes. A signed-in Watch can play on its own. A paired Watch uses a
  [scoped grant](sources/Shared/Orchestration/WatchGrant.swift) for actions
  such as saving lifts, changing gear and opening loot.
- [LiveWorkoutStore](sources/Shared/Train/LiveWorkoutStore.swift) saves the
  draft under the player's account before the view changes. The workout page,
  rest timer and Lock Screen use the same session. Look here first if resuming
  loses a set. [RunRecording](sources/iOS/Train/RunRecording.swift) selects
  the distance source. The iPad uses a connected machine or manual distance.
- [Rival profile](sources/iOS/Friends/RivalProfileView.swift) holds the season,
  gear and keepsakes. [The wager card](sources/iOS/Train/RookWagerCard.swift)
  handles offers and interrupted replies. Check the
  [settlement rules](../docs/operations/2026-12-31-rook-positive-ev.md) before
  changing what happens on retry.
- [Workout results](sources/iOS/PhoneWorkoutOutcomeScreen.swift) and the
  [Log](sources/iOS/PhoneAdventureLogScreen.swift) show what the server awarded.
  Historical workouts can have summary totals without a saved breakdown.
  [The skill page](sources/iOS/PhoneSkillDetailScreen.swift) links progress
  back to the available training history.

## Energy and Apple Health sleep

The [Energy store](sources/iOS/RecoveryEnergyStore.swift) combines workout
costs, passive recovery and optional sleep evidence. Sleep restores Energy
without awarding XP. Check [the Energy rules](../docs/technical-guide.md#energy-and-sleep-recovery)
when comparing a preview with the saved award. Health access for sleep is
separate from recording workouts and reading heart rate.

## Completed workout notifications

The [inbox](sources/iOS/PhoneOutcomeInbox.swift) reads the saved outcome
when a notification opens. Check the Log if an alert never arrives. Alerts
are granted per device. A live rest timer for a workout started in Train
is independent of a notification for a completed Hevy workout.

Use the [notification fixtures](sources/Fixtures/Notifications) and
[push guide](../docs/operations/push-notifications.md) for routing checks.
Use physical devices to verify Health permissions, background delivery,
Watch handoff, Bluetooth equipment and push delivery.

## Maintaining the app

The project is checked in. Change [project.yml](project.yml) and run
`tools/scripts/regenerate-project.sh` from the repository root for structural
changes. See the [build notes](../docs/technical-guide.md#running-it),
[device update guide](../docs/operations/app-updates.md) and
[TestFlight runbook](../docs/operations/testflight.md) for separate workflows.

The [asset notes](sources/Shared/SkillAssets.md), [field guide](../docs/art/field-guide.md)
and [font notes](sources/Shared/Fonts/README.md) cover the shared illustrations,
icons and distribution limits.
