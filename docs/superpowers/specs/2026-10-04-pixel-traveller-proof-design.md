# Proof: a pixel traveller whose muscles follow their own skills

**Date:** 2026-10-04. **Status:** approved to build by Ollie ("Yes", 4 October 2026).
**Roadmap:** `ch-pixel-traveller-proof`. **Decision:** AD-040.
**Plan:** `docs/superpowers/plans/2026-10-04-pixel-traveller-proof.md`.

## The outcome Ollie wants

"The avatar in the game reflects the avatar in real life. If you train legs a lot, you get big legs,
and if you don't train your chest, you get a small chest … our physique reflects what we train.
That's the contract." Concretely (AD-040): each of the ten lifting muscles follows its own skill in
20 stages; level 1 is weedy, level 99 almost comically large; the stages read apart at widget size;
he wears only equipped kit (today a loincloth and the Ironbound Barbell); the face is the approved
camp traveller's. The approved target look is
`design/concepts/character/2026-10-04-pixel-traveller/51-ladder-v3.png`.

## Why a 3D body rendered as pixel art

Hand-drawing cannot meet the contract: one arm shows biceps, triceps and forearm together, so 20
independent stages each make 8,000 arms per pose, and the widget alone has six poses. A 3D body
with one growth control (shape key) per muscle meets it exactly: each muscle's weight is a function
of its own skill, every pose comes from the rig's existing clips, and the same body later becomes
the realistic 3D traveller. Most of the machinery exists: the 26-joint rig and 17 clips including
the camp states (master, `tools/character/blender/_rig.py`, `assets/character/body/clips.glb`), a
bake to stills (`python -m ironroad_bake`), and Ollie's accepted independent leg muscles (AD-027 on
the PR #52 branch `codex/avatar-body-source`: `artist_leg_quads`, `_hamstrings`, `_glutes`,
`_calves` in `design/authoring/2026-09-09-rounded-muscles-v4/muscles.source.glb`).

The risk is the look: whether a rendered 3D body can match the approved pixel art at widget size.
This proof answers that before the full build is planned.

## What the proof builds

1. **Body.** The PR #52 authored body with the accepted v4 leg muscles, brought onto this branch,
   plus one new upper-body control, biceps (both arms), sculpted in the same rounded manner. The
   base (all controls at zero) is the weedy level-1 body of `50-base-level1-loincloth.png`; if the
   source body is fuller than that, a `weedy` control applied at level 1 makes it so.
2. **Level to weight.** Each level falls on one of 20 stages
   (`stage = 1 + floor((level − 1) × 20 / 99)`, `weight = (stage − 1) / 19`), so a muscle at
   level 40 sits at stage 8 of 20. Each muscle reads only its own skill.
3. **Kit.** A plain linen loincloth and the Ironbound Barbell (bar, plate stack on one end,
   leather-wrapped grip with wrist loop) as simple meshes. Nothing else is worn.
4. **Likeness.** Bald head, short dark beard, the approved skin tone. Approximate for the proof;
   exact likeness is part of the full build.
5. **Pixel finish.** Orthographic front view, three or four hard light bands, a dark warm-brown
   ink outline, rendered at the figure's native widget pixel height, palette-quantised to the
   approved ladder's colours, then enlarged with nearest-neighbour for viewing.
6. **Comparison sheet.** Five renders side by side with the approved ladder's level 1 and 99:
   everything at level 1; biceps alone at 99; legs alone at 99; biceps 40 with back 30 and legs 20
   (Ollie's approximate account, back held at its base since it has no control yet); and every
   available control at 99. A second row shows them at widget size.

## What the proof does not do

No app code changes, no new poses, no Watch or widget integration, no garments beyond the
loincloth, and only one upper-body muscle. Those belong to the full build, planned once Ollie has
judged the proof.

## How it is judged

Ollie looks at the comparison sheet and says whether the rendered traveller can stand beside the
approved ladder. The report beside it states what matches, what does not, and what the full build
would take (the remaining five upper muscles, the 20-stage mapping across all ten, the six widget
poses from existing clips, the face, the bake into the widget and Watch).
