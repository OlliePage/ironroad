# Plan A: the bake package and the production renderer (P3, P4a, P5, P6)

> Workspace paths below are relative to the main repository root. They name the
> original character-contract checkout; verify its availability before resuming.
> Historical test evidence is unchanged by this path normalisation.

**Design:** `docs/superpowers/specs/2026-09-04-avatar-demo-path-design.md`
(read it first; the atlas format, colours, sizes and decisions are there).
**Contract:** `docs/character/character-contract.md` §1.6, §2.10, §2.11, §2.14,
§3.7, §5, §6, §8.6, §9.3, §9.5, §11.4, §13.6, §13.21, Appendix E.
**Branch:** `avatar-p1-texcoords` in the worktree
`.claude/worktrees/character-contract`.

## Rules for the implementer

- Absolute paths, only under the worktree. Never edit
  `docs/character/character-contract.md`, anything under
  `tools/character/ironroad_character/`, `assets/character/{body,garments,
  props,specs}`, or `tools/character/tests/`. The bake package is a
  **consumer** of those; if you believe one of them must change, stop and
  report why. (Editing a pipeline module stales every asset manifest and costs
  an 80-minute rebuild and conformance run.)
- Do not run `build_all.py`, `python -m ironroad_character build/verify`,
  `tests/test_conformance.py` or `tests/test_validate_smoke.py`.
- Python is `.claude/worktrees/character-contract/.venv/bin/python`
  (3.11, numpy 2.4.6, scipy, scikit-image, pytest). The bake package may import
  only `ironroad_character`, numpy, scipy, scikit-image and the standard
  library.
- The shell guard blocks heredocs and computed executables; use the Write and
  Edit tools for files and plain single commands. No tool call may run longer
  than ten minutes; run anything longer detached to a log and poll it.
- Test first, one commit per task on the branch, message says what and why,
  trailer lines:
  `Co-Authored-By: Claude Fable 5.1 <noreply@anthropic.com>` and
  `Claude-Session: https://claude.ai/code/session_01SNMk9PsJCSHCyqyr44TMhb`.
  Do not push.
- No comment or docstring may assert a mechanism you have not just executed or
  read; every test must be one a one-line change to the code would fail.
- Report, never patch around, anything here that turns out to be wrong.

## Layout

```
tools/character/ironroad_bake/{__init__.py, __main__.py, raster.py, png.py, compose.py, aura.py, profile.py, atlas.py, bake.py, cli.py}
tools/character/tests_bake/{__init__.py, conftest.py, test_raster.py, test_png.py, test_compose.py, test_aura.py, test_profile.py, test_atlas.py, test_bake.py}
assets/character/profiles/{journey.json, equipment.json, README.md}
assets/character/appearances/{preview.json, preview_tunic.json, appendix_a.json, novice.json, veteran.json}
tools/character/scripts/bake_demo_set.py
.gitignore: assets/character/bakes/
```

`tests_bake/conftest.py` puts `tools/character` on `sys.path` like
`tests/conftest.py` does. Run with
`cd .claude/worktrees/character-contract/tools/character && ../../.venv/bin/python -m pytest tests_bake -q -p no:cacheprovider`.
Tests that need the committed assets read them from `assets/character`
(`REPO_ROOT = Path(__file__).resolve().parents[3]`) and skip if absent.

---

## Task 1 — `raster.py`: a vectorised rasteriser, byte-identical to the proof renderer when unlit

`rasterize(V, F, camera, width, height, origin, *, colors, normals=None, uvs=None, textures=None, materials_per_tri=None, shading=None) -> (H, W, 4) uint8`

The public entry is a superset of `ironroad_character.render.rasterize`. With
`normals=None` and only `colors` it must produce the **same bytes** as
`render.rasterize` on the same inputs.

Algorithm: project with `render.project`; per-triangle pixel bounding boxes
(clipped to the canvas, same `floor`/`ceil` as `render._triangle_bbox_px`);
bucket triangles by bbox size class `s ∈ {4, 8, 16, 32}` (the smallest class
that contains the bbox); for each class build the `(T, s, s)` grid of pixel
centres by broadcasting, compute `w0, w1, w2` exactly as `render.rasterize`
does (same formulas, same division by the signed area, same `>= 0` inside
test), mask inside-and-on-canvas, gather candidate fragments `(pixel_index,
depth, tri, w0, w1, w2)`; triangles larger than 32 px go through the existing
per-triangle loop. Resolve depth by `np.lexsort((depth, pixel_index))` and keep
the first fragment per pixel (`np.unique(..., return_index=True)`); ties keep
the earlier triangle in `F`, which is what the proof renderer's `<` test also
does when it iterates in order. Prove the tie rule with a test of two coplanar
triangles.

Shading of the winning fragments only, in one vectorised pass:

- unlit: the triangle colour;
- lit (`normals` given): interpolated normal, renormalised, flipped if facing
  away from the camera, zero-length → `-forward` (the proof renderer's rules),
  `shade = 0.30 + 0.70·max(0, n·L)` with `L = render.key_light_world(camera)`,
  plus `rim = 0.35·(1 − max(0, n·v))³·(0.80, 0.90, 1.00)` where `v = −forward`,
  plus Blinn-Phong `spec = ks·max(0, n·h)^p` with `h = normalize(L + v)`,
  `p = 8 + 56·(1 − roughness)`, `ks = 0.08 + 0.42·metallic`, multiplied by the
  material's `definition` factor (1 by default). Final RGB clipped to [0, 255].
  A `Shading` dataclass carries the constants so tests can pin them.
- textured: `uvs` (N, 2) and `textures` a list of decoded `(Th, Tw, 4)` uint8
  images, `materials_per_tri` an `(M,)` index into a list of `Material`
  dataclasses `(base_color (4,), metallic, roughness, texture_index | None,
  definition)`; the fragment's base colour is `base_color × texel` with nearest
  texel at `(floor(u·Tw) mod Tw, floor(v·Th) mod Th)` (glTF's top-left origin;
  no flip).

**Tests (`test_raster.py`)**: byte identity with `render.rasterize` on the unit
cube (unlit, three cameras) and on the committed body at yaws 0, 90, 180 at
64 px/m; the coplanar tie rule; Lambert oracle on the split-vertex cube (copy
the helper from `tests/test_render.py`) with `rim` and `spec` zeroed via
`Shading`; a rim test: a sphere-ish shape's silhouette pixels are brighter than
its centre pixel when only the rim term is enabled; a texture test: a quad with
a 2×2 checker texture renders four distinct blocks in the right places; a
speed test that rasterises the committed body at 192 px/m (the 3× journey
canvas) in under 0.6 s wall time on this machine, printed, not just asserted.

## Task 2 — `png.py`: decode embedded textures

`decode(png_bytes) -> (H, W, 4) uint8` for 8-bit colour types 2 (RGB) and 6
(RGBA), non-interlaced, filters 0–4. Unfilter per row: filters 0–2 vectorised,
3 and 4 as loops over bytes only in the rows that use them. RGB gets alpha 255.
Reject anything else with `ValueError` naming the feature.

**Tests (`test_png.py`)**: round trip through `render.encode_png` (filter 0);
hand-built rows with filters 1, 2, 3 and 4 against a tiny reference unfilter
written in the test; the demo tunic's weave PNG decodes to 64×64 with only the
two expected colours.

## Task 3 — `profile.py` and the two profiles

`load_profile(path) -> Profile` validating Appendix E's fields (`yaws_deg`
non-empty ints, `elevation_deg`, `pixels_per_metre > 0`, `frames` either
`{"all": true}` or `{"stride": n ≥ 1}`, `reduce_motion` bool, `canvas ==
"derived"`, optional `clips: [names in the registry]`), with
`Profile.sha256` = sha256 of the file bytes. `canvas_size(profile)` calls
`render.canvas_for_render_volume(ppm, elevation)`.
`sampled_frames(clip_meta, profile) -> list[int]`: all frames, or `0, s, 2s, …`
plus every marker frame plus the last frame of a `once` clip, sorted, unique;
under `reduce_motion` only frame 0 of the idle clips and nothing else (§8.6).
The clip registry is `contract.CLIPS` (name, kind, frames, markers, root
motion); read it, do not copy it.

Write `assets/character/profiles/journey.json` (8 yaws from 180 by 45°,
elevation 20, 64 px/m, stride 2, reduce_motion false), `equipment.json` (8 yaws
from 0 by 45°, elevation 10, 160 px/m, stride 2, `clips: ["idle_stand"]`) and
a `README.md` stating the `clips` extension and the stride rule from the
design.

**Tests**: validation rejects each malformed field; stride sampling keeps
markers (`unpack` at stride 2 must contain 40; `rise_camped` at stride 3 must
contain 25, 50, 80 and 99); reduce-motion sampling; both profiles load and
their canvases match `render.canvas_for_render_volume` (218×210 for journey,
per the pinned test in `tests/test_render.py`; compute equipment's).

## Task 4 — `compose.py`: one frame of the dressed, posed character with occlusion and props

Inputs: `Assets` (body doc, clips doc, worn docs by slot, camp prop docs by id,
all read once with `gltf.read_glb`), `Appearance` (channels from
`appearance.channels_from_levels`, `mu, ml, le, b` in [0, 1] from the channels
divided by 1000 as `preview_dressed.py` does, aura tier, worn map), clip name,
frame, yaw, profile.

Steps, each its own function with a test:

1. `pose_body(...)`: `animation.compose_pose` → `forward_kinematics` with the
   hips offset → `linear_blend(morph.evaluate(prim, mu, ml, le), …)`. Same for
   every worn garment primitive (they carry the body's targets and their own
   weights). A prop with no skin is placed by its socket: use the built prop's
   world positions (already at the socket at rest) transformed by the socket's
   parent joint's posed world transform relative to rest.
2. `apply_occlusion(...)`: build `occlusion.WornItem`s from each worn doc's
   `extras.ironroad` (`id, slot, hidden_vertices, occludes, coverage`), call
   `occlusion.resolve(worn, aura_tier, camp_state)`; drop body triangles whose
   three vertices are hidden; drop `weapon`/`shield` items when
   `hidden_props` says so; `pack_worn` likewise. `camp_state` for a frame is
   the state whose clips include the clip (idle → its state; enter clip →
   entering state; rise clip → the state being left before the marker, per
   §8.6, and the state being entered after).
3. `props_for_frame(clip, frame) -> (worn_pack: bool, ground_props: list[str])`
   from `contract.CAMP_STATES` and the markers: before a marker frame the
   leaving state's set, from the marker frame on the entering state's set;
   idles show their state's set; locomotion and `idle_stand` show `pack_worn`
   only. Table-test every clip's marker frames.
4. `depth_bias`: each worn item's fragments get `−depth_mm/1000` along the
   camera forward (toward the camera), from `contract.slot_by_id(slot).depth_mm`
   (check the attribute name in `contract.py`; report if absent).
5. `frame_geometry(...)` returns two `Layer`s (`character`, `props`), each a
   list of `(V, F, normals, uvs, material_index)` batches plus the material
   table, and `sockets` in world space (`ground` = root, `halo` = `socket_halo`
   posed, and the root-child sockets `pet, fire, bedroll, pack_ground`).

**Tests (`test_compose.py`)** against the committed assets: the tunic hides
torso triangles (fewer body triangles than the bare body; the hidden set
matches `extras.ironroad.hidden_vertices`); weapon dropped in `idle_seated` and
kept in `idle_stand`; `props_for_frame` table; a seated frame's `hips` is lower
than the standing one's; the posed halo socket sits above the posed head
(`y` greater than every head-region vertex).

## Task 5 — `aura.py`

Image-space layers on a canvas whose pixel ↔ world mapping is the camera's:
`pool(canvas, camera, origin, ppm, ground_world, a, colour)` draws the §6
ellipse (radii `(0.36, 0.48)·(1 + 0.5a)` in `z, x`) projected through the
camera (sample the ellipse boundary in world space, project, fill the polygon
with a radial alpha falloff from 0.35 at the centre to 0 at the edge);
`cast(...)` a disc of radius `min(0.45 + 0.50a, 0.95)` at alpha 0.18 falling
to 0; `contact_shadow(...)` a dark ellipse `(0.12, 0.18)` m at alpha 0.35;
`rim_outline(rgba, a, colour, width_px)` the alpha mask dilated by
`round(width_px)` minus the mask, at alpha `0.8a`; `motes(rgba, key_hex,
bounds_px, count, frame, reduce_motion)` `12 + 48a` two-pixel dots at
positions from a SplitMix64 stream seeded by FNV-1a of the key hex (write both
in this module; 30 lines), drifting by `frame` unless reduced. `halo_disc(...)`
returns a tessellated disc (24 segments) of radius 0.26 m at `socket_halo` in
the plane perpendicular to the camera's forward, as geometry the rasteriser
draws first with depth test, unlit, colour gold to white by radius.

Tier gating by `appearance.aura_tier` and the layer list in the design.

**Tests**: pool coverage at `a = 0` versus `a = 1` grows by the contract's
factor within 5 %; the halo disc's projected radius is `0.26·ppm` px within
one pixel; motes are identical across two calls with the same key and frame,
differ for a different key, and identical across frames when reduced.

## Task 6 — `atlas.py` and `bake.py` and the CLI

`crop(rgba) -> (rgba, origin)` to the alpha bbox with a 1 px transparent
margin; `pack(sprites, max_width=2048)` shelf packing in the given order,
returning rectangles and the sheet; `write_atlas(dir, atlas_dict, sheet)`
writing `atlas.json` (indent 2, sorted keys) and `sheet.png` via
`render.encode_png`.

`bake(appearance_path, profile_path, out_root, force=False) -> Path`: read
inputs, compute the key and the bake id (fingerprints from the committed
manifests: `json.loads(path.read_text())["fingerprint"]`; write the small
helper here), skip if `out_root/<bake_id>/atlas.json` exists unless `force`,
else render every (clip, frame, yaw) per the design, pack, write, and print the
bake id, the sprite count and the wall time. `python -m ironroad_bake bake
<appearance.json> <profile.json> [--out assets/character/bakes] [--force]`.

**Tests (`test_bake.py`)**: T-DET-05 real vector: `bake_id` for
`appendix_a.json` + `journey.json` against the committed manifests equals a
hex you compute once and pin (state in the test that it changes when any input
changes, and prove it by a mutated profile giving a different id); a tiny
profile (`yaws [180], stride 30, clips ["idle_stand"]`) bakes twice to
byte-identical `sheet.png` and `atlas.json`; the atlas validates against the
schema in the design (every sprite rect inside the sheet, `origin + size`
inside the canvas, `ground_by_yaw` inside the canvas, `frames_by_yaw` counts
equal `sampled_frames`); the journey profile's canvas is 218×210; a
`character` sprite of `idle_stand` frame 0 at yaw 180 is roughly 115 px tall
(within 10 px); the `props` layer is null on `idle_stand` and non-null on
`idle_camped`; with `preview_tunic.json` the torso pixels differ from
`preview.json`'s.

Write the five appearance files named in the design. `PreviewSkillState`'s
levels are in `Apps/Shared/PreviewSkillState.swift` (chest 62, back 64,
shoulders 58, biceps 55, triceps 57, forearms 44, quads 61, hamstrings 52,
glutes 54, calves 38, core 47, endurance 66, conditioning 49, flexibility 33,
prayer 45). Appendix A's are in `tools/character/README.md`.

## Task 7 — `scripts/bake_demo_set.py` and timing

Bake the five appearances for both profiles into `assets/character/bakes/`,
then copy each `<bake_id>/` into `Apps/iOS/Resources/Bakes/` and write
`Apps/iOS/Resources/Bakes/index.json`:

```json
{"schema": 1, "default": "<bake_id of preview × journey>",
 "profiles": {"journey": {"sha256": "…"}, "equipment": {"sha256": "…"}},
 "fingerprints": {"base_body": "…", "clips": "…", "tunic_linen": "…", "cuirass_iron": "…", "brigandine_leather": "…", "spear_ash": "…", "pack_worn": "…", "pack_ground": "…", "fire": "…", "bedroll": "…"},
 "bakes": [{"bake_id": "…", "appearance_id": "preview", "profile_id": "journey", "appearance_key": "…", "dir": "<bake_id>"}]}
```

The Swift side recomputes the bake id from these fingerprints and shas, so
record them exactly as the Python side used them. Run it detached (it takes
minutes), report the per-bake wall time and sprite count, and send the journey
sheet of `preview_tunic` and the equipment sheet of `veteran` to Fable by
naming their paths in your report. If a journey bake exceeds two minutes, say
so with the per-sprite time; do not reduce the profile silently.

## Final check

`../../.venv/bin/python -m pytest tests_bake -q -p no:cacheprovider` green;
`../../.venv/bin/python -m pytest tests -q -p no:cacheprovider --ignore=tests/test_conformance.py --ignore=tests/test_validate_smoke.py`
still 508 passed, 13 skipped (you must not have touched it, but prove it).
Report commits, counts, timings, the two sheet paths, and every mismatch
between this plan and the code.
