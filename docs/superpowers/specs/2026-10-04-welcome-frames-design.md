# A welcome that shows rather than tells

**Date:** 2026-10-04. **Status:** brief; concept art not yet approved. **Roadmap:** `sh-welcome-frames`.
**Depends on:** the first-run work (PR #283), which holds the welcome's working steps, and the
pixel traveller (PR #288, AD-040), which holds the character and the earlier concept rounds.

## Why this exists

On 3 October Ollie asked for onboarding "so that new players don't hit a dead end". The first-run
spec (`docs/superpowers/specs/2026-10-03-first-run-and-truth-design.md` on PR #283) specified five
stone plates of text, and they were built. On 4 October Ollie rejected them:

> "welcome plate is not up to standard. we arent writing essays here. we show, don't tell. it needs
> to be visual, clear. you can have static screens/aniimatd screens the user taps through that
> explains what it is . we dont do text blocks of small writing."

The rejected screen is kept in `design/reviews/2026-10-04-welcome-rejected/`. Two rounds of
illustrated frames followed (`design/concepts/welcome/2026-10-04/` on PR #288). Ollie's verdict on
the second: "This needs more work. We can have it as a separate item." This is that item.

## Rules the frames must follow

- **Show, don't tell.** Full-screen illustrated frames, static or animated, that the player taps
  through, one idea each. At most a headline of a few words and one button per frame. No paragraphs,
  no small text. Show the mechanic happening (a lift turning into a level, a casket opening) rather
  than describing it.
- **One character (AD-040).** The camp traveller's face, bald head and short dark beard. A new
  player is level 1 in every skill, so he is weedy, in a loincloth with the Ironbound Barbell, and
  nothing else (no boots, armour or pack). Body reference:
  `design/concepts/character/2026-10-04-pixel-traveller/50-base-level1-loincloth.png`; range:
  `51-ladder-v3.png` (both on PR #288).
- **The shipped pixel shell** around the frames, and the app's own font for any words. Generated
  lettering is never shipped.
- **Concept art first.** Ollie approves the frames before any screen is built. Each drawing passes
  the art quality gate (correct anatomy, matches the style, readable at phone size) before he sees
  it, and is sent as an image file, not an HTML page.
- **No accessibility code** (repository rule, 4 October): only `.accessibilityIdentifier`.

## What the frames must get across

The working steps already exist on PR #283 and stay as they are; the frames replace only the text
plates around them.

| Beat | What the player sees happen | Working step behind it (PR #283) |
|---|---|---|
| 1 | Lifting in real life turns into a level-up | none |
| 2 | Levels earn loot (the approved casket opening) | none |
| 3 | Rest restores (Energy) | none |
| 4 | Paste the setup code to connect | the paste button and connect outcome, unchanged |
| 5 | Level-up alerts | the alert permission request |
| 6 | Apple Health | the single Health permission sheet |
| 7 | Ready: into Home | opens Home |

Already decided on PR #283: the welcome is skipped for installs that are already connected, can be
replayed from Settings, and leaving early never blocks the game. Setup-code format, validation,
Keychain storage and the server are unchanged; a link or QR code carrying a setup code needs Ollie's
approval (open on PR #283).

## What went wrong in rounds 1 and 2

- Round 1 (`v1-*`): the traveller's face and build varied between frames.
- Round 2 (`v2-*`): one traveller throughout, but drawn trained and in kit the account does not own,
  before AD-040 fixed that. Ollie judged the round as needing more work without naming specifics;
  ask him what fell short before drawing round 3 rather than guessing.

## Done when

1. Ollie approves a set of frames (round 3 or later), filed in `design/concepts/welcome/` with
   prompts and his verdict.
2. The frames replace the text plates on PR #283's welcome, reviewed side by side with the approved
   frames.
3. PR #283's UI test steps through the new welcome.
