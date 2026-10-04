# Retro: lamp ritual redesign (3–4 October 2026)

## What was asked

A TestFlight tester on build 3557 said rubbing a lamp "looks like a form". Ollie asked for a new flow of screens that makes rubbing a lamp feel like a game moment, on the iPhone and on the Watch, with the Watch passing its rub to the iPhone because only the iPhone holds the server key. The same session also fixed item proportions in inventory slots (PR #280, merged).

## Where it ended

Draft PR OlliePage/ironroad#281 (branch `claude/lamp-ritual-design`, worktree `it-lamp-ritual`) holds the whole ritual: the skill chooser, hold-to-rub, the light reveal, the result card, the failure screens, and the Watch version that relays through the iPhone. It runs in the simulator on iPhone and Watch. It has not been tried on a physical phone or a paired Watch, and Ollie has not yet accepted it.

When Ollie drove it in the simulator on 4 October he raised two problems, both still open:

1. **The header overlaps the frame.** "Lesser Lamp" and Done sit on the bronze rail painted into the stone background. Cause: the header is placed 1 pt below the safe area, but the background plate starts 10 pt above the safe area, so its top rail runs straight through the header line (`PhoneLampRitualScreen.swift` `header`, and `PhoneLampRitualStoneBackdrop.plate`). The fix is to push the header below the rail and inside its side rails, then compare a fresh capture against frame 2.
2. **The "Waiting for the road to answer…" panel feels like a loading screen.** It shows while the server confirms the rub. Ollie proposed applying the result instantly, because the payout is predictable, and confirming with the server in the background. This reverses spec decision 10 and the "Pending, then the reveal" step, so it needs his ruling before it is built (see the handover).

## What went well

- The pure flow logic (the reducer, the hold gate, the single spend owner) was settled early and survived every visual rework untouched. The rework only changed views.
- Reviews after each step caught several real money-safety faults before Ollie saw anything, for example a stale result shown after a failed send and a Watch retry that could have lost track of a rub.
- A dedicated simulator stopped the Rhythm session and this one fighting over the same device.

## What went wrong, and what it cost

- **The first screens copied the wrong source.** The plan described screens in prose drawn from an early storyboard, not from the renders Ollie approved. He rejected the first build, and four rework steps followed. Lesson: when a design is approved as images, the plan must name those images as the authority and every screen task must end with a side-by-side capture.
- **The time taken.** Ollie called the elapsed time extraordinary. Fine-grained review rounds on visual work cost hours for small gains. Lesson: on visual tasks, put a rough build in front of Ollie in the simulator early, and save formal reviews for the money-safety code.
- **A design choice the renders never showed.** The waiting panel came from the spec's safety rule, not from the approved images, and nobody asked Ollie how it should feel. Lesson: any screen state that is not in the approved renders gets shown to Ollie before it is polished.
- **The header overlap was missed** because the side-by-side comparisons were judged at thumbnail size. Lesson: compare at full size around the edges, where baked artwork meets native controls.
- **The accessibility rule arrived mid-build** (OlliePage/ironroad#287). Work was removed and kept in `migrate_accessibility/lamp-ritual/`, at the cost of some rework.
