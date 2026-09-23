# P1 texture coordinates, and the proof renderer's normals and supersampling

> Workspace paths below are relative to the main repository root. They name the
> original character-contract checkout; verify its availability before resuming.
> Historical test evidence is unchanged by this path normalisation.

**Date:** 2026-09-04 · **Branch:** `avatar-p1-texcoords` (off
`worktree-character-contract`) · **Parent plan:**
`docs/superpowers/plans/2026-09-04-production-avatar-punch-card.md`, items
**P1** and the renderer half-day under **P4** ("either way the proof renderer
in `render.py` gets normals and 3× supersampling").

## What this delivers, and what it will look like

1. **Texture coordinates survive the format.** A garment or prop source with
   UVs (`TEXCOORD_0`) reads into `gltf.Primitive.texcoords`, is carried
   untouched through `build_garment` and `build_prop`, is written back out as
   `TEXCOORD_0`, and reads back equal. Today the reader and writer both skip
   the attribute, so no texture can ever reach a render.
2. **T-GAR-14 ties textures to UVs.** A material that carries a texture must be
   used only by pieces that carry texture coordinates; a textured piece without
   them fails T-GAR-14 with the piece named.
3. **The demo sources carry UVs, and the tunic carries a texture.** Every demo
   garment piece and prop piece gets a deterministic planar UV projection in
   [0, 1]; the linen tunic's material gets a 64 × 64 procedural weave PNG as its
   `baseColorTexture`. This is not art: the proof renderer does not sample
   textures yet, so nothing looks different. It exists so the committed assets,
   their manifests and the conformance suite exercise the whole path.
4. **Previews stop lying about the geometry.** `preview` (and the contact sheet
   every `build` writes) renders with Lambert shading from per-vertex normals
   under a fixed camera-relative key light, at 3× supersampling with
   premultiplied-alpha downsampling. Today's preview is a flat silhouette in
   one colour; after this, the body reads as a body: the chest, the arm
   cylinders and the thigh each shade across their curvature, and edges are
   anti-aliased. Previews stay unhashed and uncompared (§9.4).

Nothing here changes any built geometry: positions, targets, weights, regions
and clips are byte-identical before and after. Only the new `TEXCOORD_0`
accessor, the tunic's texture and the previews change. The manifests will be
stale after the module edits (they hash every `.py`); Fable rebuilds once at
the end with `tools/character/scripts/build_all.py`.

## Rules for the implementer

- Work only under `.claude/worktrees/character-contract/`.
  Use absolute paths. Refuse any edit outside that tree.
- **Do not edit** `docs/character/character-contract.md`, anything under
  `assets/character/`, or `tools/character/tests/fixtures/`. If a task cannot
  be done without changing one of those, stop and report why.
- **Do not run** `tools/character/scripts/build_all.py`, `python -m
  ironroad_character build`, `verify`, `tests/test_conformance.py` or
  `tests/test_validate_smoke.py`. T-MAN-01 and `verify` fail by design until
  the rebuild; that is expected and not yours to fix.
- Run the module tests from inside `tools/character` with the repo's venv:
  `cd .claude/worktrees/character-contract/tools/character && ../../.venv/bin/python -m pytest tests/test_gltf.py tests/test_render.py -q`
  and so on. The full module suite (everything except the two files above)
  takes about six minutes; run it once at the very end.
- Write each test so that a one-line change to the production code would
  fail it. Never write a comment or docstring asserting a mechanism you have
  not just executed or read; if a comment claims something, a test proves it.
- Commit after each task on the branch `avatar-p1-texcoords` with a message
  that says what changed and why. Do not push.
- Report, do not patch around, anything in this plan that turns out to be
  wrong against the code.

## Where things are

| Thing | Path (under the worktree root) |
|---|---|
| glTF codec | `tools/character/ironroad_character/gltf.py` |
| Garment and prop builds | `tools/character/ironroad_character/garment.py` |
| Validators | `tools/character/ironroad_character/validate.py` |
| Demo sources | `tools/character/ironroad_character/demo_garments.py` |
| Proof renderer | `tools/character/ironroad_character/render.py` |
| CLI (preview, build's contact sheet) | `tools/character/ironroad_character/cli.py` |
| Normal helpers | `tools/character/ironroad_character/geometry.py` (`vertex_normals`, `face_normals`) |
| Tests | `tools/character/tests/test_gltf.py`, `test_render.py`, `test_wrap.py` |
| Reference body for tests | `test_wrap.py::reference_body` fixture, `body.build_body({"resolution": 0.03})`, ~35 s |
| Pipeline README | `tools/character/README.md` |
| Artist guide | `docs/character/garment-authoring-guide.md` |

---

## Task 1 — `TEXCOORD_0` through `gltf.py`

**Model.** Add to `Primitive`, directly after `normals`:

```python
texcoords: np.ndarray | None = None  # (N, 2) float64, glTF convention: u right, v down from the image's top-left; carried verbatim, never flipped
```

Every construction of `Primitive` in the package and the tests passes
`normals`, `joints`, etc. by keyword, so inserting the field there is safe;
confirm with `grep -rn "Primitive(" tools/character` before relying on it.

**Writer.** In `write_glb`, after the `NORMAL` attribute and before
`JOINTS_0`:

```python
if prim.texcoords is not None:
    attributes["TEXCOORD_0"] = add_accessor(prim.texcoords, _COMPONENT_TYPE_FLOAT, "VEC2", target=34962)
```

`float32`, no quantisation (§1.5 quantises positions and deltas, not UVs).

**Reader.** In `read_glb`'s per-glTF-primitive loop, read `TEXCOORD_0` when
present. glTF allows it as `FLOAT`, or as normalised `UNSIGNED_BYTE` /
`UNSIGNED_SHORT` (`accessor["normalized"] == true`); honour the normalised
forms by dividing by 255 or 65535. Do **not** apply the node transform (UVs
are invariant to it). Accumulate into the group like normals and merge with
`_merge_optional`, so a node whose glTF primitives disagree on carrying
`TEXCOORD_0` yields `texcoords=None` for the merged Primitive, exactly as
normals do today. Pass `texcoords=` in the `Primitive(...)` at the end of the
merge.

**Docstring.** Add one line to the module docstring saying `TEXCOORD_0` is
carried as `Primitive.texcoords`, float, glTF orientation, and that mixed
presence across one node's primitives drops it for that node.

**Tests, `tests/test_gltf.py`:**

- `_build_synthetic_document` gains `texcoords` on its primitive with values
  that include 0.0, 1.0 and 0.3 (not exactly representable in float32);
  `test_synthetic_document_round_trips` asserts
  `np.testing.assert_allclose(prim2.texcoords, prim.texcoords, atol=1e-6)`
  and that the emitted JSON's primitive has a `TEXCOORD_0` accessor of
  `componentType 5126`, `type "VEC2"` (parse the JSON chunk the way
  `test_encoding_matches_contract_pinned_fields` does).
- `_write_blender_style_glb` gains a `float32` `TEXCOORD_0` accessor shared by
  both glTF primitives; `test_blender_style_static_export_reads_in_world_space`
  asserts both Primitives carry it, equal to the source array, untouched by
  the root TRS.
- A new test: a hand-built file whose `TEXCOORD_0` is normalised
  `UNSIGNED_SHORT` reads back as `value / 65535` (allclose 1e-6).
- A new test: one node, two glTF primitives on one material, only one with
  `TEXCOORD_0` → the merged Primitive's `texcoords is None`.
- A new test: a document written **without** texcoords has no `TEXCOORD_0`
  key in its emitted attributes (the writer must not emit an empty accessor).

Run: `../../.venv/bin/python -m pytest tests/test_gltf.py -q`.

## Task 2 — the builds preserve texcoords

**`garment._build_piece`.** `P` is `prim.positions` in the source's own vertex
order, so the output primitive's texcoords are the source's, row for row. In
the `out_prim = gltf.Primitive(...)` at the end of the function add
`texcoords=None if prim.texcoords is None else np.array(prim.texcoords, dtype=np.float64)`.

**`garment.build_prop`.** Same, in the `primitives.append(gltf.Primitive(...))`
inside the loop. Positions are rotated into the socket frame; texcoords are
not.

**`body.build_body`.** The procedural body has no UVs. Leave `texcoords`
unset. The read path for a sculpted body (punch card P2) is Task 1's reader.

**Tests, in `tests/test_wrap.py`** (they need `reference_body`):

- `test_build_garment_preserves_source_texcoords`: the `soft_test` piece
  fixture from `test_garment_against_reference_body_names_targets_and_matches_wrap`
  with a deterministic `(K, 2)` texcoords array; after `build_garment`,
  `garment_doc.primitives[0].texcoords` equals it exactly
  (`assert_array_equal`), and a source without texcoords builds to
  `texcoords is None`.
- `test_build_prop_preserves_source_texcoords`: the `_prop_source` helper
  gains an optional `texcoords` argument; after `build_prop` the primitive's
  texcoords equal the source's exactly while its positions are translated to
  the socket (the existing assertion).

Run: `../../.venv/bin/python -m pytest tests/test_wrap.py -q -k texcoords`.

## Task 3 — T-GAR-14 ties texture slots to UVs

The T-GAR-14 block is duplicated in `validate_garment` (around line 885) and
`validate_prop` (around line 1017). Replace both with one helper:

```python
def _gar14(doc, max_materials: int) -> Finding
```

that computes what both do today (material count against the cap, every
texture in the three permitted slots a PNG within `contract.MAX_TEXTURE`) and
additionally, for every primitive whose material (looked up in
`doc.materials` by `prim.material`) carries at least one of
`baseColorTexture`, `metallicRoughnessTexture`, `normalTexture`:

- `prim.texcoords` is not `None`, has shape `(N, 2)` with `N ==
  prim.positions.shape[0]`, and every value is finite.

Measured value: a dict with `materials`, `texture_ok`,
`textured_pieces_without_uv` (a list of piece names, empty when fine), and
`uv_range` (`[min_u, min_v, max_u, max_v]` over every primitive that has
texcoords, or `None`). Threshold: the existing dict plus `"uv": "required
under a texture"`. Message: keep "materials, texture size (file size checked
by manifest)" and append ", texture slots require TEXCOORD_0". The finding
fails when the material cap, the texture cap, or the UV rule fails.

Do not gate the UV range: the contract requires [0, 1] only for the body
(§3.1) and says nothing for garments; report it, do not fail on it.

**Tests, new file `tests/test_validate_gar14.py`** (no reference body needed;
build the prop through `garment.build_prop` from an in-memory source the way
`test_wrap.py`'s `_prop_source` does, then run `validate.validate_prop(doc,
spec=spec)` and pick the finding with `id == "T-GAR-14"`):

- a textured material on a piece **without** texcoords → `ok is False`,
  `measured["textured_pieces_without_uv"] == ["prop_piece"]`;
- the same with texcoords → `ok is True`, `uv_range` reported;
- an untextured material on a piece without texcoords → `ok is True`
  (UVs are not required without a texture);
- texcoords with a NaN under a texture → `ok is False`;
- the existing caps still bite: a 2048-wide PNG fails (`texture_ok is
  False`) — this guards the refactor.

Make the PNGs with `render.encode_png` on a small `(h, w, 4)` uint8 array.
Confirm that `validate_garment`'s own T-GAR-14 goes through the same helper
by adding one garment case to `tests/test_wrap.py` (reference body, the
`soft_test` piece, a textured material, `validate.validate_garment(doc,
body_doc=body_doc, spec=spec, source_doc=source_doc, run_anm07=False)`): no
texcoords fails T-GAR-14, with texcoords passes.

## Task 4 — demo sources carry UVs, the tunic carries a texture

In `demo_garments.py`:

- `_planar_uv(V) -> np.ndarray`: `(N, 2)` float64,
  `u = (x - x_min) / (x_max - x_min)`, `v = 1 - (y - y_min) / (y_max - y_min)`,
  over the piece's own bounds; an axis whose extent is below 1e-9 maps to
  0.5. Deterministic, all values in [0, 1].
- Every garment piece primitive (`soft_tunic`, `soft_gambeson`,
  `rigid_breastplate`, `rigid_backplate`, `soft_strap_L`, `soft_strap_R`,
  `soft_body`, `rigid_plate_chest`, `rigid_plate_back`) and every prop
  primitive (`shaft`, `head`, the camp props' `body`) gets
  `texcoords=_planar_uv(positions)`. Skip a piece with zero vertices.
- `_weave_png() -> bytes`: a 64 × 64 RGBA PNG via `render.encode_png`; pixel
  `(r, c)` is `(255, 255, 255, 255)` when `(r // 4 + c // 4) % 2 == 0`, else
  `(236, 232, 220, 255)`. Near white so `baseColorFactor` (the D4 linen
  colour) still sets the tone once a renderer multiplies them.
- `tunic_linen_source` sets `materials["linen"]["baseColorTexture"] = _weave_png()`.
  No other material gets a texture.
- Update the module docstring: sources carry a planar `TEXCOORD_0`, the
  tunic carries a texture, and why (to exercise the path, not for looks).

`demo_garments` may import `render` for `encode_png`; the package's import
graph stays closed (T-MAN-02 checks only that nothing outside numpy, scipy,
scikit-image and the standard library is imported).

**Tests, new file `tests/test_demo_garments.py`**, reading the committed
body with `gltf.read_glb(REPO_ROOT / "assets/character/body/base_body.glb")`
(see how `test_conformance.py` finds `REPO_ROOT`):

- every primitive of every demo garment source and prop source has
  texcoords of shape `(N, 2)`, finite, within [0, 1];
- `_weave_png()` is byte-identical across two calls and
  `gltf._png_dimensions(_weave_png()) == (64, 64)`;
- the tunic source's `linen` material carries that PNG; every other demo
  material has all three texture slots `None`;
- the tunic source **builds** (`garment.build_garment` with the spec from
  `demo_garments._GARMENT_SPECS["tunic_linen"]` plus `source`/`body` as
  documents, `id`, `kind`, `contract`) and the built primitive's texcoords
  equal the source's exactly, and its T-GAR-14 passes under
  `validate.validate_garment(..., run_anm07=False)`. This is the plan's "a
  textured demo garment builds and its UVs survive".

Do **not** call `write_all` against `assets/character` (it overwrites the
committed sources; Fable does that during the rebuild). Calling it against a
`tmp_path` in a test is fine.

## Task 5 — `render.py`: normals and supersampling; `cli.py` uses them

**Light and shading.** Module constants in `render.py`:

```python
KEY_LIGHT_CAMERA = (-0.35, 0.60, 0.72)  # toward the light, in (right, up, -forward) camera basis: upper-left, behind the camera
AMBIENT = 0.30
DIFFUSE = 0.70
```

`key_light_world(camera) -> (3,)`: `normalize(lx*right + ly*up - lz*forward)`
using `camera_axes`.

`rasterize(...)` gains `normals: np.ndarray | None = None` (`(N, 3)` world
space, per vertex). When given, per covered pixel: `n = w0*n0 + w1*n1 +
w2*n2`, normalised (zero-length → treat as facing the camera); if `n ·
forward > 0` negate `n` (an open shell seen from inside, or reversed
winding, shades like its front); `shade = AMBIENT + DIFFUSE * max(0, n · L)`;
`rgb = clip(round(colour * shade), 0, 255)`. Alpha stays 255. With
`normals=None` the output is byte-identical to today's.

**Supersampling.** `render_orthographic(...)` gains `normals=None` and
`supersample: int = 3`. Compute the base canvas `(W, H)` and origin exactly
as today, rasterise into `(H*s, W*s)` at `pixels_per_metre * s` with the same
origin, then downsample each `s × s` block with premultiplied alpha: `a =
mean(alpha)`, `rgb = sum(rgb * alpha) / sum(alpha)` (0 where the alpha sum is
0), rounded to uint8. `supersample=1` must reproduce today's output exactly.

**`cli._render_contact_sheet`.** Compute `N = geometry.vertex_normals(V, F)`
over the concatenated mesh (garments and props are written without normals;
the proof renderer shows the geometry, so it always derives them) and call
`render.render_orthographic(V, F, yaw, _BAKE_ELEVATION, _BAKE_PPM,
color=_PREVIEW_COLOR, normals=N)` with the default supersampling. Keep
`_PREVIEW_COLOR` and the background; check by eye that the shaded body still
reads on the grey (the darkest shade is `0.30 × colour`).

**Tests, `tests/test_render.py`:**

- A **split-vertex cube** helper (24 vertices, 4 per face, each carrying its
  face normal) so the interpolated normal is constant across a face. Render
  at yaw 45, elevation 20, `supersample=1`, colour `(200, 200, 200)`; the
  visible faces are +X, +Y, +Z. For each, project the face centre with
  `render.project` and the same origin arithmetic `render_orthographic` uses
  (expose the origin by computing it the same way in the test, or add a
  small `render.canvas_and_origin(V, camera, margin_m)` helper and use it in
  both), sample that pixel and assert each channel equals
  `round(200 * (AMBIENT + DIFFUSE * max(0, n_face · L)))` within ±2, with
  `L = render.key_light_world(camera)`. Assert the three faces have three
  distinct values.
- Unlit (`normals=None`) at `supersample=1`: the covered pixels are all
  exactly the input colour, and the image equals `rasterize` at the same
  canvas byte for byte.
- Back-face rule: one triangle, rendered with its winding and normals
  reversed, gives the identical image.
- Supersampling on the diagonal triangle from
  `test_rasterize_covers_only_inside_the_triangle_not_its_bbox` geometry via
  `render_orthographic(..., supersample=3)`: some pixels have `0 < alpha <
  255`; interior pixel centres have 255; exterior 0; `sum(alpha) / 255` is
  within ±3 of the analytic area in pixels (compute it from the canvas the
  function chose). Also every covered pixel's RGB equals the input colour
  (premultiplied averaging keeps a flat colour flat).
- `supersample=1` reproduces the existing cube-silhouette expectations
  (the existing tests continue to pass with the default 3; if a ±2 px
  tolerance now trips, report it rather than widening it).

Timing: `python -m ironroad_character preview assets/character/body/base_body.glb`
takes 3 s today; it must stay under 30 s. Report the number.

## Task 6 — docs

- `tools/character/README.md`: in the directory table, `gltf.py` "glTF 2.0
  binary reader/writer (positions, normals, `TEXCOORD_0`, skins, targets,
  clips)"; in "Validate, verify, preview", one sentence that previews are
  Lambert-shaded from derived vertex normals under a camera-relative key
  light at 3× supersampling, and remain unhashed and uncompared.
- `docs/character/garment-authoring-guide.md`, the **Materials** bullet: add
  "A material with a texture needs UVs on every piece that uses it; the build
  carries `TEXCOORD_0` through and `T-GAR-14` fails a textured piece without
  them."

The contract edits (§1.5, §4.2, the §12 T-GAR-14 row, a §13.21 entry), the
avatar handover, the punch card tick and the rebuild are Fable's, after QA.

## Final check

From `tools/character`:

```
../../.venv/bin/python -m pytest tests -q --ignore=tests/test_conformance.py --ignore=tests/test_validate_smoke.py
```

Report the pass/skip counts (481 passed, 13 skipped before this work, plus
whatever you added), the preview timing, and anything in this plan that did
not match the code.
