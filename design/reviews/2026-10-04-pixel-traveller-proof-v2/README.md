# Pixel traveller proof, version 2: a MakeHuman body (4 October 2026)

Roadmap node `ch-pixel-traveller-proof`; decision AD-040. The question is
unchanged from the first proof (`../2026-10-04-pixel-traveller-proof/`):
can a 3D body whose every lifting skill grows only its own muscles, rendered
as pixel art, stand beside the approved ladder
(`design/concepts/character/2026-10-04-pixel-traveller/51-ladder-v3.png`)?
Version 1 proved the method on a faceless mannequin. This version rebuilds it
on a professionally made human body, MakeHuman, through its Blender plugin
MPFB 2, and after a coordinator review replaces every hand-built muscle shape
with MakeHuman's own anatomy.

## Verdict

Levels 1 to 80, the face, "legs 99 only" and isolation are good and
demo-ready. Level 99 is improved but still not demo-impressive beside the
approved art, and "biceps 99 only" still reads as two lumps on stick arms.

The render-path experiment (`render-path-test.png`) answered its question:
the blockiness is mostly in the shapes, not the rasteriser. Rendering the same
posed meshes through Blender (Workbench with cavity, and EEVEE with key, rim
and ambient occlusion, at 4x with an extra subdivision level) gives slightly
rounder, cleaner light, and the sheets now use EEVEE light plus the drawn
muscle heads. But the raw Blender renders showed the same shoulder shelf and
the same bulky, undefined masses, which pointed at the geometry. Fixing the
geometry did more: the shelf is gone (the deltoid's region now hands the
inner shoulder to the trapezius and the untrained neck over a wide soft edge,
and the deltoid barely lifts at 99), so the shoulders now slope from the neck
into round caps.

What remains at 99, exactly:
1. **Muscle heads are drawn, not formed.** MakeHuman has no targets that
   separate heads, so the approved art's individually lit pecs, deltoid heads,
   quad sweep and calf diamond exist here only as shading on smooth masses.
   This is why level 99 still looks blocky beside the target.
2. **Width.** At widget size level 99 is 76 % of the approved width across the
   shoulders, 83 % across the arms and 91 % across the thighs. Widening further
   with MakeHuman's girth targets produced lumps, not muscle.
3. **Biceps alone.** A level-99 biceps on an otherwise level-1 arm is a lump on
   a stick in every render path; the approved art never shows that case, and
   making it read well needs a sculpted biceps shape.

All three point to the same next step: one sculpted level-99 corrective per
skill in Blender on the MakeHuman body, masked to the skill's region (three
to five days plus review). The render path is no longer the bottleneck.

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
  MPFB 2.0.17 bundles only T-poses, so both were authored.

## How it is built

MakeHuman supplies the body: a male base at minimum muscle and low weight
(the weedy level 1), with a few of its own shape targets to match the
character sheet (a rounder, square-jawed head, larger ears, a lower brow line,
narrower shoulders and hips, slightly shorter legs). A short Blender script
(`tools/character/pixel/mpfb_build.py`) exports, once, everything the rest
needs: the base mesh; MakeHuman's muscular builds (muscle macro at maximum,
with weight at half and at maximum) as differences from the base; every
per-region muscle target and its weedy twin; MakeHuman's girth targets for
each region; the default rig's skin weights; and the bone matrices of the two
poses. Everything after that is numpy and takes about a second per figure.

No muscle shape is hand-built. Each skill's growth at its stage weight w is
its region's share of three MakeHuman shapes, scaled past 1 for the comic top:

- the muscular macro build, x 2.2 for the upper body and x 1.7 to 3.5 for the
  legs, times w;
- the region's own muscle target, x 1.2 to 3.0, times w;
- the region's girth target, x 0.8 to 4.5, times w^1.3, so the size arrives
  late and the top stages are the comic ones;

plus the weedy twin, fading out over the first five stages. Two shaping steps
keep MakeHuman's anatomy from turning into balloons at these scales, both
applied before the region mask and so still invisible outside the region.
Leg growth is smoothed along the limb: each field's push along the surface
normal is averaged over 30 rings, so MakeHuman's short thigh and calf bellies
become continuous columns instead of bulbs with a pinched knee. Leg and
forearm growth is also weighted along the bone (`SIZE_PROFILE`): a quad
fullest in its lower two thirds, a calf belly high on the shin, a forearm
fullest below the elbow and slim at the wrist.

| Skill | Region (soft-edged mask) | MakeHuman shapes |
|---|---|---|
| Chest | front of the torso above the pecs' lower edge, half the abdomen | macro build, `torso-muscle-pectoral`, `measure-bust-circ` |
| Back | back and flanks, lower neck (trapezius), half the abdomen | macro build, `torso-muscle-dorsi`, `torso-vshape`, `measure-neck-circ` |
| Shoulders | shoulder bones and the top of the upper arm (deltoid cap) | macro build, `upperarm-shoulder-muscle`, upper-arm girth |
| Biceps | front of the upper arm below the deltoid | macro build, `upperarm-muscle`, `measure-upperarm-circ` |
| Triceps | back of the upper arm below the deltoid | macro build, `upperarm-muscle`, `measure-upperarm-circ` |
| Forearms | forearms and hands | macro build, `lowerarm-muscle`, forearm girth |
| Quads | front of the thighs | macro build, `upperleg-muscle`, `measure-thigh-circ` |
| Hamstrings | back of the thighs | macro build, `upperleg-muscle`, `measure-thigh-circ` |
| Glutes | where MakeHuman's buttock target acts, sides of the hips | lean macro build, `buttocks-volume`, `hip-scale-depth` |
| Calves | lower legs and feet | macro build, `lowerleg-muscle`, `measure-calf-circ` |

The masks blend over a few centimetres (front/back splits soft over 3 cm on
the upper arm and 2 cm on the thigh). The abdomen is shared by chest and back
because no skill trains it alone. The head and upper neck never grow.

Light (`mpfb_blender_light.py`): the posed, subdivided body is exported with
an orthographic camera matched to the renderer's 4x pixel grid, rendered by
Blender EEVEE (one more subdivision level, smooth shading, a Principled skin,
a key light from the upper left, a warm rim from behind on the left, ambient
occlusion, 16 samples), and its luminance replaces the numpy skin light,
rank-matched so the proportion of each light band is unchanged and only the
pattern of light moves. The face keeps its own light. `mpfb_sheets.py` runs
the pass for every figure (about four minutes for all four sheets);
`--numpy-light` skips it. Two independent runs gave pixel-identical Blender
output and byte-identical sheets; only the PNG files' embedded timestamps
differ.

Carving (`relief.py`): MakeHuman has no targets that separate muscle heads
(its `data/targets` holds muscle, girth, scale and shape targets per region,
none for definition), so at render time each muscle head is a patch on its
limb or torso, lit on its crown and creased round its edge, fading in from
stage weight 0.30 to 0.85 of its own skill and confined to its own skill's
region, so it changes shading only and never moves a vertex. A warm rim light
from behind on the viewer's left adds to each muscle's outer edge.

The pixel finish (`mpfb_render.py`) renders a once-Loop-subdivided body
(`subdiv.py`) with lightly smoothed normals, so the bands follow the forms
and not the polygons; a numpy z-buffer at 4x reduced by majority vote; the
ladder's own 16 colours; five light bands from the upper left; shading in the
valleys between muscles; a one-band groove where two grown muscle regions
meet; drawn lines (ribs, collarbones and sternum that fade as the chest grows;
pec line, abs and quad lines that appear with it; abs blocks lit on top);
and the face painted from its own landmarks. The head is drawn 1.36 times
life size, hands 1.22 and feet 1.12, the pixel-art convention that lets a face
read at widget size.

The barbell is held as the approved art holds it: the fist round the top of
the bar with the blue end cap showing above it, the wrapped leather grip below
the fist ending in a silver collar, the blue bar, the plates, and a long
leather loop hanging beside the grip. Seated, the bar lies across his lap and
the loincloth's front panel is dropped (the wrap alone covers him), which
keeps the lap tidy.

## Isolation (`isolation.json`)

Each skill was taken from level 1 to 99 alone and every vertex's movement
measured. The gate is 0.5 mm outside the skill's region.

| Skill | Outside its region | Largest movement inside | In the blend band (owner under half) | Posed, outside its region |
|---|---|---|---|---|
| Chest | 0.0 mm | 175 mm | 74 mm | 0.0 mm |
| Back | 0.0 mm | 360 mm | 180 mm | 64 mm |
| Shoulders | 0.0 mm | 102 mm | 52 mm | 64 mm |
| Biceps | 0.0 mm | 96 mm | 31 mm | 32 mm |
| Triceps | 0.0 mm | 136 mm | 38 mm | 32 mm |
| Forearms | 0.0 mm | 97 mm | 37 mm | 0.0 mm |
| Quads | 0.0 mm | 127 mm | 25 mm | 7 mm |
| Hamstrings | 0.0 mm | 117 mm | 27 mm | 7 mm |
| Glutes | 0.0 mm | 92 mm | 35 mm | 7 mm |
| Calves | 0.0 mm | 72 mm | 16 mm | 0.0 mm |

The back's large inside figure is the widening of the whole back and flanks
at level 99 (MakeHuman's V-shape and torso-width targets on the back region).
Drawn muscle heads and the Blender light change only shading, so they do not
appear here.

Every skill passes the gate in body shape: nothing outside its region moves
at all. Two things deserve stating plainly rather than hiding in that zero.

First, where two regions meet they blend over a few centimetres, and a vertex
there belongs partly to both, so it moves with either (the fourth column).
That band is what stops a seam appearing between, say, a level-99 biceps and
a level-1 triceps; it is intended, and it is where a real muscle's edge sits.

Second, the standing pose responds to size, a deliberate pose choice. As back
and shoulders grow the arms open by up to 24 degrees, elbows out, and the shoulders lose
their weedy slump, because a heavily built man's arms cannot hang flat against
his lats; biceps and triceps contribute half as much. As the thighs grow the
stance widens by up to 3 degrees. These move vertices outside a skill's
region once posed (the last column: forearms and hands by up to 64 mm for back
or shoulders at 99, the lower legs by 7 mm for the thigh skills). That is a
change of pose, not of shape. Hands also grow with forearms and feet with
calves, but both lie inside those regions.

## Widget-size measurements (150 px renders, the ladder's 152 to 154 px widget figure)

Widest span in pixels in each band of the figure's height, every skill at 99:

| Band | Approved level 99 | Mine | Ratio |
|---|---|---|---|
| Shoulders (18 to 30 %) | 84 | 64 | 76 % |
| Arms (30 to 48 %) | 94 | 78 | 83 % |
| Thighs (55 to 70 %) | 92 | 84 | 91 % |

## Round log

First pass (rounds 1 to 12, before the coordinator review):

1. First MakeHuman render through the new pipeline: flat lighting, egg-shaped head, barbell a blob, balloon thighs at 99.
2. Five light bands from the upper left; still a flat torso and closed-looking eyes.
3. Face painted per sample, MakeHuman head and frame targets, ribs, larger hands and feet, the fist's curl fixed: level 1 close to the approved.
4. Level 99 mass hand-built as columns along the bones plus a deltoid cap.
5. Valley shading and grooves between grown muscles; wrapped grip and loop; silver plates.
6. Beard reshaped and darkened, stance narrowed, plate colours from the ladder's palette.
7. MakeHuman's definition balanced against the hand-built mass; arms closer to the body.
8. Seated cross-legged pose built on MPFB's rig.
9. Face landmarks read from the mesh; beard follows the jaw with the mouth showing; bigger ears; frowning brow.
10. MakeHuman's weight-macro fat kept off the trained belly; pec and abs lines; abs blocks lit on top.
11. Softened normals; shorter legs and a larger head for the approved art's sturdier proportions.
12. Level 99 widened, arms brought in, barbell straightened.

After the review (levels 60 to 99 looked inflated and faceted):

13. Body Loop-subdivided before rendering: the bands now follow forms, the polygon facets are gone.
14. Hand-built mass removed; MakeHuman's muscle macro, muscle targets and girth targets carry all growth: arms and torso read as anatomy, thighs still bulbous at the hip.
15. Heavier macro for the upper body, lean for the glutes; bands retuned so lit planes read as separate muscles.
16. Face kept clean of valley shading; biceps region extended up to the deltoid and given more muscle target, less girth: biceps-only is a thick arm, not a ball.
17. Seated pose re-authored: knees lower, shins crossed in front with both feet visible, forearms forward with the bar across the lap; the loincloth panel dropped when seated.
18. Barbell rebuilt as the approved art holds it: end cap above the fist, wrapped grip and silver collar below, long visible loop; the fist turned so the bar runs through it.
19. Leg growth profiled along the bone and smoothed along the limb: continuous columns of muscle, no pinched knee; saddlebags removed.
20. Forearm fullest below the elbow and slim at the wrist; triceps girth reduced; widths checked against the approved widget row.

After the second review (levels 60 to 99 smooth, width short, barbell odd):

21. Muscle heads drawn as lit crowns with creases (`relief.py`), per skill and fading in with it; warm rim light from behind-left.
22. Creases softened, the pec crease kept to its lower edge; arm growth smoothed so the upper arm is one mass, not a stack of bulges.
23. Width pushed: heavier macro and larger girth for back, shoulders and arms; arms open further and elbows out as the upper body grows.
24. Traps reduced and the deltoid kept from rising, so the neck stays clear; deltoid growth smoothed.
25. Barbell rebuilt as the approved art holds it: fist round the wrapped grip near the top, loop hanging from the bottom of the grip, plates by the foot; seated, the bar runs across the thighs at an angle so the plates read as a round stack.
26. Biceps narrowed to the front of the arm (the outer side is the triceps' lateral head), growing forward and peaking low: biceps-only is a thick arm, not two balls.
27. Tried a larger, outer-only deltoid to close the shoulder width; it made angular spikes, so it was reverted.

After the third review (level 99 blocky with a shoulder shelf; test the render path):

28. Same meshes rendered through Blender Workbench (rim, studio and basic studio lights, cavity ridge and valley, specular) and EEVEE (key, warm rim, AO), aligned to the pixel grid and rank-matched into the light bands: rounder, cleaner light, but the raw renders show the shelf and the bulky masses are in the geometry.
29. EEVEE light plus the drawn muscle heads chosen as the closest to the approved carving (`render-path-test.png`); EEVEE and Workbench both verified pixel-deterministic across two runs.
30. Shoulder shelf removed in the geometry: the deltoid region hands the inner shoulder to the trapezius over a wide soft edge, the deltoid barely lifts at 99, and width moved to the arms and lats.
31. Traps eased (half the inner shoulder and most of the lower neck left untrained), so the shoulders slope from the neck into round caps; sheets regenerated through the EEVEE path and verified byte-identical across two complete runs.

## Reproduce

See `tools/character/pixel/README.md` for the exact Blender command (always
with `BLENDER_USER_RESOURCES` pointing at the isolated MPFB profile on the
SSD). Two independent Blender exports were array-identical, and the four
sheets rendered from them byte-identical.

Licence: MPFB-created characters and its bundled assets are CC0. Only the
rendered images and the two pose files are committed; the exported body
(about 1.5 MB) is rebuilt from MakeHuman in a few seconds.

## What remains for the full build

1. **Sculpted tops.** One sculpted corrective per skill at level 99 (in
   Blender, on the MakeHuman body, masked to the skill's region), so the
   muscle heads are real forms rather than shading: deltoid heads, pecs, quad
   and calf heads, a peaked biceps that reads on its own. This is what closes
   the remaining gap and the width with it; the render path is no longer the
   limit. Three to five days plus review.
2. **Kit polish.** A modelled hand round the grip and a knotted bow with
   tails: one to two days.
3. **The six widget poses and sleeping pose** in MPFB's pose format, each
   with the kit refitted: about two days.
4. **Baking for the widget and Watch**, unchanged from version 1's estimate:
   ten muscles at 20 stages cannot be pre-rendered as combinations, so the
   figure is rendered when a level changes (server or phone) or the renderer
   is ported. One to two weeks.
