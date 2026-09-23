# Character contract — reference implementation plan

> Workspace paths below are relative to the main repository root. They name the
> original character-contract checkout; verify its availability before resuming.
> Historical test evidence is unchanged by this path normalisation.

**Date:** 2026-09-03 · **Contract:** `docs/character/character-contract.md` v1.0.0
(revised after review — read the contract, not memory of it).

This plan turns the contract into `tools/character/`: a Python package that
builds the reference body, the clip set and three demonstration garments, and a
pytest suite that is the contract's executable form. Every module below has a
fixed public interface. Implementers work one module at a time against these
interfaces and the contract; nothing here contradicts the contract, and where
this plan is silent the contract decides. Where this plan and the contract
disagree, the contract wins and the disagreement is reported.

## Ground rules for every task

- Python 3.11. Dependencies: numpy, scipy, scikit-image, pytest — nothing else,
  and no module of the package may import anything outside those four and the
  standard library (T-MAN-02 checks the import graph). No network at any point.
  No randomness, no timestamps, no set/dict iteration order affecting output.
- Absolute paths only when reading or writing files during a task:
  `.claude/worktrees/character-contract/`.
  Never write outside that worktree.
- Run tests with `.venv/bin/python -m pytest tools/character/tests -q` from the
  worktree root.
- Numeric conventions: positions are `float64` numpy arrays shaped `(N, 3)`
  inside the package; only `gltf.py` converts to `float32`. Quaternions are
  `(x, y, z, w)` (glTF order), unit length, `w ≥ 0`; `q_mul(a, b)` applies `b`
  first (contract §1.1). Quantisation is half away from zero (§1.5).
- Every function documented with a one-line docstring stating units and shapes.
- Style: small pure functions, no classes where a dict or dataclass will do,
  `from __future__ import annotations`.

## Package layout

```
tools/character/
  README.md
  requirements.txt
  ironroad_character/
    __init__.py         CONTRACT_VERSION
    contract.py         registries (data) + weight functions + doc parser + snapshots/
    mathutil.py         quaternions, quantisation, canonical json, sha256
    gltf.py             Document model, read_glb, write_glb
    geometry.py         normals, manifold checks, volumes, closest point, rays,
                        plane sections, triangle intersections
    skinning.py         forward kinematics, linear blend skinning
    morph.py            key evaluation, the grid and corners
    appearance.py       levels → channels → key; aura tier; camp state; bake_id
    occlusion.py        the resolver
    body.py             procedural SDF body → Document
    animation.py        procedural clips, layers, gait, DCC import, posed configurations
    wrap.py             surface binding, rigid fit, hang
    garment.py          build_garment, build_prop, coverage, hidden set, clearance, transmission
    render.py           orthographic software renderer, PNG, contact sheets
    validate.py         Finding, validate_body/clips/garment/prop
    manifest.py         write/verify
    demo_garments.py    the three demonstration sources
    cli.py, __main__.py build / validate / verify / preview
  tests/
    conftest.py, test_*.py       one test function per contract §12 id
    fixtures/compat/             the 1.0.0 fixture garment (T-CMP-01)
```

## Task 1 — `contract.py` and `mathutil.py`

**contract.py** exposes, as module-level constants, every registry of contract
§2 verbatim, in order, using small frozen dataclasses:

```python
@dataclass(frozen=True) class Skill: id: str; group: str
@dataclass(frozen=True) class Axis: id: str; driven_by: str
@dataclass(frozen=True) class Channel: id: str; type: str          # geometry|pose|material|light
@dataclass(frozen=True) class ShapeKey: name: str; support: tuple[str, ...]; required: bool
@dataclass(frozen=True) class Joint: name: str; parent: str | None; position: tuple[float, float, float]
@dataclass(frozen=True) class Socket: name: str; parent: str; position: tuple; y_axis: tuple; z_axis: tuple
@dataclass(frozen=True) class Region: id: str; joints: tuple[str, ...]; adjacent: tuple[str, ...]
@dataclass(frozen=True) class Slot: id: str; kind: str; sockets: tuple[str, ...]; silhouette: bool; depth_mm: int; budget: int; envelope_space: str  # 'canonical'|'socket'
                                   envelope: tuple[tuple[float,float],tuple[float,float],tuple[float,float]]
@dataclass(frozen=True) class Feature: id: str; anchor: str; hidden_by_slots: tuple[str, ...]; unconditional_slots: tuple[str, ...]
@dataclass(frozen=True) class Clip: name: str; kind: str; frames: int; markers: Mapping[str, int]; root_motion_z: float
@dataclass(frozen=True) class CampState: id: str; after: str | None; threshold_days: int; idle_clip: str; enter_clip: str | None; rise_clip: str | None; props: tuple[str, ...]
@dataclass(frozen=True) class AuraTier: id: str; level_min: int; level_max: int; layers: tuple[str, ...]
@dataclass(frozen=True) class Loop: id: str; region: str; kind: str; joint: str; offset: float; axes: tuple[str, ...]
                                   # kind 'y': plane y = joint.y + offset; kind 'bone': ⊥ at fraction `offset` along joint→child, axes ('z', 'uxz')
@dataclass(frozen=True) class CampProp: id: str; socket: str; depth_mm: int; budget: int; envelope: tuple
```

Constants (every one pinned by a value assertion in `test_registry.py`):
`CONTRACT_VERSION`, `KEY_SCHEMA = 1`, `BODY_SHA256 = None`, `FPS = 30`,
`DISPLAY_STEP = 25`, `QUANTUM_M = 1e-4`, `SOFT_MAX_OFFSET = 0.060`,
`CONTACT_RADIUS = 0.060`, `MIN_CONTACT = 8`, `RIGID_HELD_AXIS_EXTENT = 0.040`,
`RIGID_SCALE_RANGE = (0.8, 1.9)`, `RIGID_ANISOTROPY_MAX = 1.50`,
`RIGID_AFFINE_RESIDUAL = 0.0005`, `HANG_BLEND = (0.060, 0.160)`,
`COMPOSED_VS_WRAP_MAX = 0.005`, `TRANSMISSION_MIN = 0.35`,
`COVERAGE_RAY_MAX = 0.15`, `CLEARANCE_MIN = 0.002`, `SOURCE_CLEARANCE = (-0.001, 0.002)`,
`GRAZE_MAX = 0.05`, `RENDER_VOLUME`, `CAMP_THRESHOLDS_DEFAULT` (from the states
table), `BODY_TRIANGLE_BUDGET = 30000`, `MAX_MATERIALS = {"garment": 4, "prop": 2}`,
`MAX_TEXTURE = 1024`, `MAX_GLB_BYTES = 4_000_000`, `BEARING_LAYER`,
`CLEARANCE_LAYER`, `SHARED_JOINTS` (the §8.9 table with radii: 0.25 for
torso_upper/upper_arm pairs, 0.08 otherwise), `STANCE_PAIRS` (§8.9 rule 2 with
their joints and radii), `DEFAULT_CONTACT_PAIRS` (§8.9 rule 3, clips 5–16),
`CHAIN_LIMITS` (§8.7), `CAMP_MARKER_DISTANCES` (§8.2), `POOL_RADII`, `HALO_RADIUS`.

Functions:

```python
def key_weights(mu, ml, le, present: set[str]) -> dict[str, float]         # §2.4 + §3.4.3
def joint_index(name) -> int; def joint_by_name(name) -> Joint; def parent_index(i) -> int
def deforming_joints() -> tuple[str, ...]                                   # the 22
def region_of_joint(joint_name) -> str; def region_index(id) -> int
def triangle_region(vertex_regions: (3,) ints) -> int                       # §2.7 majority rule
def shared_joints(region_a, region_b) -> tuple[tuple[str, float], ...]      # (joint, radius) candidates per §8.9 rules 1–2; () if none
def socket_rotation(name) -> np.ndarray                                      # (4,) quaternion
def slot_by_id(id) -> Slot; def clip_by_name(name) -> Clip; def camp_prop_by_id(id) -> CampProp
def registries_from_markdown(path) -> dict[str, list[dict]]
def snapshot() -> dict; def load_snapshot(version) -> dict                   # §10.2 / T-REG-04
```

`registries_from_markdown` parses each `### 2.n` table into list-of-dicts
(header → cell text, `−` normalised to `-`); T-REG-01 compares field by field
(numbers as floats). It also parses the §8.5, §8.6, §8.9 tables and the §2.11
columns.

**mathutil.py**: `quantize` (half away from zero), `q_identity`, `q_mul`,
`q_conj`, `q_normalize` (forces `w ≥ 0`), `q_from_axis_angle`, `q_to_matrix`,
`q_from_matrix`, `q_angle_deg`, `q_slerp` (shortest arc, vectorised), `rotate`,
`canonical_json` (rejects floats and any type outside str/int/bool/None/list/dict
with ValueError; accepts numpy integers), `sha256_hex`, `sha256_file`,
`blender_to_canonical`, `canonical_to_blender`.

Tests: `test_mathutil.py` (identities; composition order pinned by a
non-commuting example; matrix/rotate agreement; quantize ties), `test_registry.py`
(T-REG-01 including value assertions for every constant, T-REG-04 with a
snapshot written by `snapshot()`, T-REG-05).

## Task 2 — `gltf.py`

```python
@dataclass class Primitive:
    name: str; positions: (N,3) f64; indices: (M,3) i64; normals: (N,3)|None
    joints: (N,4) int|None; weights: (N,4) f64|None
    targets: dict[str, (N,3)]           # insertion order preserved
    region: (N,) uint8|None; material: str|None; extras: dict
@dataclass class Skeleton: names: list[str]; parents: list[int]; rest_positions: (J,3); rest_rotations: (J,4)
@dataclass class SocketNode: name: str; parent: str; position: (3,); rotation: (4,)
@dataclass class AnimationClip: name: str; rotations: dict[str, (F,4)]; root_translation: (F,3)|None; times: (F,); hips_translation: (F,3)|None = None  # §2.10 camp clips lower `hips`
@dataclass class Document: primitives: list[Primitive]; skeleton: Skeleton|None; sockets: list[SocketNode]
                          clips: list[AnimationClip]; extras: dict; materials: dict[str, dict]
def write_glb(doc, path) -> None
def read_glb(path) -> Document
```

Writer: one scene; joints as a node hierarchy (local TRS from world rest via
parent), sockets as child nodes; each Primitive its own mesh + node sharing one
skin with `inverseBindMatrices` from the rest pose; morph targets with
`extras.targetNames`; `_IR_REGION` as `UNSIGNED_BYTE`; `float32`; one 4-byte
aligned buffer; `LINEAR` samplers on `rotation`, on `root` `translation` (z, locomotion) and on `hips` `translation` (y, camp clips);
`asset.extras.ironroad`. Materials: metallic-roughness with embedded PNG images
(the writer takes raw PNG bytes). Reader: inverts all of that, applies node
transforms of unskinned mesh nodes, tolerates missing skin/targets/normals,
merges multiple primitives of one node into one Primitive **per material** (name
= node name, `material` set), reads `uint16`/`uint32` indices, reports the
presence of skins/armatures/animations (so T-GAR-01 can reject them) and the
total file size and texture dimensions (T-GAR-14).

Tests: round-trip a synthetic document exactly; a Blender-style static export
built synthetically (hierarchy with transforms, two materials on one node,
uint16 indices, no normals) comes back in world space.

## Task 3 — `geometry.py`

All functions take `V: (N,3) float64`, `F: (M,3) int64`.

```python
def face_normals(V, F); def vertex_normals(V, F)                    # area-weighted
def is_closed_manifold(V, F) -> tuple[bool, str]                     # opposite orientation on shared edges, one component
def degenerate_faces(V, F, min_edge=1e-3, min_area=1e-7) -> (M,) bool
def signed_volume(V, F) -> float
def region_volumes(V, F, tri_region: (M,), origins: dict[int, (3,)]) -> dict[int, float]   # §3.4.5 about each region's joint
def closest_points(P, V, F, k_candidates=12, mask=None) -> (tri, bary, point, signed_dist)  # exact; ties → lowest index; mask restricts triangles
def ray_hits(O, D, V, F, t_max) -> (hit, t, tri, bary)               # first hit, t > 0, any facing
def plane_section_extent(V, F, tri_mask, point, normal, axis) -> (lo, hi)|None
def self_intersections(V, F) -> (pairs (P,2), midpoints (P,3), lengths (P,))   # segment length per pair
def intersections_between(VA, FA, VB, FB) -> same
def mirror_distance(V) -> (N,)
def triangle_frames(V, F) -> (M,3,3)                                  # columns e1, e2, n per §4.4.1
```

Performance target: `self_intersections` on 20k triangles under 0.5 s;
`closest_points` for 6k points against 20k triangles under 0.5 s. numpy
throughout; cKDTree for broadphase.

## Task 4 — `skinning.py`, `morph.py`, `appearance.py`, `occlusion.py`

**skinning.py**: `local_rest`, `forward_kinematics(skel, local_rotations,
root_translation)`, `inverse_bind`, `linear_blend`, `posed_joint_positions`.

**morph.py**: `evaluate(prim, mu, ml, le)`, `GRID27`, `CORNERS17` (§3.4.7: the
16 corners of (mu, ml, le, b) plus the centre), `CORNERS9` (geometry only).

**appearance.py** — exactly §9.1–§9.3, §9.5 (`bake_id`), §9.6, §2.12:

```python
def u(level) -> int
def channels_from_levels(levels: dict[str,int]) -> dict[str,int]     # six channels in §2.3 order
def axes_from_channels(ch) -> dict[str,int]
def display(c) -> int
def aura_tier(prayer_level, bands=None) -> int
def appearance_key(channels, worn: dict[str, str|None], aura) -> str
def bake_id(key, profile_sha, body_fp, clips_fp, worn_fps: list[str], camp_fps: list[str]) -> str
def camp_state(idle_days, thresholds=None) -> str
def camp_transitions(from_state, to_state) -> list[str]              # §9.6 clip sequence
```

**occlusion.py**: `WornItem(id, slot, hidden_vertices: tuple[int,...], occludes, coverage)`;
`resolve(worn, aura_tier, camp_state) -> {"hidden_vertices", "halo_visible", "hidden_props", "coverage"}`.

Tests: Appendix A golden vector; the frozen key hex for the Appendix A byte
string; every level 1 and 99; camp thresholds and transitions; T-OCC-01..04.

## Task 5 — `body.py` (the reference body)

The reference body is a level set of a smooth union of primitives whose radii
depend on channels, meshed once at channel zero with marching cubes, with shape
keys obtained by projecting each vertex along its normal onto the level set at
other channel vectors. It exists to satisfy every §3 rule and be the exemplar
for every §12 test, not to be beautiful.

```python
@dataclass class BodyParams: resolution: float = 0.018; ...
def level_set(P, mu, ml, le, params) -> (K,)          # negative inside
def build_body(spec: dict) -> Document
```

Primitives (capsules between joint positions unless noted; radius `r0 → r1`
at the relevant channel 0 and 1):

| primitive | from → to | radius (m) | channel |
|---|---|---|---|
| head | ellipsoid centre (0,1.69,0), semi-axes (0.095, 0.11, 0.10) | fixed | — |
| neck | neck → head | 0.050 → 0.062 | mu |
| torso upper | loft of elliptic sections from y=1.12 (rx .150→.185, rz .100→.125) to y=1.46 (rx .190→.250, rz .105→.135) | | mu |
| torso lower | loft from y=0.94 (rx .150→.165, rz .100→.115) to y=1.12 (rx .140→.170, rz .095→.120) | | ml below y=1.03, mu above y=1.12, linear blend between |
| shoulder ball L/R | sphere at upper_arm joint | 0.058 → 0.080 | mu |
| upper arm L/R | upper_arm → lower_arm | 0.042 → 0.062 | mu |
| forearm L/R | lower_arm → hand | 0.036 → 0.050 | mu |
| hand L/R | hand → fingertip | 0.035 fixed | — |
| pelvis | ellipsoid centre (0, 0.94, 0), semi-axes (0.160, 0.10, 0.11) | fixed | — |
| thigh L/R | upper_leg → lower_leg | 0.070 → 0.096 | ml |
| shin L/R | lower_leg → foot | 0.048 → 0.066 | ml (calf bulge: ×1.25 at 25 % from the knee) |
| foot L/R | foot → (±0.10, 0.02, 0.24) | 0.040 fixed | — |

Smooth union with polynomial smin, `k = 0.035`. **Definition** (lean): subtract
inside `ir_lean`'s support a zero-mean ripple `0.006 · le · s(P)` (sin along
each limb/torso axis, n = 3 upper arm, 4 thigh, 5 torso) so lean adds grooves
without changing width or volume beyond tolerance; tune amplitude to pass
T-KEY-03. Check the §3.4.5 bands with the radii above and adjust radii, not
bands.

Build steps:

1. Sample the level set at channel zero on a grid with cell `resolution`;
   `skimage.measure.marching_cubes(level=0)`; orient outward; largest component;
   quantise; verify ≤ 30 000 triangles (raise resolution if not); remove
   degenerate faces by merging.
2. Skin weights: distance to every deforming bone segment; `exp(−d²/(2·0.03²))`,
   top 4, normalise; never `root`, `cape_*`; `shoulder_L/R` only within 0.06 m of
   the clavicle segment.
3. Regions: `_IR_REGION` by dominant joint (ties → lower ordinal) with the torso
   split at y = 1.12.
4. Shape keys by projection along the normal (48 steps in ±0.12 m, first sign
   change nearest 0, 24 bisections); keys at (1,0,0), (0,1,0), (0,0,1); corners
   at (1,0,1) and (0,1,1); correctives per §3.4.6 masked to support; zero every
   delta outside support with a 0.03 m linear feather inside the support
   boundary.
5. Material `skin` with `extras.ironroad = {"weathering": 0.0, "definition": 0.0}`.
6. Skeleton and sockets from `contract`; extras.

Write a contact sheet of the body at channel zero and the five key extremes to
`assets/character/previews/dev_body.png` and describe what you see.

## Task 6 — `animation.py`

```python
def build_clips(spec) -> Document
def bearing_layer(b) -> dict[str, q]; def clearance_layer(mu, ml) -> dict[str, q]
def gait_deltas(base, variant) -> dict[str, (F,4)]
def compose_pose(clips: dict[str, AnimationClip], clip_name, frame, mu, ml, le, b) -> ((J,4), (3,))
    # §8.4 posed configuration: walk as the §8.3 blend; root translation zeroed
def chain_pose(swing_deg, sway_deg) -> dict[str, q]                 # §8.7, distributed equally
def import_clip(dcc_doc, name) -> AnimationClip                     # §8.1 (corrected rule)
def sampled_frames(clip) -> list[int]                               # {0, last, every 8th, markers}
```

Procedural clip design: as before, with the revised bearing magnitudes, the
camp markers of §2.10 (author the hand to be within the §8.2 distances of the
socket at each marker), `root.y` for the seated states (returning to 0 in every
rise), the head never facing −Z, and `contact_pairs` written into the clips spec.
Verify markers with forward kinematics inside the module before returning.

## Task 7 — `wrap.py` and `garment.py`

**wrap.py**

```python
@dataclass class Binding: tri: (K,); bary: (K,3); offset_local: (K,3); d: (K,)
def bind(P, V0, F, N0, tri_mask=None) -> Binding                    # §4.4.1 (local frame from triangle_frames)
def evaluate(b, V, F) -> (K,3)                                       # q(c) + R_t(c)·o
def transfer_weights(b, joints, weights) -> ((K,4), (K,4))            # top 4 then renormalise
def rigid_fit(rest, target, anchor, policy) -> (scale (3,), translation (3,), held_axes (3,) bool)
    # closed-form per-axis regression; axes with extent < 0.040 held at 1; never clamps
def apply_fit(P, anchor, scale, translation) -> (K,3)
def hang_lambda(d) -> (K,)                                           # §4.4.3
```

**garment.py**

```python
def load_spec(path) -> dict
def build_garment(spec) -> Document      # targets per body key from wrap/rigid/hang; corner residuals; hidden set; coverage; clearance hits; transmission; T-ANM-07 garment run recorded in extras/manifest
def build_prop(spec) -> Document
def measure_coverage(body, gV, gF) -> dict[str, float]
def hidden_vertex_set(body, gV, gF, hides_body) -> np.ndarray
def clearance_hits(body, gV, gF, regions) -> hits                    # tracked at channel zero
def clearance_at(body_doc, garment_doc, hits, mu, ml, le) -> min per region
def transmission(body_doc, garment_doc, slot) -> float               # §4.7 region-restricted, hidden excluded
```

## Task 8 — `render.py`

Orthographic z-buffer rasteriser in numpy, PNG writer via zlib (no PIL),
`contact_sheet(...)`. Previews are not hashed.

## Task 9 — `validate.py`, `manifest.py`, `cli.py`, `demo_garments.py`, README

`validate_body`, `validate_clips`, `validate_garment`, `validate_prop` produce
`Finding(id, ok, measured, threshold, message)` for every applicable §12 row;
`validate_garment` runs the garment T-ANM-07 matrix and returns its result for
the manifest's `conformance` block. `manifest.py` implements §11.5 exactly
(inputs incl. requirements.txt and clips.glb; fingerprint definition; previews
unhashed; toolchain with platform; import-graph check for T-MAN-02). Specs live
under `assets/character/specs/{body,clips,garments,props}/`. Demo garments:
`tunic_linen` (soft), `cuirass_iron` (two rigid plates + soft straps),
`brigandine_leather` (soft body + rigid plates), plus one prop `spear_ash`
(weapon, upright along +Y, 0.95 m) and the four camp props as simple boxes.

## Task 10 — tests and `conftest.py`

Session-scoped fixtures build the body, clips and garments into a temporary
directory once (or read the committed assets when `IRONROAD_ASSETS=committed`).
Every §12 id becomes one test function `test_T_<CAT>_<nn>`. T-ANM-07 (body) and
T-KEY-06 run on the sampled matrix; `IRONROAD_FULL_GATE=1` runs every frame.
T-DET-03 rebuilds the body at reduced resolution twice and compares bytes.
T-CMP-01 builds the fixture garment under `tests/fixtures/compat/`.

## Open items this plan raises for the contract

None outstanding; the review's items were folded into the contract revision.
