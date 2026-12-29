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
- With level-up notices off, a workout that lost a level and gained one says both, the loss first: "One down, one up".
