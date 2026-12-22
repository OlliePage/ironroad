# The pixel traveller, 4 October 2026

Four pictures from the session in which Ollie set the rules for the traveller in today's app
(AD-042). They came from draft PR #288, which closed on 22 December 2026 without merging. Each
picture's exact prompt is in its `.prompt.txt`.

| File | What it is | Status |
|---|---|---|
| `51-ladder-v3.png` | The body at levels 1, 20, 40, 60, 80 and 99 in a loincloth with the Ironbound Barbell, plus a widget-size row | **Body and growth approved, face rejected** (AD-046, item R01) |
| `50-base-level1-loincloth.png` | The weedy level 1 body the ladder starts from | Starting point for the ladder; the same face, so not a likeness |
| `00-character-sheet.png` | The face and build the level 1 body was drawn from, kept so that picture's record is complete | Not approved: face rejected, trained body and clothes out of date |
| `sheet-widget-away.png` | The six away poses for the Skills widget: ready (0 to 1 days), restless (2 to 3), sits (4 to 6), pack off (7 to 13), fire (14 to 20), camped (21 or more) | **Poses approved on 4 October** (AD-042). The body, clothes and blue bar are out of date and are not approved |

On 19 October Ollie wrote of the ladder: "rejected. approved the body and growth, I dont like the
face. needs to look like me. I will provide reference photos later". Nobody should ask again: the
same record says no reminders.

The rules Ollie set on 4 October:

- One character on every surface of today's app: the camp traveller, drawn in pixels.
- His body follows each lifting skill separately in 20 stages, weedy at level 1 and almost
  comically large at 99.
- He wears only what the account has equipped.
- The realistic 3D traveller replaces him only when the 3D world ships.

## What stayed on the branches

Everything else is on two branches that must be kept, because this repository's records point at
them:

- `claude/ch-pixel-traveller-proof` (PR #288): the earlier ladders, the six poses as separate
  pictures, the program that builds the body and sets the face (`tools/character/pixel/`), and the
  proof in `design/reviews/2026-10-04-pixel-traveller-proof-v2/`. Its README, lines 486 to 488, is
  the only note on the body's licence: "MPFB-created characters and its bundled assets are CC0."
  Nobody has checked that claim since.
- `codex/ch-traveller-model-polish` (PR #303): the editable Blender model and `source_body.npz`,
  the 1.4 MB body that `tools/character/pixel/` reads. `tools/character/pixel/provenance.json`
  holds its commit, path and fingerprint. Ollie rejected every picture of this model on 19 October.
