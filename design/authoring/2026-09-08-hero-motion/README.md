# Relaxed stance and motion study — 2026-09-08

The body and four-clip animation sources are described in the
[source checkpoint](../../../docs/character/2026-09-08-hero-motion.md).
This is a stage-two authoring preview, not an app capture, production asset,
body freeze or approval of the hero's appearance. Visual authority remains
[AD-018](../../../docs/art/visual-standard.md).

**Dated v6 evidence, not the latest v8 body.** This completed reel pins body
`150539e41c3cded54f03b8f25dbca1aa353e8d3a5e0ad9b46a72c427021c44f4`
and movie `b8e4c936ec13552f20ff8351044066ea8c49e0390a38f2491e297cd1bf19ba97`.
Its full-growth relaxed/walking shoulder fold was subsequently repaired in
v8 by changing weights; the movie and its receipt deliberately remain intact.
Its original [v6 source](body-v6.source.glb) is preserved here for inspection,
not promoted as the current body. Its single lower-body control also predates AD-023's required independent
calves/quads/hamstrings/glutes. It is not evidence that requirement is done.

Open `index.html` and choose a chapter. It is an offline player with native
controls, keyboard-operable chapter seeking and replay, and no autoplay.
It requires no server, account, package installation or network request.

| Time | Actual operation |
|---|---|
| 0–6 s | Authored breathing/weight-shift idle with relaxed arms; full camera orbit. |
| 6–12 s | Six-frame blend from the continuing idle into the new in-place walk. |
| 12–21 s | The same walk clock continues as upper mass, lower mass and definition rise in sequence on the 0.025 display grid. |

The fixed-scale orthographic inspection camera is not the Closer-map or
fight camera. The 804 × 1748 output is exactly twice the 402 × 874 iPhone
17 Pro reference ratio. Root travel is deliberately removed. The body
grows through its actual shape keys and skinning, not a whole-mesh scale or
a camera zoom; its grounded rest stature is checked across all 27 growth
samples before the preview labels it 1.80 m.

The selected four clips are read directly only after validating canonical
rest frames, joint identity/positions, clip names, frame/timestamp counts,
sampled track shapes and finite unit rotations. The unchanged production
morph evaluator, gait rotation composer, FK and linear skinning compute the
vertices. The source-only offset rule also keeps hypothetical pelvis gait
variants consistent with rotation weights. **This reel uses the default
fixed-pelvis source**, not the experimental lowered-pelvis alternative.

Blender draws cached positions with the body's own UVs, embedded provisional
256-pixel palette and material factors. It does not author a replacement
body during rendering. The source still has high/squared shoulders and a
provisional face/material; no production garment is fitted or painted on.

## Reproduce and verify

From the repository root, with its pinned character Python environment,
Blender 5.2.1 LTS and Xcode's Swift toolchain:

```sh
.venv-body-source/bin/python tools/character/scripts/body_demo.py --source design/authoring/2026-09-08-hero-motion/body-v6.source.glb --clips-source assets/character/sources/locomotion.source.glb --natural-motion --out /tmp/ironroad-hero-motion-new
.venv-body-source/bin/python -m pytest tools/character/tests_source/test_body_demo.py tools/character/tests_source/test_body_demo_viewer.py tools/character/tests_source/test_motion_study.py -q
open design/authoring/2026-09-08-hero-motion/index.html
```

Use a new output directory. The script refuses to overwrite an existing
movie, still or receipt and refuses asset/app/tool/doc output directories.
The explicit `--source` selects the archived v6 mesh. Omitting it selects the
current v8 source and produces a new study, not this historical v6 movie.
The receipt also pins the original renderer/tool revisions; current-code
reruns must receive a new receipt rather than relabelling this one. Do not
replace the committed current source to reproduce historical footage.
`--preview-only` produces four diagnostic stills and an explicitly
incomplete receipt; it cannot stand in for a completed video.

`demo.json` is written after rendering and AVFoundation decoding. Completion
requires all 630 rendered frames, all 630 decoded frames, correct 21-second
duration/30 fps/dimensions, and unchanged inputs throughout the render.
`poster.png`, `walk.png` and `growth.png` are extracted from the encoded movie.
The receipt pins source/code/texture hashes, sampled poses and output hashes.
It is dated evidence: future source changes must not rewrite this reel.

## What this does not prove

- The committed fixed-pelvis walk still slides 440 mm during a base-walk
  half stance relative to its registered travel. In-place animation hides
  that ground-relative discrepancy; this reel is not a no-skate pass.
- Only four of seventeen clips are newly authored. Old camp-rise endpoints
  still need adaptation to the new idle. Full posed-collision acceptance and
  convincing deformation remain open.
- The production texture atlas/seams, skin materials and equipment remain
  work. This is not the approved dressed hero over the map.
- No move-point spending, terrain, combat, runtime integration, phone/Watch
  performance, independent art score or human approval is demonstrated.

The [checkpoint report](../../../docs/character/2026-09-08-hero-motion.md)
records the tests separately from the finished-movie receipt. The earlier
[body study](../2026-09-08-body-demo/index.html) remains available for comparison.
