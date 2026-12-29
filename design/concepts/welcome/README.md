# The first run, as approved

**Approved by Ollie on 26 December 2026.** Asked "Shall I build the app's first run to this
design?", Ollie answered "Yes, build it". Roadmap: `sh-welcome-frames`.

`approved-screens.png` shows every screen of the tappable mock-up Ollie saw, left to right:

1. The gate, the lift that becomes a level, the loot, the rest, saving your progress, the two words
   for Ollie.
2. Weight, Hevy, Hevy connected, Apple Health, alerts, the first session.
3. Home afterwards, no Hevy Pro, a refused key, Apple Health with nothing chosen, Home with no
   workout yet.

No new picture was drawn for it, so there are no prompts to file. Everything in it is artwork the
app already ships: the shut gate, the bench press, the lit casket, the lamp, potion and fragment, the
Energy boot and moon, the skill icons and the level-up parchment. The traveller is left out, because
AD-042's character is still waiting for its face.

The words are `FirstRunCopy` in `Apps/Shared/Orchestration/FirstRunContent.swift`. The picture's
Weigh-ins line is one draft old: the approved words are "Updates your weight".

## Where the app differs from the picture

- **"Ollie let me in"** sits under the two words. Apple's proof of who someone is works once, so a
  waiting player has to ask Apple again, and needs something to tap.
- **"I have a setup code"** sits under Apple's button and under "Ollie let me in", in the style of "I don't have
  Hevy Pro", and opens Settings › Connection at the code. Added on 28 December 2026 without a drawing, because
  nobody could get past the button without an Apple Account (`sh-first-run-on`).
- **The weight stops at 40 kg**, the lowest the server accepts. The mock-up went to 30.
- **The clock and alert on the drawn iPhone are in the game's font**, as the house rule on type
  requires. Only Sign in with Apple keeps Apple's own lettering, because it is Apple's button.
- **On an iPhone as short as an SE** the pictures are smaller, so the button always stays on the screen.

## See it

A debug build launched with `--ironroad-first-run` plays the whole thing with stand-ins for Apple,
Hevy and the server; add `--ironroad-first-run-step=weight` to start on one screen.
`IronroadFirstRunTests` walks it and keeps a picture of each screen.
