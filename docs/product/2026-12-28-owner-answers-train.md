# Ollie's answers about Train, 28 December 2026, evening

The questions were put to Ollie as below, each with two answers to choose from.

1. **Should you be able to delete a routine in Ironroad that came from Hevy?** "Yes, keep Delete": any routine can be deleted,
   wherever it came from, with a few seconds to undo. It goes from Ironroad, stays in Hevy and does not come back.
   The boards `RoutinePage` and `PadRoutine` say otherwise and are out of date on this.
2. **How should the stone that marks your next level come towards you on a run?** "Slower, further back": it stands behind the
   runners, on the ghosts' own scale. The line of `RunPass` that says "at the speed of the road" is out of date.
3. **If you finish a run on your Watch and no distance was measured, what should Save do?** "Ask for a distance first": Save stays
   grey until the crown has been turned to say how far. The board `WatchRunDoneAsk` stands. The plan
   `2026-12-28-exercises.md`, which saves such a workout and pays it by its time, does not. The iPhone's and iPad's boards
   (`RunDoneAsk`, `RowDoneAsk`, `PadRowDone`) ask in the same way, so the answer is taken for them too.
4. **Can releases go out before every built screen has been compared with its drawing?** "Yes, release now": comparing goes on
   beside a release, and faults are fixed in the next one.

Four more, later that evening, each asked beside a picture of the drawing and of the built screen:

5. **Setting up a run on the Watch: a button to choose a distance, a time or no target?** "Keep the button". The lines `crown` and
   `all-on-one` of `WatchRunSetUp` that say otherwise are out of date.
6. **A run with no target on the iPhone: what fills the page above START?** "Who to run with": the rows of `RunPick`, not the road of
   `RunPickNone`.
7. **How big should the exercise pictures be when swapping?** "Smaller and sharp": a size at which every drawn pixel is a whole number
   of the screen's. The same rule is taken for the exercise pictures of every other page, on iPhone and iPad.
8. **Should the exercise being replaced have a red Remove button?** "Keep Remove", while nothing of it has been logged.

Four more, asked without pictures:

9. **A gym bike that shows no distance: should Save work anyway?** "Save either way". Its XP never depends on the distance. Runs, walks and
   rows still ask for one first. The line `typed-if-no-machine` of `PadRideDone` is out of date; `RideDoneAsk` stands.
10. **Visitors after a gym workout, built but switched off.** "Names and art first": Ollie is brought names and pictures to choose from,
    then they are switched on. An exception, by Ollie's own choice, to "switched on by default".
11. **Should a personal best pay extra XP beside its rosette?** "Rosette only": XP stays tied to the work done. `pr-personal-record-bonus`
    is off the plan.
12. **Should gear wear out as it is used, and need repairing?** "Yes, it wears out": gear loses strength with use and is repaired at a
    campfire once the world opens. Its rules are still to be designed. No gear wears before it can be repaired.

13. **The longer prologue of the old plan, beside the welcome of four screens?** "No, the welcome is enough". The prologue is off the
    plan; the welcome is switched on with Sign in with Apple.
14. **Achievement points, beside the lamps?** "Yes, add points": each task is worth points towards a score. What the points are for is
    brought to Ollie before it is built.
15. **Should START lower the weight when a routine plans far more reps than last time?** "Offer the same weight as last time." So a
    weight last lifted for 8 is offered for a planned 20 as it is, and planning's XP is worked out from that same weight. This is how
    `LastTime.offeredWeights` works already; it is not a fault to mend.

Also asked for by Ollie, at 23:04: "Can we make a copy of Heavy's library of exercises so that when we're doing our own and me run them
natively, we have a copy of what exercises we want to add if we want to build our own routines, for example. We'll need to have a library
of options to build routines from." Built as the card `in-exercise-library`: names and muscles are kept, with Ironroad's own drawings,
and none of Hevy's pictures or instructions.

Asked whether Sign in with Apple should go live straight after the Train release, Ollie answered: "yes, release Sign in with Apple
straight after".

**Switched on by default.** In Ollie's words: "I really dislike doing all the work to merge and release things and have it switched
off and it be forgotten. So if it's merged and deployed, it should be switched on by default, and that applies to every feature.
Otherwise it's just going to get forgotten." So a part goes out on. What is not ready to be used is not merged yet. The world, fights
and shop stay closed until the 3D world is finished, which Ollie decided earlier.

**Losing a level gets its own page.** Two answers, the second in place of the first:

- 24 September 2026, "when a skill loses a level overnight, should there be a combined notification plus a card and a tile marker
  showing the old peak?": **"not built."** A drop stayed silent.
- 29 December 2026, 00:15, "Should losing a level get its own page, as big as gaining one?": **"Yes, losing a level should get its own
  page"**.

What was built for the second answer, on the card `sh-level-lost`. The details below were chosen while building; Ollie was asked only
the question above.

- iPhone, iPad and Watch each show it once, at the first opening after a level falls: what fell and to what, why, what wins it back, and
  what the total level fell by. Several levels share one page, the worst first. It has its own low sound and a dull haptic.
- Only levels that fall from 29 December 2026 on are told (`LevelFall.announcedFrom`), and on a device new to a player only from that day.
- A level that falls and is won back before the app is opened is told once, as both.
- What wins it back is the hardest of the last five sessions for that skill, scored again as the XP forecast scores a planned session, at
  normal Energy.
- There is still no push notification for a level lost. The warning before it falls is unchanged.
- "Level up!" is only for a level never reached before. One climbed back to says "Back to level 69".
- Power is judged by its own best, on the card `pr-power-best-level`. That best is not stored: the XP records are added up again in the
  order they happened. What an earlier result said does not change.
- "best 42" beside Power on Home and Skills is that same number: the most Power has been at one time. It is not what the skills' separate
  bests would come to, which were reached on different days. It shows only while Power is lower. A server that does not send it shows none.
- A level that rises beside the workout, as when its fading is undone, is judged by its own best too: "Back to level 30" when held before.
- The bests travel in a result only to an app that asks for them (`X-Ironroad-Outcome-Bests`): an older one refuses a result with a field
  it does not know, and the whole list with it.
- A skill's best goes by the same rule as Power's, on the card `pr-skill-best-held`. See "Two figures" below.
- With level-up notices off, a workout that lost a level and gained one says both, the loss first: "One down, one up".

**Two figures for a skill's best, and which is which.** Chosen while building `pr-skill-best-held` on 29 December 2026; Ollie was not
asked. A skill that fades from 49 and then earns enough to have reached 50 had it never faded has two "bests":

| In the code | What it is | In the example | What uses it |
|---|---|---|---|
| `BestsHeld`, `bestHeldLevel`, `best` | the highest level the skill has really stood at, at one moment | 49 | every word and picture that names a best: the skill's page, Skills, a result, a notice, the Log, a lamp, the levels-lost page, the widget, the Watch |
| `peakLevel` | the level all its earned and lamp XP comes to, as if none had faded | 50 | two rules: which gear may be worn (the closed world's locked paths ask the same way), and how far lost levels return at double XP |

- Why the words changed: "best 50" was never true, and reaching 50 for the first time then said "Back to level 50", which hid a real gain.
- Why the rules did not: moving them would take gear off some players and end double XP a level sooner. That is a change to the game, not
  to how it is told.
- Where a line states the rule, it gives the rule's number: "Double XP until Endurance is 50", without "again" for a level never held.
- The best held can also be the higher of the two. Double XP is worked out to fill the gap and no more, but a bonus weekend (1.5), the
  comeback bonus (2), a shake (1.1) and fresh legs (1.1) multiply it as well: 3.63 times at most. Past twice, a skill goes beyond what
  its own XP comes to. So the code never takes "at the rule's number" to mean "at its best": it reads the records of any skill that has
  ever faded. Where double XP has ended with levels still lost, the page says "No double XP", not "Nothing lost".
- Beside "PEAK 49, At peak" the page says "Double XP to 50, for faded XP", since "Double XP to 50" by itself gave no reason.
- Neither figure is stored. The best held comes from the same pass over the XP records that gives Power's best.
- `/skills` sends `bestHeldLevel` only to an app that asks (`X-Ironroad-Bests-Held`). Until the first answer that has it, the app names
  the older figure, as it did before: hiding a lost level would be worse.
- A result keeps what it said when it was made.

## The Watch says whose medal lost its place (29 December 2026)

Ollie was shown the Watch's medal page as drawn (A) and as built (B). B has two orange lines under the medal: "Your silver of 8 December is
bronze now, by 0:30". Asked which: **"B"**. The lines stay.

When first asked in words, Ollie said: "I don't know what you mean by your question. You have to show me." A question about a screen comes with
the two pictures, side by side.

## Routines are dragged into folders (29 December 2026)

Ollie: "if there is a routine that's outside of a folder, maybe it makes sense to be able to put it inside of a folder. And the modern way of
actually doing that is just holding on to the routine row and dragging it into a folder so it becomes within that."

- Hold a routine's row on the routines list and it lifts. The folders close up so that all of them can be seen, and the one under the finger
  lights up. Let go and the routine is in it. "+ New folder" and "No folder" take a routine too.
- "Move to a folder" stays at the foot of a routine's page, as the second way.
- It holds for every routine, the ready-made Push, Pull and Legs as well.

Asked "When a new player keeps one of the three, should the other two stay?": **"yes"**. Until now all three left the list as soon as the player
had a routine of their own, so putting Push in a folder would have lost Pull and Legs. Now each stays until the player deletes it. This takes
the place of "They leave once you have one of your own" in `docs/superpowers/specs/2026-12-27-train-in-ironroad-design.md`.

## Our own sessions merge without a review (29 December 2026)

The source is public and master is locked: every pull request asks for Ollie's review. Asked "May your own Claude sessions merge finished, tested
work into master without your review?": **"Yes, they may."** Anybody else's change still needs Ollie's yes.

## A walk is walked (29 December 2026)

Asked "Shall I draw your avatar a proper walk after version 61?": **"Yes"**, and then to start at once and not wait for the releases. The traveller and the
ghost have twelve walking drawings of their own on the road, outdoors and on a treadmill.
