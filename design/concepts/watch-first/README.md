# The Watch as the only device: the whole design

**What this is.** On 26 December 2026 Ollie asked for every Watch screen to be thought through "as if it were the only
surface that we were to use Iron Road on", because people leave their phones behind at the gym or on a run. This is that
design, screen by screen. Until 27 December it was only on [a private page](https://claude.ai/artifact/4EWDuojfLZpa1BfmpfkLwq);
this copy is for whoever builds next.

Ollie asked for it to be built as designed. Wording, order and figures in the drawings are Claude's proposals.

## Built, being built, and free

| Part of the design | Where it is |
|---|---|
| Boxes, lamps, gear, finds and "Same activity?" finish on the Watch. Runs, walks, hikes, swims and outdoor rides from Apple's Workout app are sent, or kept until there is signal. An old Energy reading stops counting after three days | **Live** since Server v42 and build 3611: [the design](../../../docs/superpowers/specs/2026-12-26-watch-first-release-design.md), [the Watch's key](../../../docs/superpowers/specs/2026-12-26-watch-key-design.md), [the plan](../../../docs/superpowers/plans/2026-12-26-watch-first-release.md), [the release](../../../docs/operations/2026-12-27-watch-by-itself-release.md) |
| Anything during a workout: the routine list or Train page, logging a set, last time's sets, rest, the run screen, finishing and discarding | **Belongs to Train in Ironroad**, card `sh-train-in-ironroad`, [pull request 445](https://github.com/OlliePage/ironroad/pull/445). Its design is newer and was drawn from screens Ollie supplied. **Where the two differ, follow that one** |
| The live centre cell of the honeycomb | Nobody is building it. Train in Ironroad also needs a place among the nine cells, so settle the two together |
| Choosing gear by turning the Crown | Nobody is building it |
| One notice per workout in place of one per skill | Nobody is building it. It changes what Ollie chose in September, so ask first |
| Home as three pages called You, one Log with Results inside it, Challenges as three pages, real switches in Settings, the "Next" slot on the face | Nobody is building them |
| Signing in on the Watch | Nobody is building it. It comes last |

Known differences from Train in Ironroad: here a lift is written to Hevy first, there Ironroad saves it itself and nothing
goes to Hevy. Here a run never taps the wrist, there the end of rest, a record and an overtake each do.

Hands-on testing waits until the building is finished (Ollie, 27 December 2026). What only a real Watch can show is in
[the phone-off test evening](../../../docs/superpowers/plans/2026-12-26-watch-phone-off-test-evening.md).

## The four moments

The iPhone app is a set of places you visit. A Watch is with you when the XP is earned, so each screen belongs to a moment.

### Before

![Before: the honeycomb, Train, dressing and using an item](before.jpg)

### During

![During: lifting, wrist down, resting and running](during.jpg)

### After

![After: the tally, the plate, the box and wearing the find](after.jpg)

### Between

![Between: the face, one notice, the lamp ritual and visitors](between.jpg)

## The same hands everywhere

| Do this | For |
|---|---|
| Turn the Crown | Choosing: a skill, a weight, a pair of gloves, a page. One click is one step |
| Tap | Anything harmless or that you can undo: log a set, open a box, wear a helmet, drink |
| Hold | Ending a session, throwing one away, rubbing a lamp. Gold fills the button, and lifting early cancels |
| Feel | A light click for a set logged. One tap when the rest you chose is up. The level-up haptics as they are |
| Pinch twice | Double Tap presses the gold button. On an Ultra, the Action button starts a session and then logs each set |
| Wrist down | Show what your hands need next. Hide XP |

## The other new screens

![Controls, an odd set, kept on this Watch, a run pays out, run with the wrist down, a Smart Stack card](other-new-screens.jpg)

## Every screen in turn

Of the 35 places Ironroad appears on the Watch, six stay, 18 change, ten merge into something better and one goes. The
pictures marked Today are from 26 December, before the first release.

![First run, honeycomb, the strip and Home](screens-getting-in.jpg)
![Skills, skill, log, workout, exercise, set and the question](screens-training.jpg)
![Results, a result, the plate and notices](screens-result.jpg)
![Inventory, gear, item, equipment, finds and the lamp](screens-things.jpg)
![Challenges, Energy, recovery, Kinetics, resources and forecast](screens-goals.jpg)
![Settings, connection, what is new and the slots on the face](screens-settings-and-face.jpg)

## What stays off the Watch

- **Building a week's plan.** Searching and editing routines is phone work. The Watch shows today.
- **The full achievements book, item log and Wiki.** Browsing for its own sake, two rows at a time.
- **Selling, dropping, mixing and deleting.** Rare, sometimes permanent, and easy to press by mistake.
- **Suggested weights, pace alerts, streaks and rings.** They break rules already settled.
- **The map and fights,** until they open on the iPhone.

## About the pictures

Drawn at the 46 mm size with sample numbers, using the game's own art and typeface. They have not been tried on a real Watch
or at 40 mm. They are not the approved look for fights or characters: `design/style/` stays the authority. The honeycomb
keeps its shape, size and stone, because Ollie has corrected changes to it twice.
