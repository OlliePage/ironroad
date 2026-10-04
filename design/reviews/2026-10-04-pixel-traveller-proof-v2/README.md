# Pixel traveller proof, version 2: a MakeHuman body (4 October 2026)

Roadmap node `ch-pixel-traveller-proof`; decision AD-040. The question is
unchanged from the first proof (`../2026-10-04-pixel-traveller-proof/`):
can a 3D body whose every lifting skill grows only its own muscles, rendered
as pixel art, stand beside the approved ladder
(`design/concepts/character/2026-10-04-pixel-traveller/51-ladder-v3.png`)?
Version 1 proved the method on a faceless mannequin. This version rebuilds it
on a professionally made human body, MakeHuman, through its Blender plugin
MPFB 2.

## Verdict

It is now recognisably the approved traveller, and the per-muscle machinery
holds. The same bald, short-bearded, frowning man appears at every level and
in both poses; level 1 is starved, with ribs and collarbones showing; level 99
is comically big; biceps alone and legs alone each change only their own part
of him; and the pose sheet shows the identical body sitting cross-legged with
no extra modelling. At widget size (150 px) the figures read as the ladder's
widget row does, and at 64 px the stages are still told apart.

It is not yet as good as the approved art, and the gap is in finish rather
than in method. Beside the ladder at full size, the higher levels look
inflated where the approved man looks sculpted: his muscles are drawn as
crisp, individually lit shapes, while mine are softer forms with drawn grooves
between them. My level 99 is also about 10 to 20 % narrower than the approved
level 99 at widget size. The fist around the barbell grip reads as a brown
lump rather than fingers wrapped round a leather grip, and the loincloth's
knot is a small tab where the approved one is a bow with hanging tails. I
would show this to Ollie as a convincing proof that the route works and that
the character survives it, not as finished art.

## The sheets

- `ladder.png`: levels 1, 20, 40, 60, 80 and 99 (every skill at that level),
  on the same canvas, positions and scale as `51-ladder-v3.png`, so the two
  can be flicked between. Large figures are 190 px enlarged x3 (570 px; the
  ladder's are 571 px); the widget row is 150 px at true size.
- `comparison.png`: approved level 1 | all level 1 | biceps 99 only | legs 99
  only (quads, hamstrings, glutes, calves) | Ollie's account (biceps 40, back
  30, chest, shoulders, triceps and forearms 25, legs 20) | every skill 99 |
  approved level 99, at the same scale as the ladder's large figures.
- `comparison-widget-size.png`: the same cases in true pixels at 150 px,
  beside the ladder's own widget figures (152 px), and at 64 px.
- `pose.png`: Ollie's account standing and seated cross-legged, large and at
  widget size. The seated pose is MPFB's rig driven by a pose written in
  MPFB's own pose format (`poses/pose-seated.mpfb.json`; standing is
  `poses/pose-standing.mpfb.json`), so it loads in MPFB's pose library too.

## How it is built

MakeHuman supplies the body: a male base at minimum muscle and low weight
(the weedy level 1), with a few of its own shape targets to match the
character sheet (a rounder, square-jawed head, larger ears, a lower brow line,
narrower shoulders and hips, slightly shorter legs). A short Blender script
(`tools/character/pixel/mpfb_build.py`) exports, once, everything the rest
needs: the base mesh, MakeHuman's strongest muscle build as a difference from
the base, every per-region muscle target, the default rig's skin weights and
the bone matrices of the two poses. Everything after that is numpy and runs
in about a second per figure, so iterating never reopens Blender.

Each of the ten skills owns one region of the body, a soft partition taken
from the rig's skin weights with front/back splits, so neighbouring muscles
blend without seams. A skill's growth at its stage weight is that region's
share of four things: MakeHuman's muscle build (anatomical definition), a
sculpted mass for the comic top stages (columns along the arm and leg bones,
rounded masses on the torso), MakeHuman's own target for that muscle, and that
target's weedy twin, which fades out over the first five stages.

| Skill | Region | MakeHuman target used |
|---|---|---|
| Chest | front of the torso above the pecs' lower edge, half the abdomen | `torso-muscle-pectoral` |
| Back | back and flanks of the torso, lower neck (trapezius), half the abdomen | `torso-muscle-dorsi` |
| Shoulders | shoulder bones and the top of the upper arm (deltoid cap) | `l/r-upperarm-shoulder-muscle` |
| Biceps | front half of the upper arm below the deltoid | `l/r-upperarm-muscle` (front) |
| Triceps | back half of the upper arm below the deltoid | `l/r-upperarm-muscle` (back) |
| Forearms | forearms and hands | `l/r-lowerarm-muscle` |
| Quads | front of the thighs, sides of the hips | `l/r-upperleg-muscle` (front) |
| Hamstrings | back of the thighs | `l/r-upperleg-muscle` (back) |
| Glutes | where MakeHuman's buttock target acts, sides of the hips | `buttocks-volume` |
| Calves | lower legs and feet | `l/r-lowerleg-muscle` |

The abdomen is shared by chest and back because no skill trains it alone. The
head and upper neck never grow, so the face is the same at every level.

The pixel finish (`mpfb_render.py`) keeps version 1's renderer (a numpy
z-buffer at 4x, reduced by majority vote, mapped to the ladder's own 16
colours, dark warm-brown outline) and adds: five light bands from the upper
left on softened normals; shading in the valleys between grown muscles; a
one-band groove where two grown muscle regions meet; lines a pixel artist
draws (ribs, collarbones and sternum that fade as the chest grows, pec line,
abs and quad lines that appear with it); and the face painted per sample from
its own landmarks: a dark beard following the jaw with the mouth showing, two
eyes with a light fleck, heavy frowning brows, the nose's shadowed side. The
head is drawn 1.36 times life size, hands 1.22 and feet 1.12, the pixel-art
convention that lets a face read at widget size. Blender's own renderers were
not needed; the numpy route is byte-reproducible by construction.

## Isolation (`isolation.json`)

Each skill was taken from level 1 to 99 alone and every vertex's movement
measured. The gate is 0.5 mm outside the skill's region.

| Skill | Outside its region | Largest movement inside | In the blend band (owner under half) | Posed, outside its region |
|---|---|---|---|---|
| Chest | 0.0 mm | 141 mm | 60 mm | 0.0 mm |
| Back | 0.0 mm | 218 mm | 86 mm | 67 mm |
| Shoulders | 0.0 mm | 153 mm | 75 mm | 67 mm |
| Biceps | 0.0 mm | 120 mm | 43 mm | 33 mm |
| Triceps | 0.0 mm | 153 mm | 62 mm | 33 mm |
| Forearms | 0.0 mm | 123 mm | 48 mm | 0.0 mm |
| Quads | 0.0 mm | 157 mm | 38 mm | 0.0 mm |
| Hamstrings | 0.0 mm | 140 mm | 31 mm | 0.0 mm |
| Glutes | 0.0 mm | 100 mm | 26 mm | 0.0 mm |
| Calves | 0.0 mm | 106 mm | 29 mm | 0.0 mm |

Every skill passes the gate in body shape: nothing outside its region moves
at all. Two things deserve stating plainly rather than hiding in that zero.

First, where two regions meet they blend over a few centimetres, and a vertex
there belongs partly to both, so it moves with either (the fourth column).
That band is what stops a seam appearing between, say, a level-99 biceps and
a level-1 triceps; it is intended, and it is where a real muscle's edge sits.

Second, the standing pose itself responds to size, which moves vertices
outside a skill's region once posed (the last column). As back and shoulders
grow the arms open by up to 14 degrees and the shoulders lose their weedy
slump, as a heavily built man's arms cannot hang flat against his lats; biceps
and triceps contribute half as much. That moves the forearms and hands by up
to 67 mm for back or shoulders at 99, a change of pose, not of shape. If Ollie
prefers strict posed isolation, a fixed arm angle removes it at the cost of
level 1's arms hanging a little wide or level 99's arms pressing into his
sides. Hands also grow with forearms and feet with calves, but both lie inside
those regions, so they move nothing else.

## Widget-size measurements (150 px renders, the ladder's 152 to 154 px widget figures)

Silhouette width in pixels at fractions of the figure's height (barbell
excluded from these rows):

| Figure | 25 % (shoulders) | 30 % | 35 % (upper arms) | 40 % |
|---|---|---|---|---|
| Approved level 1 | 40 | 43 | 46 | 51 |
| All level 1 | 34 | 38 | 42 | 46 |
| Ollie's account | 42 | 46 | 50 | 54 |
| All 99 | 66 | 64 | 78 | 82 |
| Approved level 99 | 81 | 85 | 88 | 95 |

Ollie's account is about 8 px wider than level 1 through the shoulders and
arms, a difference visible side by side; level 99 is 85 to 90 % of the
approved level 99's width.

## Round log

1. First MakeHuman render through the new pipeline: flat lighting, egg-shaped head, barbell a blob, balloon thighs at 99.
2. Five light bands from the upper left; still a flat torso and closed-looking eyes.
3. Face painted per sample, MakeHuman head and frame targets, ribs, larger hands and feet, the fist's curl sign fixed: level 1 close to the approved.
4. Level 99 mass rebuilt as columns along the bones plus a deltoid cap: a bodybuilder instead of balloons.
5. Valley shading and grooves between grown muscles; wrapped grip and loop; silver plates.
6. Beard reshaped and darkened, stance narrowed, plate colours from the ladder's palette, grooves softened to one band.
7. MakeHuman's definition balanced against the sculpted mass; arms closer to the body.
8. Seated cross-legged pose built on MPFB's rig, barbell across the lap.
9. Face landmarks read from the mesh; beard follows the jaw with the mouth showing; bigger ears; frowning brow; lower cranium.
10. MakeHuman's weight-macro fat kept off the trained belly; pec and abs lines; abs blocks lit on top and shaded below.
11. Softened normals so bands follow big forms; shorter legs and a larger head for the approved art's sturdier proportions; early stages more visible.
12. Level 99 widened toward the approved silhouette, arms brought in, barbell straightened so level 1's plates stay on the canvas.

## Reproduce

See `tools/character/pixel/README.md` for the exact Blender command (always
with `BLENDER_USER_RESOURCES` pointing at the isolated MPFB profile on the
SSD). Two independent Blender exports were array-identical, and the four
sheets rendered from them byte-identical.

Licence: MPFB-created characters and its bundled assets are CC0. Only the
rendered images and the two pose files are committed; the exported body
(1.3 MB) is rebuilt from MakeHuman in a few seconds.

## What remains for the full build

1. **Finish at the top stages.** The biggest gap. Either hand-sculpt the
   level-99 muscle shapes in Blender as one corrective target per skill
   (replacing the procedural mass, so they read sculpted rather than
   inflated), or draw more of the definition the way the approved art does:
   per-muscle lit shapes and separations keyed to each skill's stage. A few
   days of sculpting plus review.
2. **Hands and kit.** A modelled fist round the grip, the leather wrap and
   loop as one object, and a proper knotted bow with tails: two to three days.
3. **Width at 99.** Another 15 % across shoulders and arms without losing the
   separations: a day, once item 1 decides how mass is authored.
4. **The six widget poses and sleeping pose** in MPFB's pose format, each with
   the kit refitted: the seated pose here took under an hour, so about two
   days for all of them.
5. **Baking for the widget and Watch**, unchanged from version 1's estimate:
   ten muscles at 20 stages cannot be pre-rendered as combinations, so the
   figure is rendered when a level changes (server or phone) or the renderer
   is ported. One to two weeks.
