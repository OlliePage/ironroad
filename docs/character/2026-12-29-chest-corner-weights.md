# The chest's top corners belong to the arms

Measured on 29 December 2026 on `claude/ch-walk-arms`, while the arms were made to
swing in the walk. This is the brief for the card `ch-chest-corner-weights`.

## What is wrong

The body rests with its arms 45° from its sides. When an upper arm comes down, the
top corner of the chest goes with it: the bare chest narrows and tears at the
shoulder, and the chest folds into itself or comes through a garment.

The skin weights cause it. `_compute_skin_weights` in
`tools/character/ironroad_character/body.py` gives each corner of the skin to the
nearest bone, over 3 cm (`skin_sigma`). The shoulder joint is at x = 0.03 m and the
upper arm's at x = 0.20 m. The shoulder's weight stops 6 cm from its bone
(`shoulder_cutoff`), so between the two the chest has only the spine and the upper
arm to follow.

## Which vertices

In primitive 0 of `assets/character/body/base_body.glb`, on the left:

- `upper_arm_L` moves 403 vertices by more than 0.05, from x = 0.09 to 0.48 m and
  y = 1.18 to 1.49 m. **156 of them lie inside x = 0.17 m, on the chest, with a
  weight of up to 1.0. These are the ones to mend.**
- `shoulder_L` moves 42 vertices, none further out than x = 0.07 m, by up to 0.89.

The right side was not listed. The body is built to be symmetrical (T-BDY-04).

## What was measured

The longest crossing at the chest, in millimetres. The contract allows 50
(T-ANM-07), and does not judge skin within 25 cm of the upper arm's joint, so the
look was judged by eye. Four builds (untrained, heaviest, leanest, one between),
no stoop. The upper arm comes down by the angle in the first column and the forearm
by the rest of 35°.

| Upper arm down | Longest crossing found | Checked | Look |
|---|---|---|---|
| 12° | 170 bare, leanest; 79 in the brigandine with a spear, leanest | everything | natural from the side |
| 15° | 64 in the brigandine, heaviest | with the arms free only | best close up |
| 18° | 57 in the brigandine, between | stopped at this fault | not drawn |
| 20° | 58 in the brigandine, heaviest | stopped at this fault | not drawn |
| 21° | 51 in the brigandine with a spear, between | stopped at this fault | not drawn |
| 24° | 54 in the brigandine, between | stopped at this fault | not drawn |
| 28° | 50 in the brigandine, between | everything, 8 frames | corners visibly torn |
| 32° | 44 in the brigandine, heaviest | everything, 8 frames | corners visibly torn |

"Everything" is the bare body, the brigandine and the cuirass, with and without a
spear; at 12° the tunic too. Turning the upper arm about its own length made it
worse. So did most tries at holding the arms a little further forward or back.

## What must hold afterwards

1. With the arms at a natural angle, nothing crosses by more than 50 mm in any
   build: bare, in each garment, with and without a weapon.
2. The bare chest keeps its width and its top corners, seen from the front, the
   back and the side, in all four builds.
3. The other 14 clips are unchanged, but for the next point.
4. `idle_stand` holds its arms at the walk's angle and no longer at 45°, so that
   they do not rise when the traveller stops. The camp clips that start or end in
   `idle_stand` must follow it (T-ANM-03), and the guard in a fight is looked at
   again.
5. The garments take their weights from the body (`wrap.py`), so they are built
   again with it, with the pinned packages, and so are their manifests.

Then the arms of `claude/ch-walk-arms` get their final angle.
