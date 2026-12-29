# `ironroad_character`

The reference implementation of `docs/character/character-contract.md`
(v1.0.0): a pure Python + numpy package that builds the procedural reference
body, the clip set and a handful of demonstration garments/props, validates
them against the contract, and writes the manifests that make the pipeline
byte-reproducible (§11).

Nothing here needs Blender, a GPU, or a network connection. Every build,
validate, verify and preview step runs from the command line.

## Install

```
cd tools/character
uv venv
uv pip install -r requirements.txt
```

or the `pip`/`venv` equivalent. The pinned toolchain (exact versions the
manifests record and `verify` checks against, §11.6):

```
python==3.11
numpy==2.4.6
scipy==1.17.1
scikit-image==0.26.0
pytest==9.1.1
```

The package imports nothing outside those four and the standard library
(checked by `verify`'s import-graph report, T-MAN-02).

`python -m ironroad_character ...` needs `tools/character` on `sys.path`.
Either run it from inside `tools/character`, or from the repository root
with `PYTHONPATH=tools/character`:

```
cd <repo root>
PYTHONPATH=tools/character .venv/bin/python -m ironroad_character build ...
```

`tests/conftest.py` does this automatically for pytest, so the test suite
needs no such flag.

## Directories

```
docs/character/character-contract.md       the contract
tools/character/
    README.md                              this file
    requirements.txt                       pinned toolchain
    ironroad_character/                    the package
        contract.py, mathutil.py           registries, quaternions, hashing
        gltf.py                            glTF 2.0 binary reader/writer (positions, normals, TEXCOORD_0, skins, targets, clips)
        geometry.py                        normals, manifold, closest-point, rays, intersections
        skinning.py                        forward kinematics, linear blend skinning
        morph.py                           shape-key evaluation, channel grids
        appearance.py                      levels -> channels -> appearance key, bake id, camp state
        occlusion.py                       the §5 resolver
        body.py                            the procedural reference body
        animation.py                       procedural clips, pose layers, gait, DCC import
        wrap.py, garment.py                garment/prop binding, build_garment, build_prop
        render.py                          software orthographic renderer, PNG, contact sheets
        validate.py                        Finding, validate_body/clips/garment/prop
        manifest.py                        §11.5 manifest build/write/verify, import-graph check
        demo_garments.py                   the three demonstration sources + specs
        cli.py, __main__.py                build / validate / verify / preview
    tests/                                 the conformance suite (pytest)
design/assets/character/
    specs/{body,clips,garments,props}/     what to build (committed)
    body/                                  base_body.glb, clips.glb + manifests (committed)
    garments/<id>/, props/<id>/            <id>.source.glb, <id>.glb, <id>.manifest.json (committed)
    previews/                              contact-sheet PNGs (committed, unhashed)
```

## Build order

Body, then clips, then garments and props (garments/props read the built
body and clip set):

```
PYTHONPATH=tools/character python -m ironroad_character build design/assets/character/specs/body/base_body.spec.json
PYTHONPATH=tools/character python -m ironroad_character build design/assets/character/specs/clips/clips.spec.json
PYTHONPATH=tools/character python -m ironroad_character build design/assets/character/specs/garments/tunic_linen.spec.json
PYTHONPATH=tools/character python -m ironroad_character build design/assets/character/specs/garments/cuirass_iron.spec.json
PYTHONPATH=tools/character python -m ironroad_character build design/assets/character/specs/garments/brigandine_leather.spec.json
PYTHONPATH=tools/character python -m ironroad_character build design/assets/character/specs/props/spear_ash.spec.json
PYTHONPATH=tools/character python -m ironroad_character build design/assets/character/specs/props/pack_worn.spec.json
PYTHONPATH=tools/character python -m ironroad_character build design/assets/character/specs/props/pack_ground.spec.json
PYTHONPATH=tools/character python -m ironroad_character build design/assets/character/specs/props/fire.spec.json
PYTHONPATH=tools/character python -m ironroad_character build design/assets/character/specs/props/bedroll.spec.json
```

`build` always ends by running `validate` on what it built and refuses to
write the `.glb`/manifest if any row fails (§11.3: "an asset that fails
validation is never committed"). A garment or prop build re-reads
`design/assets/character/body/base_body.glb` and `clips.glb`, so re-run body/clips
first whenever either changes -- and then rebuild every garment and prop,
since their manifests record both hashes as inputs (§11.5) and their own
`T-ANM-07` self-intersection check runs against whatever clip set is
currently on disk.

The three demonstration garment sources (`tunic_linen`, `cuirass_iron`,
`brigandine_leather`) and their specs, plus the `spear_ash` weapon prop and
the four camp-prop sources, are generated by `demo_garments.py` from the
already-built reference body (they are literal offsets of the body's own
mesh, not freehand art, so their coverage/clearance/transmission are correct
by construction). Regenerate them with:

```
PYTHONPATH=tools/character python -c "
from ironroad_character import gltf, demo_garments
body_doc = gltf.read_glb('design/assets/character/body/base_body.glb')
demo_garments.write_all(body_doc, 'design/assets/character')
"
```

before the garment/prop `build` calls above, if the sources are not already
committed or the reference body has changed enough to want new ones.

## Sculpted body

`base_body.spec.json`'s `"generator"` key (Appendix B) selects the body
build path: `"procedural"` (or absent) is the marching-cubes reference body
above; `"sculpted"` builds from an artist's own `.glb`, named by
`"source"` (a path relative to the repo root; a script or a test may also
pass an in-memory `gltf.Document` in its place).

The source must carry (§11.3; `docs/character/garment-authoring-guide.md`'s
"Body" section is the artist-facing version of this list):

- one glTF primitive; a skin with the registry's 26 joints and parents
  (§2.5), each within 2 mm / 0.5 deg of the registry;
- skin weights: at most 4 influences per vertex, weighted only to a
  deforming joint (never `root` or `cape_01..03`), summing to 1 (§3.2);
- five morph targets: `ir_mass_upper`, `ir_mass_lower`, `ir_lean`,
  `src_corner_upper_lean`, `src_corner_lower_lean` -- the two corners are
  the *whole body* at that corner (`P0 + corner`), not a delta from the
  linear sum;
- optionally `_IR_REGION` (else regions are derived from each vertex's
  highest-weighted joint, §2.7); optionally `TEXCOORD_0` and textures,
  carried verbatim, never re-quantised or authored (§13.21); optionally
  §3.4.3's in-between keys `ir_mass_upper_h`/`ir_mass_lower_h`, each masked
  against its own mass key's declared support, the same as that key.

Two gates, both 5 mm: a plain key (`ir_mass_upper`/`ir_mass_lower`/
`ir_lean`) that changes the body outside its declared §3.4.4 support, or a
corrective corner that disagrees with `base + mass + lean` outside its own
support (§3.4.6), fails the build naming the key or corner and the
millimetres, rather than repair, project, smooth or despike the sculpt --
that disagreement is the artist's to fix. An overreach of at most 5 mm is
not an error: it is zeroed silently (the sculpted rule is a hard gate at
the declared support, not a feather) and recorded in the primitive's
`extras.key_largest_masked_magnitude_m` / `corrective_largest_masked_
residual_m` for the record.

`scripts/export_sculpted_source.py` round-trips the committed procedural
body into this shape; rebuilt through the sculpted path it reproduces the
same geometry, keys, weights, regions, skeleton and sockets array for
array (`tests/test_body_build.py`'s round-trip test) -- the file differs
only in the build's own extras -- the acceptance test for this path, and
for any real artist body after it:

```
.venv/bin/python tools/character/scripts/export_sculpted_source.py [--out PATH]
```

## Validate, verify, preview

```
PYTHONPATH=tools/character python -m ironroad_character validate design/assets/character/garments/cuirass_iron/cuirass_iron.glb
PYTHONPATH=tools/character python -m ironroad_character verify
PYTHONPATH=tools/character python -m ironroad_character preview design/assets/character/body/base_body.glb
```

`validate <asset.glb>` infers the asset's kind from its path (§11.1's fixed
layout) and, where the sibling spec/source/body/clips files it needs also
exist on disk, runs every applicable §12 row against the file as written --
not against an in-memory object -- printing each finding's id, measured
value and threshold. `verify` recomputes every hash and fingerprint of every
manifest under `design/assets/character` (T-MAN-01) and checks the installed
toolchain against the pin and every manifest (T-MAN-02). `preview` (also run
automatically by `build`) writes an 8-yaw contact-sheet PNG next to the
asset for visual inspection; previews are Lambert-shaded from vertex normals
derived fresh from the mesh under a fixed camera-relative key light, at 3x
supersampling for anti-aliased edges, and are never hashed or compared (§9.4).

## Tests

```
cd <repo root>
.venv/bin/python -m pytest tools/character/tests -q
```

`tests/test_conformance.py` is the §12 conformance suite: one
`test_T_<CAT>_<nn>` per contract row, run against whatever is committed
under `design/assets/character` (rows whose asset is missing skip with a reason).
`tests/test_validate_smoke.py` is the pipeline's own re-validation of the
committed files; the other `tests/test_*.py` files are the module tests the
builders were tuned against (the conformance suite reuses their measurement
helpers so both compute the same numbers). `tests/fixtures/compat_1_0_0/` is
the frozen 1.0.0 garment source and spec T-CMP-01 rebuilds under the current
suite.

Validating a garment exercises `T-ANM-07`'s full corner x clip x
sampled-frame matrix (§8.4), so a clean run of the garment specs above, of
`test_validate_smoke.py`, or of the conformance suite takes minutes per
garment -- a property of the check, not of this implementation. Set
`IRONROAD_FAST=1` to skip the garment matrix in the conformance suite (each
garment's manifest records the result of the check at build time).

## Appendix A golden key hex

Appendix A's worked example (levels chest 60, back 55, shoulders 50, biceps
45, triceps 45, forearms 30, quads 20, hamstrings 15, glutes 25, calves 10,
core 40, endurance 70, conditioning 35, flexibility 20, prayer 99; nothing
worn; aura tier 4) canonicalises to exactly the byte string the contract
shows:

```
{"aura":4,"channels":[450,150,525,275,700,1000],"key_schema":1,"worn":[null,null,null,null,null,null,null,null,null,null,null]}
```

and its SHA-256 (T-DET-02's golden vector) is:

```
75b94b50f889a0afc05f851b0c466cefdbfc2d9d12f8ed306f380ca1cf171095
```
