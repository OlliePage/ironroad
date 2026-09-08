# Anatomical body source — stage-two work

> **Historical first-source checkpoint:** the source and material measurements
> below describe hash `ead319…3b6`, preserved in the first reel and its commit.
> The [revised body/four-clip checkpoint](2026-09-08-hero-motion.md) now tracks
> the current source, relaxed-arm motion and seam-equivalence proof. Neither
> checkpoint is a body freeze or an approved production hero.

Roadmap: `ch-body-script`. Branch: `codex/avatar-body-source`, based on
`codex/avatar-runtime-proof` (PR #50). Visual authority remains AD-018 and
[the approved standard](../art/visual-standard.md).

This is an **unapproved anatomical study**, not a completed production hero.
It does not replace the phone's mannequin, change the app, fit production
garments, or freeze `BODY_SHA256`. Authoring previews are not in-game evidence.

## What is authored

`tools/character/blender/body.py` builds its geometry from nothing in Blender:
curved torso and limb sections, a shaped skull/jaw/nose/eye area, ears, palms,
fingers and grounded feet. Voxel union makes one skin; budgeted decimation and
an explicitly indexed mirror retain the contract topology. The twenty-six-joint
rig comes from `_rig.py`, not a new skeleton or downloaded character.

The source has seventeen regions, at most four weights per vertex, three
growth keys and two whole corner shapes. The existing sculpted loader derives
the two corrective keys. Upper-body growth is authored by integrating a radial
field to avoid folding the armpit; runtime morphing remains the contract's
ordinary linear shape-key sum. Lower growth remains continuous across the
crotch. Stature, bone positions, head, hands and feet do not grow.

A 1024-pixel warm skin study is embedded with UVs. A front-face island keeps
facial features off the nose/rear; body and rear skin share a deliberately
limited study projection. This is **not a finished character atlas, normal
map or final face**. It introduces no production garment or painted-on
equipment. Full material art remains open.

## Reproduce and check

Use Blender 5.2.1 LTS and the existing pinned Python 3.11 character toolchain.
No network or external mesh is read while generating the source. Package
installation is a separate setup step:

```sh
uv venv --python 3.11 .venv-body-source
uv pip install --python .venv-body-source/bin/python -r tools/character/requirements.txt
/Applications/Blender.app/Contents/MacOS/Blender --factory-startup -b --python tools/character/blender/body.py -- --out /tmp/body-a.source.glb
/Applications/Blender.app/Contents/MacOS/Blender --factory-startup -b --python tools/character/blender/body.py -- --out /tmp/body-b.source.glb
cmp /tmp/body-a.source.glb /tmp/body-b.source.glb
IRONROAD_BODY_SOURCE=/tmp/body-a.source.glb .venv-body-source/bin/python -m pytest tools/character/tests_source -q
```

`tools/character/tests_source` adapts the **existing** body conformance helpers
to this source. It does not accidentally test the committed mannequin. It
loads and quantises the source through the real sculpted loader in memory,
without writing a replacement built body or staling garment manifests.
`scripts/test-python.sh` also runs this suite, including all 27 rest-growth
combinations in its default mode. Set `IRONROAD_BLENDER` for an alternate
Blender installation; only the fresh-generation test skips if it is absent.

The source gate covers topology, budget, stature/facing, symmetry, rig/weights,
regions/boundary, key support, growth bands on both sides, skeletal hip limits,
volume/width-neutral definition, monotonic growth and all 27 rest-growth
combinations (intersection, inversion and edge stretch). The thirteen skips
are only requests for a right-side counterpart to a non-sided measurement
such as chest; they are not skipped growth combinations.

For optional modelling previews, add `--preview-dir /tmp/body-authoring`.
Those are stamped **AUTHORING STUDY — NOT IN-GAME OR ART APPROVED** and
render a fresh mesh from the exported positions; Blender's active shape-key
editing state must not stand in for the exported base body.

## Source checkpoint evidence — 2026-09-08

The exported source is `assets/character/sources/base_body.source.glb`:

- SHA-256: `ead31921f2ca33ec493b71d1140c4ec29bfbee58a6ccf18d2277a791661eb3b6`.
- 12,331 vertices, 24,658 triangles, 2,551,508 bytes.
- Blender 5.2.1 LTS; a clean headless rebuild is byte-identical, including
  rig, keys, UVs, embedded texture and recorded input hashes.
- Final source suite: **86 passed, 13 skipped in 522.74 s**, run from
  `tools/character` with the command the local gate uses. All 27 rest-growth
  combinations pass the existing intersection, inversion and stretch gates.
  The thirteen skips are the duplicate non-sided measurements described above.
- The registered-clip render-volume check passes for all 17 corners. This
  checks bounds, **not** posed self-intersection or animation quality.
- Art tests: **28 passed**. Roadmap tests: **15 passed**. Art validation,
  generated-page freshness, `bash -n scripts/test-python.sh` and
  `git diff --check` pass.
- Existing shipped-asset conformance, with `IRONROAD_FAST` unset:
  **59 passed, 1 skipped in 1757.86 s**. Command from `tools/character`:
  `env -u IRONROAD_FAST ../../.venv-body-source/bin/python -m pytest tests/test_conformance.py -q --tb=short`.
  This exercised the full existing garment matrix; it is a regression check
  on the unchanged shipped assets, not a full conformance pass for the new
  anatomical source.

An additional read-only pose spot-check used the same source loaded through
`body.sculpted_body`, the committed clips, `animation.compose_pose`, linear
skinning, and `tests.test_animation_build._unexempted_pairs` with the clips'
resolved contact declarations. At channels `(0, 0, 0)`, bearing `1`, rest,
`idle_stand` frame 0 and `walk` frame 8 had no unexempted intersections.
`idle_seated` frame 0 had no unexempted cross-region intersections and **126
own-region crease pairs**, reported under §8.9 rule 5. This is four static
configurations, not the full pose/growth/bearing matrix or a motion review.

No shipped GLB, garment, prop, spec, hashed character-pipeline module, USDZ
or app file changed. The shipped-asset conformance suite is a separate
regression check; it must not be presented as validation of this new source.

## Motion-study workflow — same source, separate evidence

The [local viewer](../../design/authoring/2026-09-08-body-demo/index.html) and
[reproduction notes](../../design/authoring/2026-09-08-body-demo/README.md)
make this study inspectable in motion: a 0–6 s rest-mesh turnaround,
6–12 s in-place walk and 12–21 s sequential upper/lower/definition growth
while the same walking clock continues. The completed output is 630 frames
at 30 fps, 804 × 1748, with camera scale fixed during growth.

`tools/character/scripts/body_demo.py` samples the unchanged source through
the real sculpted loader, morph evaluator, gait composer and linear skinning.
Blender draws the temporary vertex cache; the Swift verifier decodes the
encoded movie and extracts its stills. No source geometry, clip, built asset,
garment fit, USDZ or application code changes for this reel.

A preparation check projects all 630 posed meshes inside the frame, below
the header and above the footer, at the fixed camera scale. This checks the
sampled geometry's framing, not the encoded movie's completion or quality.

**Completed motion-study evidence:** `demo.json` records `complete: true`,
630 rendered and decoded frames, 21 seconds at 30 fps, and 804 × 1748 output.
Movie SHA-256:
`f1d2523266e934e05bfb1b947ad3d847142912419bda86e898abcba644481620`.
The encoded stills show the actual walking and growth states. An additional
AVFoundation check confirms H.264 and exact `frame / 30` presentation times.

Combined demo, viewer, art and roadmap tests: **84 passed in 9.87 s**, with no
skips; eleven quick source checks also pass (88 deselected). Independent
technical review found no current blocker. Offline Chrome QA exercised
chapter seeks, native keyboard activation/replay, decoded-frame progress,
missing-source feedback and six viewport widths. These are technical checks,
not an independent art critique or phone playback test. The source
regeneration and full conformance results above belong to the earlier source
checkpoint; they are not new runs of the motion-study workflow.

This is authoring/debugging evidence only. It exposes the existing shoulders,
face/UV projection and basic gait; it does not pass natural-motion,
posed-collision, art-approval or phone-performance gates. `ch-body-script`
stays active. Integration of the unchanged source belongs to a different
session under art-pipeline §2.3 and is outside this authoring reel's scope.

## Open UV-seam interoperability defect

Production UV work has a pipeline gap, not just a painting task. The existing
`_rig._texcoords` averages differing face-corner UVs and asks the author to
split vertices at seams. `gltf.Primitive` carries one UV per vertex and
`body.sculpted_body` preserves those vertices/indices. But
`geometry.is_closed_manifold`, used by T-BDY-02, tests connectivity of the
raw indices: a correctly coincident UV split is treated as an open edge.

A read-only minimal probe on 2026-09-08 confirmed this. An outward closed
tetrahedron passed `(True, 'ok')`; duplicating the three vertices of one face,
without changing any triangle position, failed with
`edge (4, 5) shared by 1 triangle(s), expected 2`. This does not prove a
production seam implementation; it demonstrates why merely following the
export helper's instruction is insufficient.

Roadmap gap `ch-body-uv-seams` must reconcile render-vertex seams with physical
surface topology before the production atlas is accepted. The solution needs
to preserve distinct UVs and consistent seam normals, skin weights and morph
deltas while continuing to reject real cracks, coincident disconnected
surfaces and incompatible deformation. Do not silently average away seams,
relax T-BDY-02, or add a broad distance weld. No exporter, validator or
contract change is made in this checkpoint; this study's limited projection
has no split vertices and is not the production solution.

## Still required

- Finish the face, anatomical transitions and production UV/material work:
  the study still has visibly coarse shoulder joins and face-projection
  distortion. The preview is useful for finding these defects, not accepting
  their appearance.
- Resolve `ch-body-uv-seams` before declaring the body atlas production-ready.
- Full posed-body/camp conformance and visible deformation review on this
  source; passing rest-growth tests is not a T-ANM-07 or natural-motion pass.
- A **different session** performs integration, unchanged source first, under
  art-pipeline §2.3. It must not reuse old fitted mannequin garments as if
  they had been validated on this body.
- Actual map/fight/equipment captures, independent blind critique, and Ollie's
  approval. No author scoring or sign-off is supplied here.
- Only after the production body is approved and its hash frozen may the
  production garment-fitting work start. The phone converter also needs
  texture preservation verified; the current lab proved untextured geometry.

The `ch-body-script` node stays active while these authoring gates remain open.
Neither this source nor an editor render is evidence that the approved look
has shipped.
