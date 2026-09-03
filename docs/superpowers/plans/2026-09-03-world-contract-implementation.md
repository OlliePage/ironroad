# World contract — reference implementation plan

**Date:** 2026-09-03 · **Contract:** `docs/world/world-contract.md` v1.0.0

`tools/world/` is the reference generator, composer, chart layout and
conformance suite for the world contract. Its committed outputs are the golden
files a Swift port must reproduce byte for byte, so exactness matters more than
elegance: every step of contract §4 and §8 is implemented in the order written,
with the named streams, and nothing else draws randomness.

## Ground rules

As `2026-09-03-character-contract-implementation.md`: Python 3.11, numpy only
(no scipy needed here), pytest; absolute paths inside the worktree
`/Users/ollie/Developer/fitscape/.claude/worktrees/character-contract/`; no
network; no randomness other than the contract's streams; no timestamps except
the clock inputs the contract names, and those are passed in, never read from
the system. Run tests with `.venv/bin/python -m pytest tools/world/tests -q`.
Integers everywhere in documents; `float64` only inside the spline and noise
functions, quantised to millimetres before storage.

## Layout

```
tools/world/
  README.md, requirements.txt
  ironroad_world/
    __init__.py       CONTRACT_VERSION, GENERATOR_VERSION
    contract.py       registries §2, params Appendix A, banned vocabulary §9.4
    rng.py            SplitMix64, fnv1a64, Stream, draw, draw_weighted
    noise.py          noise2
    graph.py          Region, Node, Leg dataclasses; depth; paths; validation helpers
    generate.py       generate(seed, levels, params, history) → Region     (§4)
    road.py           control points per leg, frame(leg, s), arc length      (§1.3, §3.4)
    layout.py         chart(region, seed) → positions, content_size; reveal  (§7)
    biomes.py         weights, bands                                          (§4.3)
    bosses.py         rotation pick                                           (§4.5)
    copy.py           names, ids, BANNED, scan                                (§9)
    stages.py         stage sockets                                           (§5)
    composer.py       compose(region, leg, s, weather, light) → Vista         (§6)
    weather.py        weather_for_day, light_for_hour, music gains            (§4.6, §4.7, §2.5)
    document.py       Region ⇄ JSON (canonical + pretty), Vista ⇄ JSON
    validate.py       W-* checks as Finding lists
    manifest.py       as tools/character (may import from a shared helper? No: copy the 60 lines; the two packages stay independent)
    preview.py        chart PNG and a top-down vista PNG (pure Python PNG writer)
    cli.py, __main__.py
  tests/
```

## Task 1 — contract.py, rng.py, noise.py

`contract.py`: every §2 table as ordered tuples of frozen dataclasses;
`PARAMS_DEFAULT` from Appendix A; `BANNED` from §9.4 plus Hevy muscle group
names (chest, back, shoulders, biceps, triceps, forearms, quadriceps, quads,
hamstrings, glutes, calves, abdominals, abs, core, lats, traps, neck, cardio,
full body); `registries_from_markdown(path)` as in the character package.

`rng.py`:

```python
MASK = (1 << 64) - 1
def splitmix64_next(state: int) -> tuple[int, int]     # (new_state, output)
def fnv1a64(data: bytes) -> int
def stream_seed(seed: int, name: str, *ordinals: int) -> int   # fnv1a64(seed.to_bytes(8,'big') + name.encode() + b''.join(o.to_bytes(8,'big') for o in ordinals))
class Stream:  # holds state; next() returns u64
def draw(stream, lo, hi) -> int                # lo + next % (hi - lo + 1); raises if lo > hi
def draw_weighted(stream, weights: list[int]) -> int   # raises if sum == 0
```

Streams are created **once per (name, ordinals)** and advanced in order; the
generator keeps a dict keyed by `(name, ordinals)` so a repeated `draw("cost")`
continues the same stream. Document this in the module docstring; it is the
rule a port must copy.

`noise.py`: `noise2(seed, x, y)` per §8.2 using `draw` on stream
`("noise", i, j)` for lattice values (create the stream, draw once). Quintic
interpolation. Test: symmetric, in [0,1], reproducible.

Tests: SplitMix64 against the reference vector (seed 0 → first output
0xE220A8397B1DCDAF, second 0x6E789E6AA1B965F4 — these are the standard
SplitMix64 outputs for seed 0; verify in code before hard-coding), fnv1a64 of
b"" == 0xcbf29ce484222325, draw ranges, weighted draw boundaries.

## Task 2 — graph.py, copy.py, biomes.py, bosses.py, stages.py, weather.py

Dataclasses `Node(id, kind, depth, name, road_mm, position)`,
`Leg(id, from_id, to_id, kind, cost_mp, length_m, control_mm, gate)`,
`Region(...)` per Appendix B. Helpers: `depths(region)` (longest road path;
shortcuts excluded), `paths(region)` (all entrance→boss road paths),
`is_dag`, `entrance`, `sink`, `forks`, `road_path_between(a, b)`.

`copy.py`: `make_name(stream, biome, kind)`, `make_id(name, taken)`,
`scan_banned(obj) -> list[str]` walking any JSON-like value.

`biomes.py`: `weights(levels) -> list[int]`, `bands(stream, n_legs) -> list`.

`bosses.py`: `pick(stream, region_index, history: list[str]) -> str` per §4.5
step 12; `history` is the list of boss ids of previous regions (the generator
takes it as an input — record this as an open item: the contract's §4 signature
lacks `history`; the plan passes it explicitly and the contract must add it).

`stages.py`: `STAGES` dict per §5; `sockets_world(node, region) -> dict` using
`road.frame` at the node.

`weather.py`: `weather_for_day(seed, levels, day, hour)`, `light_for_hour(hour,
weather)`, `music_gains(levels)`.

## Task 3 — road.py and generate.py

`road.py`: control points for a leg: start at the from-node's `road_mm`, end at
the to-node's; two interior points at 1/3 and 2/3 of the straight line, offset
laterally by `draw("bend", -2500, 2500)` mm and vertically by
`draw("rise", -600, 600)` mm each, on stream `("road", leg_ordinal)`, in that
order (bend then rise, first interior then second). Node positions themselves:
the entrance at (0, 0, 0); each next node along the main path at the previous
node's position plus `length_m × 1000` along a heading that turns by
`draw("heading", -25, 25)` degrees from the previous heading (start heading +Z),
y unchanged except `draw("climb", -3000, 3000)` mm per leg clamped so the grade
rule holds; branch nodes fan out ±35° at the fork and return at the rejoin.
`frame(leg, s)`: evaluate the centripetal Catmull-Rom (alpha 0.5) with
phantom end points reflected; tangent by finite difference 1 mm; arc length by
1 m sampling. `length_m` in the document is `cost_mp × metres_per_mp`; W-ROAD-02
tolerates 10 % between that and the spline length, so scale interior offsets down
if the tolerance fails.

`generate.py`: `generate(seed: int, levels: list[int], params: dict,
history: list[str]) -> Region`, executing §4.1–§4.5 and §4.7 exactly, then
`layout.chart`, then names/ids (§9.2), then validation; raises on any failed
MUST. Stream names and ordinals exactly as the contract's step text
(`"length"`, `"forks"`, `"fork_at"` with ordinal k, …). Where the contract says
"redraw up to 8 times", each redraw is another `draw` on the same stream.
"Uniformly chosen remaining waypoint": index candidates in **document node
order** (main path by depth, then branch nodes in creation order) and
`draw("place_<kind>", 0, len(candidates) − 1)`.

## Task 4 — layout.py, composer.py, document.py, preview.py

`layout.chart(region, seed)` per §7; `layout.revealed(region, node_id,
reveal_legs) -> set[node ids]` per §7 step 5.

`composer.compose(region, leg_id, s_m: int, weather: str, light: str) -> Vista`
per §6, streams `("props", leg_ordinal, stretch)`, framing from
`("framing", leg_ordinal, stretch)`, focal from `("focal", leg_ordinal,
stretch)`. Prop assets are placeholders: the biome prop table in `contract.py`
lists `(class, asset_id, footprint_m, silhouette, per_100m_mid, per_100m_far)`
rows with asset ids like `tree_pine_01`; no mesh files exist yet and none are
needed for the vista document.

`document.py`: `region_to_json(region, pretty: bool) -> str`,
`region_from_json(str)`, `vista_to_json`, canonical JSON identical to the
character package's rule.

`preview.py`: chart PNG (nodes as glyphs by kind, legs as lines, shortcuts
dashed) and vista PNG (top-down: road polyline, props as circles by band).

## Task 5 — validate.py, manifest.py, cli.py, specs, golden files, tests

Implement every W-* row of contract §12 as a check; `build` runs generate +
validate + preview + manifest for each spec in `assets/world/specs/regions/`
(ship three: `lowlands_seed_42` with a beginner vector, `quarry_seed_7` with a
lifter vector, `causeway_seed_9` with a swimmer vector), and writes two vista
golden files per region (at the entrance leg s=0 and at the boss leg s=0, weather
`overcast`, light `day`). Tests: one function per W-* id, plus W-DET-02 which
regenerates every golden region and vista and compares bytes.

## Open items for the contract

1. §4's signature needs `history` (previous regions' boss ids) or W-BOSS-02
   cannot be met; add it to the generation input and the spend-log record.
2. §4.2 step 6 must state candidate ordering and the draw form; §4.1 must state
   how branch nodes are numbered and given depth; both are fixed above and must
   be written into the contract.
3. §7 needs the chart's handling of a branch node sharing a depth with a
   main-path node (same row, different lane) to be explicit, and the app's
   `WorldMapRegion.validate` (unique leg indices) will reject such a region: the
   app model needs a MINOR change to accept `(depth, lane)`; record as a product
   task.
