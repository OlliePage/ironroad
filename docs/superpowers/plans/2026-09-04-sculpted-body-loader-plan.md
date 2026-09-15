# Plan C: the sculpted-body loader (P2)

> Workspace paths below are relative to the main repository root. They name the
> original character-contract checkout; verify its availability before resuming.
> Historical test evidence is unchanged by this path normalisation.

**Punch card:** P2. **Contract:** `docs/character/character-contract.md` §1.5
(conversions, quantisation), §2.5 (skeleton), §2.7 (regions from the dominant
joint), §3.1–§3.3, §3.4.4 (support), §3.4.6 (the corrective gate, sculpted
rule), §3.4.7, §11.3 (the source file), Appendix B, §13.20, §13.21.
**Branch:** `avatar-p1-texcoords` in the worktree
`.claude/worktrees/character-contract`.

## What this delivers

`body.build_body` honours `generator: "sculpted"` with `source: <path.glb>`:
an artist's body, exported from Blender per the guide, becomes a built
`base_body.glb` that the rest of the pipeline treats exactly like the
procedural one. The acceptance test is the procedural body itself: re-exported
as a sculpted source, it builds back to the same geometry, keys, weights,
regions, skeleton and sockets. After this, any artist body is judged by the
conformance suite, and the demo path (plan A, plan B) needs no change to show
it.

This edits `tools/character/ironroad_character/body.py`, which every asset
manifest hashes. Fable runs the rebuild and the conformance suite after QA;
the implementer does neither.

## Rules for the implementer

- Absolute paths under the worktree only. Never edit
  `docs/character/character-contract.md`, `assets/character/`, or
  `tests/fixtures/`. Never run `build_all.py`, `python -m ironroad_character
  build/verify`, `tests/test_conformance.py` or `tests/test_validate_smoke.py`.
- Do not touch `tools/character/ironroad_bake/` or `tests_bake/` (another
  agent's), nor `Apps/`, `Sources/`, `Tests/`.
- Python: `.claude/worktrees/character-contract/.venv/bin/python`;
  module tests from inside `tools/character`:
  `../../.venv/bin/python -m pytest tests/test_body_build.py -q -p no:cacheprovider`
  and the whole module suite at the end (excluding the two files above).
- Shell guard: no heredocs, no computed executables; Write/Edit for files;
  no tool call over ten minutes (a full-resolution procedural body build is
  about 66 s; the sculpted path must be faster).
- Test first; one commit per task with explicit `git add` paths; the two
  trailer lines from the other plans. Do not push.
- No comment asserting a mechanism you have not just executed or read;
  every test must be one a one-line change would fail.
- Report, never patch around, anything here that is wrong against the code.

## The source file (§11.3), as the loader reads it

Read with `gltf.read_glb` (it resolves node transforms to world space and
merges one node's primitives per material). Required:

- exactly one `Primitive` after the merge (§3.1 "one mesh, one primitive");
  fail naming the count otherwise;
- a skin: `doc.skeleton` with the registry's 26 joint names and parents
  (`contract.JOINTS`), each rest position within 2 mm and rotation within 0.5°
  of the registry (T-SKL-03's tolerances; `mathutil.q_angle_deg`); fail with
  the first offending joint;
- `joints`/`weights` on the primitive (≤ 4 influences per vertex, rows sum to
  1 within 1e-5; deforming joints only, per §3.2; fail otherwise);
- morph targets named `ir_mass_upper`, `ir_mass_lower`, `ir_lean`,
  `src_corner_upper_lean`, `src_corner_lower_lean`; any other target is
  ignored (§2.4 permits non-`ir_` keys); fail if one of the five is missing;
- optional `_IR_REGION`; optional `texcoords` and textures, carried verbatim
  (§13.21); the first material becomes the body material, with
  `extras.ironroad.weathering = 0.0` and `definition = 0.0` added as the
  procedural path does.

## Task 1 — `body.sculpted_body(spec) -> gltf.Document` and the dispatch

`build_body` dispatches on `spec["generator"]`: `"procedural"` (or absent) is
today's path, untouched; `"sculpted"` calls `sculpted_body(spec)`; anything
else fails. `source` is resolved like the other spec paths (relative to the
repo root; see how `garment._load_document`/`cli._resolve` do it and follow
the same rule; a `gltf.Document` passed in place of a path is accepted, as
`build_garment` accepts one, so tests need no temp files).

Steps, each a function with its own test:

1. `_load_sculpted_source(source)`: the checks above, returning the primitive
   and skeleton.
2. `_regions_from_weights(joints, weights)`: `_IR_REGION` if present, else the
   §2.7 dominant-joint rule: the highest-weighted joint of each vertex (ties
   to the lower joint ordinal) mapped to its region through the table's third
   column (build the joint→region map from `contract.REGIONS`; read the
   dataclass to find the field that lists the deriving joints; report if there
   is none). No torso override at y = 1.12: T-REG-03 judges the artist's
   boundary.
3. `_masked_key(delta, mask) -> (masked, largest_outside_m)`: multiply by the
   §3.4.4 feather mask for the key's support (`_feather_mask`, as the
   procedural path does) and return the largest magnitude the mask removed.
   For the three sculpted keys, if the removed magnitude exceeds
   `contract.CORRECTIVE_GATE_M` (5 mm; check the constant's name), fail with
   the key name and the millimetres: the sculpt changes the body where the key
   may not act (the sculpted reading of §3.4.4, mirrored on §3.4.6's gate).
4. `_corrective_from_corner(corner, delta_mass, delta_lean, mask)`:
   `residual = corner − delta_mass − delta_lean` (the corner target is the
   whole-body delta at the corner, so the true corner shape is
   `P0 + corner`), masked to the corrective's support; the largest masked
   residual outside the support is reported and, past 5 mm, fails the build
   (§3.4.6's sculpted rule, verbatim). No projection, no `_repair_grid27_joint`,
   no smoothing, no despike: a sculpt that fails §3.4.7 is the artist's to
   fix, and `validate_body`'s T-KEY-06 says where.
5. Quantise positions and every delta to 0.1 mm (`mathutil.quantize`,
   `contract.QUANTUM_M`) as §1.5 requires of built files; normals recomputed
   from the quantised positions (`geometry.vertex_normals`), as the procedural
   path ships them.
6. Assemble the `gltf.Document` exactly as the procedural path does: keys in
   `contract.SHAPE_KEYS` order, `_skeleton()` and `_sockets()` from the
   registry (the artist's joints were checked against them), the material
   carried, `extras` with `corrective_largest_masked_residual_m`,
   `corrective_largest_magnitude_m`, plus `key_largest_masked_magnitude_m`
   (the three keys) and `generator: "sculpted"`; document extras carry
   `kind: "body"` and `generator` too.

## Task 2 — the round-trip source and the acceptance test

`tools/character/scripts/export_sculpted_source.py`: reads the committed
`assets/character/body/base_body.glb` and writes a source `.glb` (default path
under the scratch dir; `--out` to choose) with: positions, indices, the
skeleton and skin weights, `_IR_REGION`, the three keys as they are, and the
two corner shapes as `src_corner_upper_lean = Δ_upper + Δ_lean + Δ_corr_upper`
and `src_corner_lower_lean = Δ_lower + Δ_lean + Δ_corr_lower` (the linear sum
plus the corrective is the built body's own corner shape). `extras.ironroad`
`{"contract": "1.0.0", "kind": "body_source", "id": "base_body"}`.

Tests in `tests/test_body_build.py`:

- `test_sculpted_round_trip_of_the_procedural_body`: build the source from
  the committed body in memory (call the script's function, not a
  subprocess), build it through `build_body({"generator": "sculpted",
  "source": <doc>})`, and assert equality of positions, indices, normals,
  joints, weights, region, every target (exact, `assert_array_equal`, the
  inputs are already quantised), skeleton names/parents/rest arrays, sockets,
  and the material's factors and extras. Extras that differ by construction
  (`corrective_largest_masked_residual_m` is about 9 and 13 mm for the derived
  corner and 0 here) are asserted to their own expected values, and the test
  says why they differ.
- the built sculpted document passes `validate.validate_body(doc)` on every
  row that needs no clips (same call the procedural build makes; read
  `cli.cmd_build` for how the body is validated and pass the committed
  clips doc from `assets/character/body/clips.glb` if a row wants it).
- failure cases, each by mutating the in-memory source: a missing key names
  the key; a joint moved 5 mm names the joint; five influences fails; a corner
  perturbed by 8 mm outside the corrective's support fails with the
  millimetres; a mass key perturbed by 8 mm outside its support fails
  likewise; a second primitive fails naming the count.
- regions: with `_IR_REGION` removed from the source, the derived regions
  equal the committed ones on at least 95 % of vertices (the procedural
  assignment is by level-set ownership, not dominant joint, so exact equality
  is not expected; print the agreement; if it is below 95 %, report the number
  and the regions that disagree rather than lowering the bar).
- time: the sculpted build of the full-resolution body completes in under
  30 s (print it).

## Task 3 — docs

- `tools/character/README.md`: a "Sculpted body" paragraph: the spec keys,
  what the source must carry, the two gates, the round-trip script.
- `docs/character/garment-authoring-guide.md` gains a short "Body" section
  pointing at §3 and §11.3 and listing the five target names, the regions as
  vertex groups, the 26 joints at the registry positions, and the export
  settings the garment section already gives.

The contract edits (a §11.3 sentence on the sculpted key gate and a §13.22
entry) are Fable's, after QA.

## Final check

`../../.venv/bin/python -m pytest tests -q -p no:cacheprovider --ignore=tests/test_conformance.py --ignore=tests/test_validate_smoke.py`
green (508 passed plus your additions). Report commits, counts, the round-trip
agreement figure for regions, the sculpted build time, and every mismatch
between this plan and the code.
