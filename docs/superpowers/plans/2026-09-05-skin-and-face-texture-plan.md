# Plan D: UVs, skin and a face for the sculpted reference body

**Context.** On 2026-09-05 Fable re-sculpted the procedural body in
`tools/character/ironroad_character/body.py` (`_named_body_components`):
cranium, jaw, brow, nose, neck, a V-tapered torso with pecs and deltoids,
arms with a biceps swell, mitten hands with a thumb, thighs, knees, calves,
heeled feet, glutes. It still has no UVs and no texture, so it renders as a
single skin tone. This plan gives it UVs and a procedural albedo texture
with a face, so the equipment view (160 px/m) shows eyes, brows, a mouth and
a shaved scalp, and the journey view (64 px/m) shows a warmer, less uniform
skin. The bake renderer already samples `baseColorTexture` (P1, P4).

**Contract:** §3.1 ("UVs, if present, in [0, 1] on a single tile"), §3.7
(weathering and definition stay material extras; the texture is the base),
§1.2 (eye line 1.690 m), §13.21. **Branch:** off `avatar-p1-texcoords`.

## Rules

- Edit only `tools/character/ironroad_character/body.py` (a new section
  after the shape keys), `tools/character/tests/test_body_build.py`, and
  `tools/character/README.md`. Never the contract, `assets/`, `ironroad_bake`.
- Do not run `build_all.py`, `build/verify`, the conformance or smoke suites.
  The body test file builds the body at 18 mm (about 70 s); run it with
  `../../.venv/bin/python -m pytest tests/test_body_build.py -q -p no:cacheprovider`
  from `tools/character`. No tool call over ten minutes.
- Test first, explicit `git add`, the two trailer lines from the other plans.
- Every test must be one a one-line change would fail; no comment may claim
  what no test proves. Report, do not patch around, anything wrong here.

## Task 1 — UVs by region

`_body_uvs(V, regions) -> (N, 2)`, called by `build_body` (both generators
may keep a source's own UVs; the procedural path computes these). Per §2.7
region:

- `head`, `neck`: spherical about `(0, 1.66, 0)`: `u = atan2(x, z) / (2π) + 0.5`
  (the face, +z, at `u = 0.5`), `v = (1.80 − y) / 0.32` clamped to [0, 1].
- `torso_upper`, `torso_lower`, `pelvis`: cylindrical about the spine:
  `u = atan2(x, z) / (2π) + 0.5`, `v = (1.52 − y) / 0.70`.
- limbs: cylindrical about the bone (`upper_arm_*`, `forearm_*`, `hand_*`,
  `thigh_*`, `shin_*`, `foot_*`): `u` from the angle about the bone axis in
  the plane spanned by the bone's two perpendiculars (deterministic choice,
  documented), `v = t` along the bone. Each region gets its own tile
  rectangle of the atlas so no two regions overlap: lay the 17 regions out in
  a 4 × 5 grid of the unit square, each region's `(u, v)` scaled into its
  cell (`u_cell + u × 0.25`, `v_cell + v × 0.2`). Seam at `u = 0` / `1` is a
  straight line down the back for the head and torso; the bake's nearest
  texel sampling makes a one-texel seam invisible at these scales.

**Tests:** UVs within [0, 1]; every region's UVs inside its own cell; the
face vertex of maximum z (the nose) lands at `u ≈ 0.5` of the head cell; a
vertex at the crown lands at `v ≈ 0` of the head cell; UVs symmetric under
x → −x (`u` mirrored about the cell centre within 1e-3).

## Task 2 — the albedo texture

`_body_albedo(size=1024) -> bytes` (PNG via `render.encode_png`), painted
per region cell in the same layout:

- skin base: the D4 skin tone (0.82, 0.65, 0.55) with a low-amplitude
  deterministic mottle (value noise from a hash of the texel, ±4 % in
  luminance) so the surface is not flat; slightly warmer on the cheeks and
  knuckles is optional.
- face (head cell, front half around `u = 0.5`): two eyes at eye line
  1.690 m (`v` from the spherical mapping), 0.030 m apart from the centre
  line, each an almond of sclera (0.94, 0.93, 0.90) 0.026 m wide with a dark
  iris (0.25, 0.17, 0.12) and a pupil; brows as dark arcs 0.012 m above;
  a mouth as a darker line at 1.615 m, 0.045 m wide, with a slightly redder
  lower lip; nostrils as two small dark dots either side of `u = 0.5` at
  1.652 m. Convert metres to texels through the head cell's mapping.
- scalp: above the brow line and behind the temples (the top and back of
  the head cell), a shaved-head stubble tone (0.36, 0.28, 0.22) blended in
  over a 0.02 m feather.
- feet: nails as slightly lighter patches on the toe cap are optional.

The material keeps `baseColorFactor` (1, 1, 1, 1) when a texture is present
so the texture is the colour; `extras.ironroad` weathering and definition
stay as they are. The texture is deterministic (no randomness) so
`base_body.glb` stays byte-reproducible (T-DET-03).

**Tests:** the PNG decodes to 1024 × 1024 via `ironroad_bake.png.decode` is
not allowed (that package must not be imported by the pipeline); use the
tiny PNG reader in `tests/test_render.py` or write the texels first and
assert on the array: the eye texels are near-white with a dark centre, the
scalp texels darker than the cheek, the mouth line darker than the chin,
symmetry of the face about the cell's `u` centre, determinism (two calls
byte-identical), and the whole array within the expected tone range.
`build_body` output: `primitives[0].texcoords` present and the material's
`baseColorTexture` is the PNG; the T-BDY rows still pass.

## Task 3 — prove it renders

A test that runs `ironroad_bake` is out of bounds for this package's tests;
instead add `tools/character/scripts/preview_face.py` that builds the body
(or reads the committed one), renders the head at 400 px/m through
`ironroad_bake.raster` with the texture, and writes a PNG to a path given on
the command line; run it once and name the output in your report so Fable
can look at it.

## Final check

`tests/test_body_build.py` green; the module suite (excluding conformance and
smoke) green. Report counts, the preview path, and every mismatch.
