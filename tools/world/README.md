# ironroad_world

The reference generator, composer, chart layout and conformance suite for
`docs/world/world-contract.md`. This is the companion tool to
`tools/character/`, built against the world contract's own §11 pipeline —
independent of the character package at runtime (one test only, by path,
checks the two contracts' node-stage sockets coincide).

Its committed outputs under `assets/world/` (region documents, vista
documents, previews, manifests, the noise golden file) are the golden files
any other implementation — notably a Swift port — must reproduce byte for
byte (W-DET-02). Exactness matters more than elegance here: every generator
and composer step runs in the order the contract writes it, with the named
streams and ordinals, and nothing else draws randomness.

## Install

```
cd tools/world
uv venv && uv pip install -r requirements.txt
```

or the `pip`/`venv` equivalent. Python 3.11; `numpy` and `pytest` at the
exact versions pinned in `requirements.txt` — no other runtime dependency
(checked by the manifest's own import-graph report, W-MAN-01).

## Build a region

```
python -m ironroad_world build assets/world/specs/regions/moor_seed_42.spec.json
```

Reads a region spec (§11.2: `contract`, `id`, `seed`, `levels`, `params`
overrides, `outputs`), generates the region, runs the full §12 suite this
reference can check from a document alone, and — only if every check
passes — writes the region document (`outputs.region`), a chart preview PNG
(`outputs.preview`), and the manifest (`outputs.manifest`) with hashes over
the spec, every `ironroad_world` module and `requirements.txt`. Exits `1`
without writing anything if any check fails; pass `--quiet` to suppress the
per-check report, `--no-preview` to skip the PNG.

The three shipped specs under `assets/world/specs/regions/` are
`moor_seed_42` (a beginner skill vector, `forks_max: 0, shortcuts_max: 0` —
the linear, app-compatible profile), `quarry_seed_7` (a lifter vector,
default params) and `causeway_seed_9` (a swimmer vector, default params,
`region_index: 4`). Their golden outputs live under
`assets/world/regions/1.0.0/`.

## Validate a region document

```
python -m ironroad_world validate assets/world/regions/1.0.0/moor_seed_42.region.json
```

Runs the same §12 suite `build` runs, on any region document — generated or
hand-authored — read from disk. Prints one line per check (id, ok/FAIL,
measured value, threshold) and exits `1` on any failure.

## Verify every manifest

```
python -m ironroad_world verify
```

Recomputes every hash and fingerprint of every `*.manifest.json` under
`assets/world/` (or a given root directory) and checks the toolchain against
the pin (W-MAN-01). Exits `1` on any mismatch — a changed builder module, a
different numpy, or a golden file edited without rebuilding, all fail this.

## Compose a vista

```
python -m ironroad_world compose <region.json> <leg_id> <s_mm> <weather> <light> [node_state.json] \
    [--gates gates.json] [--out vista.json] [--manifest manifest.json] [--preview preview.png]
```

`compose(region, leg_id, s_mm, weather, light, node_state, gates) -> vista
document` (§6). Prints the vista's committed JSON to stdout by default;
`--out` writes it to a file instead (repository-relative paths are resolved
against the repository root), with `--manifest`/`--preview` writing a
manifest and a top-down PNG alongside it. `node_state` and `--gates` each
take a path to a JSON file holding that argument (omit `node_state` for
`null`; omit `--gates` for `{}`). Runs W-COMP-01..05 against the result and
exits `1` if any fails; because this command has the region in hand, it
passes it to `validate.validate_vista(vista, region=region)`, which lets
W-COMP-03 use a boss stage's own (larger) §2.8 radius instead of just the
non-boss default -- `validate_vista(vista)` alone (the general, document-only
form any other caller uses) reports that one sub-check "not checked" rather
than guess.

The six golden vistas under `assets/world/vistas/1.0.0/` are the entrance
leg and the boss leg, each at `s_mm = 0`, of all three shipped regions, all
composed at `weather = overcast`, `light = day`, `node_state.state =
revealed`.

## Make the props

`ironroad_props` makes the Lowlands' cairn, milestone, campfire, gate, stile, wall, bothy, lantern post, spruces and
boulders, with the pebbles, and paints the grass, flowers, shrubs and spruce boughs on see-through cards (`cards.py`). Shape, skin and file all come from the script: the same input
gives the same model, nothing is downloaded, and Blender is not needed. It uses `usdcat` and `sips`, which are on every Mac.

```
cd tools/world
python -m ironroad_props build --out <folder outside the repository>
python -m ironroad_props sheet --models <that folder> --out sheet.png
```

`build` writes one `.usdz` for each model and `props.json`, with the numbers a row of `WorldMeshes.json` needs. `sheet`
draws each model beside the approved picture, at the camera, size and light the phone uses. `python -m
ironroad_props stretch --models <that folder> --out stretch.png` draws a made-up piece of road beside the approved
picture, grown by the app's own rules, and counts its triangles; `land.py` does the same sums as `vista_land` in
`VistaShaders.metal`, so change both together. A model goes into the app
only when somebody other than its maker has seen it there and agreed, and it has a row in `docs/art/decision-log.md`:
`python -m ironroad_props install --models <that folder> --approved AD-062 cairn milestone`. Then run
`scripts/regenerate-project.sh`.

## Make the pets

`ironroad_pets` makes the animals that follow the traveller, each from a page of its own (`fox.py`): a skeleton, the
flesh along its bones, and its coat. The mesh, the weights, the picture and the `.glb` all come from that, in a few
seconds. `docs/character/pet-rig.md` says what the app needs of one, and how it gets into the app.

```
cd tools/world
python -m ironroad_pets build                      # into assets/pets
python -m ironroad_pets sheet --out sheet.png fox  # in the approved picture, and in each of its postures
```

## Draw the creatures of the fights

`ironroad_creatures` draws who the traveller fights, one picture for each thing they do, seen as the fight sees them
(`docs/art/fight-treatment.md`). A creature has a page of its own (`wolf.py`): the pets' skeleton with a jaw, its flesh,
the colour of its coat, and its postures by the names the fight gives them (`FightPosture`). The flesh is laid anew over
the bones of each posture, and every lock of hair is a stroke of its own, lit in three bands and inked. Nothing is
downloaded, and no picture model has a part in it.

```
cd tools/world
python -m ironroad_creatures draw fell_wolf              # all seven, into the app's pictures: about two minutes
python -m ironroad_creatures draw --to /tmp fell_wolf drawn   # one of them, to look at
```

The app shows a creature by `Species.art` and the posture after it (`CreatureDrawing.swift`); one with no drawings is a
plain shape. `design/reviews/2026-12-29-fell-wolf/` has the wolf beside what stood there before it, and what it still lacks.

## The Swift port and the parity sweeps

`Sources/IronroadCore/World/` is the app's port of `generate` (with the road
sampler, `frame`, `noise2` and the canonical serialiser). Three golden regions
prove it for three inputs; `assets/world/parity/1.0.0/generator-sweep.json`
proves it for 630: seven level vectors × eighteen parameter profiles × five
seeds, each recorded as the region's canonical SHA-256, or as the §12 row ids
the reference refused it on. It also carries the registry values the
generator reads and `frame(leg, s)` along every golden leg.

```
python tools/world/parity_sweep.py          # rewrite the sweep
python tools/world/parity_sweep.py --check  # exit 1 if it is stale
```

`parity_sweep.py` sits beside the package, not in it, because the manifests
fingerprint every `ironroad_world` module. `tests/test_parity_sweep.py` fails
if the sweep is stale; `WorldGeneratorParityTests` in the Swift suite fails if
the port disagrees with any row.

The composer has the same arrangement. The six golden vistas all stand at
`s_mm = 0` under one weather and light, so
`assets/world/parity/1.0.0/composer-sweep.json` holds the hash of every prop in
67 regions and of 815 scenes chosen where a port is likeliest to go wrong, with
the ground, cameras and weather beside them.

```
python tools/world/composer_sweep.py          # rewrite the sweep
python tools/world/composer_sweep.py --check  # exit 1 if it is stale
```

`tests/test_composer_sweep.py` and `WorldComposerParityTests` guard its two
sides. The registries both ports read are `emit_swift_registry.py`'s output.

## Tests

```
cd ../..   # repository root
.venv/bin/python -m pytest tools/world/tests -q
```

One function named `test_W_<CAT>_<nn>...` per §12 row (`tests/`'s own
coverage audit, in `test_validate.py`, parses §12 straight from the contract
text and fails if a row is ever added without one), `test_W_GEN_01_...`
generating and checking 200 seeds under default parameters, and
`test_W_DET_02_...` regenerating every golden region and vista from its spec
and comparing canonical bytes.
