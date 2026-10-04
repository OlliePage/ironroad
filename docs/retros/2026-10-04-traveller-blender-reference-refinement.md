# Traveller Blender refinement retro

4 October 2026. Best-effort checkpoint, stopped at Ollie's deadline of 5 October 2026, 00:00 Europe/London.

The session produced a more credible editable traveller and preserved the independent muscle-growth system. It did not reach the supplied reference quality or a standard suitable for release to paying players. The principal remaining work is anatomical sculpting and coherent skin/face materials, followed by animation and runtime qualification.

## What helped

- **One body and stable vertex correspondence.** Keeping the MakeHuman base and its pose mapping let the same mesh carry ten independent skills, twenty stages each, and supply both 3D and pixel outputs. Improvements did not require discarding the progression system.
- **Separate colour and clay review.** Clay renders exposed flat shoulder caps, weak joints and schematic muscle attachments that looked more convincing beneath projected reference colour. Independent review also caught hand inflation, clothing contacts and thigh crossings during the broader session.
- **Reusing a suitable asset.** The MakeHuman CC0 skin already matches the body topology. Restoring its native UV corners removed the need to keep stretching front/rear reference photographs across the torso. The texture, licence evidence and provenance are preserved with the authoring source.
- **Bounded experiments and recoverable versions.** Two Blender Studio donor-face strengths were tested and rejected when they flattened the lips without improving likeness. The previous face was retained. Earlier Blender checkpoints remain available.
- **Reviewing the verification itself.** Independent code review found that merely finding a packed texture did not prove it shaded the body. The verifier now checks the active material connections. The texture dependency also gained a hash check before Blender starts.

## What cost time or reduced quality

We relied too much on procedural adjustments before establishing a convincing neutral sculpt. Enlarging a mathematically defined region is straightforward; producing the overlapping planes of a deltoid, pectoral attachment or knee is a different task. Repeated smoothing and volume changes improved continuity but left the anatomy schematic. That meant render-and-review cycles without an equivalent gain in resemblance.

Reference colour made some early changes look more successful than the underlying mesh warranted. Moving to the native body texture made the geometry easier to judge, but also removed apparent detail and exposed a pale, overly smooth torso. The correct response is to improve the sculpt and material; adding more photographic shading would hide the same problem again. A final local torso/arm colour correction helped the palette after global corrections made the legs too orange or red; it did not add missing anatomy.

Fine face and hair details were developed while larger body forms still needed work. They are useful, and the body hair follows growth, but 4,200 fine strands are barely visible in a full-body preview. They did not close the main visual gap. Large anatomical forms should have received a greater share of the effort.

The reference images are generated illustrations. They are useful art direction, but their bodies, hidden surfaces and lighting are not a single consistent model. R03 and R07 are more muscular than the intended starting character. Treating every image detail as a simultaneous geometric requirement would create contradictions; the written design contract needs to remain the authority.

## What the research changed

The researched agentic Blender projects support scripted edits, visual feedback and bounded iteration. They do not establish that a connector or autonomous loop can produce this entire realistic, independently growing protagonist to release quality. The useful methods are reusable anatomical assets, stable topology, explicit local corrections, fixed-camera comparisons and separate sculpt/detail baking. No new framework was installed merely to gain another way to issue Blender commands.

The practical reuse test was mixed: the CC0 native skin was useful; the donor face transfer was not. That distinction matters more than whether a workflow is described as agentic. See the [sourced research](../art/2026-10-04-agentic-character-workflow-research.md).

## What to do differently next

1. Work on the neutral clay body until shoulder, chest, elbow, knee and facial planes are convincing from front, profile and three-quarter views. Keep a small set of measured landmarks and compare the immediately previous checkpoint.
2. Use an anatomically authored donor or character artist for form where needed, then transfer controlled corrections onto the retained topology. Do not replace the model wholesale without accounting for growth, identity and clothing.
3. Build coherent skin maps and facial detail from a proper sculpt/material workflow. Replace the remaining photographed head lighting; retain source rights and reproducibility.
4. Recalibrate developed anatomy and mixed training only after the starting body is stable. The exact level99 endpoint remains open.
5. Treat the animation rig, deformations in motion, garment collisions, export, LODs and device budget as explicit later gates. A good standing render cannot certify those.

There is a working technical foundation to continue from. There is also a substantial artistic gap. The next session should spend its effort on that gap, with the growth checks protecting the work already done.
