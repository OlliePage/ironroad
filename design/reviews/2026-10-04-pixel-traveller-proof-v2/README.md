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

The route works and the character survives it. The same bald, short-bearded,
frowning man appears at every level and in both poses. Level 1 is starved,
with ribs and collarbones showing. From level 60 up he is a recognisable
bodybuilder whose shapes come from MakeHuman's anatomy: pecs, a six-pack,
deltoid caps, a thick upper arm, a forearm fullest below the elbow, and legs
that are continuous columns of muscle with a calf belly high on the shin.
Biceps 99 alone gives a thick upper arm between level-1 neighbours; legs 99
alone gives big legs under a starved torso; each skill moves nothing outside
its own region. The seated pose shows the identical body cross-legged with
both shins and feet visible. At widget size (150 px) and at 64 px the stages
read apart.

It is still short of the approved art at the top, and the gap is now one of
finish rather than shape. The approved level 99 is drawn with crisp,
individually lit muscle heads (separate quad heads, a split calf, striated
deltoids). Mine has the right masses but softer, broader light, so beside the
target it looks smooth rather than carved. It is also narrower: about 85 % of
the approved level 99's width through the shoulders and arms at widget size.
I would demo it as a convincing proof that MakeHuman plus per-skill regions
plus this pixel finish produces the traveller across the whole range. I would
not yet present levels 80 and 99 as finished art.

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
| Chest | 0.0 mm | 152 mm | 60 mm | 0.0 mm |
| Back | 0.0 mm | 214 mm | 97 mm | 67 mm |
| Shoulders | 0.0 mm | 143 mm | 76 mm | 67 mm |
| Biceps | 0.0 mm | 113 mm | 40 mm | 33 mm |
| Triceps | 0.0 mm | 177 mm | 58 mm | 33 mm |
| Forearms | 0.0 mm | 139 mm | 55 mm | 0.0 mm |
| Quads | 0.0 mm | 127 mm | 25 mm | 7 mm |
| Hamstrings | 0.0 mm | 117 mm | 27 mm | 7 mm |
| Glutes | 0.0 mm | 92 mm | 35 mm | 7 mm |
| Calves | 0.0 mm | 72 mm | 16 mm | 0.0 mm |

Every skill passes the gate in body shape: nothing outside its region moves
at all. Two things deserve stating plainly rather than hiding in that zero.

First, where two regions meet they blend over a few centimetres, and a vertex
there belongs partly to both, so it moves with either (the fourth column).
That band is what stops a seam appearing between, say, a level-99 biceps and
a level-1 triceps; it is intended, and it is where a real muscle's edge sits.

Second, the standing pose responds to size, a deliberate pose choice. As back
and shoulders grow the arms open by up to 14 degrees and the shoulders lose
their weedy slump, because a heavily built man's arms cannot hang flat against
his lats; biceps and triceps contribute half as much. As the thighs grow the
stance widens by up to 3 degrees. These move vertices outside a skill's
region once posed (the last column: forearms and hands by up to 67 mm for back
or shoulders at 99, the lower legs by 7 mm for the thigh skills). That is a
change of pose, not of shape. Hands also grow with forearms and feet with
calves, but both lie inside those regions.

## Widget-size measurements (150 px renders, the ladder's 152 to 154 px widget figures)

Silhouette width in pixels at fractions of the figure's height:

| Figure | 25 % (shoulders) | 30 % | 35 % (upper arms) | 40 % |
|---|---|---|---|---|
| Approved level 1 | 40 | 43 | 46 | 51 |
| All level 1 | 34 | 38 | 42 | 46 |
| Ollie's account | 42 | 46 | 48 | 54 |
| All 99 | 62 | 60 | 74 | 76 |
| Approved level 99 | 81 | 85 | 88 | 95 |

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

## Reproduce

See `tools/character/pixel/README.md` for the exact Blender command (always
with `BLENDER_USER_RESOURCES` pointing at the isolated MPFB profile on the
SSD). Two independent Blender exports were array-identical, and the four
sheets rendered from them byte-identical.

Licence: MPFB-created characters and its bundled assets are CC0. Only the
rendered images and the two pose files are committed; the exported body
(about 1.5 MB) is rebuilt from MakeHuman in a few seconds.

## What remains for the full build

1. **Carved finish at the top stages.** The biggest remaining gap. Either
   per-skill line sets that separate the muscle heads (quad sweep and
   teardrop, calf heads, deltoid heads, biceps peak), keyed to each skill's
   stage the way the ribs fade today, or one sculpted corrective per skill in
   Blender on top of MakeHuman's shapes. Two to four days plus review.
2. **Width at 99.** Another 15 % across shoulders and arms, most likely from
   the lats and deltoids: a day once item 1 settles how definition is drawn.
3. **Kit polish.** The fist is still a simplification of the approved hand on
   the grip, and the knot is a simple bow: one to two days.
4. **The six widget poses and sleeping pose** in MPFB's pose format, each
   with the kit refitted: about two days.
5. **Baking for the widget and Watch**, unchanged from version 1's estimate:
   ten muscles at 20 stages cannot be pre-rendered as combinations, so the
   figure is rendered when a level changes (server or phone) or the renderer
   is ported. One to two weeks.
