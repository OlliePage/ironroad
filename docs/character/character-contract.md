# Ironroad Character Contract

**Version:** 1.0.0 · **Date:** 2026-09-03 · **Status:** Proposed, decide-once.

This document is the technical contract for Ironroad's character: the body, the
skeleton, the growth axes, every equipment slot, the aura and halo, the camp
states, and the pipeline that builds and verifies all of it. Every garment,
animation and prop made for the game is authored against this document, and the
conformance tests in `tools/character/` are its executable form. If the prose and
the tests disagree, that is a defect in one of them and is fixed before any asset
is accepted; neither is quietly relaxed.

It serves the product design in
`docs/product/2026-09-03-journey-view-and-living-world.md` and takes its mechanics
from `ironroad-app-spec.md`. It changes neither. Where it makes a decision the
design left open, the decision is marked **Decided** and the reasoning is in §13.

The words MUST, MUST NOT, SHOULD and MAY are used in the RFC 2119 sense. Anything
marked MUST has a conformance test named in §12; anything that cannot be tested
is marked SHOULD.

---

## 0. How to use this document

| You are | Read |
|---|---|
| Making a garment or prop | §1, §2.8, §4, §5, §11, Appendix C, and `docs/character/garment-authoring-guide.md` |
| Making an animation | §1, §2.5, §2.10, §8 |
| Sculpting a production body | §1, §2, §3, §12 |
| Implementing the appearance function in the app | §2.2–§2.3, §9, §10 |
| Building the sprite bake | §1.6, §9.5, §11 |
| Changing this contract | §10 first, then everything |

The registries in §2 are the contract's data. They are mirrored, verbatim, in
`tools/character/ironroad_character/contract.py`, and a test fails if the two
drift (T-REG-01). The Python file is the machine-readable copy; this document is
the human-readable one; the tables here are normative and the code is required to
match them, not the other way round.

---

## 1. Canonical space and the irreversible conventions

These are the decisions that cannot be changed without invalidating every asset.

### 1.1 Units, axes, handedness

| Property | Value |
|---|---|
| Length unit | **metre**. One unit is one metre in every file. |
| Handedness | **Right-handed** |
| Up | **+Y** |
| Forward | **+Z**. The character's face, chest and toes point toward +Z. |
| Character's left | **+X**. The left hand is at positive X. |
| Ground | The plane **y = 0**. The soles of the feet touch it at rest. |
| Origin | On the ground, directly beneath the `hips` joint at rest. |
| Rotation | Right-hand rule. A positive rotation about +X tilts +Y toward +Z (a forward nod). |
| Angle unit | Degrees in this document and in spec files; radians inside code. |
| Time | Seconds. Animation is authored at **30 frames per second**. |

This is the glTF 2.0 coordinate convention and USD's Y-up convention. Blender's
glTF exporter produces it from a Blender scene by default (Blender Z-up, character
facing −Y), so a Blender artist changes nothing. Maya and Houdini are Y-up already;
in those tools the character faces +Z directly. Section 1.5 gives the conversions.

### 1.2 Base figure

The base figure is the body at **channel vector zero** (§2.3): the scrawny,
untrained starting character. Garments are fitted to it and nothing else.

| Measurement | Value |
|---|---|
| Standing height (crown of head) | **1.800 m** |
| Eye line | 1.690 m |
| Shoulder joint height | 1.460 m |
| Hip joint height | 0.940 m |
| Knee joint height | 0.500 m |
| Stance (ankle to ankle, X) | 0.200 m |
| Bideltoid width at channel zero | 0.400 m ± 0.02 |

Height is invariant across every growth channel. Growth is width, depth and
definition, never stature (§3.4).

### 1.3 Rest pose

The rest pose (bind pose) is an **A-pose**:

- Spine vertical, head level, eyes toward +Z.
- Arms straight, abducted **45°** from the vertical in the XY plane: the arm
  direction from shoulder to wrist is `(±0.7071, −0.7071, 0)`.
- Palms face the body; thumbs point toward +Z.
- Legs straight and parallel, feet flat, toes toward +Z, ankles 0.200 m apart.

Every joint's world-space orientation at rest is the **identity** (§2.5). A
joint's local axes at rest coincide with the canonical axes. Animations are
stored as rotations relative to that (§8.1), which is what makes clips
transferable between tools without a bone-roll convention.

### 1.4 Identifiers

All names in this contract, and all names in conforming assets, match:

```
identifier := [a-z][a-z0-9_]*        optionally followed by  _L | _R
```

Lower-case ASCII, digits and underscores, with a capital `_L` / `_R` suffix for
sided elements. No dots, hyphens, spaces or unicode. This grammar is valid as a
USD prim name, a glTF node name, a Swift identifier and a Blender name, and
Blender's symmetry tools recognise the `_L`/`_R` pair. Contract-owned shape keys
carry the prefix `ir_` (§2.4); sockets carry `socket_` (§2.6); garment pieces
carry a mode prefix (§4.3). Nothing else may use those prefixes.

Names are permanent. A name is never renamed or reused with a different meaning
(§10).

### 1.5 Interchange format and tool conventions

**Decided: the interchange and committed format is glTF 2.0 binary (`.glb`).**
Every committed body, garment, prop and clip is a `.glb`. USD is a derived output
for a RealityKit runtime, produced by conversion from the committed glTF, never
authored directly. Reasons are in §13.2.

Encoding rules for committed files:

- Positions, normals and morph-target deltas are `float32`, quantised to
  **0.1 mm** (`round(x × 10000) / 10000`) before writing (§9.4).
- Joints are glTF nodes named per §2.5; sockets are glTF nodes named per §2.6.
  Node *indices* carry no meaning; only names do.
- Skin weights: at most 4 influences per vertex, `float32`, summing to 1 within
  1e-5.
- Morph targets carry their contract name in the mesh `extras.targetNames` array
  (the convention Blender and three.js both read).
- Custom vertex attributes use glTF's `_` prefix and are upper-case:
  `_IR_REGION` (unsigned byte, region index per §2.7) on bodies.
- Every file carries `asset.extras.ironroad = { "contract": "1.0.0", "kind": ... }`.

Conversions into the canonical space:

| Tool | Author with | Export |
|---|---|---|
| Blender | Z-up, character faces **−Y**, 1 BU = 1 m | glTF, "+Y Up" ticked (default) |
| Maya, Houdini, Unity | Y-up, character faces +Z | glTF, default settings |
| USD tools | `upAxis = "Y"`, `metersPerUnit = 1` | convert to glTF for validation |

Canonical `(x, y, z)` corresponds to Blender `(x, −z, y)`; a Blender point
`(bx, by, bz)` is canonical `(bx, bz, −by)`.

### 1.6 The bake frame

Sprites are rendered orthographically. The **render volume** that every
conforming asset, in every pose and at every channel vector, MUST stay inside is:

```
x ∈ [−1.00, 1.00]    y ∈ [−0.05, 2.20]    z ∈ [−1.00, 1.00]
```

(T-ENV-02). The bake camera is defined by a **bake profile** (§11.4), not by
this contract, but every profile's canvas is derived from this volume, so an
asset that stays inside it can never be cropped by any camera.

Camera yaw `φ` is measured about +Y, with `φ = 0` meaning the camera looks along
−Z at the character's face, and `φ = 180` the camera behind the character looking
along +Z. Elevation `ε` is the camera's angle above the ground plane. The journey
view is `φ = 180`, `ε ≈ 20`, the "low three-quarter behind" of the product design.

---

## 2. Registries

Each registry is an ordered list. **Order is stable and append-only** (§10): new
entries go at the end, entries are never removed, and the ordinal position of an
entry is what the appearance key (§9.3) and the `_IR_REGION` attribute serialise.

### 2.1 Skills

The fifteen skills, in the app's fixed grid order (`IronroadCore.Skill`).

| # | id | group |
|---|---|---|
| 0 | chest | lifting, upper |
| 1 | back | lifting, upper |
| 2 | shoulders | lifting, upper |
| 3 | biceps | lifting, upper |
| 4 | triceps | lifting, upper |
| 5 | forearms | lifting, upper |
| 6 | quads | lifting, lower |
| 7 | hamstrings | lifting, lower |
| 8 | glutes | lifting, lower |
| 9 | calves | lifting, lower |
| 10 | core | lifting, trunk |
| 11 | endurance | cardio |
| 12 | conditioning | cardio |
| 13 | flexibility | passive |
| 14 | prayer | passive |

"The ten lifting skills" in the product design are #0–#9; core (#10) feeds
bearing, not mass. "Upper six" is #0–#5; "lower four" is #6–#9.

### 2.2 Axes (the product vocabulary)

The five axes are what the product design names and what the app reports. Each
is an integer in **[0, 1000]** (per mille), derived from levels by §9.1.

| id | driven by | reads as |
|---|---|---|
| mass | mean of lifting #0–#9 | broader, thicker silhouette |
| leanness | endurance, conditioning | definition |
| proportion | upper six against lower four; 500 is balanced | leg day, or its absence |
| bearing | core, flexibility | how upright the character stands |
| weathering | endurance | pallor giving way to sun and wind |

Axes are **reported**, not consumed. Assets consume channels.

### 2.3 Channels (what assets consume)

A channel is one thing an asset can respond to. Each is an integer in
**[0, 1000]**; its continuous weight is `channel / 1000`.

| # | id | type | derived from | axes it realises |
|---|---|---|---|---|
| 0 | mass_upper | geometry | mean of skills #0–#5 | mass, proportion |
| 1 | mass_lower | geometry | mean of skills #6–#9 | mass, proportion |
| 2 | lean | geometry | mean of #11, #12 | leanness |
| 3 | bearing | pose | mean of #10, #13 | bearing |
| 4 | weathering | material | #11 | weathering |

The two mass channels carry both mass and proportion without loss:
`mass = (6·mass_upper + 4·mass_lower) / 10` and
`proportion = 500 + (mass_upper − mass_lower) / 2`, in integer arithmetic per
§9.1. **Decided:** the geometry is driven by regional mass rather than by a global
mass shape plus a proportion shape, because two regional shapes cannot double-count
each other's volume and a proportion shape would have to subtract what a mass shape
added (§13.3).

Channel *types* say how an asset responds:

- **geometry** — through shape keys (§2.4, §3.4).
- **pose** — through an additive pose layer on the skeleton (§8.5). No shape key
  may exist for a pose channel.
- **material** — through a material parameter (§3.7). No shape key may exist for
  a material channel.

### 2.4 Shape keys

The complete set of contract shape keys on the body. A garment carries the same
names, derived by the build (§4.4); it never authors them.

| # | name | weight function | support regions (§2.7) | required |
|---|---|---|---|---|
| 0 | ir_mass_upper | `mu` | neck, torso_upper, torso_lower, upper_arm_L/R, forearm_L/R | yes |
| 1 | ir_mass_lower | `ml` | torso_lower, pelvis, thigh_L/R, shin_L/R | yes |
| 2 | ir_lean | `le` | all except head, hand_L/R, foot_L/R | yes |
| 3 | ir_mass_upper_x_lean | `mu · le` | as ir_mass_upper | yes |
| 4 | ir_mass_lower_x_lean | `ml · le` | as ir_mass_lower | yes |
| 5 | ir_mass_upper_h | in-between at 0.5, see §3.4.3 | as ir_mass_upper | no |
| 6 | ir_mass_lower_h | in-between at 0.5, see §3.4.3 | as ir_mass_lower | no |

`mu`, `ml`, `le` are the continuous weights of channels 0, 1, 2. A body MUST carry
every required key and MUST NOT carry any `ir_`-prefixed key not in this table
(T-KEY-01). Non-`ir_` keys are permitted and ignored by the contract.

### 2.5 Joints

Twenty-six deforming joints. Positions are the world-space rest positions in
metres; every rest orientation is the identity (§1.3). Tolerance for a conforming
skeleton is **±2 mm** per coordinate (T-SKL-02).

| # | name | parent | x | y | z |
|---|---|---|---|---|---|
| 0 | root | — | 0.000 | 0.000 | 0.000 |
| 1 | hips | root | 0.000 | 0.960 | 0.000 |
| 2 | spine_01 | hips | 0.000 | 1.060 | 0.000 |
| 3 | spine_02 | spine_01 | 0.000 | 1.180 | 0.000 |
| 4 | spine_03 | spine_02 | 0.000 | 1.320 | 0.000 |
| 5 | neck | spine_03 | 0.000 | 1.500 | 0.000 |
| 6 | head | neck | 0.000 | 1.580 | 0.000 |
| 7 | shoulder_L | spine_03 | 0.030 | 1.470 | 0.020 |
| 8 | upper_arm_L | shoulder_L | 0.200 | 1.460 | 0.000 |
| 9 | lower_arm_L | upper_arm_L | 0.405 | 1.255 | 0.000 |
| 10 | hand_L | lower_arm_L | 0.589 | 1.071 | 0.000 |
| 11 | shoulder_R | spine_03 | −0.030 | 1.470 | 0.020 |
| 12 | upper_arm_R | shoulder_R | −0.200 | 1.460 | 0.000 |
| 13 | lower_arm_R | upper_arm_R | −0.405 | 1.255 | 0.000 |
| 14 | hand_R | lower_arm_R | −0.589 | 1.071 | 0.000 |
| 15 | upper_leg_L | hips | 0.100 | 0.940 | 0.000 |
| 16 | lower_leg_L | upper_leg_L | 0.100 | 0.500 | 0.000 |
| 17 | foot_L | lower_leg_L | 0.100 | 0.080 | 0.000 |
| 18 | toes_L | foot_L | 0.100 | 0.020 | 0.140 |
| 19 | upper_leg_R | hips | −0.100 | 0.940 | 0.000 |
| 20 | lower_leg_R | upper_leg_R | −0.100 | 0.500 | 0.000 |
| 21 | foot_R | lower_leg_R | −0.100 | 0.080 | 0.000 |
| 22 | toes_R | foot_R | −0.100 | 0.020 | 0.140 |
| 23 | cape_01 | spine_03 | 0.000 | 1.440 | −0.100 |
| 24 | cape_02 | cape_01 | 0.000 | 1.120 | −0.150 |
| 25 | cape_03 | cape_02 | 0.000 | 0.800 | −0.170 |

Segment lengths that follow: upper arm 0.290, forearm 0.260, hand 0.180 (to the
fingertips, no joint), thigh 0.440, shin 0.420. The hand direction continues the
forearm; fingertips are at `(±0.716, 0.944, 0)`.

Joint positions are **invariant across all channels** in this version. A future
channel that must move joints (stature, for instance) uses the reserved
`joint_offsets` block (§10.3); nothing in 1.x moves a joint.

`cape_01..03` are the drape chain: they deform `hang` pieces (§4.3) and are driven
procedurally (§8.7). Bodies do not weight to them.

### 2.6 Sockets

A socket is a non-deforming node, child of a joint, with a rest position and a
rest orientation given as its three local axes in world space. Props (§4.8) are
authored in the socket's local frame with the socket at their origin.
Tolerances: **±2 mm**, **±0.5°** (T-SKL-03).

| # | name | parent | position (x, y, z) | local +Y | local +Z | purpose |
|---|---|---|---|---|---|---|
| 0 | socket_ground | root | (0, 0, 0) | +Y | +Z | aura pool, shadow, camp origin |
| 1 | socket_head | head | (0, 1.690, 0) | +Y | +Z | head-slot reference origin |
| 2 | socket_halo | head | (0, 1.700, −0.020) | +Y | +Z | halo billboard centre (§6) |
| 3 | socket_cape | spine_03 | (0, 1.440, −0.080) | +Y | +Z | cape-slot reference origin |
| 4 | socket_neck | spine_03 | (0, 1.420, 0.070) | +Y | +Z | neck-slot prop origin |
| 5 | socket_ammunition | spine_03 | (−0.100, 1.400, −0.140) | +Y | +Z | ammunition-slot prop origin (quiver) |
| 6 | socket_weapon | hand_R | (−0.639, 1.021, 0.000) | (−0.7071, −0.7071, 0) | +Z | grip centre; +Y runs grip → tip |
| 7 | socket_body | spine_02 | (0, 1.250, 0) | +Y | +Z | body-slot reference origin |
| 8 | socket_shield | lower_arm_L | (0.532, 1.198, 0.000) | (−0.7071, 0.7071, 0) | (0.7071, 0.7071, 0) | strap centre; +Z is the face normal, +Y runs toward the elbow |
| 9 | socket_legs | hips | (0, 0.960, 0) | +Y | +Z | legs-slot reference origin |
| 10 | socket_hands_L | hand_L | (0.589, 1.071, 0) | +Y | +Z | hands-slot reference, left |
| 11 | socket_hands_R | hand_R | (−0.589, 1.071, 0) | +Y | +Z | hands-slot reference, right |
| 12 | socket_feet_L | foot_L | (0.100, 0.080, 0) | +Y | +Z | feet-slot reference, left |
| 13 | socket_feet_R | foot_R | (−0.100, 0.080, 0) | +Y | +Z | feet-slot reference, right |
| 14 | socket_ring | hand_L | (0.660, 1.000, 0.010) | +Y | +Z | ring-slot prop origin |
| 15 | socket_pack | spine_03 | (0, 1.240, −0.160) | +Y | +Z | worn pack (camp prop) |
| 16 | socket_pet | root | (0.350, 0, −0.900) | +Y | +Z | pet rest anchor (§8.8) |
| 17 | socket_fire | root | (0.550, 0, 0.300) | +Y | +Z | camp fire (§8.6) |
| 18 | socket_bedroll | root | (−0.600, 0, −0.100) | +Y | +Z | camp bedroll |
| 19 | socket_pack_ground | root | (0.450, 0, −0.350) | +Y | +Z | pack set down |

Local +X is `+Y × +Z` in every case. `socket_weapon` is the hand joint moved 0.07 m
along the hand toward the fingertips, rotated so that a blade authored along +Y
continues the line of the arm. `socket_shield` is the forearm midpoint moved
0.05 m outward, oriented so the shield's face points away from the body.

Every slot in §2.8 names the sockets it uses. Sockets follow their parent joint
through animation and do not move with channels.

### 2.7 Body regions

Seventeen regions partition the body surface. A body vertex belongs to exactly
one.

| # | id | derived from dominant joint | adjacent to |
|---|---|---|---|
| 0 | head | head | neck |
| 1 | neck | neck | head, torso_upper |
| 2 | torso_upper | spine_02, spine_03, shoulder_L, shoulder_R | neck, torso_lower, upper_arm_L, upper_arm_R |
| 3 | torso_lower | spine_01 | torso_upper, pelvis |
| 4 | pelvis | hips | torso_lower, thigh_L, thigh_R |
| 5 | upper_arm_L | upper_arm_L | torso_upper, forearm_L |
| 6 | forearm_L | lower_arm_L | upper_arm_L, hand_L |
| 7 | hand_L | hand_L | forearm_L |
| 8 | upper_arm_R | upper_arm_R | torso_upper, forearm_R |
| 9 | forearm_R | lower_arm_R | upper_arm_R, hand_R |
| 10 | hand_R | hand_R | forearm_R |
| 11 | thigh_L | upper_leg_L | pelvis, shin_L |
| 12 | shin_L | lower_leg_L | thigh_L, foot_L |
| 13 | foot_L | foot_L, toes_L | shin_L |
| 14 | thigh_R | upper_leg_R | pelvis, shin_R |
| 15 | shin_R | lower_leg_R | thigh_R, foot_R |
| 16 | foot_R | foot_R, toes_R | shin_R |

A body MAY carry an explicit `_IR_REGION` attribute; if it does not, regions are
derived from the vertex's highest-weighted joint by the third column (T-REG-02).
Regions are used for shape-key support (§2.4), coverage declarations (§4.5), body
hiding (§5), and the self-intersection rule (§8.9).

### 2.8 Equipment slots

The eleven slots of `PhoneWornSlot`, in its order. `kind` says whether the slot
holds a **garment** (a skinned mesh that deforms with the body, §4) or a **prop**
(a rigid mesh mounted on a socket, §4.8). `depth` is the render depth bias in
millimetres toward the camera, resolving coincident surfaces deterministically
(§5.4).

| # | id | kind | sockets | silhouette | depth | envelope (x, y, z ranges, m) |
|---|---|---|---|---|---|---|
| 0 | head | garment | socket_head | yes | 3 | [−0.30, 0.30] [1.40, 2.10] [−0.30, 0.30] |
| 1 | cape | garment | socket_cape | yes | 4 | [−0.60, 0.60] [0.05, 1.60] [−0.60, 0.08] |
| 2 | neck | prop | socket_neck | no | 2 | [−0.20, 0.20] [1.20, 1.55] [−0.15, 0.15] |
| 3 | ammunition | prop | socket_ammunition | no | 3 | [−0.40, 0.25] [0.90, 1.90] [−0.45, 0.05] |
| 4 | weapon | prop | socket_weapon | yes | 5 | socket space: x, z ∈ [−0.20, 0.20], y ∈ [−0.30, 1.10] |
| 5 | body | garment | socket_body | yes | 1 | [−0.75, 0.75] [0.70, 1.62] [−0.35, 0.35] |
| 6 | shield | prop | socket_shield | yes | 5 | socket space: x, y ∈ [−0.40, 0.40], z ∈ [−0.05, 0.25] |
| 7 | legs | garment | socket_legs | yes | 1 | [−0.45, 0.45] [0.00, 1.15] [−0.35, 0.35] |
| 8 | hands | garment | socket_hands_L, socket_hands_R | yes | 2 | [−0.90, 0.90] [0.80, 1.35] [−0.20, 0.20] |
| 9 | feet | garment | socket_feet_L, socket_feet_R | yes | 2 | [−0.35, 0.35] [0.00, 0.35] [−0.20, 0.35] |
| 10 | ring | prop | socket_ring | no | 2 | socket space: a cube of side 0.05 centred on the origin |

"Silhouette: yes" marks the eight slots the product design counts as changing the
silhouette. Envelopes are **reach limits**, not exclusive volumes: they overlap on
purpose (a tunic and trousers share the waist). A garment MUST stay inside its
envelope at every channel grid sample in the rest pose; a prop MUST stay inside
its socket-space envelope (T-ENV-01).

### 2.9 Occludable features

Things a worn item can hide. An item declares them in `occludes` (§4.6).

| # | id | anchor | may be declared by slots |
|---|---|---|---|
| 0 | halo | socket_halo | head, cape |
| 1 | hair | head | head, cape |

The aura pool (§6, tier 0) is never occludable: it is the readability floor.

### 2.10 Animation clips

All clips are authored at 30 fps on the §2.5 skeleton. `loop` clips return to
their first frame; `once` clips hold their last frame. Frame counts are exact
(T-ANM-01). Phase markers are frame indices; locomotion clips carry them so
variants blend (§8.3).

| # | name | kind | frames | markers | root motion (z per cycle) |
|---|---|---|---|---|---|
| 0 | idle_stand | loop | 120 | — | 0 |
| 1 | idle_restless | loop | 240 | — | 0 |
| 2 | walk | loop | 32 | contact_L 0, passing_L 8, contact_R 16, passing_R 24 | 1.280 |
| 3 | walk_heavy | loop | 32 | as walk | 1.180 |
| 4 | walk_light | loop | 32 | as walk | 1.360 |
| 5 | sit_down | once | 45 | — | 0 |
| 6 | idle_seated | loop | 120 | — | 0 |
| 7 | unpack | once | 60 | — | 0 |
| 8 | idle_unpacked | loop | 120 | — | 0 |
| 9 | light_fire | once | 75 | — | 0 |
| 10 | idle_fire | loop | 120 | — | 0 |
| 11 | make_camp | once | 90 | — | 0 |
| 12 | idle_camped | loop | 180 | — | 0 |
| 13 | rise_seated | once | 40 | — | 0 |
| 14 | rise_unpacked | once | 60 | — | 0 |
| 15 | rise_fire | once | 75 | — | 0 |
| 16 | rise_camped | once | 100 | — | 0 |

Root motion is carried on `root` as a translation along +Z that increases
monotonically through a locomotion cycle and is reset by the player; every other
joint is authored in place. Clips 5–16 are the camp set (§8.6). Every `once` clip
begins on frame 0 of the idle it leaves and ends on frame 0 of the idle it enters
(§8.2, T-ANM-03).

### 2.11 Camp states

| # | state | idle clip | entered by | left by |
|---|---|---|---|---|
| 0 | standing | idle_stand | rise_* | — |
| 1 | restless | idle_restless | crossfade from standing | crossfade to standing |
| 2 | seated | idle_seated | sit_down | rise_seated |
| 3 | unpacked | idle_unpacked | unpack | rise_unpacked |
| 4 | fire | idle_fire | light_fire | rise_fire |
| 5 | camped | idle_camped | make_camp | rise_camped |

The state is a pure function of days since the last session (§9.6); the
thresholds are parameters with defaults from the product design (0–1 standing,
2–3 restless, 4 seated, 7 unpacked, 14 fire, 21 camped).

### 2.12 Aura tiers

| # | tier | default prayer level | layers present | anchor |
|---|---|---|---|---|
| 0 | pool | 1–19 | pool | socket_ground |
| 1 | rim | 20–49 | pool, rim | socket_ground, body silhouette |
| 2 | motes | 50–79 | pool, rim, motes | body volume |
| 3 | cast | 80–98 | pool, rim, motes, ground light | socket_ground |
| 4 | halo | 99 | all, plus halo | socket_halo |

Level bands are parameters; tier ids and their layer sets are contract.

### 2.13 Measurement loops

Named cross-sections used by the growth and transmission tests. Each is a plane
through the rest-pose body, restricted to one region. "Width" is the extent of the
section along the stated axis; it is well-defined for any mesh, watertight or not.

| # | id | region | plane | width axis |
|---|---|---|---|---|
| 0 | neck | neck | y = 1.540 | x |
| 1 | shoulders | torso_upper | y = 1.440 | x |
| 2 | chest | torso_upper | y = 1.320 | x, z |
| 3 | waist | torso_lower | y = 1.060 | x, z |
| 4 | hips | pelvis | y = 0.960 | x, z |
| 5 | upper_arm_L | upper_arm_L | ⊥ to the upper arm at 45 % from the shoulder | both in-plane |
| 6 | forearm_L | forearm_L | ⊥ to the forearm at 50 % | both in-plane |
| 7 | thigh_L | thigh_L | y = 0.750 | x, z |
| 8 | calf_L | shin_L | y = 0.360 | x, z |

Right-side loops mirror the left and are measured too; the tests report both.

---

## 3. The body

The body is the decide-once asset. This section is written for whoever sculpts the
production body; the procedural reference body in `tools/character/` satisfies
every rule here and is the exemplar for each test.

### 3.1 Mesh

- One glTF mesh, one primitive, triangles. **≤ 30 000 triangles** (T-BDY-01).
- **Closed and manifold**: every edge shared by exactly two triangles, one
  connected component, consistent outward winding (T-BDY-02). Volumes (§3.4.5)
  are computed from this and are meaningless otherwise.
- Fits the base figure of §1.2: crown at 1.800 ± 0.010, soles at 0.000 ± 0.003,
  and the nose (the vertex of maximum z in region `head`) at z > 0.06 (T-BDY-03,
  the facing check).
- Bilaterally symmetric about x = 0 within 3 mm, measured as the distance from
  each vertex to the nearest vertex of the mirrored mesh (T-BDY-04).
- Positions quantised per §1.5. UVs, if present, in [0, 1] on a single tile.

### 3.2 Skinning

- Every vertex weighted to at most four of the joints in §2.5; never to
  `cape_01..03` or `root` (T-SKN-01).
- Weights are non-negative and sum to 1 (T-SKN-02).
- Under any registered clip at channel zero, no vertex moves more than 0.02 m
  from where the same pose would carry its nearest joint's rigid frame plus the
  rest offset — the "candy-wrapper" bound, which catches weights painted to the
  wrong joint (T-SKN-03, SHOULD).

### 3.3 Regions

Regions come from §2.7, either explicitly through `_IR_REGION` or by derivation
from the dominant joint. Either way, the region partition MUST satisfy: each region
is non-empty; the `torso_upper` / `torso_lower` boundary lies between y = 1.10 and
y = 1.14 at x = 0 on the front (T-REG-03). The reference body sets the boundary
at the midpoint between `spine_01` and `spine_02`, y = 1.120.

### 3.4 Shape keys and how they compose

#### 3.4.1 Storage

A shape key is a per-vertex delta from the rest mesh, stored as a glTF morph
target named per §2.4. Deltas are position-only; normals are recomputed from the
deformed mesh (tangent space is not shipped).

#### 3.4.2 Composition

For a channel vector `c` with continuous weights `mu, ml, le`, the deformed rest
position of every vertex is

```
P(c) = P0 + Σ_k  w_k(c) · Δ_k
```

where `k` ranges over the keys present and `w_k` is the key's weight function from
§2.4. Skinning is applied *after* morphing, in the rest-pose joint frames, which is
the glTF evaluation order and the only one this contract admits.

There is no normalisation, no clamping and no ordering effect: the composition is
linear, so a runtime, a bake and a DCC preview all produce identical vertices from
the same weights (§9).

#### 3.4.3 In-between keys

If the optional `ir_mass_upper_h` key is present, the weights of the upper-mass
pair become

```
w_h    = 1 − |2·mu − 1|                 (peaks at mu = 0.5)
w_full = max(0, 2·mu − 1)               (0 until mu = 0.5, then ramps to 1)
```

and `Δ_h` is the *absolute* delta at `mu = 0.5`, not a delta from the full key.
With both present the path from 0 to 1 is piecewise linear through the authored
mid shape. The corrective `ir_mass_upper_x_lean` is unaffected. Same for the lower
pair with `ml`.

#### 3.4.4 Support

A key MUST be zero (|Δ| < 0.5 mm) on every vertex outside its support regions
(T-KEY-02). The band where `torso_lower` is in the support of both mass keys is
the only place the two may both act, and that is what lets the waist join an
upper body and a lower body that grew separately.

#### 3.4.5 Volume and definition

The mass keys carry volume; the lean key carries definition and MUST NOT carry
volume:

- `ir_lean` changes the enclosed volume of every region by **no more than ±4 %**
  and every §2.13 width by no more than ±5 % (T-KEY-03).
- `ir_mass_upper` at full weight increases the `chest` width by **20–45 %**, the
  `shoulders` width by 15–40 %, the `upper_arm` in-plane widths by 30–80 %, and
  the `forearm` widths by 20–60 % (T-KEY-04).
- `ir_mass_lower` at full weight increases the `thigh` widths by 20–60 % and the
  `calf` widths by 20–60 % (T-KEY-04).
- `hips` width changes by no more than 15 % under either mass key: hips are
  skeletal.
- Every §2.13 width is **monotone non-decreasing** in `mu` and in `ml` along the
  channel grid (T-KEY-05).

These bands are identity-critical: below them the growth arc does not read;
above them the character stops being the same person.

#### 3.4.6 The corrective keys

`ir_mass_upper_x_lean` is defined as the residual between the true shape at
`(mu, le) = (1, 1)` and the linear sum `P0 + Δ_upper + Δ_lean`. Its job is to move
definition to where the enlarged muscles actually are, and to undo any crease the
two linear deltas produce together. A body author sculpts the `(1, 1)` corner as a
whole shape and the build derives the corrective (§11.3); nobody sculpts a
corrective by hand.

#### 3.4.7 Well-formedness across the space

At every sample of the **channel grid** — `mu, ml, le ∈ {0, 0.5, 1}`, twenty-seven
samples — the morphed rest mesh MUST have (T-KEY-06):

- no self-intersecting triangle pairs, under the §8.9 rule;
- no inverted triangle: the angle between a triangle's morphed normal and its rest
  normal < 90°;
- every edge between 0.25× and 4× its rest length.

### 3.5 Height and joints do not change

Stature, limb lengths and joint positions are constant across channels (§2.5). The
mass keys grow the body outward from the bones. This is what lets one animation set
serve every body (§8.4) and one skeleton serve every garment.

### 3.6 Bearing

Bearing is a pose channel and has no shape key. Its pose layer is specified in
§8.5.

### 3.7 Weathering and definition in the material

Two material inputs are driven at render time and stored as `extras` on the body's
material: `ironroad.weathering ∈ [0,1]` (skin tone from pallor to weathered) and
`ironroad.definition ∈ [0,1]` (equal to `le`, for any surface-detail treatment
that a shading model wants to add on top of the lean geometry). A body MUST NOT
carry a shape key for either (T-KEY-01).

---

## 4. Garments and props

A **garment** is a mesh that binds to the body and deforms with it: head, cape,
body, legs, hands, feet. A **prop** is a rigid mesh mounted on a socket: neck,
ammunition, weapon, shield, ring. Both are packaged the same way.

### 4.1 Package

```
assets/character/garments/<id>/
    <id>.spec.json          what to build        (authored)
    <id>.source.glb         the artist's mesh    (authored)
    <id>.glb                the bound asset      (built, committed)
    <id>.manifest.json      hashes               (built, committed)
```

`<id>` is an identifier (§1.4) and is the item's stable id in the game. The spec
schema is Appendix C.

### 4.2 The source mesh

The source is what the artist makes. Rules (T-GAR-01..04):

- Canonical space (§1), fitted to the **base figure at channel zero** in its rest
  pose (§1.3). Nothing else: not a mid body, not a preferred physique.
- **Static.** No skin, no morph targets, no animation. Node transforms are
  permitted (the build applies them); the *result* must be the fitted garment.
- One or more mesh nodes, each named by §4.3. Any other named node is an error;
  unnamed helper nodes without meshes are ignored.
- Every piece lies **outside or on** the body: for every source vertex, the signed
  distance to the body surface (positive along the outward normal) is ≥ −1 mm.
- Triangle budgets, whole garment: head 2 500 · cape 3 000 · body 6 000 ·
  legs 4 000 · hands 1 500 · feet 1 500 · props 2 000.
- Stays inside its slot envelope (§2.8) at every grid sample after binding.

### 4.3 Pieces and deformation modes

A garment is made of **pieces**. A piece is one mesh node in the source, and its
name declares how it deforms:

| prefix | mode | what happens to it | typical use |
|---|---|---|---|
| `soft_` | **soft** | every vertex follows the body surface it was fitted to, keeping its offset | cloth, leather, padding, a hood |
| `rigid_` | **rigid** | the whole piece moves as one shell: a per-axis scale about its anchor, fitted to what the body under it did | a breastplate, a pauldron, a greave, a helmet bowl |
| `hang_` | **hang** | the part touching the body follows it like `soft`; the rest is carried by the drape chain and scaled with the collar | a cape, a skirt, a tabard |

Piece name grammar: `(soft|rigid|hang)_[a-z][a-z0-9_]*(_L|_R)?`. Examples:
`soft_tunic`, `rigid_breastplate`, `rigid_pauldron_L`, `hang_cape`.

**This is the answer to "per-region, not per-item".** A brigandine is one garment
with a `soft_body` piece and several `rigid_plate_*` pieces. The leather deforms;
each plate scales and repositions with the leather under it, so plates never
stretch and never detach.

Every piece MAY be overridden in the spec's `pieces` table (Appendix C) for its
anchor joint and fit policy; the defaults below are right for almost everything.

### 4.4 How the build binds a garment

The build derives everything a garment needs from the body. Artists author only
the source and the spec. This is what makes a garment bind first time: there is
nothing to get wrong except the mesh.

#### 4.4.1 Surface binding

For every vertex `v` of every piece, find the closest point `q` on the base body
at channel zero: triangle `t`, barycentric `(b0, b1, b2)`, and the offset
`d = (v − q) · n(q)` along the interpolated body normal. The tuple
`(t, b, d)` is the vertex's **binding** and is fixed for the life of the asset.

The bound position under any channel vector `c` is

```
v(c) = q(c) + d · n(c)
```

where `q(c)` and `n(c)` are the same barycentric point and normal on the body
morphed by §3.4.2. This is a wrap deformer; it is linear in the body's shape keys,
so the garment's shape keys are exactly

```
Δ_k(v) = q_k − q_0 + d · (n_k − n_0)
```

for each body key `k`, evaluated at the body morphed by that key alone — plus the
same residual rule for correctives as §3.4.6 so that the garment's `(1,1)` corner
matches the body's. The build writes one morph target per body key, with the body
key's name. A garment therefore **automatically gains a shape key for any channel
the body gains** (§10).

Soft-piece rule: `|d| ≤ 0.060 m` for every vertex (T-GAR-05). Cloth further from
the skin than 6 cm is not following the body and must be `hang` or `rigid`.

#### 4.4.2 Rigid fit

A rigid piece uses the same bindings to decide **what its shell would have done**,
then replaces that with a single affine transform.

1. The piece's **contact set** is its vertices with `|d| ≤ 0.060`; if fewer than
   8, the whole piece is the contact set (T-GAR-06 warns).
2. Its **anchor** is the joint with the greatest total transferred skin weight over
   the contact set (§4.4.4), unless the spec overrides it.
3. For a channel vector `c`, compute the wrapped positions `v(c)` of the contact
   set by §4.4.1, then solve for the per-axis scale `s = (sx, sy, sz)` and
   translation `t` that minimise `Σ |diag(s)·(v − a) + a + t − v(c)|²` over the
   contact set, where `a` is the anchor joint's rest position. Axes not in the fit
   policy are held at scale 1.
4. Apply that transform to **every** vertex of the piece.

Fit policies: `scale_xz` (default: width and depth grow, height does not — a
bigger chest makes a wider, deeper cuirass, not a taller one), `scale_xyz`,
`scale_uniform`, `translate`. The scale is clamped to `[0.8, 1.6]` per axis
(T-GAR-07) so a bad contact set cannot explode a piece.

Because the transform is linear in `v(c)` and `v(c)` is linear in the body keys,
the rigid piece's morph targets are computed the same way as soft ones, one per
body key, and the corner residual rule applies. The piece keeps its shape exactly:
every edge scales by at most `max(s)/min(s)` (T-GAR-08 asserts ≤ 1.35 at every
grid sample, which is what "not wobbly" means numerically).

#### 4.4.3 Hang

A hang piece's contact set is bound as soft. Its remaining vertices take the
collar's affine fit (computed as §4.4.2 over the contact set, policy `scale_x`),
so a cape grows wider with the shoulders but no longer. Skin weights for the
non-contact vertices go to `cape_01..03` by nearest chain segment, blended over
0.10 m at the boundary.

#### 4.4.4 Skin weights

- Soft vertices: the barycentric interpolation of the body's weights at `q`,
  renormalised, top four.
- Rigid vertices: weight 1.0 to the anchor joint.
- Hang vertices: as above by region.

An artist MAY ship a skin on the source. If present, it is used unchanged and MUST
reference only §2.5 joints (T-SKN-01).

#### 4.4.5 Build output

`<id>.glb` contains one mesh with one primitive per piece, the skin, one morph
target per body key (named), and `extras.ironroad` recording the contract version,
the piece table with resolved anchors and fits, the coverage measured (§4.5) and
the transmission measured (§4.7).

### 4.5 Coverage

The spec declares what body regions the garment covers, in three grades:

| grade | meaning | measured as (fraction of the region's body vertices whose outward normal ray hits the garment within 0.15 m) |
|---|---|---|
| `none` | region not covered | < 0.25 |
| `partial` | some of the region shows | 0.25 – 0.90 |
| `full` | region hidden | ≥ 0.90 |

Undeclared regions are `none`. The build measures coverage on the source at
channel zero and the declaration MUST agree with the measurement (T-GAR-09).
Declared coverage is what the occlusion resolver (§5) uses; it is declared rather
than only measured so that a garment cannot silently change what it hides.

### 4.6 What a garment hides

- `hides_body`: body regions removed from rendering while the item is worn. Every
  region declared `full` MUST be listed here, or pass the clearance test below at
  every grid sample; `partial` regions MUST pass the clearance test (T-GAR-10).
- **Clearance**: for every body vertex of a covered region whose normal ray hits
  the garment, the hit is at distance ≥ 2 mm, at all twenty-seven grid samples in
  the rest pose. A rigid piece that scales less than the body under it fails here,
  which is the intended signal: add the region to `hides_body` or fit the piece.
- `occludes`: features from §2.9 the item hides. Only slots listed there may
  declare a feature (T-GAR-11).

### 4.7 Transmission: armour must not hide the arc

For garments in the `body` and `legs` slots the build computes, at the `chest`
loop for body and the `thigh` loops for legs:

```
T = (W_worn(c_max) − W_worn(c_0)) / (W_body(c_max) − W_body(c_0))
```

where `W` is the silhouette width (x extent) of the body-plus-garment union at
the loop, `c_0` is channel zero and `c_max` is the relevant mass channel at 1000.
A conforming garment has **T ≥ 0.35** (T-GAR-12). Cloth on a `soft` piece
transmits close to 1.0 by construction; full plate under `scale_xz` lands around
0.6–0.8; a plate with `translate` only would score 0 and is rejected. The spec
MAY raise its own threshold; it MAY NOT lower it below 0.35.

This is the enforceable form of the design's "full plate must not conceal it
entirely". Plate conceals *detail* (definition never shows through steel) and
transmits *bulk*; that is the concealment the design wants to be a real choice.

### 4.8 Props

A prop is authored in its socket's local frame (§2.6): the socket is the origin,
+Y and +Z as the table gives. It carries no skin and no morph targets; the build
attaches it to the socket, checks the socket-space envelope (§2.8) and copies it
through with its metadata. A prop MAY declare `occludes` where §2.9 allows.

Props do not respond to channels. A weapon is the same size in every hand, which
is true of weapons.

### 4.9 Layering across slots

When two garments are worn together, each was fitted to the bare body, so they
can interpenetrate at shared regions (a tunic hem and a belt). Resolution is by
`hides_body` and the depth biases of §2.8; the contract does not fit garments to
garments. A garment SHOULD keep its hem and cuffs at least 5 mm above the skin so
the neighbouring slot's item reads through the bias (not tested; it is the one
place taste is required).

---

## 5. Occlusion resolution

Given a worn set `W` (at most one item per slot), the aura tier, and the body:

1. **Body hiding.** `H = ∪ hides_body(i) for i ∈ W`. Body triangles whose three
   vertices all lie in regions of `H` are not rendered.
2. **Feature occlusion.** A feature `f ∈ §2.9` is rendered unless some `i ∈ W`
   lists `f` in `occludes`. The halo is additionally rendered only at aura tier 4.
3. **Coverage report.** For the app and the compendium, the effective coverage of
   region `r` is the maximum grade declared by any worn item over `r`. This is
   informational; it drives no rendering.
4. **Depth.** Meshes are rendered with a z-buffer. Each item's surface is offset
   toward the camera by its slot's `depth` bias in millimetres (§2.8); the body is
   at 0. Two items with the same bias on the same surface are an authoring error
   the bias cannot resolve, and the envelope overlap tests exist so that it is
   rare.
5. **Order among slots is not needed.** Everything above is set-valued; no rule
   depends on which slot was equipped first.

The resolver is a pure function `(W, tier) → (hidden regions, hidden features)`
and is implemented once, in `ironroad_character.occlusion`, with test vectors
(T-OCC-01..03).

---

## 6. Prayer: aura and halo

Prayer has no body expression. It is light, in five tiers (§2.12).

- **Pool** (all tiers): an ellipse on the ground at `socket_ground`, minor radius
  0.30 m, major 0.42 m along x. It is never smaller, never hidden, and is the
  readability floor the product design requires.
- **Rim**: the body silhouette (post-occlusion) outlined.
- **Motes**: particles within the body's bounding volume.
- **Cast**: light on the ground within 1.2 m of `socket_ground`.
- **Halo**: a **flat disc billboard**, radius **0.26 m**, centred on
  `socket_halo`, always facing the camera, rendered **behind** the head's geometry
  (drawn first, depth test on, or as a separate sprite layer beneath the
  character). A three-dimensional torus is not permitted (§13.6).

The halo is occluded by any worn item declaring `halo` (§2.9) and by nothing
else. It follows *current* prayer level (it is a mirror), so it is derived from
the channel input of §9 and never stored.

---

## 7. Skillcapes

Fifteen garments in the `cape` slot, ids `cape_skill_<skill id>` for each skill of
§2.1. Each is an ordinary cape-slot garment under §4 (typically one `hang_cape`
piece plus a `soft_collar`) and is subject to the same tests. They are trophies:
the game equips them on peak level, not current, and that is the app's business,
not this contract's. Nothing about a skillcape is special to the rig.

---

## 8. Animation

### 8.1 Storage and the rest-relative rule

All registered clips live in one file, `assets/character/body/clips.glb`, as glTF
animations named per §2.10, targeting the §2.5 joints by name. Every joint that a
clip moves is keyed **on every frame** at `t = frame / 30`, rotation as a unit
quaternion, `LINEAR` interpolation. `root` may additionally carry a translation
channel for root motion; no other joint carries translation or scale (T-ANM-01).

A clip's rotation for joint `j` at frame `f` is the joint's rotation **relative to
its rest orientation, expressed in its parent's rest frame**. Because every rest
orientation is the identity (§1.3), that is simply a rotation in canonical axes:
a knee bend is a rotation about +X, an arm abduction about +Z. This is the glTF
local rotation and it needs no bone-roll convention.

**Importing from a DCC.** A tool that exports its own rest orientations (Blender
gives every bone a Y-along-bone frame) is imported by the build with the
rest-relative rule: for each joint and frame, take the exported joint's world
rotation, right-multiply by the inverse of that tool's exported rest world
rotation to get the world-space delta from rest, then re-express that delta in
the canonical parent frame. The committed clip never depends on the tool's
conventions. `ironroad_character.animation.import_clip` implements this.

### 8.2 Clip rules

- **Frame counts** are exactly those of §2.10 (T-ANM-01).
- **Loops** close: for every joint, the angular step from the last frame to frame
  0 is at most twice the clip's median per-frame step plus 2° (T-ANM-02).
- **Once clips** chain: `sit_down` starts within 2° per joint of `idle_stand`
  frame 0 and ends within 2° of `idle_seated` frame 0; `unpack` from
  `idle_seated` to `idle_unpacked`; `light_fire` from `idle_unpacked` to
  `idle_fire`; `make_camp` from `idle_fire` to `idle_camped`; each `rise_<state>`
  from `idle_<state>` frame 0 to `idle_stand` frame 0 (T-ANM-03). The player
  crossfades over 0.2 s from wherever a loop is into a once-clip's first frame.
- **Contact markers** mean something: at `contact_L` (frame 0) `foot_L` is at its
  lowest height in the cycle (within 5 mm) and at its greatest z relative to
  `root` (within 2 frames); likewise `foot_R` at `contact_R` (T-ANM-04).
- **Ground**: no joint goes below y = −0.01 in any frame of any clip (T-ANM-05).
- **Range**: no joint rotates more than 175° from rest (T-ANM-06).
- **Reserved joints**: clips MUST NOT key `cape_01..03` (T-ANM-09); they are
  driven procedurally (§8.7).

### 8.3 Gait: additive variants

`walk` is the base cycle. `walk_heavy` and `walk_light` are authored as complete
cycles on the same 32 frames with the same markers; the build stores them as
authored and also derives their **additive deltas** against `walk`:

```
δ_variant(j, f) = q_walk(j, f)⁻¹ · q_variant(j, f)
```

At runtime the locomotion pose is

```
q(j, f) = q_walk(j, f) · slerp(I, δ_heavy(j, f), w_heavy) · slerp(I, δ_light(j, f), w_light)
w_heavy = (6·mu + 4·ml) / 10
w_light = le · (1 − w_heavy)
```

Root motion per cycle interpolates the same way from the §2.10 values, so a heavy
character covers less ground per cycle at the same cadence. This is the design's
"gait varies with training": the heavy walk carries weight through the hips and
shortens the stride; the light walk is quick and high.

Additive layers are the mechanism because they need no corner clips and compose
with any base — an `idle_stand` variant can be added the same way later without a
registry change to the base.

### 8.4 One animation set, every body

Clips are authored once, at channel zero, and are valid for every channel vector
because joints never move (§3.5). What can go wrong at the extremes is
interpenetration: a heavy upper body swings its arms into its own lats; heavy
thighs meet at the knee. Two things keep the set valid:

- the **clearance layer** (§8.6), which opens the arms and legs by an amount
  that grows with mass; and
- the **validity test** (T-ANM-07): every clip, sampled on every fourth frame
  plus its markers, at the nine channel samples `mu, ml ∈ {0, 1}, le ∈ {0, 1}`
  and the centre, on the bare body and on the body with each committed garment,
  MUST satisfy the §8.9 self-intersection rule.

A clip that fails at a corner is fixed by editing the clip or the clearance
angles, never by constraining the body.

### 8.5 Bearing layer

Bearing is a pose channel. With `b` the continuous bearing weight, the additive
layer applies to each listed joint a rotation about the given axis of
`degrees × (1 − b)`:

| joint | axis | degrees at b = 0 |
|---|---|---|
| spine_01 | +X | 5 |
| spine_02 | +X | 4 |
| spine_03 | +X | 3 |
| neck | +X | −4 |
| head | +X | −6 |
| shoulder_L | +Y | −8 |
| shoulder_R | +Y | 8 |

At `b = 1` the layer is the identity and the character stands as authored. At
`b = 0` the spine rounds forward, the head comes up to keep looking down the road,
and the shoulders roll in. The head joint moves 0.04–0.12 m further along +Z at
`b = 0` than at `b = 1` in `idle_stand` frame 0 (T-ANM-08).

### 8.6 Clearance layer and the camp set

The clearance layer is additive, scaled by the mass channels:

| joint | axis | degrees at channel 1000 | scaled by |
|---|---|---|---|
| upper_arm_L | +Z | 10 | mu |
| upper_arm_R | +Z | −10 | mu |
| upper_leg_L | +Z | 4 | ml |
| upper_leg_R | +Z | −4 | ml |

Layers compose in this order, all in joint-local space:
`q = q_clip · q_gait · q_bearing · q_clearance`.

The **camp set** (clips 5–16, states §2.11) is authored around the camp sockets:
the pack goes to `socket_pack_ground` during `unpack`, the fire is lit at
`socket_fire`, the bedroll unrolls at `socket_bedroll`, and the seated idles face
+Z. Camp props are ordinary props (§4.8) on those sockets, shown by state:

| state | props shown |
|---|---|
| standing, restless | pack on `socket_pack` |
| seated | pack on `socket_pack` |
| unpacked | pack on `socket_pack_ground` |
| fire | pack on ground, fire on `socket_fire` |
| camped | pack on ground, fire, bedroll on `socket_bedroll` |

Reduce Motion: the player pins `idle_stand` frame 0 (with the bearing and
clearance layers, which are poses, not motion) and applies camp states as their
idle's frame 0 without transitions.

### 8.7 The drape chain

`cape_01..03` are driven procedurally by the player: each link rotates about +X
(swing) within ±25° and about +Z (sway) within ±10°, following root acceleration
and a sinusoid locked to the walk phase. The driver is a runtime concern; the
contract fixes only the joint names, their rest positions, the limits and the
rule that clips never key them, so that any `hang` piece is valid under any
driver that respects the limits.

### 8.8 The pet

The pet follows the trail of `root`: its anchor is the point 0.90 m back along
the path the character has walked, offset 0.35 m to the character's left, and at
rest it stands on `socket_pet`. Its camp state mirrors the character's (§2.11) and
on the return it rises **0.4 s before** the character's `rise_*` begins. The pet's
own rig is a separate contract; this one fixes the anchor, the lag, the offset
and the state mirror so that the character and the pet can be baked separately
and composited.

### 8.9 The self-intersection rule

Given a set of posed triangle meshes — the body after §5 hiding, plus every worn
garment — a pair of intersecting triangles is a **violation** unless all of the
following hold:

1. both triangles belong to the body;
2. their regions are adjacent in the §2.7 table, or equal;
3. the midpoint of the intersection segment lies within **0.08 m** of the posed
   position of the joint the two regions share (`head` for head/neck, `neck` for
   neck/torso_upper, `spine_02` for torso_upper/torso_lower, `spine_01` for
   torso_lower/pelvis, the `upper_arm_*` joint for torso_upper/upper_arm_*, and
   the child region's joint for every other adjacent pair; for equal regions,
   any joint that derives the region).

Triangles from two *different* worn items are not tested against each other
(§4.9). Garment-against-body pairs are tested, with hidden body triangles
excluded. Coplanar touching (shared edge or vertex only) is not an intersection.

---

## 9. Determinism and replay

The character's appearance is a pure function. There is no stored appearance
state anywhere: not on the server, not on the phone, not in a sprite cache's
name. Everything below is integer arithmetic or a hash of integers.

### 9.1 Levels to channels

Input: the fifteen current levels, integers in [1, 99], from the projection the
app already computes over the append-only ledger. Output: the five channels.

```
u(s)        = ((level(s) − 1) × 1000) // 98            // floor division; 0 at level 1, 1000 at 99
mean(S)     = (Σ_{s∈S} u(s)) // |S|

mass_upper  = mean({chest, back, shoulders, biceps, triceps, forearms})
mass_lower  = mean({quads, hamstrings, glutes, calves})
lean        = mean({endurance, conditioning})
bearing     = mean({core, flexibility})
weathering  = u(endurance)
```

and the reported axes:

```
mass        = (6 × mass_upper + 4 × mass_lower) // 10
leanness    = lean
proportion  = (1000 + mass_upper − mass_lower) // 2       // 500 is balanced
bearing, weathering as above
```

Worked example (Appendix A): levels chest 60, back 55, shoulders 50, biceps 45,
triceps 45, forearms 30, quads 20, hamstrings 15, glutes 25, calves 10, core 40,
endurance 70, conditioning 35, flexibility 20, prayer 99 give channels
`(474, 167, 525, 295, 704)` and axes mass 351, leanness 525, proportion 653,
bearing 295, weathering 704. These are golden vectors (T-DET-01).

The aura tier is the §2.12 band containing the current prayer level.

### 9.2 Display quantisation

Before use, each channel is quantised to the **display step** of 25:

```
display(c) = (c // 25) × 25           // 41 values: 0, 25, …, 1000
```

so that an appearance changes at most every 2.45 levels of the mean skill and a
sprite cache is reused across sessions that do not move the body visibly. The
step is a contract constant; changing it is a MINOR bump because it changes which
keys exist, not what any key means.

### 9.3 The appearance key

```
key = SHA-256( canonical_json({
    "contract": "1.0.0",
    "channels": [display(mass_upper), display(mass_lower), display(lean),
                 display(bearing), display(weathering)],
    "worn":     [item id or null, for each slot in §2.8 order],
    "aura":     tier
}) )
```

`canonical_json` is JSON with keys sorted, no whitespace, UTF-8, integers only.
The key names a sprite set, a cache entry, or a test fixture. Two players with the
same levels and gear have the same key; one player's key changes exactly when the
ledger projection moves a display channel, their loadout, or their aura tier.
Golden vectors in T-DET-02.

### 9.4 Byte determinism of assets

- Positions and deltas are quantised to 0.1 mm before writing (§1.5). Floating
  point noise across platforms is orders of magnitude below that step, so the
  same build on any machine yields the same bytes and the manifests (§11.5) hold.
- The build uses no randomness, no timestamps, and no iteration over unordered
  containers.
- Building twice from a clean state yields identical files (T-DET-03).

### 9.5 The bake is per appearance key

A pre-baked grid is impossible, and this contract says so rather than letting
someone discover it. The registry's clips total 1 541 frames. Even a coarse grid
of 5 × 5 × 3 × 3 body samples at 8 yaws is 225 × 8 × 1 541 ≈ 2.8 million sprites
**per garment**. Therefore:

- A bake takes an **appearance key** and a **bake profile** (§11.4) and renders
  the composed character — body morphed by the key's channels, worn items bound
  by §4, occlusion by §5, aura by §6 — for the profile's yaws and frames. That is
  on the order of 12 000 sprites per key at 8 yaws, or 7 700 with mirrored yaws,
  which a phone or the server produces in seconds.
- The bake output is cached by key. It is regenerated when the key changes and
  never otherwise, and two bakes of the same key with the same profile are
  byte-identical.
- Nothing in the contract depends on where the bake runs. The renderer is not
  specified; its inputs are.

This is why every rule above is a rule about the 3D assets and none is a rule
about pixels: the pixels are a function of the assets and the key.

### 9.6 Camp state from the ledger

```
idle_days = floor((now − last_session_end) / 86 400)
state     = the highest §2.11 state whose threshold ≤ idle_days
```

`last_session_end` comes from the ledger; `now` from the same clock the app uses
for grace periods. A late-arriving workout replayed into the ledger moves
`last_session_end` and therefore the state, and the state machine handles any
transition: the player plays the `rise_*` of the current state to reach
`standing`, then descends by the `once` clips to the new state. The pause toggle's
effect on `idle_days` is the app's decision (the product design leaves it open);
the contract consumes `idle_days` and nothing else. Vectors in T-DET-04.

---

## 10. Versioning and forward compatibility

### 10.1 Version numbers

The contract carries a semantic version. Every asset, spec and manifest records
the contract version it was built against.

| bump | when | what happens to existing assets |
|---|---|---|
| PATCH | a clarification, a tolerance loosened, a test bug fixed | nothing; they remain valid |
| MINOR | a registry gains an entry: a channel, a shape key, a joint or socket, a slot, a clip, a state, a feature, a tier; the display step changes | **rebuilt**, not re-authored: sources are untouched, the build derives the new data, manifests are re-pinned in the same change |
| MAJOR | anything renamed, removed, reordered or given a new meaning; a region added or split; a joint moved; the rest pose changed | every asset is re-authored; this is the "every garment breaks at once" event the contract exists to prevent |

Assets authored against `1.a` validate against `1.b` for all `b ≥ a`.

### 10.2 Registry rules

Registries (§2) are **append-only**. An entry is never renamed, reordered or
deleted. An entry no longer wanted is flagged `deprecated` and keeps its ordinal.
The `_IR_REGION` attribute, the appearance key's channel and slot arrays, and the
bake cache all serialise ordinals, which is why order is contract.

### 10.3 Reserved extension points

- **A sixth growth channel.** Append to §2.3 with a type. If `geometry`: append
  its key(s) to §2.4 with a weight function and support, the body ships the key
  in a rebuild, and every garment gains it on its next build with no source edit
  (§4.4.1). If `pose`: append a layer like §8.5. If `material`: append a material
  input like §3.7. All MINOR.
- **A twelfth slot.** Append to §2.8 with kind, sockets, silhouette, depth and
  envelope; append its socket(s) to §2.6. Existing loadouts serialise `null` for
  it. MINOR.
- **Joint offsets.** A key MAY, in a future MINOR, carry a `joint_offsets` block
  in `extras.ironroad` giving a translation per joint at full weight; a runtime
  that does not understand it ignores it. Nothing in 1.0 sets one. Any channel
  that needs it MUST also pass T-ANM-07, which is what will actually constrain it.
- **In-between keys** (§3.4.3) are already defined so they can appear without a
  bump.
- **Pet rig.** Reserved prefix `pet_` for joints and clips.

### 10.4 What is deliberately not extensible

The canonical space (§1.1), the rest pose (§1.3), the base figure's height and
joint positions (§1.2, §2.5), the identifier grammar (§1.4) and the interchange
format (§1.5). Changing any of these is a new contract, not a new version.

---

## 11. Pipeline

Adopted from the discipline in `world-of-claudecraft`: a spec says what, a script
says how, a manifest records hashes, and a test recomputes them. The pipeline is
**run by hand and never by the app build**, its output is committed, and it
depends on no network service at any point.

### 11.1 Layout

```
docs/character/
    character-contract.md              this document
    garment-authoring-guide.md         the artist's walkthrough
tools/character/
    README.md                          how to install and run
    requirements.txt                   pinned toolchain
    ironroad_character/                the package (build, validate, contract data)
    tests/                             the conformance suite (pytest)
assets/character/
    specs/
        body/base_body.spec.json
        clips/clips.spec.json
        garments/<id>.spec.json
    body/
        base_body.glb                  built body
        base_body.manifest.json
        clips.glb                      built clip set
        clips.manifest.json
    garments/<id>/
        <id>.source.glb                authored (or generated for the demonstrations)
        <id>.glb                       built
        <id>.manifest.json
    previews/                          contact sheets written by the build, committed
```

### 11.2 Specs

A spec is JSON, has `"contract"` and `"kind"` (`body`, `clips`, `garment`,
`prop`), and names its sources by path relative to the repository root. Schemas
are in Appendices B and C. A new garment is a new spec and a new source; the
build script is never edited for an asset.

### 11.3 Build

```
python -m ironroad_character build   assets/character/specs/body/base_body.spec.json
python -m ironroad_character build   assets/character/specs/clips/clips.spec.json
python -m ironroad_character build   assets/character/specs/garments/<id>.spec.json
python -m ironroad_character validate assets/character/garments/<id>/<id>.glb
python -m ironroad_character verify                       # every manifest
python -m ironroad_character preview <asset.glb>          # contact sheet PNG
```

Order: body, then clips, then garments; garments read the built body. For a
sculpted body the spec names a source `.glb` carrying keys `ir_mass_upper`,
`ir_mass_lower`, `ir_lean` and the two **corner shapes** `ir_corner_upper_lean`
and `ir_corner_lower_lean` (the whole body at `(1,1)`), from which the build
derives the correctives (§3.4.6). The reference body is procedural and needs no
source.

`build` always ends by running `validate` on what it wrote and fails if the
asset does not conform; an asset that fails validation is never committed.

### 11.4 Bake profile

A JSON file naming: the yaws (degrees), the elevation, pixels per metre, the
frames to render per clip (all, or a stride), and whether to mirror. The canvas
size is derived from the §1.6 render volume and the pixels-per-metre, so no
profile can crop a conforming asset. Schema in Appendix E. No profile is shipped
by this contract; the journey view's is a product decision.

### 11.5 Manifest

```json
{
  "contract": "1.0.0",
  "kind": "garment",
  "spec": {"path": "...", "sha256": "..."},
  "inputs":  [{"path": "...", "sha256": "..."}],
  "outputs": [{"path": "...", "sha256": "..."}],
  "toolchain": {"python": "3.11", "numpy": "2.4.6", "scipy": "1.17.1", "scikit-image": "0.26.0"},
  "fingerprint": "sha256 of the input hashes, concatenated in path order"
}
```

`inputs` always includes the spec, every source file, the built body it was bound
to (for garments and clips), and every module of `ironroad_character` (so a
builder change invalidates every asset it built, which is the point). The test
suite recomputes every hash from disk and fails on any difference (T-MAN-01),
and fails if the installed toolchain differs from the pinned one (T-MAN-02),
because a different numpy is a different builder.

### 11.6 Toolchain

Python 3.11, numpy, scipy, scikit-image and pytest at the exact versions in
`tools/character/requirements.txt`. Nothing else. Blender is not required by any
step (§13.1). Install with `uv venv && uv pip install -r tools/character/requirements.txt`
or the equivalent.

---

## 12. Conformance tests

Every MUST above names one of these. The suite is `tools/character/tests/` and
each id is a pytest node. "Grid" means the twenty-seven samples of §3.4.7;
"corners" the nine of §8.4.

| id | subject | checks | threshold |
|---|---|---|---|
| T-REG-01 | contract.py | registries in this document match the code | exact |
| T-REG-02 | body | region derivation; every region non-empty | — |
| T-REG-03 | body | torso upper/lower boundary height | 1.10 ≤ y ≤ 1.14 |
| T-SKL-01 | skeleton | joint names and parents are exactly §2.5 | exact |
| T-SKL-02 | skeleton | rest positions; rest orientations identity | ±2 mm, ±0.1° |
| T-SKL-03 | skeleton | sockets present, positions, axes | ±2 mm, ±0.5° |
| T-BDY-01 | body | triangle count | ≤ 30 000 |
| T-BDY-02 | body | closed, manifold, one component, outward | exact |
| T-BDY-03 | body | crown, soles, facing | ±10 mm, ±3 mm, z > 0.06 |
| T-BDY-04 | body | mirror symmetry | ≤ 3 mm |
| T-SKN-01 | body, garment | ≤ 4 influences, deform joints only | exact |
| T-SKN-02 | body, garment | weights normalised | 1e-5 |
| T-SKN-03 | body | candy-wrapper bound (SHOULD) | ≤ 0.02 m |
| T-KEY-01 | body | key set exact; no pose/material keys | exact |
| T-KEY-02 | body | support | < 0.5 mm outside |
| T-KEY-03 | body | lean is volume- and width-neutral | ±4 %, ±5 % |
| T-KEY-04 | body | growth magnitudes | §3.4.5 bands |
| T-KEY-05 | body | widths monotone in mu, ml | grid |
| T-KEY-06 | body | no self-intersection, inversion, stretch at grid | §3.4.7 |
| T-ENV-01 | garment, prop | inside slot envelope | grid |
| T-ENV-02 | all | inside render volume | corners × clips |
| T-GAR-01 | garment source | canonical, static, no skin/morphs | — |
| T-GAR-02 | garment source | piece naming | grammar |
| T-GAR-03 | garment source | outside or on the body | ≥ −1 mm |
| T-GAR-04 | garment source | triangle budget | §4.2 |
| T-GAR-05 | garment | soft offsets | ≤ 0.060 m |
| T-GAR-06 | garment | rigid contact set size (warns) | ≥ 8 |
| T-GAR-07 | garment | rigid scale within clamp at grid | [0.8, 1.6] |
| T-GAR-08 | garment | rigid edge ratio at grid | ≤ 1.35 |
| T-GAR-09 | garment | coverage declaration matches measurement | §4.5 grades |
| T-GAR-10 | garment | hides_body and clearance at grid | ≥ 2 mm |
| T-GAR-11 | garment, prop | occludes permitted for slot | §2.9 |
| T-GAR-12 | garment (body, legs) | transmission | ≥ 0.35 |
| T-GAR-13 | garment | morph target names equal the body's | exact |
| T-OCC-01..03 | occlusion | resolver vectors: union of hides, feature occlusion, halo tier gate | exact |
| T-ANM-01 | clips | clip set, frame counts, keyed every frame, channels | exact |
| T-ANM-02 | clips | loop continuity | 2× median + 2° |
| T-ANM-03 | clips | once-clip endpoints | ≤ 2° per joint |
| T-ANM-04 | clips | contact markers | 5 mm, 2 frames |
| T-ANM-05 | clips | joints above ground | y ≥ −0.01 |
| T-ANM-06 | clips | rotation range | ≤ 175° |
| T-ANM-07 | clips + body + garments | self-intersection rule | corners × sampled frames |
| T-ANM-08 | bearing layer | head z shift; identity at b = 1 | 0.04–0.12 m |
| T-ANM-09 | clips | cape joints never keyed | exact |
| T-PRP-01 | prop | no skin, no morphs, in socket envelope | exact |
| T-DET-01 | appearance | level → channel golden vectors | exact |
| T-DET-02 | appearance | appearance key golden vectors | exact |
| T-DET-03 | build | rebuild yields identical bytes | exact |
| T-DET-04 | camp | idle_days → state vectors | exact |
| T-MAN-01 | manifests | every hash recomputes | exact |
| T-MAN-02 | manifests | toolchain matches the pin | exact |

`validate <asset>` runs the subset that applies to the asset's kind and prints
each finding with the id, the measured value and the threshold, so that an artist
can act on it without reading this document.

---

## 13. Decisions and their reasons

Short, because the decisions are above; this records why, so nobody reopens them
without new information.

**13.1 Pure Python and numpy, not bpy.** The brief preferred Blender's Python
because it has rigging and shape keys natively. It is not installed, it is a
300 MB dependency for a validation step that must run in this repository's CI,
and — decisive — its subdivision, shape-key and export behaviour changes between
versions, which would make the manifests' byte hashes hostage to whichever
Blender is on the machine. Everything bpy offers "natively" is an array in glTF:
the wrap deformer, the rigid fit and the skin transfer are a few hundred lines of
numpy, and the validators must read exported glTF from any tool regardless. A
pinned numpy is byte-reproducible; Blender is not. Blender remains the artist's
tool; `garment-authoring-guide.md` is written for it.

**13.2 glTF as interchange.** Fully specified, JSON plus binary, readable and
writable in pure Python, exported by every DCC with the canonical space as the
default, and it carries morph targets, skins and animations with names. USD is
better as a runtime scene format and worse as a thing to validate without a
200 MB library; RealityKit consumes USDZ, and a committed glTF converts to it
mechanically when a runtime path is built. Identifiers were chosen (§1.4) to be
USD-safe so that conversion never renames anything.

**13.3 Regional mass instead of mass plus proportion.** A global mass shape and a
proportion shape would both move the same vertices; combined extremes would
double-count and a proportion shape would have to *subtract* volume the mass
shape added, which is the classic double-count failure. Two regional volume keys
that meet in a shared band, plus one volume-neutral definition key, plus two
correctives at the interacting corners, is the smallest scheme that is
well-formed over the whole space, and the tests (T-KEY-02..06) check exactly the
properties the scheme relies on.

**13.4 Garments never author shape keys.** Hand-sculpted garment keys are where
"binds on the second attempt, not the first" comes from: an artist matches five
keys by eye and misses one. Deriving them from the body through a fixed binding
makes conformance a property of the mesh alone, and gives forward compatibility
for free: a new body key is a garment rebuild, not a garment edit.

**13.5 Rigid pieces are fitted affines.** The alternative — measuring named loops
and scaling by their ratio — needs the artist to place and name loops. Fitting a
per-axis scale to what the soft binding would have done needs nothing from the
artist but a name prefix, gives the right answer for any piece shape, and
degrades safely (the clamp).

**13.6 A billboard nimbus.** A torus seen from the low rear camera foreshortens
to a sliver and clips the skull. A disc that always faces the camera reads at any
angle and any distance. The product design chose the form for iconographic
reasons; the contract fixes it for geometric ones.

**13.7 Per-key bake.** §9.5. The number is 2.8 million sprites per garment for a
coarse grid; the arithmetic ends the discussion.

**13.8 Identity rest orientations.** A bone-roll convention is the single most
common cause of an animation importing wrongly. With every joint's rest frame
equal to the world frame, a rotation of zero is the rest pose in every tool, and
the import rule (§8.1) absorbs whatever a DCC does internally.

**13.9 A-pose.** Garments authored in A-pose deform less at the shoulder under
the walk cycle than T-pose garments, and the arm-down poses the character spends
its life in are closer to A than to T. 45° is the common industry value.

**13.10 Rejected.** Storing appearance (drift; §9). Driving the body from peak
level (the design rejected it first). Per-item deformation flags (a brigandine
needs both). Coverage measured only, not declared (a garment could then silently
change what it hides). A global self-intersection ban with no joint exemption
(every armpit fails it). Blender vertex groups for regions and pieces (glTF
exporters drop them; names survive everything).

---

## Appendix A. Worked derivation

Levels: chest 60, back 55, shoulders 50, biceps 45, triceps 45, forearms 30,
quads 20, hamstrings 15, glutes 25, calves 10, core 40, endurance 70,
conditioning 35, flexibility 20, prayer 99.

```
u: chest 602  back 551  shoulders 500  biceps 448  triceps 448  forearms 295
   quads 193  hamstrings 142  glutes 244  calves 91
   core 397  endurance 704  conditioning 346  flexibility 193  prayer 1000

mass_upper = (602+551+500+448+448+295) // 6 = 2844 // 6 = 474
mass_lower = (193+142+244+91) // 4        =  670 // 4 = 167
lean       = (704+346) // 2               = 525
bearing    = (397+193) // 2               = 295
weathering = 704

mass       = (6×474 + 4×167) // 10        = 3512 // 10 = 351
proportion = (1000 + 474 − 167) // 2      = 1307 // 2  = 653
aura tier  = 4 (prayer 99)

display channels = (450, 150, 525, 275, 700)
```

## Appendix B. Body spec (`kind: "body"`)

```json
{
  "contract": "1.0.0",
  "kind": "body",
  "id": "base_body",
  "generator": "procedural",                    // or "sculpted"
  "source": null,                               // sculpted: path to the .glb with keys and corner shapes
  "resolution_m": 0.015,                        // procedural: marching-cubes cell size
  "outputs": {"glb": "assets/character/body/base_body.glb",
              "manifest": "assets/character/body/base_body.manifest.json",
              "previews": "assets/character/previews/base_body"}
}
```

## Appendix C. Garment and prop spec (`kind: "garment" | "prop"`)

```json
{
  "contract": "1.0.0",
  "kind": "garment",
  "id": "cuirass_iron",
  "slot": "body",
  "source": "assets/character/garments/cuirass_iron/cuirass_iron.source.glb",
  "body": "assets/character/body/base_body.glb",
  "pieces": {                                   // optional; keys are piece node names
    "rigid_breastplate": {"anchor": "spine_03", "fit": "scale_xz"},
    "rigid_backplate":   {"fit": "scale_xz"}
  },
  "coverage": {"torso_upper": "full", "torso_lower": "full",
               "upper_arm_L": "partial", "upper_arm_R": "partial"},
  "hides_body": ["torso_upper", "torso_lower"],
  "occludes": [],
  "transmission_min": 0.35,                     // optional; may only raise the contract minimum
  "outputs": {"glb": "assets/character/garments/cuirass_iron/cuirass_iron.glb",
              "manifest": "assets/character/garments/cuirass_iron/cuirass_iron.manifest.json",
              "previews": "assets/character/previews/cuirass_iron"}
}
```

Field rules: `slot` is a §2.8 id and its `kind` must match; `coverage` keys are
§2.7 ids and values are `none | partial | full`; `hides_body` is a list of §2.7
ids; `occludes` is a list of §2.9 ids permitted for the slot; `pieces.*.anchor` is
a §2.5 joint; `pieces.*.fit` is `scale_xz | scale_xyz | scale_uniform | scale_x |
translate`. A prop spec omits `body`, `pieces`, `coverage`, `hides_body` and
`transmission_min`.

## Appendix D. Manifest

See §11.5. `outputs` lists every file the build wrote, previews included.

## Appendix E. Bake profile

```json
{
  "contract": "1.0.0",
  "kind": "bake_profile",
  "id": "journey",
  "yaws_deg": [180, 225, 270, 315, 0, 45, 90, 135],
  "elevation_deg": 20,
  "pixels_per_metre": 64,
  "mirror": true,                               // render 5 yaws, mirror the rest
  "frames": {"stride": 2},                      // or {"all": true}
  "canvas": "derived"                           // from §1.6 and pixels_per_metre; never authored
}
```

## Appendix F. Glossary

| term | meaning |
|---|---|
| axis | one of the five product-facing growth quantities (§2.2) |
| channel | one asset-facing input in [0, 1000] (§2.3) |
| channel vector | the five channels together; `c` |
| channel zero | all channels 0: the base figure |
| grid | the twenty-seven samples of §3.4.7 |
| corners | the nine samples of §8.4 |
| key | a shape key / glTF morph target (§2.4) |
| piece | one named mesh node of a garment with a deformation mode (§4.3) |
| binding | a garment vertex's `(triangle, barycentric, offset)` on the body (§4.4.1) |
| contact set | a rigid or hang piece's vertices within 6 cm of the body |
| anchor | the joint a rigid piece scales about |
| loop | a measurement cross-section (§2.13) |
| transmission | how much of the body's width change a garment passes through (§4.7) |
| appearance key | the hash naming one appearance (§9.3) |
| display step | the channel quantisation, 25 (§9.2) |
