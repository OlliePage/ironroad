# Retro: from "the collection log" to exercise pictures in the app (22–23 Sep 2026)

## What was asked, and where it ended

Ollie asked for a demo-able pick from the tech tree. The collection log was
chosen, and mockups of it prompted a better question: what the collection log
is for at all, measured against Old School RuneScape. The session ended with a
clearer product split and a small shipped-to-branch slice: pixel-art pictures
for the 13 exercises Ollie has logged since joining Ironroad, showing beside
each exercise in the Adventure Log.

- **Decided.** `docs/product/2026-09-22-collections-achievements-and-quests.md`
  (on PR #122) splits four things: the collection log is items, as in OSRS;
  records and lifetime counts ("your bench press count is 512") live inside
  each skill; achievements hold diaries, strength standards and fight tasks;
  quests stay as the short-lived notice board. Tech tree: `it-collection-log`
  re-briefed, `sh-skill-records`, `it-achievements` and
  `ch-exercise-pictures` added.
- **Designed.** Concept screens on the Design canvas
  (https://claude.ai/artifact/HV95SKUpQ78Pmhpc2DMmqN) built from the app's own
  font, palette and art; renders in `design/concepts/records/`.
- **Built.** 13 generated exercise pictures approved by Ollie, an asset
  catalogue, a Hevy-template-ID lookup, and the Adventure Log row and exercise
  page using them. 390 iPhone app tests pass on `claude/exercise-pictures`;
  the art validator passes.
- **Not done.** Not merged and not installed on the phone (Ollie asked to stop
  at a draft PR). One Python check out of 1,065 failed in a run on this
  branch and was not yet diagnosed when the session stopped; a second run was
  still going.

## What went well

- **Designing from the real app.** Mockups used the actual RuneScape font,
  colour constants from `IronroadStyle.swift`, the gate backdrop and the skill
  icons, so they read as Ironroad rather than a generic game UI.
- **Proving a direction with one example.** One generated bench press settled
  "buy GymVisual or draw our own" in twelve minutes; GymVisual would have cost
  about $150 and broken the look.
- **The style reference held.** Using the approved bench press as the reference
  for every later picture kept 13 images consistent; only one (the first
  deadlift) needed redrawing.
- **Hevy's CSV export** answered two questions without any credential: which
  exercises to draw, and that history reaches back to 7 Mar 2022 (so lifetime
  counts cover about four and a half years, not ten).

## What went wrong, and what it cost

- **Built the spec's definition without checking it against the game.** The
  first mockups followed the app spec's "collection log = per-movement PR
  book". Ollie had to bring OSRS screenshots to show that the log is items.
  Cost: one round of mockups. Lesson: when a feature borrows an OSRS name,
  check what the OSRS feature does before designing to our spec's wording.
- **A weapon used as an exercise icon.** The bench press screen reused the
  Ironbound Barbell item art. Lesson: an in-game item never stands in for a
  real-world movement.
- **Promised a script that needed a key nobody had to hand.** The read key
  lives only in Fly secrets and the phone's Keychain, and Ollie had no setup
  code. Two round trips were lost before switching to the Hevy export, which
  needed no credential. Lesson: check the credential exists before asking the
  operator to run something that needs it.
- **Art validator run late.** `tools/art/validate_art.py` wants a prompt
  sidecar per concept PNG; running it only at the end meant 28 breaches to fix.
  Run it the moment generated images land in `design/concepts/`.

## Snags worth remembering

- The app's `runescape_uf.ttf` is rejected by Chrome's font sanitiser; a
  fontTools re-save to woff2 loads everywhere. Web mockups must use the woff2.
- `codex exec -i a.png -i b.png "prompt"` swallows the prompt as an image path
  and then waits on stdin. Use `--image a.png,b.png -` with the prompt on stdin.
- Codex's built-in `image_gen` needs no API key when signed in with ChatGPT;
  one image took 12 minutes cold, four took about four minutes.
- Generated "pixel art" sits on flat black and off-grid; the cleaner
  (`tools/art/clean_exercise_picture.py`) removes large black regions,
  including ones enclosed by limbs, and snaps to 64 x 64.
- Headless Chrome screenshots hang unless bounded (`perl -e 'alarm 40; exec'`).
- Pushing needs the roadmap graph to move in the same push, and the live
  preview artifact is republished by other sessions too: compare node sets
  against the live copy before republishing.
- The phone updater installs master only, so a feature that must reach the
  phone needs its own mergeable branch; PR #122 carries an unfinished claim
  and cannot merge.

## Next

1. Diagnose the one failing Python check, then merge `claude/exercise-pictures`
   and run `make update` to put the pictures on Ollie's iPhone.
2. Build `sh-skill-records` (per-skill lifts, lifetime counts, count lines) on
   PR #122, reading full Hevy history for counts only.
3. `claude/skill-records` holds a local rebase onto master that was not pushed;
   its remote copy is the pre-rebase history and loses nothing.
