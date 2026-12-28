---
source: "direct"
project: "ironroad"
tags: [agent-output]
---

# Training in Ironroad: the design

Nothing is built. This is a design for logging workouts in Ironroad itself, on iPhone, Watch and iPad. It is one log for every app: workouts from Hevy and Apple Health keep arriving, such as a swim recorded on the Watch, and pay the same XP.

- Screens you can play with: https://claude.ai/artifact/SVHzxQ8PJ5HyLCqJKuoeh9
- Draft pull request with the pictures and the written design: https://github.com/OlliePage/ironroad/pull/445

## What it does

- **Lifting.** Every set has its own row and a lettered block that opens the set types. A set table like Hevy's. Under the current set, each rep shows the XP it pays, and tapping the rep you stopped on logs the set.
- **Records.** One line: a rosette, which record it is, and the figure.
- **Levels.** XP gathers during the workout. Levels land only when you save, so a discarded workout takes nothing back.
- **Rest.** A road that brightens from night to full daylight, with your next set ready to log. Each rest shows one line: your own note, something from your history, or a fact about the muscle.
- **Running.** Pick who to run with, or set a pace, and they run beside you with their name overhead. A strip shows the whole run and where levels will come. You can switch to a map or plain numbers. Pausing stops your ghost as well, and finishing shows your whole route before you save. The locked phone shows one panel that updates itself.
- **Watch.** The full workout, built from your screens: routines, sets, rest, finish and discard.
- **iPad.** The same workout with more room, laid out like the iPad app that went live today. A run has a corner map and the same three views as the iPhone.

## What to know

- The screens use the game's existing art, plus small pieces made in code. No new painted art could be made.
- The Watch counting reps for you is drawn as a later idea and unproven.
- The Watch work happening elsewhere could not be read, so the Watch screens need checking against it.
- The muscle facts drawn are examples. Each would need a source before going in the app.
- A current rule stops any screen naming an exercise as something to do. Workout screens would need an exception.

## Your decision

Whether to build it. The recommended start is lifting on the iPhone: log, rest, save, and levels at the end.
