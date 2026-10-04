# Pixel traveller proof: review, 4 October 2026

Roadmap node `ch-pixel-traveller-proof`; decision AD-040. Spec:
`docs/superpowers/specs/2026-10-04-pixel-traveller-proof-design.md`. The
question this proof answers is whether a 3D body with one growth control per
muscle, rendered as pixel art, can stand beside the approved ladder
(`design/concepts/character/2026-10-04-pixel-traveller/51-ladder-v3.png`).

## Verdict

The machinery works and the look does not yet. Growing one muscle changes
that muscle and nothing else, measured to the vertex; the renders are
byte-reproducible; and the pixel finish (palette, banded light, ink outline,
contour lines, the loincloth and barbell) reads as the same kind of image as
the ladder. The figure, though, is visibly a different and cruder man than
the approved traveller, at full size and at widget size. Almost all of that
gap is in the body the finish is applied to (proportions, hands, feet, head,
and the absence of sculpted anatomy), not in the pixel finish itself. Five
of the six cases also cannot reach the level-99 target, because only biceps
and the four leg muscles have controls so far. A fair summary is that the
approach is sound and the base body needs authoring before Ollie should be
asked to accept a look.

## The sheets

- `comparison.png`: the approved level 1, the five proof cases, the
  approved level 99. Proof figures are rendered 143 px tall and enlarged x4,
  matching the ladder's apparent pixel size (its large figures are 571 px
  tall, about 4 image pixels per art pixel).
- `comparison-widget-size.png`: true pixels. Top row: the ladder's own
  widget figures (153 px) either side of the proof at 150 px. Bottom row: the
  proof at 64 px.

The five cases: every muscle at level 1; biceps 99 alone; the four leg
muscles 99 alone; biceps 40 with legs 20 (Ollie's approximate account; back
30 has no control yet, so the back stays at its level-1 base); every
available control at 99.

## What matches

- **Palette.** Every render is mapped to 16 colours taken from the ladder
  itself; skin falls on the ladder's four skin tones, the cloth on its
  creams, the bar on its blue.
- **Finish.** Three or four hard light bands per material, one dark
  warm-brown ink pixel outside the silhouette, a one-band darker rim inside
  it, and shadow-tone contour lines where a limb crosses the body. No
  anti-aliased fringe survives quantisation.
- **Level 1 at widget size.** Silhouette widths sit within a pixel or two of
  the approved widget level 1 (table below), and the ribs, collarbones and
  sternum lines give the same starved read.
- **Kit.** Linen loincloth with a slanted hem, folds and a knot on his left
  hip; the Ironbound Barbell in the right fist, grip up, plates down and
  outward, clear of the leg by at least 118 mm even with legs at 99.
- **Isolation and reproducibility** (below).

## What does not match

- **Proportions.** The PR #52 body is a stage-two anatomical study: longer
  neck and legs, a narrower, egg-shaped skull and squarer shoulders than the
  traveller. Next to the ladder he reads as a mannequin.
- **Head and face.** A 1.2x head scale (a pixel-art convention, constant
  across all cases) was needed before the face read at all at widget size.
  With it, eyes, brows and beard read as a face, but not as the approved
  face: no ears, no likeness, beard shape approximate.
- **Anatomy is painted, not modelled.** The source mesh has no ribs, pecs,
  abs, kneecaps or calf form. The rib, sternum, collarbone and knee lines are
  drawn in rest space (as the full build would, keyed to each muscle's
  stage); the ladder's level-99 definition (abs, pec and deltoid separations)
  has no equivalent yet beyond two quad sweeps.
- **Hands and feet.** The source has tapered stubs for hands and narrow
  stubs for feet. The proof adds simple ellipsoid hands (an open hand, a
  fist) and splays the forefoot; at x4 they read as paddles and blobs.
- **Legs at 99 grow too little from the front.** The accepted v4 leg shapes
  (AD-027) grow mostly front to back: glutes and hamstrings behind, quads
  forward. From the front the thigh at 99 is 12 px wide against the
  ladder's 24 px. Reaching the ladder needs more lateral growth in those
  sculpts, which would be a change to an accepted shape and so needs Ollie.
- **Biceps alone looks like a balloon.** With deltoid, triceps and forearm
  still at level 1, a 99 biceps bulges between thin neighbours. This is what
  "biceps alone" should look like, but the shape is rounder than a real
  biceps and will need sculpting with its neighbours present.
- **Small stages are subtle at widget size.** Biceps 40 with legs 20 differs
  from all level 1 by about one pixel per limb at 150 px: visible side by
  side, not at a glance. Spec review focus 1 is therefore only partly met.
- **Plates.** The plate stack hatches more than the ladder's at native size.

## Widget-size measurements (150 px proof, 152–154 px ladder; pixels)

Measured on the figure's left side (the viewer's right, away from the
barbell). Half-width is from the head's centre line to the outermost pixel at
upper-arm height.

| Figure | Half-width at upper arms | Thigh | Calf | Shoulder span |
|---|---|---|---|---|
| Approved level 1 | 24.5 | 11 | 9 | 40 |
| All level 1 | 23 | 9 | 9 | 43 |
| Biceps 99 only | 27 | 9 | 9 | 45 |
| Legs 99 only | 23 | 12 | 11 | 43 |
| Biceps 40, legs 20 | 24 | 10 | 10 | 45 |
| Every control 99 | 27 | 12 | 11 | 45 |
| Approved level 99 | 45 | 24 | 22 | 80 |

## Isolation (from `design/authoring/2026-10-04-pixel-traveller-proof/isolation.json`)

Gate: under 0.5 mm of movement outside the control's own region. "Upper
arms" are the `upper_arm_L/R` regions; "legs" are pelvis, thighs, shins and
feet.

| Measure | Outside its region | Largest movement inside |
|---|---|---|
| `proof_biceps` key alone | 0.0 mm | 70.0 mm |
| Body, biceps 99 vs all level 1 (keys and weedy fade together) | 0.0 mm | 86.0 mm |
| Same, posed and with the shoulder corrective, as rendered | 0.0 mm | 86.0 mm |
| `artist_leg_quads`, `_hamstrings`, `_calves` keys alone | 0.0 mm each | 82.0, 63.1, 32.2 mm |
| `artist_leg_glutes` key alone | 66.1 mm | 77.8 mm |
| Body, legs 99 vs all level 1, posed | 66.1 mm (178 vertices) | 98.8 mm |
| Body, legs 20 vs all level 1 | 10.4 mm | 26.4 mm |

Crown and sole heights are unchanged under every control (0.0 mm). The only
spill is the accepted v4 glutes shape, which reaches 66 mm into 178
vertices that the joint-based region map labels `torso_lower`. All of them
are on the back (rest z ≤ 0.3 mm forward of the spine line) between 1.01 and
1.10 m, which is the top of the buttock. It is invisible from the front and
would show in a back view as glute growth reaching the lower back. It is the
accepted shape, left unchanged here; whether to trim it is Ollie's call.

An earlier version of the shoulder smoothing leaked 27 mm of biceps growth
onto torso vertices. It is now a fixed pose corrective (computed once from the
unmorphed body and added unchanged), which is why the posed row reads 0.0 mm.

## How the proof was built

- **Source.** Brought across from PR #52 (`origin/codex/avatar-body-source`,
  commit ccfd9875) with `git checkout`: exactly
  `design/authoring/2026-09-09-rounded-muscles-v4/muscles.source.glb`
  (SHA-256 `8b7c7c08…808a`, matching `approval.md`) and `approval.md`. That
  file is the accepted v4 sculpt's complete output (13,800 vertices, the
  26-joint skin and all four `artist_leg_*` keys), so neither `body.py` nor
  `lower_muscle_sculpt_v4.py` (and its v3/v2 dependency chain) was needed.
  The PR #52 body was used; no fallback to master's procedural body. Master's
  body was looked at and is a cruder mannequin.
- **Controls.** `proof_biceps` (front and sides of each upper arm, peak
  70 mm, sized from the ladder's 22 px to ~70 px arm on a 571 px figure).
  The plan's single `proof_weedy` key would have tied every region to the
  mean of all muscles, so growing biceps would have fattened the legs. It is
  split into `proof_weedy_upper_arms` (fades with biceps),
  `proof_weedy_legs` (fades with the four leg muscles) and
  `proof_weedy_static` (torso, shoulders, forearms: their skills have no
  control yet, so they stay at level 1). Each fades to zero as its own
  muscles reach weight 0.25. Level to weight: `tools/character/pixel/levels.py`.
- **Pose.** The rig's `idle_stand` clip keeps the 45° rest A-pose arms, so the
  proof lowers the arms itself (`STANDING_POSE`) and adds the fixed shoulder
  corrective.
- **Renderer.** A numpy z-buffer (`render_pixel.py`), not Blender EEVEE, for
  the reasons the repository's still bake (`ironroad_bake.raster`) is one:
  byte-identical by construction, no GPU, and pixel-exact control of bands
  and one-pixel lines. It renders at 4x and takes the majority label per
  native pixel, with small features (eyes, mouth, anatomy lines, grip, bar)
  weighted up. Blender was not needed for any step.
- **Not committed.** The built body glb (2.6 MB, duplicating the committed
  source) is rebuilt in memory in under a second; `build_proof_body.py --glb
  PATH` writes it for inspection.

## Reproduce

```
python3 tools/character/pixel/build_proof_body.py          # isolation.json
PYTHONPATH=tools/character python3 tools/character/pixel/compare_sheet.py
python3 -m pytest tools/character/pixel/tests -q
```

Needs Python 3.11 with numpy and Pillow. Two runs of `compare_sheet.py`
produced byte-identical sheets, and two runs of the 150 px and 64 px renders,
raw and quantised, compared equal.

## What the full build would take

This is an estimate, not a plan. It assumes agent-led work with Ollie's
review between steps, and that the 20-stage contract stays as AD-040 sets it.

1. **A base body authored for this character** (proportions, head and face
   likeness, real hands and feet, torso form), from an artist mesh or a
   parametric human base. This is the largest gap, at about one to two
   weeks plus review rounds.
2. **The five remaining upper controls** (chest, back, shoulders, triceps,
   forearms), sculpted together so neighbours meet cleanly, plus revisiting
   the biceps among them: about one week.
3. **Wider leg growth from the front.** This means amending the accepted v4
   sculpts, which needs Ollie's approval: two to three days.
4. **Anatomy line sets per muscle and stage** (ribs fading with chest and
   core, abs, pec and deltoid separations, quad and calf lines): three to
   four days.
5. **The six widget poses and the sleeping pose from the existing clips**,
   with the kit refitted per pose: about one week.
6. **Baking into the widget and Watch.** Ten muscles at 20 stages cannot be
   pre-baked as combinations, so either each account's figure is rendered
   when a level changes (server or phone) or the renderer is ported to the
   app. Deciding that and building it is one to two weeks.

The total is roughly five to eight weeks of work, with the first item gating
the look.
