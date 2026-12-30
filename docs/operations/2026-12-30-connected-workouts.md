# Follow a workout after Save

The appraisal asks whether a player can always find their workout. Use the phone tests below with the [practice rig](qa-rig.md). Each journey needs its own practice player, store and workout history. Record only after setup. A practice recording can show an animation, but only the practice server can confirm what was paid.

## Two journeys through the existing app

- **Outdoor run** · Use the moving location option with `TrainRunTests/testARealRunIsKeptAndPaid`. Pause, resume and reopen during the run. Stop the practice server before finishing. Look for XP waiting. Restore the server and let every skill finish. The button occupies space before the player can use it, so its action identifier follows the same readiness condition as the visible button. Let the forge play to View rewards. Return through Done to Train, Home, the Adventure Log and Skills.
- **Legs A** · Use `r-legs-a` with `IronroadJourneyTests/testALiftFromStartToPaid`. Correct a set, remove and restore it, then compare the pre-save estimate with the completed result. After Done, reopen the app and check for a repeated result. Check the record again after sending a matching Hevy copy.

## Who decides what was earned?

1. The existing recorder keeps the draft. The app displays the award. Neither the camera nor the test chooses the outcome.
2. When the offer appears, open the chest and collect it. Pass the observed choice to the practice controller. Other tests can omit this check.
3. The controller finds the one new workout on that account and compares its ID with the bundles from `/drops`. It expects exactly one opened bundle if the app offered one, otherwise none. It refuses an ambiguous workout, an unopened or duplicate bundle, or a missing match on a full page where older bundles might be hidden.
4. The controller checks the skill gain against the displayed whole XP within the existing rounding tolerance. It also checks total level and the number of workouts. A missing offer and an extra offer are both failures. A run without a drop cannot demonstrate the opening animation.

## Keep the next experiment separate

Try showing a previous set alongside the next planned set. Keep the routine prescription intact. Read a confirmed set from this player's history for the matching exercise and show which session it came from. If it cannot be matched, leave the plan alone. Keep the XP breakdown and earned reward available. Use the existing exercise illustrations, equipment and character art.

On the iPad, leave Start available while Watch status is unknown. A status message needs evidence from the paired Watch. Check the recording owner, rest cue, hand-off after a disconnect and award count on physical devices before promising that behaviour. A simulator result does not establish any of those radio or haptic behaviours.

## What happened on 30 December

These are observations from isolated iPhone 17 simulator sessions, not expected constants for future tests.

| Session | Phone | Practice server | End of the journey |
| --- | --- | --- | --- |
| Outdoor run with simulated movement | 0.34 km, 2,134 XP | One outing, 2,134.4 XP gained | The forge carried progress forward. The chest held a Moor Palette Fragment. Take all, Done, Train, Home, Log and Skills followed. |
| Legs A | 10,004 XP | One lift, 10,004 XP gained | No chest. The result stayed dismissed after reopening. A duplicate from Hevy added no workout or XP. |

The second test then deliberately deleted its practice lift, verified the gain returned to zero and checked the Hevy switch in both directions. Those are separate rig checks after the player journey.
