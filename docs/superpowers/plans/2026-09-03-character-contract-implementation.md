# Character contract — reference implementation plan

**Date:** 2026-09-03 · **Contract:** `docs/character/character-contract.md` v1.0.0

This plan turns the contract into `tools/character/`: a Python package that
builds the reference body, the clip set and three demonstration garments, and a
pytest suite that is the contract's executable form. Every module below has a
fixed public interface. Implementers work one module at a time against these
interfaces and the contract; nothing here contradicts the contract, and where
this plan is silent the contract decides.

## Ground rules for every task

- Python 3.11. Dependencies: numpy, scipy, scikit-image, pytest — nothing else.
  No network at any point. No randomness, no timestamps, no set/dict iteration
  order affecting output.
- Absolute paths only when reading or writing files during a task:
  `/Users/ollie/Developer/fitscape/.claude/worktrees/character-contract/`.
  Never write outside that worktree.
- Run tests with `.venv/bin/python -m pytest tools/character/tests -q` from the
  worktree root.
- Numeric conventions: positions are `float64` numpy arrays shaped `(N, 3)`
  inside the package; only `gltf.py` converts to `float32`. Quaternions are
  `(x, y, z, w)` (glTF order), unit length.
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
    contract.py         registries (data) + weight functions + doc parser
    mathutil.py         quaternions, quantisation, canonical json, sha256
    gltf.py             Document model, read_glb, write_glb
    geometry.py         normals, manifold checks, volumes, closest point, rays,
                        plane sections, triangle intersections
    skinning.py         forward kinematics, linear blend skinning
    morph.py            key evaluation, the channel grid
    appearance.py       levels → channels → key; aura tier; camp state
    occlusion.py        the resolver
    body.py             procedural SDF body → Document
    animation.py        procedural clips, layers, gait, DCC import
    wrap.py             surface binding, rigid fit, hang
    garment.py          build_garment, build_prop, coverage, transmission
    render.py           orthographic software renderer, PNG, contact sheets
    validate.py         Finding, validate_body/clips/garment/prop
    manifest.py         write/verify
    demo_garments.py    the three demonstration sources
    cli.py, __main__.py build / validate / verify / preview
  tests/
    conftest.py         fixtures: built body, clips, garments (session scope)
    test_registry.py    T-REG
    test_skeleton.py    T-SKL
    test_body.py        T-BDY, T-SKN, T-KEY
    test_garments.py    T-GAR, T-ENV, T-PRP
    test_occlusion.py   T-OCC
    test_animation.py   T-ANM
    test_determinism.py T-DET
    test_manifest.py    T-MAN
```

## Task 1 — `contract.py` and `mathutil.py`

**contract.py** exposes, as module-level constants, every registry of contract
§2 verbatim, in order, using small frozen dataclasses:

```python
@dataclass(frozen=True) class Skill: id: str; group: str
@dataclass(frozen=True) class Channel: id: str; type: str          # geometry|pose|material
@dataclass(frozen=True) class ShapeKey: name: str; support: tuple[str, ...]; required: bool
@dataclass(frozen=True) class Joint: name: str; parent: str | None; position: tuple[float, float, float]
@dataclass(frozen=True) class Socket: name: str; parent: str; position: tuple; y_axis: tuple; z_axis: tuple
@dataclass(frozen=True) class Region: id: str; joints: tuple[str, ...]; adjacent: tuple[str, ...]
@dataclass(frozen=True) class Slot: id: str; kind: str; sockets: tuple[str, ...]; silhouette: bool; depth_mm: int; envelope: tuple[tuple[float,float],tuple[float,float],tuple[float,float]] | None; socket_envelope: ... | None
@dataclass(frozen=True) class Feature: id: str; anchor: str; slots: tuple[str, ...]
@dataclass(frozen=True) class Clip: name: str; kind: str; frames: int; markers: dict[str, int]; root_motion_z: float
@dataclass(frozen=True) class CampState: id: str; idle_clip: str; enter_clip: str | None; leave_clip: str | None
@dataclass(frozen=True) class AuraTier: id: str; level_min: int; level_max: int; layers: tuple[str, ...]
@dataclass(frozen=True) class Loop: id: str; region: str; kind: str; value: float; axes: tuple[str, ...]  # kind: 'y' plane at y=value, or 'bone' with value = fraction along the region's joint segment
```

Constants: `CONTRACT_VERSION`, `FPS = 30`, `DISPLAY_STEP = 25`, `QUANTUM_M = 1e-4`,
`SOFT_MAX_OFFSET = 0.060`, `CONTACT_RADIUS = 0.060`, `MIN_CONTACT = 8`,
`RIGID_SCALE_CLAMP = (0.8, 1.6)`, `RIGID_EDGE_RATIO_MAX = 1.35`,
`TRANSMISSION_MIN = 0.35`, `COVERAGE_RAY_MAX = 0.15`, `CLEARANCE_MIN = 0.002`,
`JOINT_INTERSECTION_RADIUS = 0.08`, `RENDER_VOLUME`, `CAMP_THRESHOLDS_DEFAULT =
{"standing": 0, "restless": 2, "seated": 4, "unpacked": 7, "fire": 14, "camped": 21}`,
`TRIANGLE_BUDGETS = {"head": 2500, "cape": 3000, "body": 6000, "legs": 4000,
"hands": 1500, "feet": 1500, "prop": 2000}`, `BODY_TRIANGLE_BUDGET = 30000`,
bearing and clearance layer tables from §8.5/§8.6, the once-clip chain table from
§8.2, and the shared-joint table from §8.9.

Functions:

```python
def key_weights(mu: float, ml: float, le: float, present: set[str]) -> dict[str, float]
    # §2.4 + §3.4.3. Returns weight for every key in `present`.
def joint_index(name) -> int; def joint_by_name(name) -> Joint; def parent_index(i) -> int
def region_of_joint(joint_name: str) -> str
def region_index(id) -> int
def shared_joint(region_a: str, region_b: str) -> str | None      # §8.9 rule 3; None if not adjacent/equal
def socket_rotation(name: str) -> np.ndarray                       # (4,) quaternion from y_axis, z_axis
def slot_by_id(id) -> Slot; def clip_by_name(name) -> Clip
def registries_from_markdown(path) -> dict[str, list[dict]]
    # Parses the tables under §2.1–§2.13 of the contract into rows of strings.
```

`registries_from_markdown` is what T-REG-01 uses: it parses each `### 2.n` table
into list-of-dicts (header → cell text, with `−` normalised to `-`) and the test
compares field by field with the constants (numbers compared as floats).

**mathutil.py**:

```python
def quantize(x: np.ndarray, quantum: float = QUANTUM_M) -> np.ndarray   # round half away from zero, returns float64
def q_identity(); def q_mul(a, b); def q_conj(q); def q_normalize(q)
def q_from_axis_angle(axis: np.ndarray, degrees: float) -> np.ndarray
def q_to_matrix(q) -> (3,3); def q_from_matrix(m) -> q
def q_angle_deg(a, b) -> float                  # angle between two rotations
def q_slerp(a, b, t) -> q                       # vectorised over leading dims
def rotate(q, v) -> v'                          # vectorised
def canonical_json(obj) -> bytes                # sorted keys, separators (',', ':'), ensure_ascii, ints only (raise on float)
def sha256_hex(data: bytes) -> str; def sha256_file(path) -> str
def blender_to_canonical(p) / canonical_to_blender(p)
```

Tests to write in this task: `tests/test_mathutil.py` (quaternion identities,
quantize half-away-from-zero, canonical_json rejects floats).

## Task 2 — `gltf.py`

A minimal, dependency-free glTF 2.0 reader/writer that covers exactly what the
contract needs.

```python
@dataclass class Primitive:
    name: str                         # piece name for garments; "body" for the body
    positions: np.ndarray             # (N,3) float64
    indices: np.ndarray               # (M,3) int64
    normals: np.ndarray | None
    joints: np.ndarray | None         # (N,4) int  (indices into Skeleton.names)
    weights: np.ndarray | None        # (N,4) float64
    targets: dict[str, np.ndarray]    # key name → (N,3) delta; insertion order preserved
    region: np.ndarray | None         # (N,) uint8  → _IR_REGION
    material: str | None
    extras: dict

@dataclass class Skeleton:
    names: list[str]; parents: list[int]        # parent -1 for root
    rest_positions: np.ndarray                  # (J,3) world
    rest_rotations: np.ndarray                  # (J,4) world (identity for conforming files)

@dataclass class SocketNode: name: str; parent: str; position: np.ndarray; rotation: np.ndarray   # world at rest

@dataclass class AnimationClip:
    name: str
    rotations: dict[str, np.ndarray]            # joint → (F,4) local quaternions
    root_translation: np.ndarray | None         # (F,3)
    times: np.ndarray                           # (F,) seconds

@dataclass class Document:
    primitives: list[Primitive]
    skeleton: Skeleton | None
    sockets: list[SocketNode]
    clips: list[AnimationClip]
    extras: dict                                # asset.extras.ironroad
    materials: dict[str, dict]                  # name → {"baseColor": [r,g,b,a], "extras": {...}}

def write_glb(doc: Document, path: str) -> None
def read_glb(path: str) -> Document
```

Writer rules: one scene; skeleton joints as a node hierarchy (node names = joint
names, local TRS derived from world rest via parent), sockets as child nodes with
name and local TRS; each Primitive as its own mesh+node (name = primitive name)
sharing one skin whose `inverseBindMatrices` come from the rest pose; morph
targets in `targets` order with `extras.targetNames`; `_IR_REGION` as
`UNSIGNED_BYTE`; `float32` for all floats; a single binary buffer, 4-byte aligned;
animations with `LINEAR` samplers on `rotation` (and `translation` for root).
`extras` written to `asset.extras.ironroad`. Reader inverts all of this, applies
node transforms of mesh nodes that are not part of a skin (so an artist source
with transforms comes back in world space), tolerates files without skin/targets,
and reads `targetNames` from mesh extras. Reader must handle an arbitrary Blender
export of a static mesh: node hierarchy with transforms, multiple primitives per
mesh (concatenate into one Primitive per node, name = node name), `uint16` or
`uint32` indices, missing normals.

Tests: round-trip a synthetic document (body-like primitive with targets, skin,
region, sockets, one clip) and compare arrays exactly (after float32 cast).

## Task 3 — `geometry.py`

All functions take `V: (N,3) float64`, `F: (M,3) int64`.

```python
def face_normals(V, F) -> (M,3) unit
def vertex_normals(V, F) -> (N,3) unit, area-weighted
def edge_list(F) -> (E,2) sorted unique edges
def is_closed_manifold(V, F) -> tuple[bool, str]        # every edge in exactly 2 faces with opposite orientation; one component
def connected_components(F, n_vertices) -> (N,) labels
def signed_volume(V, F) -> float                          # divergence theorem; positive for outward winding
def region_volumes(V, F, region: (N,) ) -> dict[int, float]
    # per region: volume of the closed region shell obtained by clipping? NO — define as
    # Σ over faces whose 3 vertices share a region of the tetra volume to origin, which
    # sums to the region's share of the closed-mesh volume when regions partition the mesh.
    # Report per-region signed tetra sums; the lean test compares them at le=0 vs 1.
def closest_points(P: (K,3), V, F, k_candidates=12) -> tuple[tri: (K,), bary: (K,3), point: (K,3), signed_dist: (K,)]
    # cKDTree over triangle centroids → candidate triangles → exact point-triangle distance
    # (Ericson's closest-point-on-triangle, vectorised). Sign from the dot with the face normal
    # of the winning triangle (positive = outside). Must be exact for the winning triangle.
def ray_hits(O: (K,3), D: (K,3), V, F, t_max: float) -> tuple[hit: (K,) bool, t: (K,), tri: (K,)]
    # First hit along each ray within t_max, Möller–Trumbore, front and back faces.
    # Broadphase: candidate triangles from a KD-tree over centroids with radius = t_max + max triangle radius.
def plane_section_extent(V, F, mask: (N,) bool, point: (3,), normal: (3,), axis: (3,)) -> tuple[float, float] | None
    # Intersect every face whose vertices all satisfy mask with the plane; project segment
    # endpoints on `axis`; return (min, max). None if no face crosses.
def self_intersections(V, F, exclude_pairs=None) -> np.ndarray (P,2) int, midpoints (P,3)
    # All intersecting triangle pairs not sharing a vertex. Broadphase via cKDTree.query_pairs
    # on centroids with radius = 2 × max circumradius; narrowphase: vectorised Möller
    # tri-tri test returning the intersection segment midpoint. Coplanar/touching-at-vertex are not intersections.
def intersections_between(VA, FA, VB, FB) -> (P,2), midpoints
def mirror_distance(V) -> (N,) distance from each vertex to nearest vertex of the x-mirrored set
def triangle_circumradius(V, F)
```

Performance target: `self_intersections` on 20k triangles in under 0.5 s;
`closest_points` for 6k points against 20k triangles in under 0.5 s. Use numpy
throughout; no Python loops over triangles.

Tests: unit cube (closed, volume 1, normals outward), two crossing triangles
(intersection found, midpoint correct), a triangle touching at a vertex (not an
intersection), closest point inside/outside sign, plane section of a cube,
ray hit on a cube.

## Task 4 — `skinning.py`, `morph.py`, `appearance.py`, `occlusion.py`

**skinning.py**

```python
def local_rest(skel: Skeleton) -> (J,3) rest translations relative to parent
def forward_kinematics(skel, local_rotations: (J,4), root_translation: (3,) | None) -> world (J,4,4)
    # world_j = world_parent · T(local_rest_j) · R(local_rotations_j); root gets root_translation added
def inverse_bind(skel) -> (J,4,4)
def linear_blend(positions, joints, weights, world, inv_bind) -> (N,3)
def posed_joint_positions(world) -> (J,3)
```

**morph.py**

```python
def evaluate(prim: Primitive, mu, ml, le) -> (N,3) positions       # §3.4.2 with contract.key_weights
GRID27: list[tuple[float,float,float]]     # mu, ml, le ∈ {0, .5, 1}, lexicographic
CORNERS9: list[...]                        # (0/1)^3 plus (.5,.5,.5)
```

**appearance.py** — exactly §9.1–§9.3, §9.6, §2.12:

```python
def u(level: int) -> int
def channels_from_levels(levels: dict[str, int]) -> dict[str, int]     # keys are channel ids in order
def axes_from_channels(ch) -> dict[str, int]
def display(c: int) -> int
def aura_tier(prayer_level: int, bands=None) -> int
def appearance_key(channels: dict, worn: dict[str, str | None], aura: int) -> str   # hex sha256
def camp_state(idle_days: int, thresholds=None) -> str
```

**occlusion.py**

```python
@dataclass class WornItem: id: str; slot: str; hides_body: tuple[str, ...]; occludes: tuple[str, ...]; coverage: dict[str, str]
def resolve(worn: list[WornItem], aura_tier: int) -> dict:  # {"hidden_regions": sorted list, "hidden_features": sorted list, "halo_visible": bool, "coverage": {region: grade}}
```

Tests: Appendix A golden vector; edge cases level 1 and 99 for every skill; the
appearance key of a fixed input is a fixed hex string recorded in the test (record
it on first run and freeze it); camp thresholds; resolver vectors T-OCC-01..03.

## Task 5 — `body.py` (the reference body)

The reference body is a level set of a smooth union of primitives whose radii
depend on channels, meshed once at channel zero with marching cubes, with shape
keys obtained by projecting each vertex along its normal onto the level set at
other channel vectors. It exists to satisfy every §3 rule and be the exemplar for
every §12 test, not to be beautiful.

```python
@dataclass class BodyParams:            # all metres; defaults produce §1.2
    resolution: float = 0.015
    # radii at channel zero → at channel one, per primitive (see table below)
def level_set(P: (K,3), mu: float, ml: float, le: float, params) -> (K,) float   # negative inside
def build_body(spec: dict) -> Document
```

Primitives (all capsules between two joint positions unless noted; radius given
as `r0 → r1` meaning at the relevant channel 0 and 1; `lean` multiplies the
"definition" term below):

| primitive | from → to | radius (m) | channel |
|---|---|---|---|
| head | ellipsoid centre (0,1.69,0), semi-axes (0.095, 0.11, 0.10) | fixed | — |
| neck | neck → head | 0.050 → 0.062 | mu |
| torso upper | loft: elliptic sections from y=1.12 (rx .150→.185, rz .100→.125) to y=1.46 (rx .190→.250, rz .105→.135) | | mu |
| torso lower | loft from y=0.94 (rx .150→.165, rz .100→.115) to y=1.12 (rx .140→.170, rz .095→.120) | | ml below y=1.03, mu above y=1.12, blended linearly in between (the §3.3 band) |
| shoulder ball L/R | sphere at upper_arm joint | 0.058 → 0.080 | mu |
| upper arm L/R | upper_arm → lower_arm | 0.042 → 0.062 | mu |
| forearm L/R | lower_arm → hand | 0.036 → 0.050 | mu |
| hand L/R | hand → fingertip | 0.035 fixed | — |
| pelvis | ellipsoid centre (0, 0.94, 0), semi-axes (0.160, 0.10, 0.11) | fixed | — |
| thigh L/R | upper_leg → lower_leg | 0.070 → 0.098 | ml |
| shin L/R | lower_leg → foot | 0.048 → 0.066 | ml (calf bulge: radius peaks at 25 % from the knee, ×1.25) |
| foot L/R | foot → (±0.10, 0.02, 0.24) | 0.040 fixed | — |

Smooth union with polynomial smin, `k = 0.035`. **Definition** (lean): subtract
from the field, inside the support of `ir_lean`, a term
`0.006 · le · s(P)` where `s` is a zero-mean ripple along each limb/torso
(`sin(2π·t·n)` with `n` = 3 along the upper arm, 4 along the thigh, 5 along the
torso height), so that lean adds grooves without changing width or volume beyond
tolerance. Verify T-KEY-03 holds; tune amplitude down if not.

Build steps:

1. Sample the level set at channel zero on a grid covering the render volume's
   body extent with cell `resolution`; `skimage.measure.marching_cubes(level=0)`;
   translate vertices back to metres. Orient faces outward (check signed volume >
   0, flip if not). Keep the largest connected component. Quantise.
2. Skin weights: for every vertex, distance to every deforming bone segment
   (joint → child joint; for leaf joints use the primitive's end point); weight
   `exp(−d² / (2·0.03²))`, keep top 4, normalise. Never `root`, `cape_*`.
   `shoulder_L/R` weights limited to vertices within 0.06 m of the clavicle
   segment.
3. Regions: `_IR_REGION` from dominant joint via `contract.region_of_joint`, with
   the torso split at y = 1.12 (vertices dominated by spine_02 with y < 1.12 go
   to torso_lower; by spine_01 with y ≥ 1.12 go to torso_upper).
4. Shape keys by projection: for each required key, and for the two corner
   shapes, evaluate the level set along `v + t·n` for `t ∈ [−0.12, 0.12]` in 48
   steps, find the first sign change nearest t = 0, bisect 24 times, `Δ = t·n`.
   Keys: `ir_mass_upper` at (1,0,0); `ir_mass_lower` at (0,1,0); `ir_lean` at
   (0,0,1); corner shapes at (1,0,1) and (0,1,1); correctives per §3.4.6. Zero
   every delta outside its support (§3.4.4) and smooth the support boundary over
   the band with the vertex's distance to the boundary (linear over 0.03 m) so
   support is exact and the surface is continuous.
5. Materials: `skin` with `extras.ironroad = {"weathering": 0.0, "definition": 0.0}`.
6. Skeleton from `contract.JOINTS`; sockets from `contract.SOCKETS`; extras.
7. Return the Document; the CLI writes it, then previews, then validates.

The dominant-joint/region derivation must produce a non-empty region for all 17.

## Task 6 — `animation.py`

```python
def build_clips(spec) -> Document            # all §2.10 clips, procedural
def bearing_layer(b: float) -> dict[str, q]
def clearance_layer(mu, ml) -> dict[str, q]
def gait_deltas(base: AnimationClip, variant: AnimationClip) -> dict[str, (F,4)]
def compose_pose(clip: AnimationClip, frame: int, mu, ml, le, b, variants: dict | None) -> (J,4) local rotations, (3,) root translation
def import_clip(dcc_doc: Document, name: str) -> AnimationClip   # §8.1 rest-relative retarget
```

Procedural clip design (keep it simple, make the tests pass, and make it read as
a walk when rendered):

- `walk`: 32 frames. Hips: 0.020 m vertical bob at 2× cycle frequency (in root
  translation y? No — root carries only z; put the bob on `hips` local
  translation? Not permitted: only rotations. Use a small pelvis pitch instead.)
  Thighs: ±28° about +X, sinusoidal, left leads (contact_L at frame 0 means the
  left thigh is at its most forward at frame 0: rotation −28° about +X swings
  the leg forward since +X rotation tilts −Y toward −Z... derive the sign from
  §1.1 and verify with `forward_kinematics` that foot_L z is maximal at frame 0).
  Knees: flex during swing (0 → 45° → 0 about +X, positive bends the shin back),
  straight at contact. Arms: ±20° about +X counter-phase to the same-side leg.
  Spine: ±3° yaw about +Y. Root: z = 1.280 × frame/32.
- `walk_heavy`: thighs ±22°, arms ±12° with 8° extra abduction (about +Z, sign
  per side), spine sway ±5° about +Z, root z = 1.180 × f/32.
- `walk_light`: thighs ±32°, knees to 55°, arms ±26°, root 1.360 × f/32.
- `idle_stand`: 120 frames; breathing: spine_03 ±1.5° about +X at period 120,
  weight shift: hips ±2° about +Z at period 60.
- `idle_restless`: 240; as stand plus a head turn (head ±25° about +Y) for
  frames 60–150, and a weight shift to one leg.
- `sit_down`/`idle_seated`: cross-legged: thighs 90° flexion about +X and 45°
  abduction, knees 120°, hips lowered — hips cannot translate (rotation only) so
  the seated pose must be reachable by rotation alone: rotate `root`? Root has
  translation: allow `root` translation y to −0.55 in camp clips (contract §2.10
  says root motion is z; **amend**: the plan permits root translation in y for
  camp clips and the contract must say so — flag this in the plan's open items).
- The other camp clips: plausible poses; continuity per §8.2 is what matters.
  Once-clips interpolate with an ease curve between the two idle frame-0 poses,
  with a mid-pose keyframe where the design needs a gesture (rise_*: lean
  forward then up).

Verify with `skinning.forward_kinematics` inside the module (assertions) that
contact-marker semantics (T-ANM-04) hold before returning.

`import_clip`: for each frame and joint, `W_dcc(j,f)` the DCC world rotation,
`R_dcc(j)` its rest world rotation; delta `D = W_dcc · R_dcc⁻¹`; canonical world
`W = D` (canonical rest is identity); canonical local `L(j) = W(parent)⁻¹ · W(j)`.

## Task 7 — `wrap.py` and `garment.py`

**wrap.py**

```python
@dataclass class Binding: tri: (K,) int; bary: (K,3); offset: (K,)
def bind(P: (K,3), V0, F, N0) -> Binding                     # §4.4.1 using geometry.closest_points; offset = signed distance
def evaluate(b: Binding, V, F, N) -> (K,3)                   # q(c) + d·n(c)
def transfer_weights(b, joints, weights) -> (K,4) joints, (K,4) weights   # top 4 of barycentric mix
def rigid_fit(rest: (K,3), target: (K,3), anchor: (3,), policy: str) -> tuple[scale (3,), translation (3,)]
    # least squares per axis: for axis a in policy, s_a = Σ (r_a−a_a)(t_a−a_a) / Σ (r_a−a_a)²  ... derive properly:
    # minimise Σ|s⊙(r−a) + a + t − target|². Solve per axis: with centred variables it is a 2-parameter linear LS per axis.
    # clamp scale to RIGID_SCALE_CLAMP; axes not in policy → 1. 'scale_uniform' → one s for all three; 'translate' → s=1.
def apply_fit(P, anchor, scale, translation) -> (K,3)
```

**garment.py**

```python
def load_spec(path) -> dict                                      # validates schema (Appendix C), raises ValueError with the field
def build_garment(spec: dict) -> Document                        # §4.4; per piece by prefix; targets per body key; corner residual rule
def build_prop(spec: dict) -> Document
def measure_coverage(body_doc, garment_V, garment_F) -> dict[str, float]     # §4.5 fraction per region
def coverage_grade(fraction) -> str
def clearance(body_doc, garment_doc, mu, ml, le) -> dict[str, float]        # min hit distance per covered region at that sample
def transmission(body_doc, garment_doc, slot) -> float                       # §4.7
```

Garment targets: for body key `k`, morph the body by `k` alone (weight 1),
recompute normals, `evaluate` → `Δ_k = v_k − v_0`. For correctives: morph the
body at the corner (`mu=1, le=1` → keys upper, lean, upper_x_lean all at 1),
evaluate → `v_corner`; `Δ_corr = v_corner − v_0 − Δ_upper − Δ_lean`. Rigid
pieces: compute the wrapped contact positions per key/corner, fit, apply to all
vertices, then deltas as above. Hang: contact set soft; rest via the collar fit
with policy `scale_x`; weights per §4.4.3.

The build writes `extras.ironroad` with `pieces`, `coverage_measured`,
`transmission`, `contract`.

## Task 8 — `render.py`

```python
def render(meshes: list[tuple[V, F, rgb]], yaw_deg, elev_deg, ppm=64, canvas=None) -> (H,W,4) uint8
    # orthographic; camera per §1.6; z-buffer rasteriser in numpy (bounding-box scanline per triangle,
    # vectorised by chunk); flat shading from a fixed light; background transparent.
def write_png(path, rgba)                                        # zlib + struct, no PIL
def contact_sheet(path, doc_body, garments: list[Document], samples: list[(mu,ml,le)], yaws=(180, 135, 90, 0))
```

Contact sheets are the artist-facing preview and my own sanity check; they are
committed under `assets/character/previews/`.

## Task 9 — `validate.py`, `manifest.py`, `cli.py`, `demo_garments.py`

**validate.py**

```python
@dataclass class Finding: id: str; ok: bool; measured: str; threshold: str; message: str
def validate_body(doc) -> list[Finding]            # T-SKL, T-BDY, T-SKN, T-KEY, T-REG-02/03
def validate_clips(doc, body) -> list[Finding]     # T-ANM-01..06, 08, 09; T-ANM-07 and T-ENV-02 optional flag full=True
def validate_garment(doc, spec, body, source) -> list[Finding]   # T-GAR-*, T-ENV-01, T-SKN, T-GAR-13
def validate_prop(doc, spec) -> list[Finding]
def format_report(findings) -> str
```

Each finding prints `T-XXX-nn  ok|FAIL  measured=…  threshold=…  message`.

**manifest.py**: exactly §11.5; inputs = spec + sources + built body (for
garments/clips) + every `ironroad_character/*.py` + `requirements.txt`;
`verify(path) -> list[str]` of mismatches; toolchain from `importlib.metadata`.

**cli.py**: `build`, `validate`, `verify`, `preview`; `build` ends with validate
and exits non-zero on any failed MUST.

**demo_garments.py**: three procedural sources written to
`assets/character/garments/<id>/<id>.source.glb` from the built body:

- `tunic_linen` (body slot): the body's torso_upper + torso_lower + upper_arm
  surface offset outward by 0.012 m, cut at y = 1.00 (hem) and at 60 % down the
  upper arm (sleeve), as one `soft_tunic` piece; coverage torso_upper full,
  torso_lower full, upper_arm partial; hides_body torso_upper, torso_lower.
- `cuirass_iron` (body slot): torso_upper surface offset 0.025 m, split at
  x·z sign into `rigid_breastplate` (z ≥ 0) and `rigid_backplate` (z < 0),
  smoothed (Laplacian, 5 iterations) so it reads as plate, plus `soft_strap_L/R`
  bands over the shoulders; coverage torso_upper full; hides_body torso_upper.
- `brigandine_leather` (body slot): `soft_body` = torso surface offset 0.015 m
  cut at y = 0.98, plus a grid of `rigid_plate_<n>` rectangles (0.06 × 0.05 m,
  0.008 m thick) placed on the front and back at 0.020 m offset; coverage
  torso_upper full, torso_lower full; hides_body both.

Each demo has its spec under `assets/character/specs/garments/`.

## Task 10 — tests and `conftest.py`

Session-scoped fixtures build the body, clips and garments into a temporary
directory once (or read the committed assets when `IRONROAD_ASSETS=committed`).
Each test id becomes one test function named `test_T_XXX_nn`. T-ANM-07 and
T-KEY-06 run on the sampled matrix by default; `IRONROAD_FULL_GATE=1` runs every
frame.

## Open items this plan raises for the contract

1. Camp clips need `root` translation in y (sitting lowers the pelvis). The
   contract §2.10/§8.1 currently permits only z. Amend: root translation may
   carry y and z; y returns to 0 by the end of every `rise_*`.
2. §3.2 T-SKN-03 as worded is not implementable without defining "nearest joint's
   rigid frame"; define as: for each vertex, the joint with the highest weight;
   the bound compares LBS output with rigid transform by that joint alone.
