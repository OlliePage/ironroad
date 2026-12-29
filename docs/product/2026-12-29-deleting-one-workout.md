# Deleting one workout

**Date:** 29 December 2026. **Card:** `pl-delete-one-workout`. **Status:** built on `claude/pl-delete-one-workout`, not released. It has
been parsed and never compiled or tested. "Until now" is what the version before it does. [As built](#as-built) says where the
code is and where it differs from the plan.

The privacy policy says that a player may have "any part of it" deleted. A player can delete one kind of data, or
everything. For one workout there is only the Log's **Delete**, and that hides it.

## Until now

Swipe a row in the Log on an iPhone, or open its menu on an iPad, and press Delete. Nothing is asked and nothing is said.

| | What Delete did |
|---|---|
| The workout | Hidden. Its name, times, exercises, sets, weights and the track of a run all stay on the server |
| XP and levels | Taken back, and later workouts are counted again without it |
| Loot in a chest that is still shut | Goes, a Whetstone found in it as well |
| Loot already opened | Stays in the bag |
| Kinetics | A lift's go. **A run's, a ride's and a row's stay** (`reconcileKinetics` leaves out every `activity-`) |
| What a Whetstone at work paid on it | **Stays.** The bonus is an award of its own, `whetstone:<use>:<workout>`, and a replay keeps every award of that sort (`SQLiteProjectionStore`, `kind = 'granted'`) |
| Medals | The next best takes its place |
| Wear | Given back. A piece that this workout broke is whole again, with one use left |
| Energy | Stays spent |
| A pet that it won | Stays |

The two in bold look like faults and not like choices. A player can record a run, keep its Kinetics and delete it, again and again.

## What it is to be

**Delete deletes.** One button, in the same two places. It asks first, says exactly what is lost, and then the workout is
gone from the server for good. There is no second button that only hides.

The figures come as they do for one kind of data (`SQLitePlayerDataStore`): the server does the whole deletion, reads what
changed and undoes it. The question's figures therefore cannot differ from the deletion's, and the deletion is refused if
anything has changed since the question was shown.

### What goes with it

The rule: **whatever the workout gave goes. What it cost stays spent, but for wear.** `2026-12-28-no-soft-landings.md` asks for the hard
version where nothing else is said, so this is that version. Each line marked **choice** is not Ollie's own word, and is Ollie's to
change. The lead chose three of them on 29 December: opened loot and a pet go, with the shop's price for what is not there any more;
every loss is named before it happens; a run's Kinetics go with it. Each stands in one place in the code.

| | |
|---|---|
| **XP** | All of it, with every bonus on it: the weekend's, the return's, a drink's and a Whetstone's. Levels fall where they fall |
| **Loot, chest shut** | The chest goes |
| **Loot, chest opened** | **Choice.** Comes out of the bag. A piece being worn comes off. If it has been used, mixed or sold, the shop's price for it is taken in Kinetics instead. What the shop has no price for, a rubbed lamp or a used Whetstone, costs nothing. Otherwise a workout typed wrong could win a rare piece and be deleted |
| **Kinetics** | What it forged, for a run as for a lift. The balance can go below nothing, and nothing can be bought until it is made up. **Choice:** the purse shows that ("−9"). An older app still shows 0, because it refuses a figure below it |
| **A pet** | **Choice.** Leaves, if this workout won it |
| **Clue scrolls** | **Choice.** One it found and nobody has solved is lost. One it solved is open again, because the prize was in its chest |
| **Medals and records** | The next best run takes the medal, and the best lift before this one is the record again |
| **Achievements** | Ticks that need it are taken away, and a rank can be lost. **Choice:** the reward of a tier that was finished goes back only while all of it is still in the bag. Once any of it is used it stays, because what a lamp paid was another day's |
| **Wear** | Given back, as `claude/b3-a` settled: gear is not worn by a workout that is not there. That mends a piece it broke |
| **A Whetstone's use** | What it paid goes. **Choice:** the stone stays as worn down as it was. The roll goes with the workout, so another copy of it cannot be rolled again |
| **Energy** | **Choice.** Stays spent, as today |
| **The road** | The movement points go, below nothing if they have been walked. Places reached and fights decided stay |
| **A visitor** | **Choice.** What a visitor gave stays, as today |
| **A planned day** | Reads missed, if nothing else fills it |
| **Fading** | A skill last trained by it begins to fade from the workout before |
| **What it was** | Name, times, exercises, sets, notes, the track, its result and every notice of it, from the server at once and from the daily copies within 15 days |

**What stays:** its id, when it ended and what sort it was, so that Hevy, Apple Health or a phone cannot have it counted
again. The policy already says so of the other deletions.

### What the player is told

One question, with what is lost first and largest. Only the lines that apply are shown. The figures here are made up.

> **Delete Push A, 28 December?**
>
> **−36,600 XP**
> Chest falls from 62 to 61. Triceps falls from 55 to 54.
> −9 Kinetics.
> Leather Hood is no longer in your bag. Its price goes instead: 2 Kinetics.
> You will be 4 Kinetics short.
> Out of your bag: Ironbound Harness, 2 lamps.
> Your Chest pet leaves.
> Silver over 5 km goes to your run of 12 December.
> Your heaviest Bench Press falls from 100 kg to 95 kg.
> You lose 3 achievements, and fall back to Dustfoot.
> The 14 Energy it cost stays spent.
> It can't be undone.
>
> **Delete it** · **Keep it**

For a workout that came from elsewhere there is one line more: "Hevy keeps its own copy. Delete it there too." or "Apple Health
keeps its own copy. Delete it there too." Ironroad promises never to delete anything in Apple Health, so it does not offer to.

Where a deletion costs nothing, it says "No XP goes with it." Afterwards a level that fell has the page that any lost
level has. No comfort, no lecture, and no way back.

## As built

| | |
|---|---|
| The deletion | `SQLiteWorkoutDeletion.swift`, an extension of the store that deletes one kind of data. The question runs it and undoes it |
| What a workout gave, table by table | `DeletedSessions.ofItsWinnings`, `takenWithOne` and `leftByOne`. `WorkoutDeletionTests` fails for a table on none of them |
| The price of what is gone | `charge` in the same file. One line in `kinetics_ledger` for each sort of thing, `workout-deletion:<workout>:<item>` |
| Addresses | `GET` and `DELETE /my-data/workouts/<id>`; `GET` and `DELETE /my-data/hidden-workouts` |
| The words | `WorkoutDeletionCopy.swift` |
| The page | `WorkoutDeletionQuestion.swift`, from the Log on iPhone and iPad. The Watch's Log has no Delete |

- **No migration.** What stays fits the tables there are. A workout deleted by itself is in `data_left_out` under the kind `workout`,
  with its id, what sort it was and when it ended. Hevy's are in `hevy_workout_left_out`, without the sort.
- **Hevy may stay on.** A change that Hevy sends later is passed over, and so is the workout when its history is read again.
- **A lift logged here that Hevy sends later** is known by its end alone, to within ten minutes, because no sets are left to
  compare. One typed into Hevy again on purpose, within those ten minutes, is kept out too.
- **Two apps, one session.** Both halves go. A run inside one of Hevy's workouts goes with that workout. Deleted by itself, it
  leaves its line in that workout.
- **While a fight is open** a workout whose loot is in the bag cannot be deleted. The fight counts on that bag. The app says so.
- **Not named in the question:** Move Points, while the world is closed to players, though they go; and a record for repetitions
  or in a lift done with the body's own weight, for which there is no one figure.
- **Older apps** call `DELETE /workouts/<id>` and ask nothing. That still hides. From this version a run hidden so gives its
  Kinetics back as well.

## Workouts deleted before this version

**Nothing changes for them.** The Kinetics that a run left, and the XP that a Whetstone paid on a deleted workout, stay where they are
until Ollie says otherwise. No replay and no other deletion takes them, and tests hold both to that (`WorkoutDeletionTests`,
`SQLiteWhetstoneStoreTests`).

**The hidden ones stay hidden and stay kept.** Settings says how many there are, "3 workouts you deleted are still kept", with a button
under Every workout counts. It asks first. Pressing it deletes what they were and changes no XP, Kinetics, loot or pet: the XP went when
each was hidden. Nothing happens by itself.

**A run or row that was logged inside a hidden workout** stands in the Log by itself and stays when the hidden ones go. Its XP rests on
the Energy that workout was done on, so that one figure is kept for as long as the run or row is, and goes with it.

## What does not wait for it

The first friend need not wait for its release. Somebody who asks by letter for one workout to be deleted has to have it done within a
month, and this is the only way to do it. So it is to be out before a friend can be a month in.
