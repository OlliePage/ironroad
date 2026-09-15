# World contract — reference implementation plan

> Workspace paths below are relative to the main repository root. They name the
> original character-contract checkout; verify its availability before resuming.
> Historical test evidence is unchanged by this path normalisation.

**Date:** 2026-09-03 · **Contract:** `docs/world/world-contract.md` v1.0.0,
generator 1.0.0 (revised after review — read the contract, not memory of it).

`tools/world/` is the reference generator, composer, chart layout and
conformance suite for the world contract. Its committed outputs are the golden
files a Swift port must reproduce byte for byte, so exactness matters more than
elegance: every step of contract §4, §6, §7 and §8 is implemented in the order
written, with the named streams and ordinals, and nothing else draws randomness.
Where this plan and the contract disagree, the contract wins and the
disagreement is reported.

## Ground rules

As the character plan: Python 3.11, numpy only (no scipy needed), pytest;
absolute paths inside the worktree
`.claude/worktrees/character-contract/`; no
network; no randomness other than the contract's streams; no timestamps except
the clock inputs the contract names, and those are passed in, never read from
the system. Run tests with `.venv/bin/python -m pytest tools/world/tests -q`.
Integers everywhere in documents; `float64` only inside the spline, noise and
terrain functions, in the exact operation order the contract states, quantised
to millimetres by the contract's `mm()` before storage. Every module documents
which contract section it implements, step by step.

## Layout

```
tools/world/
  README.md, requirements.txt (numpy==2.4.6, pytest==9.1.1)
  ironroad_world/
    __init__.py       CONTRACT_VERSION, GENERATOR_VERSION
    contract.py       registries §2 + Appendix E biome records + Appendix A params + BANNED (§9.4 ∪ Appendix D) + markdown parser
    rng.py            splitmix64_next, fnv1a64, Streams (memoised per call), draw, draw_weighted, mm(), rnd()
    noise.py          noise2 exactly per §8.2, memoised lattice
    graph.py          Node, Leg, Region dataclasses; depths; paths; forks/rejoins; reachability
    road.py           road samples per §1.3 (Barry–Goldman, 64 steps, arc table), frame(leg, s)
    generate.py       generate(seed, levels, params) → Region, steps §4.0–§4.8 in order
    layout.py         chart(region, streams) → positions/content_size; reveal(region, spend_log, reveal_legs)
    biomes.py         weights(levels, params), bands(streams, n_legs)
    bosses.py         pick(region_index) → boss id
    copy.py           names/ids per §9.2, BANNED, scan(doc) over display strings only
    stages.py         STAGES table §5, sockets_world(region, node, node_state)
    composer.py       compose(region, leg_id, s_mm, weather, light, node_state) → Vista per §6
    terrain.py        h(x, z) per §6.3/§6.4 (world-space field over all road samples)
    weather.py        weather_for_day(seed, levels, day), light_for_hour(hour, weather), music_gains(levels)
    document.py       canonical_json(doc) bytes, committed_json(doc) str, region ⇄ dict, vista ⇄ dict
    validate.py       every W-* row of §12 as a Finding list
    manifest.py       as the character package (copy the ~80 lines; the packages stay independent)
    preview.py        chart PNG and top-down vista PNG (pure-Python PNG writer, zlib)
    app_model.py      the current Swift WorldMapRegion.validate() rules in Python (W-APP-01)
    cli.py, __main__.py
  tests/
```

## Task 1 — contract.py, rng.py, noise.py, document.py

`contract.py`: every §2 table and Appendix E record as ordered tuples of frozen
dataclasses, `PARAMS_DEFAULT` from Appendix A, `BANNED`, `LEANS = ("max_hit",
"accuracy", "defence")`, `KIND_TAILS`, `STAGE_RADIUS_DEFAULT = 4000`, band
limits, window limits, budgets, `CLASS_DEFAULT_HEIGHT_MM` and
`CLASS_MIN_FOOTPRINT_MM` (§11.3), `GENERATOR_PREFIXES = {"1.0.0": {"biomes": 8,
"weather": 6, "bosses": 9}}` (§10), and the integer tables `SIN_E9` and
`COS_E9` for θ ∈ [−60, 60] (`round(sin(radians(θ)) × 1e9)` computed once by a
generator script committed beside them and pasted as literals — the module
itself never calls `math.sin`); `registries_from_markdown(path)` parsing §2.1–
§2.11, §5, Appendix A, D and E tables.

`rng.py`:

```python
MASK = (1 << 64) - 1
def splitmix64_next(state: int) -> tuple[int, int]        # (new_state, output)
def fnv1a64(data: bytes) -> int
def stream_key_bytes(seed: int, name: str, ordinals: tuple[int, ...]) -> bytes   # seed 8 BE ‖ name utf8 ‖ each ordinal 8 BE signed
class Streams:                                              # one per generate/compose call
    def __init__(self, seed: int) ...
    def draw(self, name, lo, hi, *ordinals) -> int          # raises ValueError if lo > hi
    def draw_weighted(self, name, weights, *ordinals) -> int  # raises ValueError if sum == 0
def rnd(x: float) -> int                                    # half away from zero
def mm(v: float) -> int                                     # rnd of a millimetre value
```

`noise.py`: `noise2(streams, x, y)` exactly per §8.2 with a memoised lattice on
the Streams object.

`document.py`: `canonical_json(obj) -> bytes` (sorted keys by code point,
separators `,`/`:`, `ensure_ascii` with lower-case `\uXXXX`, no newline, raises
on floats), `committed_json(obj) -> str` (`json.dumps(obj, sort_keys=True,
indent=2, ensure_ascii=True) + "\n"`), `sha256_canonical(obj)`.

Tests: SplitMix64 reference outputs from state 0 (`0xE220A8397B1DCDAF`,
`0x6E789E6AA1B965F4`), `fnv1a64(b"") == 0xCBF29CE484222325`, signed ordinal
encoding, stream memoisation (two draws differ; a fresh Streams reproduces),
draw/draw_weighted boundaries and errors, `rnd` ties, noise2 in [0,1] and
reproducible, canonical/committed round trip, W-REG-01, W-BIO-01, W-BOSS-01/03,
W-COPY-02, W-NPC-01 (reaction registry is empty in 1.0 — the test asserts the
schema).

## Task 2 — graph.py, road.py, biomes.py, bosses.py, copy.py, stages.py, weather.py, terrain.py

`road.py`: `samples(control_mm) -> (K,3) int` and `arc_table(samples) -> (K,)
int` per §1.3 (n = 2 lerp; phantom points; knots via `sqrt(sqrt(d2))`; the
Barry–Goldman lines exactly as written, per coordinate, left to right, in
float64; `mm()` per coordinate; integer chord sums); `frame(leg_samples, arc,
s_mm) -> (origin (3,), X, Y, Z)` for `0 ≤ s ≤ L` with the horizontal-tangent
rule and `mm()` of the interpolated origin; `left_perp(a, b) -> (3,) float`
the unit left-perpendicular of an integer XZ chord (§4.4 step 17, used for
wiggle, branch offsets and shortcut offsets); `heading_step(x, z, L_mm, theta)`
using `SIN_E9`/`COS_E9` in integer arithmetic (§4.4 step 16).

`graph.py`: dataclasses per Appendix B; `depths`, `paths` (DFS, legs in
creation order), `forks`, `rejoins`, `is_dag`, `reachable_within(region, node,
n_legs, foreclosed)`, `road_path(a, b)`.

`biomes.py`: `weights(levels, params)` (§4.3 step 11 integer formula),
`bands(streams, n_legs)` (step 12), `biome_of_band(streams, weights, m,
previous)`.

`bosses.py`: `pick(region_index) -> Boss` (§4.5 step 20).

`copy.py`: `name_for(streams, node_ordinal, kind, biome)`, `id_for(name,
taken)`, `leg_id(from_id, to_id, kind, taken)`, `region_name(streams, biome)`,
`scan(doc) -> list[str]` walking only the display fields §9.4 names.

`stages.py`: `STAGES`, `stage_frame(region, node)`, `sockets_world(region,
node, node_state)`.

`weather.py`: `weather_for_day(streams, levels, day)`, `light_for_hour(hour,
weather)`, `music_gains(levels)` integers.

`terrain.py`: `TerrainField(region)` building the road-sample set with aprons
and band lookup; `height(x_mm, z_mm, streams) -> int mm` per §6.3/§6.4;
`is_water(x, z)`.

Tests: road samples of a 2-point leg are the straight chord; arc table monotone;
frame orthonormal on a grade; depths on a forked synthetic region; `pick`
rotation W-BOSS-02 over 30 indices; names/ids collisions; W-STAGE-01 socket
coincidence against `tools/character/ironroad_character/contract.py`'s SOCKETS
(import it via path); weather integer weights; terrain water rule.

## Task 3 — generate.py and layout.py

`generate(seed, levels, params) -> Region` executing §4.0–§4.8 exactly:
streams created per key, node/leg ordinals as defined, forced then free
placements, band cuts, costs, main-path geometry with clamped headings, branch
bulge, control points and wiggle, road samples and `arc_mm`, shortcuts with the
reveal guard (implement `reveal_guard(region, params)` in graph.py), boss pick,
names/ids, chart, `music`, `id`, `params`. Then `validate.run(region)` and raise
on any failed MUST (W-GEN-01 asserts none over 200 seeds).

`layout.py`: `chart(region, streams)` per §7 steps 1–3; `reveal(region,
spend_log, reveal_legs, shown_before)` per §7 step 5 where `spend_log` is a list
of leg ids spent (in order) and the function returns the shown node set, the
player's node, foreclosed legs and node states are the app's.

Tests: W-GEN-01 (200 seeds, default params, all W-* pass), a fixed-seed golden
structure assertion (node count, fork count) frozen after first run, W-MAP-01
scenarios (respawn before a taken fork; near the boss; shortcut reveal).

## Task 4 — composer.py, preview.py, app_model.py

`compose(region, leg_id, s_mm, weather, light, node_state, gates) -> dict` (the
vista document) per §6 with the exact composition order (legs by ordinal;
stations, then stretches; markers, slots, rows), the placed-set rejection rule,
the continuation path behind and ahead, the framing selection with the
occlusion test, and every stream name/ordinal of §6.1–§6.2. The whole region's
props are placed once (`place_region(region) -> per-leg placement`) and cached
on the region; `compose` then selects by window. W-COMP-01..05 must be checkable
from the document alone (props carry `kind`, `s_mm`, `u_mm`, `footprint_mm`,
`height_mm`).

`preview.py`: chart PNG (glyphs by kind and state), top-down vista PNG.

`app_model.py`: `validate_linear(region_doc)` reproducing the current Swift
`WorldMapRegion.validate()` rules (unique ids, contiguous unique leg indices,
one boss last, a campfire, positions inside content size) and
`validate_graph(region_doc)` for the revised rules.

Tests: W-COMP-01..05 on composed vistas of a generated region at several `s`;
W-DET-03 (same inputs → same bytes; adjacent `s` share world-fixed props; gear
and idle_days are not inputs); W-APP-01.

## Task 5 — validate.py, manifest.py, cli.py, specs, golden files, tests

Every W-* row of §12 as a check. `build` runs generate + validate + preview +
manifest for each spec under `assets/world/specs/regions/`: ship
`moor_seed_42` (beginner vector, `forks_max: 0, shortcuts_max: 0` — the
app-compatible linear profile), `quarry_seed_7` (lifter vector, defaults) and
`causeway_seed_9` (swimmer vector, defaults, region_index 4); write golden
regions under `assets/world/regions/1.0.0/` and two vistas per region (entrance
leg s = 0 and boss leg s = 0; weather `overcast`, light `day`, node_state
`revealed`) under `assets/world/vistas/1.0.0/`; noise golden values under
`assets/world/noise/1.0.0.json`. Tests: one function per W-* id
(`test_W_<CAT>_<nn>`), W-DET-02 regenerating every golden file and comparing
canonical bytes, W-DET-01 re-serialisation, W-COPY-01 over every golden file,
W-MAN-01. README with install, build, validate, compose usage.
