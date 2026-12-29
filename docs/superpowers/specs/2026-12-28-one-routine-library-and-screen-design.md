# One routine library, and one screen to choose from it

**Date:** 2026-12-28. **Status:** approved by Ollie on 28 December 2026 ("Approve it"); not built yet.
**Roadmap:** `in-routine-library`, then `sh-one-routine-screen`.
**Pictures:** `design/concepts/2026-12-28-one-routine-screen/`.

## What Ollie asked for

Choosing a routine to plan the week and choosing one in TRAIN look like two different things. Ollie, 28 December 2026:

- "They should ultimately be two routes into the same interface and they just surface in different ways."
- "Actually the core of it sits on Iron Road such that the user can select any routine in that library and actually start
  doing it natively on the app (rather than it just being a representation of what's on the third-party app)."
- Shown three ways to keep the library, Ollie chose **"Iron Road owns it"**: a one-off copy, then updates from Hevy
  that never undo a change made here.

## Why

The two moments ask one question: which routine?

- **Planning the week** asks it early: what should my week look like, and what would it earn me? It ends with a plan.
- **Training** asks it in the gym. If the plan has answered it, TRAIN should not ask again. It ends with a workout started.

## How it is today

Planning and TRAIN already read one list on the server: Hevy's routines as last read, with the player's own in it. Any
of them can be started in Ironroad. But every read of Hevy replaces that copy, so a routine deleted there is lost here,
a changed connection empties the list, and only Hevy can make a folder. A routine changed here is already the player's
own and safe. Deleting that version brings Hevy's back.

# Part 1: the library

1. **One copy, once.** Every routine and folder from Hevy becomes Ironroad's own. It happens by itself after the
   release. Names, folders, order, last times and saved plans stay the same. Routines already changed here stay as they
   are.
2. **After that, Hevy only adds.** The round-arrow button beside the search box updates from Hevy, in planning, in TRAIN
   and on the Watch. It never runs by itself.

| What happened | In Ironroad |
|---|---|
| New in Hevy | Added, in its folder |
| Changed in Hevy, not here | Updated |
| Changed here, not in Hevy | Yours stays |
| Changed in both | Yours stays, and Hevy's is offered |
| Deleted in Hevy | Stays |
| Deleted here | Does not come back, even if Hevy's changes later |
| Moved to another folder in Hevy, not moved here | Moves |
| Moved here | Stays where you put it |

3. **It says what it did:** "2 added, 1 updated", or "Nothing new in Hevy". If Hevy does not answer, the list stays and
   a line says so. A half-finished read changes nothing.
4. **Changed in both.** The row says "Newer in Hevy". The routine's page offers a look at Hevy's version, with two
   buttons: **Keep mine** and **Use Hevy's**. Keep mine is not asked again until Hevy's changes again. Use Hevy's has
   Undo for six seconds, and from then on the routine follows Hevy again.
5. **Any routine can be changed, moved or deleted,** wherever it came from. Moving offers the folders there are, no
   folder, or a new one. Deleting has Undo for six seconds, as now. A folder with nothing in it goes.
6. **The Hevy badge means "came from Hevy".** It stays after a change.
7. **Nothing is ever sent to Hevy.** Without Hevy, everything here still works.
8. **One XP figure for a routine, everywhere.** Today planning works it out from the weights saved in Hevy, and TRAIN from
   the weights last lifted. Both will use the weights START offers, which are the ones last lifted. So some of planning's
   figures change on the day of the release, and some that say "?" may gain one. A plan already saved keeps its figure.
9. **A weight alone is not a newer version.** START offers the weight last lifted, so a routine that differs from Hevy's
   only in its weights never says "Newer in Hevy".

This replaces three rules of `2026-12-27-train-in-ironroad-design.md`, "Making a routine": that Hevy's version comes back
when yours is deleted, that a routine still Hevy's cannot be deleted, and that a changed one loses its badge. It also
brings folders forward from its version 2.

# Part 2: the screen

"Your routines" is one screen, opened from a day in the week and from the TRAIN tab. It opens in place, inside the
app's frame; planning's pop-up goes. The folders, search, past sessions, XP, levels in reach and New routine are the
same in both. These differ:

| | Planning | Training |
|---|---|---|
| Line at the top | ADD TO MONDAY 28 | TRAIN NOW |
| Already ticked | Nothing | Today's planned workout |
| How many | Several | One |
| Main button | Add to Monday | START |
| Also there | Back to the week | |

1. **What TRAIN ticks.** The first workout planned for today that is not done. With none, the routine done longest ago,
   as now. The row says why: "Planned for today" or "Longest since you did it". The list opens with it in view.
2. **Two workouts in one day.** Each workout you finish settles one planned workout: the one it was started from, or else
   the first still waiting. The other stays planned until the day ends. **This changes a rule:** today one finished gym
   workout settles everything planned that day, so the second disappears from the week, Home and the reminders.
3. **START does what was planned.** It begins the routine as it is now, with any sets, reps or weights changed for that day
   on top, and the row's XP counts them. Those changes follow the routine by the rule planning's "Update" already has. If
   the routine has been deleted since, it still shows on its day, from the plan's own copy.
4. **THIS WEEK in TRAIN** is the week if the ticked workout is done now. A different one counts in place of today's plan.
5. **The arrow** opens the same routine page from both. Its button says Add to Monday or START.
6. **What goes from TRAIN.** The big card, the Routines tile and the separate Routines page. The card's exercises, sets,
   minutes and "Last time 42,646 XP" are on the routine's page. On iPad they stay in view beside the list.
7. **Past sessions** are in both. In TRAIN, a past lifting workout starts with the same exercises, sets and reps, and the
   weights last lifted. If it was done from a routine still in the library, it counts as doing that routine again. A past
   run opens the run screen with that run to race. One that Ironroad cannot record, such as a swim, can be planned; in
   TRAIN its START is dimmed and a line says why.
8. **A player with no routines** sees Push, Pull and Legs in both. Today planning does not show them.
9. **No signal.** TRAIN still opens with the last list and starts a workout, as now. That includes changes made for the day.
10. **iPad.** The list is on the right in both. On the left is the week, or the ticked routine with the levels in reach.
11. **Watch.** Its list keeps its look. It reads the same library, and ticks and starts by rules 1 to 3.

Two rules came of trying it on an iPhone (28 December 2026):

- **While something is typed in the search**, the XP line, the switch and the main button make way for the rows, for the keyboard takes
  half the page and left them no room. Ticking a row puts the keyboard away and brings them back.
- **There is one way back.** The arrow beside ADD TO MONDAY 28 goes to the week, and the frame's own Back, which would leave
  planning altogether, is not shown over it.

## Exercises

Ollie approved this on 28 December 2026: "Yes", to the drawing in pictures 13 to 18.

Ollie, 28 December 2026: "I'm looking for a single exercise, like a run or a swim or a cycle or a walk, whereas a routine has
sets and multiple things. What if I just want to have one thing and what if I also just want to have it as a one-off rather
than a recurring thing that I save as a routine?"

**Today.** Build 3638 can record a run or a walk from a Run tile on TRAIN, below the levels in reach. It is easy to miss and does not
say that walks are in it. There is no cycle and no swim, one lift can be started alone only while there are no routines, and
planning offers a run or a swim only by copying a past one. A run can be set by distance, and not by time.

**What it becomes.** Under the line at the top, two choices: **Routines** and **Exercises**. Routines is what stands above.

12. **Exercises** lists Run, Walk, Cycle, Swim and Row, each with its two kinds as two buttons: Outdoors or Treadmill, Outdoors or
    Treadmill, Outdoors or Gym bike, Open water or Pool, Outdoors or Machine. All exercises stands under them. It is the same in planning
    and in TRAIN. It replaces the Run button at the top. New routine shows only beside Routines.
13. **The two kinds are two exercises** everywhere after that: "Outdoor run" and "Treadmill run" have their own page, picture, last target
    and name in the plan, the Log and Health. The run page's "Indoor run" becomes "Treadmill run", and "Indoor walk" "Treadmill walk".
14. **Pressing one** opens its page. The same three choices stand at the top of every one: **Distance, Time, No target**. Minus and plus
    change the distance, or the time by 5 minutes, and pressing the number types it, so 12 minutes can be set. Under it is about how long
    or how far that is at the usual pace, once there is one. Then START, or Add to Monday. It opens as that exercise was last set.
15. **An outdoor run or walk keeps its ghosts,** whichever of the three is chosen. "Set a pace" says what it comes to: "27:30 for 5 km" or
    "2.7 km in 15 min". While planning there are none, because the ghost is chosen on the day.
16. **On the way with a time set,** the clock is the big number, "10:30 of 15 min", with the distance beneath it, and the line fills to the
    flag as the minutes pass. When the time is up it sounds and buzzes once, and carries on until FINISH, so nothing done is lost.
17. **All exercises** opens the app's list of exercises, and the one picked is the whole workout. While planning, a lift goes into
    the day at once with last time's sets, which can be changed there like a routine's; a run opens its page, as it does in TRAIN.
18. **Nothing is saved as a routine.** It goes in the Log and pays XP like any other workout.
19. **How far is measured where the iPhone can:** a run, a walk, a cycle and a row outdoors. On a treadmill, a gym bike or a rowing machine,
    and for any swim, it keeps the time and asks how far at the end. A distance is never made up. Since 29 December 2026 an iPhone that is carried
    measures a treadmill run or walk by the player's steps (Ollie: "using the built-in step counter and accelerometer"). That is Apple's estimate, so
    the finish asks whether it is right. An iPhone on the treadmill's shelf counts nothing, and there the distance is asked for as before. Joining a treadmill or a bike to the
    iPhone is `sh-train-treadmill-bike` and its neighbours; a swim measured by the Watch is still version 2 of Train.
20. **A planned one** shows on its day with its name and target, "Treadmill run, 15 min", and TRAIN ticks it by rule 1.
21. **The Watch's run page** gets Distance, Time and No target too.

22. **On iPad** the list and START stay on the right, and the exercise chosen opens on the left, where a routine does. An iPad cannot
    measure how far, so for a cycle or a row outdoors it keeps the time and asks, and says "Your iPad".

This changes rule 7: a swim can be started, so a past one is no longer dimmed in TRAIN.

**Ollie's corrections to the first drawing,** 28 December 2026. The heading was "Just one thing": "It's sloppy copy. You need to think of a
better heading for that that's complementary to routines." The versions were one row: "Need to distinguish between running and running on
a treadmill, walking and walking on a treadmill, cycling and cycling on a spin". And only distance could be set: "if you look at how Apple
sets up the workouts, you have the option of time or distance and so should we."

Pictures: `13-exercises-training`, `14-exercises-planning`, `15-a-15-minute-run`, `16-on-that-run`, `17-a-20-minute-swim`,
`18-planning-the-gym-bike`, `19-ipad-exercises`. A gym bike and a rowing boat need pictures of their own in the app's style.

# For whoever builds it

## Approaches

| | What it means | Trade-off |
|---|---|---|
| **Ironroad owns it, Hevy adds** (chosen) | A copy, then a merge by the table above | Most work: it must know what changed on each side |
| Copy once, then stop | The same copy and no merge | Simple, but nothing later in Hevy ever arrives |
| Leave it as it is | Hevy's copy with changed ones laid over it | No work, but Hevy still decides what is there |

For the screen, one shared screen was chosen over keeping TRAIN's big card above a shared list. Ollie found the two
versions side by side confusing, and wants one interface.

## What must hold

- **Build on what is there.** Each of Hevy's routines is kept under Hevy's own ID, as it was last taken. A routine changed
  here stays a row in `train_routine` that stands over it, as today. So every ID that a phone, a plan or a past workout
  holds goes on working. *(Settled in the build plan: simpler than turning every routine into the player's own row.)*
- **"Changed" is told apart by those two.** The kept copy against Hevy's new one shows a change there; the player's row
  shows a change here. A folder move counts separately from a change to the routine.
- **History stays joined.** Last done, last XP, offered weights and plans are found under Hevy's ID and title today, and
  must still be found.
- **Plans stay quiet.** After the first copy, no plan may say its routine has a newer version when nothing changed.
- **The limit of 100 routines** applies to making one, never to the copy or an update.
- **Older apps keep working,** on the iPhone and the Watch, until they are updated. Their folder IDs are numbers.
- **One player's library is theirs alone.** Only the owner's Hevy is read until friends can connect their own
  (`pl-hevy-per-user`).
- **The new controls follow TRAIN's switch.** Until a player may lift in TRAIN, which today is only the owner, planning
  shows them no New routine, move, delete or ready-made routines.
- **A way back.** Hevy's own saved copy is left as it was, so the previous server can go back in. The release is
  rehearsed on a copy of the live data: the list, last times, saved plans and the forecast made from them are the same
  before and after. Only the figures of routines not yet planned may move (Part 1, rule 8).
- **What a saved workout earns does not change,** and no saved workout is touched.

## Order

Part 1 first, then Part 2, each with its own release. They can be built side by side. The states left
undrawn here were drawn on the same day, `07` to `12`: what an update says, "Newer in Hevy" and its two versions, choosing a
folder, and a past swim in TRAIN. Nothing is built until Ollie has seen them.

**Build plans:** Part 1, `docs/superpowers/plans/2026-12-28-routine-library.md`. Part 2 is four releases in two plans:
`2026-12-28-exercises.md` (a time as well as a distance, then Exercises in TRAIN) and `2026-12-28-one-routine-screen.md`
(one screen, then Exercises in the week).

## Not in this

Sending anything to Hevy, updating by a timer, renaming a folder here, a list of deleted routines, supersets, and
changing routines on the Watch.

## Calls made without asking

- Updates run only when the button is pressed, so the list never moves by itself.
- A deleted routine is kept on the server, but there is no screen to bring it back after the six seconds.
- Run is on TRAIN only, because it starts a run there and then. *(Part 2 replaces it with "Exercises".)*
- A past lifting workout can be started from TRAIN. Until now only a routine could.
- Finishing one of two planned workouts leaves the other planned (Part 2, rule 2).
- Planning's XP uses the weights last lifted (Part 1, rule 8).
- A planned routine starts with the changes made for that day (Part 2, rule 3).

## Left to the builder

How the changes are stored and sent, whether one request serves both ways in, and how the screen is divided in code.
