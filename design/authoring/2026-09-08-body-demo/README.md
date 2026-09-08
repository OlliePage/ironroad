# Body motion study — 2026-09-08

**Completed authoring reel:** `demo.json` records all 630 rendered and decoded
frames, 21 seconds, 30 fps, 804 × 1748. Movie SHA-256:
`f1d2523266e934e05bfb1b947ad3d847142912419bda86e898abcba644481620`.

Open `index.html` locally and choose a chapter, or open
`body-demo.mp4` in QuickTime. The viewer has native video controls, chapter
seeking and replay.
It needs no server, account, network request or package installation, and
does not autoplay (including when Reduce Motion is enabled).

This is a **stage-two authoring preview**, not a game capture, production
asset, approved appearance, body freeze or phone-performance result.
Visual authority remains [AD-018](../../../docs/art/visual-standard.md).

## What is shown

| Time | Actual source operation |
|---|---|
| 0–6 s | Full camera orbit around the untrained exported rest mesh. |
| 6–12 s | Existing registered walk, including its gait/bearing/clearance composition, with root travel deliberately removed. Six frames blend from rest into walking. |
| 12–21 s | The same walking clock continues while upper mass, lower mass and definition rise sequentially on the contract's 0.025 display grid. |

The orthographic camera scale stays fixed at 4.05 m throughout. Skeletal
height remains 1.80 m; growing mass does not enlarge the whole character.
Resolution is 804 × 1748, exactly twice the 402 × 874 iPhone 17 Pro
reference framing. This is a portrait inspection stage, **not** the approved
Closer map camera or fight renderer.

Input is `assets/character/sources/base_body.source.glb`, SHA-256
`ead31921f2ca33ec493b71d1140c4ec29bfbee58a6ccf18d2277a791661eb3b6`:
12,331 vertices and 24,658 triangles, with its own embedded provisional skin
texture and material factors. There is no mannequin fallback or painted-on
equipment. The animation comes from the existing `body/clips.glb`, not
AI-generated video or newly improved animation.

## Reproduce

From the repository root, with the existing character Python environment,
Blender 5.2.1 LTS and Xcode's Swift toolchain on macOS:

```sh
.venv-body-source/bin/python tools/character/scripts/body_demo.py --out /tmp/ironroad-body-demo-new
open /tmp/ironroad-body-demo-new/body-demo.mp4
```

For the dated reel beside this README, check its receipt and open its viewer:

```sh
.venv-body-source/bin/python -m pytest tools/character/tests_source/test_body_demo.py -q
open design/authoring/2026-09-08-body-demo/index.html
```

The receipt test skips while `demo.json` is absent; that skip is not a
successful movie check. A fresh render's output directory contains the
movie/evidence, not a copied HTML viewer.

Use a fresh output directory: the command refuses to overwrite an existing
movie/receipt/still and refuses asset, app, tools or docs output directories.
`--preview-only` produces four diagnostic composition stills and an explicitly
incomplete receipt; `--width 402` offers a smaller render at the same ratio.

The preparation step uses the **unchanged** sculpted loader, morph evaluator,
registered gait composer, forward kinematics and linear skinning in the
pinned character Python environment. Temporary arrays are handed to Blender
only for drawing: no source regeneration, mesh modifiers, garment fitting,
asset build, sprite bake, USDZ conversion or application integration occurs.
Any authored hips offsets are applied; authored root distance is not applied
again. UV origin is converted from glTF top-origin to Blender bottom-origin.

Blender EEvee renders 630 frames at 30 fps to H.264. The Swift verifier then
**decodes every frame** with AVFoundation, checks ordering, and extracts
`poster.png`, `walk.png` and `growth.png` from the encoded movie itself.
`demo.json` records source/code/texture hashes, all 630 sampled channel/clip
states, render completion, decoded dimensions/frame count/duration, and
movie/still hashes. Inputs must remain unchanged throughout generation.

The receipt is dated evidence, not a promise that future source versions
match this video. Reproduction uses the input versions recorded in its
commit; future pipeline edits do not rewrite this historical reel.

## Verification of this reel

- Combined demo, viewer, art and roadmap tests: **84 passed in 9.87 s**, no
  skips, including the completed receipt and movie/still hashes.
- Eleven quick existing source checks pass (88 deselected). No asset changed;
  the earlier full source and shipped-asset conformance runs remain the
  separate historical checkpoint in the body report.
- An additional AVFoundation read confirms the actual track is H.264 and
  all decoded presentation times are `frame / 30`, starting at zero.
- All 630 projected poses fit below the header and above the footer without
  head, hand or foot cropping. Stills inspected here come from the encoded
  movie, not the initial composition renders.
- Independent technical code review found no current blocker. Independent
  viewer QA exercised actual offline Chrome playback, all three chapter
  seeks, Enter activation, Space replay, decoded-frame progress and visible
  missing-source fallback. Six viewport widths from 320 to 1280 px preserve
  the portrait ratio with no horizontal overflow. This is not phone/Safari
  playback or art sign-off.

## What remains wrong or unproven

- The shoulder transitions are coarse; arm deformation is not convincing.
- The face/UV projection and skin material are provisional. Production seam
  interoperability is still tracked separately as `ch-body-uv-seams`.
- The existing walk is basic, especially its arms. Showing it does not pass
  natural-motion, grounded-foot or full posed-collision acceptance.
- No production clothing, equipment, terrain, enemy, combat sequence or
  map movement is demonstrated. No phone or Watch build was changed.
- Editor lighting and smooth mesh normals are diagnostic presentation, not
  an approved replacement for either production rendering treatment.

The next authoring work is the anatomical transitions, face/material/UV
work and convincing deformation. A separate session must integrate the
unchanged source first, then obtain actual game-camera evidence and the
independent/human approvals required by the art contract. The body node
remains **active**, not complete, based on this reel.
