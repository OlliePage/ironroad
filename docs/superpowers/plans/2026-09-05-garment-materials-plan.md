# Plan E: garment materials and a trousers garment

**Context.** The demo garments (`tools/character/ironroad_character/demo_garments.py`)
are offsets of the body's own mesh with planar UVs; only the tunic carries a
texture (a 64 × 64 weave). The turnaround reference
(`design/character/turnaround-reference.png`) shows a sleeveless linen tunic
over linen trousers to the calf, an iron cuirass over a quilted gambeson with
leather straps, and a riveted leather brigandine. This plan gives every demo
material a procedural texture that reads at 64 and 160 px/m, and adds the
trousers as a fourth garment so the character is dressed in every panel.

**Contract:** §4.2 (materials, textures ≤ 1024², three slots, UVs under
textures, T-GAR-14), §4.3 piece names, §2.8 slots and budgets (`legs`
4 000 triangles), Appendix C spec fields. **Branch:** off `avatar-p1-texcoords`.

## Rules

- Edit only `tools/character/ironroad_character/demo_garments.py`,
  `tools/character/tests/test_demo_garments.py`, and
  `tools/character/README.md`. Never the contract, `assets/`, `ironroad_bake`,
  or `body.py` (Fable and plan D are in it).
- Do not run `build_all.py`, `build`, `verify`, the conformance or smoke
  suites. `tests/test_demo_garments.py` reads the committed body and builds
  the tunic; keep it under two minutes. No tool call over ten minutes.
- Test first, explicit `git add`, the two trailer lines. Report, never
  patch around.

## Task 1 — procedural textures, one function per material

All deterministic, `render.encode_png`, 256 × 256 unless stated, near-white
so `baseColorFactor` sets the tone (the tunic's weave is the model):

- `_weave_png()` (exists): keep.
- `_quilt_png()`: the gambeson's diamond quilting: a lattice of lines at
  ±45° every 32 texels, darker (0.86) on the seams with a soft shadow 2
  texels wide, slightly lighter (1.0) at the centre of each diamond.
- `_brushed_iron_png()`: horizontal brushed streaks (value noise stretched
  16:1) between 0.84 and 1.0, plus a darker 6-texel border on the plate's
  edges is not possible in a planar UV, so skip borders.
- `_leather_png()`: a fine grain (value noise, ±6 %) at 0.9–1.0, and for the
  brigandine body a rivet grid: dots of radius 4 texels every 32 texels, iron
  grey (0.55, 0.56, 0.58) with a lighter top-left highlight texel.
- `_strap_png()`: leather grain with a stitch line down each edge.

Materials: `gambeson` gets the quilt; `iron` the brushed iron; `leather` the
riveted leather; `leather_strap` the strap; `linen` keeps the weave; the new
`linen_trousers` reuses the weave. Iron's `metallicFactor` 0.9,
`roughnessFactor` 0.45; leather 0.0 / 0.8; linen 0.0 / 0.9.

**Tests:** each PNG decodes (use the tiny reader in `tests/test_render.py`
or assert on the array before encoding) to the expected size, is
deterministic, has the expected number of rivets in a row (count dark dots
along one scanline), and the quilt's seam texels are darker than its centre
texels; every textured material's pieces carry UVs (T-GAR-14 passes on the
built tunic, already tested; add the cuirass and brigandine builds only if
they stay under two minutes each, else assert on the source documents).

## Task 2 — trousers

`trousers_linen_source(body_doc)`: one `soft_trousers` piece = the body's
`pelvis`, `thigh_L`, `thigh_R`, `shin_L`, `shin_R` regions offset 0.007 m
outward, cut at the calf (`y ≥ 0.30`), with planar UVs and the weave
texture; material `linen_trousers` at the D4 linen colour darkened 8 %.
Spec: `slot: "legs"`, `coverage: pelvis/thigh_L/thigh_R/shin_L/shin_R
"full"`, `hides_body` the same five, `occludes: []`. Register it in
`_GARMENT_SPECS`, `_GARMENT_BUILDERS` and `write_all`. Note in the module
docstring that the tunic hem and the trousers' waist overlap by design (the
tunic covers `torso_lower`, the trousers `pelvis`).

**Tests:** the source has one piece named `soft_trousers`, its lowest vertex
is at or above 0.29 m, its vertices are all at least 6 mm from the body
along the body normal (sample 200 vertices against `geometry.closest_points`),
UVs in [0, 1], the material carries the weave; `write_all` into a tmp dir
writes `trousers_linen.source.glb` and `trousers_linen.spec.json` with the
fields above.

## Task 3 — docs

README: the fourth garment and the material list. Fable rebuilds the sources
and assets and runs conformance afterwards.

## Final check

`tests/test_demo_garments.py` and the module suite (excluding conformance and
smoke) green. Report counts and every mismatch.
