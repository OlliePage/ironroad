# Revised body and four-clip motion study

Roadmap: `ch-body-script`, `ch-animation`, `ch-body-uv-seams`, `ch-muscle-growth`. This is a
stage-two source checkpoint on `codex/avatar-body-source`, extending draft
PR #52. Visual authority remains AD-018 and
[the approved standard](../art/visual-standard.md). Nothing here approves
the hero, freezes its body hash or changes the iPhone/Watch build.

## Source changes

`blender/body.py` now authors a continuous clavicle/deltoid bridge, a sloping
trapezius, slimmer shoulder depth and feathered medial shoulder weights.
The face has revised orbital, nose, mouth and chin planes; extra facial
samples survive the budget reduction. The existing link-condition collapse
also handles thin triangles, with the same edge/area and topology gates.

The old face projection could stretch eye/mouth colour across unrelated
triangles. The current provisional material evaluates colour on the 3D
surface and encodes it in a **256 × 256 affine palette**. Interpolating a
triangle cannot sweep through unrelated painted features. This is not a
production texture atlas, a seam fix, a normal map or finished skin art.
It introduces no painted-on equipment.

| Source | SHA-256 |
|---|---|
| `assets/character/sources/base_body.source.glb` (v8) | `f204f2eee22d059248c9b3ebe94a5abcc2500a22bd51da920487e7a2cacff7d1` |
| `assets/character/sources/locomotion.source.glb` | `a87afcd8ef9d25ffc915bdb28ddca0cc2e6292ff3c026e136c26f20d86819b80` |

The body has 13,800 vertices and 27,596 triangles. It retains the canonical
26 joints, 17 regions, five source targets, four-weight limit and 1.80 m
rest stature. Existing growth bands, masks, region volumes and numerical
limits are unchanged. No generated or downloaded mesh was used.

The relaxed-arm poses exposed two real defects during refinement: v6 folded
the full-growth upper torso; a weight-only v7 repair moved the fold to the
untrained walking upper arm. The v8 repair widens the radial shoulder-weight
feather. Compared with v6, geometry, UVs, five morph targets, material bytes,
regions and skeleton are exactly unchanged: only skin weights/joint assignment
and provenance differ. The original 10° walk / 8° heavy-walk arm swing remains.
No collision tolerance, exemption or region was changed to obtain a pass.

## Actual authored motion, deliberately partial

`blender/locomotion.py` builds the canonical armature, keys its Blender
quaternion/location channels, samples Blender's evaluated poses and removes
the Blender rest frames. A sampled bone-position comparison against the
existing FK checks that conversion. Exported clips use canonical identity
rest rotations and carry input hashes and explicit unapproved-source flags.

Only `idle_stand` (120 frames) and `walk`, `walk_heavy`, `walk_light` (32
frames each) are authored, all at 30 fps. Arms lower from the A-pose to
relaxed carriage, elbows bend gently, and walking adds restrained
counter-swing. Breathing and a small weight shift move the torso above
planted feet. Existing growth clearance and bearing still compose on top.

This is **four of seventeen clips**, not a completed registered set. The new
idle also exposes a real chaining gap: unchanged camp-rise endpoints return
to the old A-pose, more than 30 degrees from the new relaxed idle. They must
be adapted and revalidated; copying the other thirteen old clips does not
finish this source.

### Grounding problem and unapproved alternative

The committed source keeps the current rule: no locomotion hips
translation. Its registered root travel and contact markers are unchanged,
but they do not prove planted feet. With a hip at 0.94 m, an ankle at 0.08 m
and a 0.44 + 0.42 m leg, reaching 0.32 m ahead requires 0.9176 m: longer
than the entire straight leg. The short fixed-pelvis stance therefore slides.

Measured world-space left-stance ankle drift over frames 0–16:

| Walk | Registered cycle travel | Fixed-pelvis stance drift |
|---|---:|---:|
| Base | 1.28 m | 440.00 mm |
| Heavy | 1.18 m | 405.62 mm |
| Light | 1.36 m | 467.50 mm |

These failures are recorded explicitly by source tests. The in-place reel
removes root travel and must not be presented as proof of no sliding.

`--pelvis-study` is an **experimental, unratified alternative**, never the
default export. It authors only hips-Y, within an 85 mm downward bound;
root-Y/X, the rest skeleton, movement accounting and registered travel stay
unchanged. Measured drop ranges are base −76.14 to −18 mm, heavy −66.50 to
−18 mm, light −84.51 to −18 mm. Its unlayered world ankle stance is locked
to sub-micrometre numerical precision. That is not automatically a guarantee
for skinned soles, growth/bearing layers, transitions or fitted clothing;
the separate tests measure those surfaces too.

Adopting it requires Ollie's explicit approval and a narrow §2.10/§8
translation-layer amendment. It also needs two real integration fixes:

1. `animation.import_clip` currently discards `hips_translation`. An
   executable strict xfail preserves this evidence; the importer is unchanged.
2. Base/heavy/light hips translations must blend with the same gait weights
   as their rotations, then blend with idle during transitions. The preview
   implements this as a **source-inspection rule only**; the production
   composer/validator/runtime still need the approved implementation.

## Seam infrastructure

The [seam-equivalence proof](2026-09-08-uv-seam-proof.md) adds an isolated
helper and 74 adversarial tests. It requires explicit correspondence to the
original physical topology, exact seam-mate deformation attributes and
area-weighted physical normals. It rejects real cracks down to 1 nm,
forged correspondence and coincident disconnected surfaces.

This proves the proposed seam rule on fixtures, not production atlas support.
The existing raw-index manifold interpretation and missing metadata/normal
preservation remain unchanged. The report records the narrow contract/schema
clarification and downstream consumers needing work. No broad proximity weld
or relaxed manifold gate was introduced.

## Independent legs now gate body completion

Ollie's AD-023 correction requires calves, quads, hamstrings and glutes to
grow independently. The [requirement and migration boundary](2026-09-08-independent-muscle-growth.md)
is now part of the visual standard and character §13.25. The current
schema-1 body/motion tests still use aggregate lower mass; they do not satisfy
this requirement. `ch-muscle-growth` is a prerequisite of `ch-body-script`.

The separate lower-muscle source study uses four actual Blender `artist_leg_*`
keys on the held v8 basis. These are inspection fields, not production
schema keys. It leaves the unassigned anterior-pelvis/tibial/transition
remainder of the old shape inactive rather than mislabelling it as a muscle.
The follow-on [distinct v2 gallery](../../design/authoring/2026-09-08-lower-muscles-v2/index.html)
instead authors new anatomical fields: front quads, rear hamstrings, high
glutes and posterior calves. Its 33 independent geometry checks pass all 28
sampled complete-body configurations, but the glute has a shelf-like lower
edge. AD-025 requests roughly 1.5–2 times the added quad/hamstring/glute growth
for stronger clothed/game-scale readability. The separate
[v3 comparison](../../design/authoring/2026-09-09-lower-muscles-v3/index.html)
now shows those stronger peak targets and a 100 pt size proxy, with calves
unchanged. Its 37 scoped geometry checks pass; the glute lower taper improves,
but the angular upper ridge remains. Neither study is art-approved.
Production projection, versioned appearance keys, finished muscle shapes,
garments, bake and RealityKit still need the coordinated migration.

## Reproduce

Use the existing character environment and Blender 5.2.1 LTS. All authoring
commands build source geometry/animation from the scripts, not an external
mesh service. Use fresh output directories for diagnostic renders.

```sh
/Applications/Blender.app/Contents/MacOS/Blender --factory-startup -b --python-exit-code 1 --python tools/character/blender/body.py -- --out /tmp/ironroad-body-repeat.source.glb
/Applications/Blender.app/Contents/MacOS/Blender --factory-startup -b --python-exit-code 1 --python tools/character/blender/locomotion.py -- --out /tmp/ironroad-motion-repeat.source.glb
cmp /tmp/ironroad-body-repeat.source.glb assets/character/sources/base_body.source.glb
cmp /tmp/ironroad-motion-repeat.source.glb assets/character/sources/locomotion.source.glb
.venv-body-source/bin/python -m pytest tools/character/tests_source -q
.venv-body-source/bin/python tools/character/scripts/body_demo.py --clips-source assets/character/sources/locomotion.source.glb --natural-motion --out /tmp/ironroad-hero-motion-repeat
```

The optional pelvis experiment must be written to a separate diagnostic path,
never over the fixed-pelvis source:

```sh
/Applications/Blender.app/Contents/MacOS/Blender --factory-startup -b --python-exit-code 1 --python tools/character/blender/locomotion.py -- --pelvis-study --out /tmp/ironroad-pelvis-study.source.glb
IRONROAD_LOCOMOTION_SOURCE=/tmp/ironroad-pelvis-study.source.glb .venv-body-source/bin/python -m pytest tools/character/tests_source/test_locomotion_source.py -q
```

## Verification and limitations

Completed checks on the exact v8 body and fixed-pelvis motion hashes above.
The combined 389-test row is the earlier `b7838f7` checkpoint, before the
distinct v2 source was added; later study evidence is separately scoped:

| Check | Result and scope |
|---|---|
| Combined source/tool/gallery suite at `b7838f7` | 389 passed, 14 skipped, 1 strict xfail, 235.80 s. Includes the body, four-clip motion, first independent-muscle experiment, preview controls, topology helper and source regressions at that checkpoint; do not add subset counts together. |
| Body source + refinement regressions | 89 passed, 13 skipped, 155.64 s; fresh Blender regeneration byte-identical, all 27 legacy rest-growth samples, and three new shoulder/material regressions. Skips are duplicate non-sided measurements. |
| Motion source + intersection-helper regressions | 45 passed, 1 skipped, 1 strict xfail, 68.56 s. All 12 complete-body collision samples (zero/full legacy growth × idle 0/60 and walk 0/8/16/24, bearing 1) and all 17 legacy sole/gait samples pass. Not the full posed matrix. |
| Seam-equivalence fixtures | 74 passed; isolated helper only, not production seam import. |
| Independent-muscle source experiment | 94 passed; independent controls and source preservation, not production growth/pose/garment acceptance. |
| Distinct v2 fast source/tool subset | 347 passed in 11.38 s, including 20 new sculpt and 67 new comparison tests. Excludes the slow body/refinement/locomotion suites and separately run posed-sculpt matrix. |
| Distinct v2 independent geometry | 33 passed in 190.15 s, including 28 complete-body rest/idle/walk configurations and four isolated muscle-peak checks. Legacy mass/lean off, bearing 1; not full production growth/pose/garment acceptance. |
| Final v3 fast source/tool subset | 417 passed in 17.26 s; includes the prior fast suites, 20 stronger-sculpt tests and 50 stronger-comparison tests with completed images. Same slow-suite exclusions as the v2 fast subset; do not sum overlapping counts. |
| Stronger v3 independent geometry | 37 passed in 198.82 s: 28 complete-body configurations with zero raw intersections/inversions/degenerates, four additional surface-only 0.75 interaction samples, and five source/locality checks. Legacy mass/lean off, bearing 1; no garment or full-production pass. |
| Art + roadmap suites | 43 passed; art validator and generated-page freshness also pass. |
| Full unchanged shipped-asset conformance | 59 passed, 1 skipped, 2523.07 s, `IRONROAD_FAST` unset. This checks the existing shipped body/garments; it is not new-source or independent-muscle acceptance. |

The motion skip explicitly records that the default fixed-pelvis source
cannot lock subframe world stance. The strict xfail preserves the unchanged
production importer's loss of hips translation. Neither is hidden as a pass.

The source rest-grid test now batches the existing intersection narrow phase
to bound temporary memory. It preserves the full original `cKDTree.query_pairs`
candidate list/order, the exact triangle kernel and the existing thresholds.
Five parity/candidate-coverage tests check that equivalence. The test applies
the substitution locally and restores it afterwards; no hashed production
validator module changes or reduced geometry sampling were needed.

The new [offline viewer](../../design/authoring/2026-09-08-hero-motion/index.html)
shows breathing/turnaround, an idle-to-walk blend and sequential growth with
the same walking clock. **It is the dated v6 reel, not a capture of v8.** Its
receipt pins body `150539e4…`; its known full-growth shoulder fold remains in
the movie. All 630 rendered and decoded frames, 21-second duration, 30 fps and
804 × 1748 dimensions were verified. Its [receipt and reproduction notes](../../design/authoring/2026-09-08-hero-motion/README.md)
distinguish complete movie decoding from pose/art/device acceptance. The
[first body reel](../../design/authoring/2026-09-08-body-demo/README.md) remains
unchanged historical evidence for its earlier source hash.

Still open: independent-muscle production migration; convincing shoulders under every pose/growth state; finished
face, skin and atlas; full posed-body/camp conformance; the pelvis/seam
decisions and implementation; body approval and freeze; production clothing
and equipment; separate-session integration and actual map/fight captures;
independent art critique and signed-device performance. This is progress
toward the dressed, animated Closer-map hero, **not that deliverable finished**.

The binding AD-023 product requirement is recorded, but no executable schema
registry, golden vector, hashed `ironroad_character` module, built body,
garment, prop, USDZ, iOS or watchOS source has changed in this checkpoint.
