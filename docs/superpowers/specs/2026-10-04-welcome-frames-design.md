# A welcome that shows rather than tells

**Date:** 4 October 2026, corrected 22 December 2026. **Status:** approved by Ollie on 26 December 2026
and built, but closed at launch until friends can sign in. The approved screens and words are in
[`design/concepts/welcome/`](../../../design/concepts/welcome/README.md); where this page differs, they win.
**Roadmap:** `sh-welcome-frames`.

This is the one page about the welcome. It comes from draft PR #314, with the useful parts of PR
#283's design. Both drafts closed on 22 December without merging, and their branches stay:
`claude/sh-first-run-truth` (#283) holds working welcome steps, `claude/ch-pixel-traveller-proof`
(#288) the earlier drawings.

## Why this exists

On 3 October Ollie asked for onboarding "so that new players don't hit a dead end". The first design
specified five stone plates of text, and they were built. On 4 October Ollie rejected them:

> "welcome plate is not up to standard. we arent writing essays here. we show, don't tell. it needs
> to be visual, clear. you can have static screens/aniimatd screens the user taps through that
> explains what it is . we dont do text blocks of small writing."

Illustrated rounds followed. Ollie on the second: "This needs more work. We can have it as a separate
item." The fourth was rejected on 19 October (AD-046, item W01), and that record adds: no further
drawing, no integration and no reminders. Ollie raised it again on 26 December 2026, asking for an
onboarding that "showcases the app", and approved the screens now being built.

## Rules the frames must follow

- **Show, don't tell.** Full-screen illustrated frames, still or animated, that the player taps
  through, one idea each. At most a headline of a few words and one button per frame. No paragraphs
  and no small text. Show the thing happening (a lift turning into a level, a casket opening) rather
  than describing it.
- **One character (AD-042).** A new player is level 1 in every skill, so the traveller is weedy, in a
  loincloth, wearing only what the account has equipped. Body:
  `design/concepts/character/2026-10-04-pixel-traveller/`. His face must come to look like Ollie,
  which waits for photos Ollie said they would provide later. Do not ask for them again.
- **The shipped pixel shell** around the frames, and the app's own font for any words. Generated
  lettering is never shipped.
- **Pictures first.** Ollie approves the frames before any screen is built. Each drawing passes the
  art quality gate (correct anatomy, matches the style, readable at phone size) before Ollie sees
  it, and is sent as an image file, not a web page.
- **No accessibility code** (repository rule, 4 October): only `.accessibilityIdentifier`.

## What the frames must get across

| Beat | What the player sees happen | Working step behind it |
|---|---|---|
| 1 | Lifting in real life turns into a level-up | none |
| 2 | Levels earn loot (the approved casket opening) | none |
| 3 | Rest restores (Energy) | none |
| 4 | Sign in with Apple | the sign-in screen of `pl-auth` |
| 5 | Level-up alerts | the alert permission request |
| 6 | Apple Health | one Health permission sheet |
| 7 | Ready: into Home | opens Home |

Beat 4 used to be "paste the setup code". On 22 December Ollie chose "Friends sign in with Apple, not
with an invite code" (`docs/product/2026-12-22-owner-answers.md`), so a new friend never sees a code.
Setup codes stay for Ollie's own install and the test server, and the earlier question about putting
one in a link or QR code no longer matters here.

## How the working steps behave

Settled in PR #283's design, and still wanted whatever the pictures become:

- The welcome is skipped for installs that are already connected, can be replayed from Settings, and
  leaving it early never blocks the game.
- **Apple Health asks once.** Four switches, all off to begin with (recorded activity, mindful
  minutes, sleep, weigh-ins), then one combined request, so Apple shows a single sheet instead of four.
  They were to start on until 22 December (D32): choosing for the player would not count as consent, and
  the privacy policy says they start off.
- **Alerts are asked for once**, and the step is skipped when permission is already decided. Today
  they are asked for only from a button in Settings (`Apps/iOS/SettingsScreen.swift`).
- **It says whether Hevy is linked**, from the existing source-status call.

These three asks don't need a picture. They belong to `sh-onboarding`, the card the friends' build
waits for.

## Done when

1. Ollie approves a set of frames, filed in `design/concepts/welcome/` with their prompts and
   Ollie's verdict.
2. The welcome matches the approved frames, reviewed side by side.
3. A UI test steps through it.
