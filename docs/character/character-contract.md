# Ironroad Character Contract

> **Current visual authority (2026-09-08):** `docs/art/visual-standard.md`
> and `design/style/approved-visuals.json` record the approved character/fight
> look and Closer map framing. `docs/product/2026-09-08-intent-only-combat.md`
> makes intent-only binding. These supersede conflicting presentation guidance
> below, not mesh/generator schemas or combat balance. Read them before visual
> work; run `python3 tools/art/validate_art.py` before handing it off.

**Version:** 1.0.0 · **Date:** 2026-09-03 · **Status:** Proposed, decide-once. Revised
after a nine-lens adversarial review; the review's findings and their resolutions
are in §13.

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

The words MUST, MUST NOT, SHOULD and MAY are used in the RFC 2119 sense. Every
MUST names a conformance test in §12; anything that cannot be tested is a SHOULD.

---

## 0. How to use this document

| You are | Read |
|---|---|
| Making a garment or prop | §1, §2.8, §2.14, §4, §5, §11, Appendix C, and `docs/character/garment-authoring-guide.md` |
| Making an animation | §1, §2.5, §2.10, §2.11, §8 |
| Sculpting a production body | §1, §2, §3, §12 |
| Implementing the appearance function in the app | §2.2–§2.3, §9, §10 |
| Building the sprite bake | §1.6, §9.5, §11.4 |
| Making any art for the character (concept, sculpt, texture) | `docs/art/art-pipeline-contract.md` first; then §1, §2, §3, §11.3, §12 |
| Changing this contract | §10 first, then everything |

The registries in §2 are the contract's data. They are mirrored, verbatim, in
`tools/character/ironroad_character/contract.py`, and a test fails if the two
drift (T-REG-01). The Python file is the machine-readable copy; this document is
the human-readable one; the tables here are normative and the code is required to
match them, not the other way round.

---

## 1. Canonical space and the irreversible conventions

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
| Quaternions | `(x, y, z, w)`, unit length, scalar part `w ≥ 0`. `q_a · q_b` applies `q_b` first, then `q_a`; a child's world rotation is `W_parent · q_local`. |
| Angle unit | Degrees in this document and in spec files; radians inside code. |
| Time | Seconds. Animation is authored at **30 frames per second**. |

This is the glTF 2.0 coordinate convention and USD's Y-up convention. Blender's
glTF exporter produces it from a Blender scene by default (Blender Z-up, character
facing −Y), so a Blender artist changes nothing. Maya and Houdini are Y-up already;
in those tools the character faces +Z directly. §1.5 gives the conversions.

### 1.2 Base figure

The base figure is the body at **channel vector zero** (§2.3): the scrawny,
untrained starting character. Garments are fitted to it and nothing else.

| Measurement | Value |
|---|---|
| Standing height (crown of head) | **1.800 m** |
| Eye line | 1.690 m |
| `upper_arm_*` joint height | 1.460 m |
| `upper_leg_*` joint height | 0.940 m |
| Knee joint height | 0.500 m |
| Stance (ankle to ankle, X) | 0.200 m |
| Bideltoid width at channel zero | 0.520 m ± 0.03 (the `upper_arm_*` joints alone span 0.400 m) |

Height and joint positions are invariant across every 1.0 channel (§3.5). Growth
is width, depth and definition, never stature.

### 1.3 Rest pose

The rest pose (bind pose) is an **A-pose**:

- Spine vertical, head level, eyes toward +Z.
- Arms straight, abducted **45°** from the vertical in the XY plane: the arm
  direction from shoulder to wrist is `(±0.7071, −0.7071, 0)`.
- Palms face the body; thumbs point toward +Z. Hands are open and relaxed;
  fingers are not modelled around a grip.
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

Names are unique within a registry. The same name MAY appear in several
registries only when it denotes the same thing (`neck` is a joint, a region, a
slot and a loop). A registry entry is never renamed, and an ordinal is never
reused (§10).

### 1.5 Interchange format and tool conventions

**Decided: the interchange and committed format is glTF 2.0 binary (`.glb`).**
Every committed body, garment, prop and clip is a `.glb`. USD is a derived output
for a RealityKit runtime, produced by conversion from the committed glTF, never
authored directly. Reasons are in §13.2.

Encoding rules for **built** files (the build re-quantises and stamps; an artist's
source `.glb` need carry none of this):

- Positions, normals and morph-target deltas are `float32`, quantised to
  **0.1 mm** before the cast: `sign(x) · floor(|x| × 10000 + 0.5) / 10000` (round
  half away from zero, which is what C and Swift `round` do) (§9.4).
- Joints are glTF nodes named per §2.5; sockets are glTF nodes named per §2.6.
  Node *indices* carry no meaning; only names do.
- Skin weights: at most 4 influences per vertex, `float32`, summing to 1 within
  1e-5.
- Morph targets carry their contract name in the mesh `extras.targetNames` array
  (the convention Blender and three.js both read).
- Custom vertex attributes use glTF's `_` prefix and are upper-case:
  `_IR_REGION` (unsigned byte, region ordinal per §2.7) on bodies.
- Texture coordinates, when present, are `TEXCOORD_0`, `float32`, carried
  verbatim from the source in glTF's orientation (u right, v down from the
  image's top-left); the build neither re-quantises nor flips them. Within one
  node, glTF primitives that disagree on carrying `TEXCOORD_0` carry none after
  the merge of §4.3 (§13.21).
- Every built file carries `asset.extras.ironroad = { "contract": "1.0.0", "kind": ... }`.
- After quantisation every edge is ≥ 1.0 mm and every triangle has area
  ≥ 0.1 mm²; a degenerate triangle is a conformance failure (T-BDY-02, T-GAR-04).

Conversions into the canonical space:

| Tool | Author with | Export |
|---|---|---|
| Blender | Z-up, character faces **−Y**, 1 BU = 1 m | glTF, "+Y Up" ticked (default) |
| Maya, Houdini, Unity | Y-up, character faces +Z | glTF, default settings |
| USD tools | `upAxis = "Y"`, `metersPerUnit = 1` | convert to glTF for validation |

Canonical `(x, y, z)` corresponds to Blender `(x, −z, y)`; a Blender point
`(bx, by, bz)` is canonical `(bx, bz, −by)`.

### 1.6 The render volume

Sprites are rendered orthographically. The **render volume** that every
conforming asset, in every registered pose and at every channel vector, MUST
stay inside is:

```
x ∈ [−1.20, 1.20]    y ∈ [−0.05, 2.20]    z ∈ [−1.20, 1.20]
```

(T-ENV-02). The volume is a rule about the **in-place** character: every clip is
evaluated with the `root` translation channel zeroed, because root motion is
applied by the player to the sprite's placement, never to its pixels (§2.10). The
bake camera is defined by a **bake profile** (§11.4), not by this contract, but
every profile's canvas is derived from this volume, so an asset that stays inside
it can never be cropped by any camera.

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
| 10 | core | trunk |
| 11 | endurance | cardio |
| 12 | conditioning | cardio |
| 13 | flexibility | passive |
| 14 | prayer | passive |

"The ten lifting skills" in the product design are #0–#9. Core (#10) is a lifting
skill in the app, but for the body it feeds bearing, not mass (§2.2). "Upper six"
is #0–#5; "lower four" is #6–#9.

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

**Decided:** mass is the mean of skills #0–#9; core feeds bearing only. The
world-map design's max hit uses eleven levels, so the design's "looks as strong
as it hits, for nothing" holds only to within `u(core)/11`; core carries no
regional volume the two mass keys can express (§13.11).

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
| 5 | prayer | light | #14 | (the aura, §6) |

The two mass channels carry both mass and proportion without loss:
`mass = (6·mass_upper + 4·mass_lower) // 10` and
`proportion = (1000 + mass_upper − mass_lower) // 2` (floor division; every
operand is non-negative). **Decided:** the geometry is driven by regional mass
rather than by a global mass shape plus a proportion shape, because two regional
shapes cannot double-count each other's volume and a proportion shape would have
to subtract what a mass shape added (§13.3).

Channel *types* say how an asset responds:

- **geometry** — through shape keys (§2.4, §3.4). `G` is the number of geometry
  channels (3 in 1.0).
- **pose** — through an additive pose layer on the skeleton (§8.5). No shape key
  may exist for a pose channel. `P` is the number of pose channels (1 in 1.0).
- **material** — through a material parameter (§3.7). No shape key may exist for
  a material channel.
- **light** — through the aura (§6). No shape key may exist for a light channel.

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
(T-KEY-01). Non-`ir_` keys are permitted and ignored by the contract. T-KEY-01
applies to built bodies; a sculpted source's corner shapes use the `src_` prefix
(§11.3).

### 2.5 Joints

Twenty-six joints: twenty-two **deforming** joints, `root`, and the three-link
drape chain `cape_01..03`. Names and parents are exactly as tabled (T-SKL-01).
Positions are the world-space rest positions in metres; every rest orientation
is the identity (§1.3). Tolerance for a conforming skeleton is **±2 mm** per
coordinate and **±0.1°** (T-SKL-02).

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

The **channel-zero skeleton** above never changes (§10.4). No 1.0 channel moves a
joint; a future channel that must (stature, for instance) does so only through
the reserved `joint_offsets` mechanism of §10.3, which leaves this table intact.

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
| 6 | socket_weapon | hand_R | (−0.639, 1.021, 0.000) | +Y | +Z | grip centre; a weapon authored along +Y stands upright |
| 7 | socket_body | spine_02 | (0, 1.250, 0) | +Y | +Z | body-slot reference origin |
| 8 | socket_shield | lower_arm_L | (0.532, 1.198, 0.000) | (−0.7071, 0.7071, 0) | (0.7071, 0.7071, 0) | strap centre; +Z is the face normal, +Y runs toward the elbow |
| 9 | socket_legs | hips | (0, 0.960, 0) | +Y | +Z | legs-slot reference origin |
| 10 | socket_hands_L | hand_L | (0.589, 1.071, 0) | +Y | +Z | hands-slot reference, left |
| 11 | socket_hands_R | hand_R | (−0.589, 1.071, 0) | +Y | +Z | hands-slot reference, right |
| 12 | socket_feet_L | foot_L | (0.100, 0.080, 0) | +Y | +Z | feet-slot reference, left |
| 13 | socket_feet_R | foot_R | (−0.100, 0.080, 0) | +Y | +Z | feet-slot reference, right |
| 14 | socket_ring | hand_L | (0.660, 1.000, 0.010) | +Y | +Z | ring-slot prop origin |
| 15 | socket_pack | spine_03 | (0, 1.240, −0.160) | +Y | +Z | worn pack (§2.14) |
| 16 | socket_pet | root | (0.350, 0, −0.900) | +Y | +Z | pet rest anchor (§8.8) |
| 17 | socket_fire | root | (0.550, 0, 0.300) | +Y | +Z | camp fire (§2.14) |
| 18 | socket_bedroll | root | (−0.600, 0, −0.100) | +Y | +Z | camp bedroll (§2.14) |
| 19 | socket_pack_ground | root | (0.450, 0, −0.350) | +Y | +Z | pack set down (§2.14) |

Local +X is `+Y × +Z` in every case. `socket_weapon` is the hand joint moved 0.07 m
along the hand toward the fingertips; its axes are the canonical axes, so a
weapon authored with its grip at the origin and its tip along +Y stands upright in
the rest pose, pommel or butt toward −Y (**Decided**, §13.16). `socket_shield` is
the forearm midpoint moved 0.05 m outward, oriented so the shield's face points
away from the body.

Every slot in §2.8 names the sockets it uses. Sockets follow their parent joint
through animation and through `joint_offsets` (§10.3); they do not move with
channels in 1.0.

### 2.7 Body regions

Seventeen regions partition the body surface. A body vertex belongs to exactly
one; ties in the dominant-joint derivation go to the joint with the lower §2.5
ordinal. A **triangle's region** is the region held by the majority of its
vertices; if all three differ, the lowest ordinal. Sections (§2.13), volumes
(§3.4.5) and the self-intersection rule (§8.9) use the triangle region; body
hiding (§5.1) uses vertices.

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

The eleven slots of the app's `PhoneWornSlot`, in its order. **Order is owned by
this table from 1.0.0**; `PhoneWornSlot` and any successor in `IronroadCore` MUST
mirror it (T-REG-01). `kind` says whether the slot holds a **garment** (a skinned
mesh that deforms with the body, §4) or a **prop** (a rigid mesh mounted on a
socket, §4.8). `depth` is the render depth bias in millimetres toward the camera
(§5.4): no two slots share a bias, and the outer garment of every overlapping
pair carries the larger (T-REG-05). `budget` is the triangle budget for the whole
item (T-GAR-04, T-PRP-01).

| # | id | kind | sockets | silhouette | depth | budget | envelope |
|---|---|---|---|---|---|---|---|
| 0 | head | garment | socket_head | yes | 7 | 2 500 | canonical: x ∈ [−0.30, 0.30], y ∈ [1.40, 2.10], z ∈ [−0.30, 0.30] |
| 1 | cape | garment | socket_cape | yes | 9 | 3 000 | canonical: x ∈ [−0.60, 0.60], y ∈ [0.05, 2.10], z ∈ [−0.60, 0.15] |
| 2 | neck | prop | socket_neck | no | 6 | 2 000 | socket: x ∈ [−0.20, 0.20], y ∈ [−0.22, 0.13], z ∈ [−0.22, 0.08] |
| 3 | ammunition | prop | socket_ammunition | no | 8 | 2 000 | socket: x ∈ [−0.30, 0.35], y ∈ [−0.50, 0.50], z ∈ [−0.31, 0.19] |
| 4 | weapon | prop | socket_weapon | yes | 11 | 2 000 | socket: x, z ∈ [−0.20, 0.20], y ∈ [−0.30, 1.00] |
| 5 | body | garment | socket_body | yes | 2 | 6 000 | canonical: x ∈ [−0.75, 0.75], y ∈ [0.70, 1.62], z ∈ [−0.35, 0.35] |
| 6 | shield | prop | socket_shield | yes | 10 | 2 000 | socket: x, y ∈ [−0.35, 0.35], z ∈ [−0.05, 0.20] |
| 7 | legs | garment | socket_legs | yes | 1 | 4 000 | canonical: x ∈ [−0.45, 0.45], y ∈ [0.00, 1.15], z ∈ [−0.35, 0.35] |
| 8 | hands | garment | socket_hands_L, socket_hands_R | yes | 4 | 1 500 | canonical: x ∈ [−0.90, 0.90], y ∈ [0.80, 1.35], z ∈ [−0.20, 0.20] |
| 9 | feet | garment | socket_feet_L, socket_feet_R | yes | 3 | 1 500 | canonical: x ∈ [−0.35, 0.35], y ∈ [0.00, 0.35], z ∈ [−0.20, 0.35] |
| 10 | ring | prop | socket_ring | no | 5 | 500 | socket: a cube of side 0.05 centred on the origin |

"Silhouette: yes" marks the eight slots the product design counts as changing the
silhouette. Garment envelopes are canonical-space ranges in the rest pose; prop
envelopes are always socket-space ranges. Envelopes are **reach limits**, not
exclusive volumes: they overlap on purpose (a tunic and trousers share the
waist). A garment MUST stay inside its envelope at every grid sample (§3.4.7) in
the rest pose (T-ENV-01); a prop MUST stay inside its socket-space envelope
(T-PRP-01). Every socket-space envelope, transformed by its socket at rest and
under the §8.6 clearance layer at channel 1000, lies inside the §1.6 render
volume (T-REG-05).

### 2.9 Occludable features

Things a worn item can hide. An item declares them in `occludes` (§4.6).

| # | id | anchor | hidden by |
|---|---|---|---|
| 0 | halo | socket_halo | any item in the **head** slot, whether or not it declares `halo`; any item in the **cape** slot that declares `halo` (a hood) |

**Decided:** occupying the head slot hides the halo unconditionally, as the
product design says ("occupying the head slot covers the halo"); a cape item may
additionally declare it (§13.12). The aura pool (§6, tier 0) is never occludable:
it is the readability floor. Hair is not a 1.0 feature: the 1.0 body carries no
hair mesh (§10.3 reserves it).

### 2.10 Animation clips

All clips are authored at 30 fps on the §2.5 skeleton. `loop` clips return to
their first frame; `once` clips hold their last frame. Frame counts are exact
(T-ANM-01). Markers are frame indices with defined meanings (§8.2).

| # | name | kind | frames | markers | root motion Z (m per cycle) |
|---|---|---|---|---|---|
| 0 | idle_stand | loop | 120 | — | 0 |
| 1 | idle_restless | loop | 240 | — | 0 |
| 2 | walk | loop | 32 | contact_L 0, passing_L 8, contact_R 16, passing_R 24 | 1.280 |
| 3 | walk_heavy | loop | 32 | as walk | 1.180 |
| 4 | walk_light | loop | 32 | as walk | 1.360 |
| 5 | sit_down | once | 45 | — | 0 |
| 6 | idle_seated | loop | 120 | — | 0 |
| 7 | unpack | once | 60 | pack_down 40 | 0 |
| 8 | idle_unpacked | loop | 120 | — | 0 |
| 9 | light_fire | once | 75 | fire_on 55 | 0 |
| 10 | idle_fire | loop | 120 | — | 0 |
| 11 | make_camp | once | 90 | bedroll_out 70 | 0 |
| 12 | idle_camped | loop | 180 | — | 0 |
| 13 | rise_seated | once | 40 | — | 0 |
| 14 | rise_unpacked | once | 60 | pack_up 35 | 0 |
| 15 | rise_fire | once | 75 | fire_out 25, pack_up 55 | 0 |
| 16 | rise_camped | once | 100 | bedroll_in 25, fire_out 50, pack_up 80 | 0 |

**Root motion.** For a locomotion loop of `N` frames with per-cycle distance `Z`,
`root.z(0) = 0` and `root.z(f) = Z · f / N` within ±5 mm for `f = 0 … N−1`; `Z`
is reached at the wrap and the player adds `Z` on each wrap (T-ANM-01 checks the
three locomotion clips against the registry). Camp clips (5–16) MAY carry
**`hips` translation in y** (sitting lowers the pelvis); `hips.y` is at its rest
offset on frame 0 of `idle_stand` and of every clip that ends there. The three
locomotion clips MAY carry it too, at most 85 mm down and never up: half a stride
is further than a straight leg reaches from the hips' rest height (§13.29). `root`
never carries y: it is the ground reference, and every ground socket
(`socket_ground`, `socket_pet`, `socket_fire`, `socket_bedroll`,
`socket_pack_ground`) is its child and stays on the ground while the character
sits. No other joint carries translation or scale. Every other joint is
authored in place.

The camp set is the clips named by §2.11. Every `once` clip begins on frame 0 of
the idle it leaves and ends on frame 0 of the idle it enters (§8.2, T-ANM-03).
Camp props change socket at the marker frames (§8.6).

### 2.11 Camp states

| # | state | after | threshold (days) | idle clip | enter clip | rise clip | props shown (§2.14) |
|---|---|---|---|---|---|---|---|
| 0 | standing | — | 0 | idle_stand | — | — | pack_worn |
| 1 | restless | standing | 2 | idle_restless | crossfade | crossfade | pack_worn |
| 2 | seated | restless | 4 | idle_seated | sit_down | rise_seated | pack_worn |
| 3 | unpacked | seated | 7 | idle_unpacked | unpack | rise_unpacked | pack_ground |
| 4 | fire | unpacked | 14 | idle_fire | light_fire | rise_fire | pack_ground, fire |
| 5 | camped | fire | 21 | idle_camped | make_camp | rise_camped | pack_ground, fire, bedroll |

The state is a pure function of days since the last session (§9.6). Thresholds
are parameters with the product design's defaults; they MUST be strictly
increasing along the `after` chain (T-DET-04). Each state's enter clip runs from
`idle_<after>` frame 0 to `idle_<state>` frame 0; each rise clip from
`idle_<state>` frame 0 to `idle_stand` frame 0 (T-ANM-03). From `seated` onward
the weapon and shield slots are not rendered: the character has set them down
(§8.6).

### 2.12 Aura tiers

| # | tier | default prayer level | layers present | anchor |
|---|---|---|---|---|
| 0 | pool | 1–19 | pool | socket_ground |
| 1 | rim | 20–49 | pool, rim | character silhouette |
| 2 | motes | 50–79 | pool, rim, motes | body volume |
| 3 | cast | 80–98 | pool, rim, motes, cast | socket_ground |
| 4 | halo | 99 | all, plus halo | socket_halo |

Level bands are parameters; tier ids and their layer sets are contract. Within a
tier every layer also grows continuously with the `prayer` channel (§6).

### 2.13 Measurement loops

Named cross-sections used by the growth and transmission tests. Each is a plane
through the rest-pose body, restricted to one region (by triangle region, §2.7).
A loop is the set of skin points the plane cuts **at channel zero**, and it
moves with the skin: at any other channel sample the same points (the same
triangles at the same barycentric coordinates) are measured on the morphed
mesh. A plane fixed in space would sample a different ring of the body as the
skin grows past it (the pelvis skin moves down as it widens) and read that as
shrinkage; the loop cannot. "Width" is the extent of the loop along each listed
axis, measured separately; it is well-defined for any mesh. Planes are stated
relative to joints so that they survive `joint_offsets` (§10.3); in 1.0 the
numbers are as given in brackets.

| # | id | region | plane | width axes |
|---|---|---|---|---|
| 0 | neck | neck | y = neck.y + 0.040 (1.540) | x |
| 1 | shoulders | torso_upper | y = spine_03.y + 0.120 (1.440) | x |
| 2 | chest | torso_upper | y = spine_03.y (1.320) | x, z |
| 3 | waist | torso_lower | y = spine_01.y (1.060) | x, z |
| 4 | hips | pelvis | y = hips.y (0.960) | x, z |
| 5 | upper_arm_L | upper_arm_L | ⊥ to the upper arm at `upper_arm_L + 0.45·(lower_arm_L − upper_arm_L)` | +Z and `u × Z`, `u` the unit vector shoulder → elbow |
| 6 | forearm_L | forearm_L | ⊥ to the forearm at 50 % | +Z and `u × Z` |
| 7 | thigh_L | thigh_L | y = upper_leg_L.y − 0.190 (0.750) | x, z |
| 8 | calf_L | shin_L | y = lower_leg_L.y − 0.140 (0.360) | x, z |

Right-side loops mirror the left and are measured too; the tests report both.

### 2.14 Camp props

Props that are not equipment: the character's own pack, fire and bedroll. They
are `kind: "prop"` specs with `camp_prop` in place of `slot` (Appendix C), are
absent from the worn array (§9.3), and are rendered by camp state (§2.11). Each
is authored in its socket's frame with its ground contact or attachment point at
the origin.

| # | id | socket | depth | budget | envelope (socket space) |
|---|---|---|---|---|---|
| 0 | pack_worn | socket_pack | 3 | 800 | x ∈ [−0.20, 0.20], y ∈ [−0.25, 0.25], z ∈ [−0.25, 0.02] |
| 1 | pack_ground | socket_pack_ground | 0 | 800 | x, z ∈ [−0.25, 0.25], y ∈ [0, 0.45] |
| 2 | fire | socket_fire | 0 | 600 | x, z ∈ [−0.35, 0.35], y ∈ [0, 0.60] |
| 3 | bedroll | socket_bedroll | 0 | 400 | x ∈ [−0.40, 0.40], y ∈ [0, 0.15], z ∈ [−0.85, 0.85] |

The worn pack is **not rendered while the cape slot is occupied** (it is under
the cape; the drape chain passes through `socket_pack`) (T-OCC-04, **Decided**,
§13.14). Camp props are baked with every camp clip as part of the character's
sprite set (§9.5).

---

## 3. The body

The body is the decide-once asset. This section is written for whoever sculpts the
production body; the procedural reference body in `tools/character/` satisfies
every rule here and is the exemplar for each test.

### 3.0 Freeze

The production body is frozen by recording the SHA-256 of `base_body.glb` here
and as `BODY_SHA256` in `contract.py`. While the value is unset (1.0.0 ships the
procedural exemplar), T-BDY-05 is skipped; once set, T-BDY-05 fails if the built
body's hash differs. **No production garment is fitted before the hash is
recorded**; changing the frozen body afterwards is MAJOR (§10.1).

### 3.1 Mesh

- One glTF mesh, one primitive, triangles. **≤ 30 000 triangles** (T-BDY-01).
- **Closed and manifold**: every edge shared by exactly two triangles with
  opposite orientation, one connected component, outward winding (positive
  signed volume), no degenerate triangles (§1.5) (T-BDY-02).
- Fits the base figure of §1.2: crown at 1.800 ± 0.010, soles at 0.000 ± 0.003,
  and the nose (the vertex of maximum z in region `head`) at z > 0.06 (T-BDY-03,
  the facing check).
- Bilaterally symmetric about x = 0 within 3 mm, measured as the distance from
  each vertex to the nearest vertex of the mirrored mesh (T-BDY-04).
- Positions quantised per §1.5. UVs, if present, in [0, 1] on a single tile.
- No hair mesh in 1.0.

### 3.2 Skinning

- Every vertex weighted to at most four of the twenty-two deforming joints in
  §2.5; never to `cape_01..03` or `root` (T-SKN-01). Garments follow the same
  rule except that `hang_` pieces may weight to `cape_01..03` (§4.4.3).
- Weights are non-negative and sum to 1 within 1e-5 (T-SKN-02).

### 3.3 Regions

Regions come from §2.7, either explicitly through `_IR_REGION` or by derivation
from the dominant joint. Either way: each region is non-empty (T-REG-02), and the
`torso_upper` / `torso_lower` boundary lies at the waist: with `U` the minimum y
over `torso_upper` vertices with z > 0 and |x| ≤ 0.02, and `L` the maximum y over
`torso_lower` vertices with the same restriction, `1.10 ≤ L ≤ U ≤ 1.14`
(T-REG-03). The reference body sets the boundary at y = 1.120.

### 3.4 Shape keys and how they compose

#### 3.4.1 Storage

A shape key is a per-vertex delta from the rest mesh, stored as a glTF morph
target named per §2.4. Deltas are position-only; normals are recomputed from the
deformed mesh (tangent space is not shipped). Vertex normals, at rest and under
every key, are the normalised sum of incident face normals weighted by face area,
computed from the quantised positions.

#### 3.4.2 Composition

For a channel vector `c` with continuous weights `mu, ml, le`, the deformed rest
position of every vertex is

```
P(c) = P0 + Σ_k  w_k(c) · Δ_k
```

where `k` ranges over the keys present and `w_k` is the key's weight function from
§2.4. Skinning is applied *after* morphing, in the joint frames of §2.5 translated
by `Σ_k w_k(c) · o_{k,j}` (the `joint_offsets` of §10.3; every `o` is zero in
1.0). This is the glTF evaluation order and the only one this contract admits.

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
volume. The **volume of a region** `r` is
`V(r) = Σ_{t ∈ r} (1/6) · (v0 − j) · ((v1 − j) × (v2 − j))` over the region's
triangles, with `j` the rest position of the first joint listed for `r` in §2.7
(the same `j` at every channel sample). Each width band applies to every axis the
loop lists, separately.

- `ir_lean` changes the volume of the whole body and of every region by **no
  more than ±4 %**, and every §2.13 width by no more than ±5 % (T-KEY-03).
- `ir_mass_upper` at full weight increases the `chest` widths by **20–45 %**, the
  `shoulders` width by 8–30 % (the joints are frozen, so only the deltoids can
  widen it), the `upper_arm` widths by 30–70 %, and the `forearm` widths by
  20–60 % (T-KEY-04).
- `ir_mass_lower` at full weight increases the `thigh` widths by 20–45 % and the
  `calf` widths by 20–50 % (T-KEY-04).
- `hips` widths change by no more than 15 % under either mass key: hips are
  skeletal.
- Every §2.13 width is **monotone non-decreasing** (within 1 mm: a plane-section
  width on an 18 mm mesh moves by that much as the section ring shifts) in `mu` and in
  `ml` along the channel grid (T-KEY-05).

The bands are sized so that a body at the top of every band still clears its own
stance and armpits under the §8.9 exemptions (§13.17). They are identity-critical:
below them the growth arc does not read; above them the character stops being
the same person.

#### 3.4.6 The corrective keys

`ir_mass_upper_x_lean` is the residual between the true shape at
`(mu, le) = (1, 1)` (with `ml = 0`) and the linear sum `P0 + Δ_upper + Δ_lean`,
**taken on the corrective's support regions only**. `ir_mass_lower_x_lean` is
defined identically from the `(ml, le) = (1, 1)` corner with `mu = 0`, on
`ir_mass_lower`'s support. Its job is to move definition to where the enlarged
muscles actually are, and to undo any crease the two linear deltas produce
together.

A body author sculpts each corner as a whole shape (§11.3); the build derives the
corrective, zeroes it outside its support, reports the largest masked residual,
and **fails the build if that residual exceeds 5 mm** (the corner then disagrees
with the lean key where the corrective may not act). Nobody sculpts a corrective
by hand. T-KEY-02 is evaluated on the written keys.

The **masked residual** is what the zeroing leaves behind: the corner's
disagreement with `base + mass + lean` outside the corrective's support (and
in its feather), where the corrective may not act. Inside the support the
corrective is as large as the corner needs — the procedural reference, which
derives each corner by projecting the linearly composed shape onto the corner
level set along the composed shape's own normals, closes the armpit crease by
several centimetres at full upper mass and lean, and that is the corrective
doing its job, not an outlier. Nothing despikes, smooths or clamps it.

The 5 mm gate is about a sculpted corner: a sculpt that changes the body where
the corrective may not act cannot be represented, so the build fails rather
than silently alter it. A derived corner has no sculpt to disagree: what falls
outside the support is the growth field's own reach beyond the declared
regions — the same reach §3.4.4 masks off the mass key — and it is discarded
at the corner exactly as it is there. The reference build reports it
(`corrective_largest_masked_residual_m`, about 9 mm upper and 13 mm lower in
1.0.0) alongside the corrective's own largest magnitude
(`corrective_largest_magnitude_m`) in the primitive's `extras.ironroad`, and
fails only if the reach exceeds its 30 mm support feather, which would mean
the §2.4 support itself is wrong (§13.20).

#### 3.4.7 Well-formedness across the space

The **channel grid** is `{0, 0.5, 1}^G` over every geometry channel (twenty-seven
samples in 1.0). The **corners** are `{0, 1}^(G+P)` over every geometry and pose
channel plus the centre (seventeen samples in 1.0). At every grid sample the
morphed rest mesh MUST have (T-KEY-06):

- no self-intersecting triangle pairs, under the §8.9 rule;
- no inverted triangle: the angle between a triangle's morphed normal and its rest
  normal < 90°;
- every edge between 0.25× and 4× its rest length.

### 3.5 Height and joints do not change

Stature, limb lengths and joint positions are constant across every 1.0 channel
(§2.5). The mass keys grow the body outward from the bones. This is what lets one
animation set serve every body (§8.4) and one skeleton serve every garment.

### 3.6 Bearing

Bearing is a pose channel and has no shape key. Its pose layer is specified in
§8.5.

### 3.7 Weathering and definition in the material

Two material inputs are driven at render time and stored as `extras` on the body's
material: `ironroad.weathering ∈ [0,1]` and `ironroad.definition ∈ [0,1]` (equal
to `le`). Weathering drives skin tone from pallor to weathered **and** a
surface-detail mask (freckling and roughness), so its endpoints differ in
luminance and texture, not only in hue (invariant 20 of the world-map design;
**Decided**, §13.15). A body MUST NOT carry a shape key for either (T-KEY-01).

---

## 4. Garments and props

A **garment** is a mesh that binds to the body and deforms with it: head, cape,
body, legs, hands, feet. A **prop** is a rigid mesh mounted on a socket: neck,
ammunition, weapon, shield, ring, and the camp props of §2.14. Both are packaged
the same way.

### 4.1 Package

```
assets/character/specs/garments/<id>.spec.json     what to build         (authored)
assets/character/garments/<id>/
    <id>.source.glb          the artist's mesh     (authored)
    <id>.glb                 the bound asset       (built, committed)
    <id>.manifest.json       hashes                (built, committed)
```

Props use `assets/character/specs/props/<id>.spec.json` and
`assets/character/props/<id>/`. `<id>` is an identifier (§1.4) and is the item's
stable id in the game. The spec schema is Appendix C.

### 4.2 The source mesh

The source is what the artist makes. Rules:

- Canonical space (§1), fitted to the **base figure at channel zero** in its rest
  pose (§1.3). Nothing else: not a mid body, not a preferred physique (T-GAR-01).
- **Static.** No skin, no morph targets, no animation, no armature, no body mesh
  (Blender: export with Include → Selected Objects). Node transforms are
  permitted; the build applies them (T-GAR-01).
- One or more mesh nodes, each named by §4.3; the piece name is the glTF **node**
  name (in Blender, the Object name; the mesh datablock name is ignored). Nodes
  without a mesh are ignored after their transforms are applied to their children
  (T-GAR-02).
- **Clearance from the skin** (garments only; props may pass through the body):
  for every source vertex the binding offset `d` of §4.4.1 is ≥ −1 mm where the
  vertex's closest body triangle lies in a region the spec lists in `hides_body`,
  and ≥ +2 mm everywhere else (T-GAR-03). The second bound is the same clearance
  T-GAR-10 will require at every grid sample, so the source test reports it
  before the build does.
- Triangle budget per §2.8 / §2.14 for the whole item; no degenerate triangles
  (T-GAR-04).
- **Materials:** glTF 2.0 metallic-roughness only, no extensions; at most 4
  materials per garment and 2 per prop; textures embedded PNG ≤ 1024 × 1024,
  `baseColor`, `normal` and `metallicRoughness` only; vertex colours permitted;
  a material that carries a texture is used only by pieces that carry
  `TEXCOORD_0`, finite and one per vertex (the UV range is reported, and gated
  only for the body, §3.1); the built `.glb` ≤ 4 MB (T-GAR-14).
- Stays inside its slot envelope (§2.8) at every grid sample after binding
  (T-ENV-01).

### 4.3 Pieces and deformation modes

A garment is made of **pieces**. A piece is one mesh node in the source, and its
name declares how it deforms:

| prefix | mode | what happens to it | typical use |
|---|---|---|---|
| `soft_` | **soft** | every vertex follows the body surface it was fitted to, keeping its offset | cloth, leather, padding, a hood, a skirt |
| `rigid_` | **rigid** | the whole piece moves as one shell: a per-axis scale about its anchor, fitted to what the body under it did | a breastplate, a pauldron, a greave, a helmet bowl |
| `hang_` | **hang** | the part touching the body follows it like `soft`; the rest is carried by the drape chain and scaled with the collar | a cape |

Piece name grammar: `(soft|rigid|hang)_[a-z][a-z0-9_]*(_L|_R)?` (T-GAR-02).
Examples: `soft_tunic`, `rigid_breastplate`, `rigid_pauldron_L`, `hang_cape`.

In 1.x `hang_` pieces are permitted only in the `cape` slot (T-GAR-02 rejects them
elsewhere): the only drape chain hangs behind the torso. A skirt or tabard is
`soft` and therefore subject to the 6 cm rule; front and side drape chains are a
reserved MINOR addition (§10.3).

**This is the answer to "per-region, not per-item".** A brigandine is one garment
with a `soft_body` piece and several `rigid_plate_*` pieces. The leather deforms;
each plate scales and repositions with the leather under it, so plates never
stretch and never detach.

Every piece MAY be overridden in the spec's `pieces` table (Appendix C) for its
anchor joint, fit policy and binding regions; the defaults below are right for
almost everything.

### 4.4 How the build binds a garment

The build derives everything a garment needs from the body. Artists author only
the source and the spec. This is what makes a garment bind first time: there is
nothing to get wrong except the mesh.

#### 4.4.1 Surface binding

For every vertex `v` of every piece, find the closest point `q` on the base body
at channel zero: the search is exact over all body triangles (or over the
triangles of the piece's `bind_regions`, if the spec gives them); among
candidates whose distance is within 1e-9 m of the minimum, the lowest triangle
index wins. Record the triangle `t`, the barycentric coordinates `b`, the offset
`d = (v − q) · n(q)` along the interpolated body normal (§3.4.1), and the offset
vector `o = R_tᵀ · (v − q)` in the triangle's **local frame**
`R_t = [e1, e2, n_t]` with `e1 = normalise(v1 − v0)`, `n_t` the face normal and
`e2 = n_t × e1`. The tuple `(t, b, o)` is the vertex's **binding** and is fixed
for the life of the asset. `d` is used by the rules that need a signed distance.

The bound position under any channel vector `c` is

```
v(c) = q(c) + R_t(c) · o
```

where `q(c)` is the same barycentric point on the body morphed by §3.4.2 and
`R_t(c)` is the same triangle's frame after morphing. At `c = 0` this is `v`
exactly. This is a wrap deformer. It is evaluated **only to derive targets**:

- for each non-corrective body key `k`, at the body morphed by that key alone at
  weight 1: `Δ_k = v_k − v_0`;
- for each corrective, by the residual rule of §3.4.6 against the wrap of the body
  at that corner.

The build writes one morph target per body key, with the body key's name
(T-GAR-13). **At every other channel vector the garment is the §3.4.2 linear
composition of those targets** — that, not the wrap, is what the runtime, the
bake and every grid test evaluate. The composition equals the wrap at every key
corner; elsewhere it deviates by at most 5 mm at every grid sample (T-GAR-15). A
garment therefore **automatically gains a shape key for any channel the body
gains** (§10).

Soft-piece rule: `|d| ≤ 0.060 m` for every vertex (T-GAR-05). Cloth further from
the skin than 6 cm is not following the body and must be `hang` or `rigid`.

#### 4.4.2 Rigid fit

A rigid piece uses the same bindings to decide **what its shell would have done**,
then replaces that with a single affine transform.

1. The piece's **contact set** is its vertices with `|d| ≤ 0.060`; if fewer than
   8, the whole piece is the contact set and T-GAR-06 warns.
2. Its **anchor** is the joint with the greatest total transferred skin weight over
   the contact set (§4.4.4), unless the spec overrides it. A torso plate SHOULD
   be anchored at the joint at the *base* of the region it covers (`spine_02`
   for a breastplate over `torso_upper`): the plate pivots about its anchor
   under the bearing layer (§8.5), and a plate hung from a joint above its own
   centre swings its lower edge into the belly by about 2 cm at `b = 0`. A
   front plate also SHOULD end below the collarbone (about `y = 1.40` at rest),
   where the shoulders' 6° roll carries the skin forward into anything rigid.
3. For a key corner `c` (a single key at weight 1, or a corrective's corner),
   compute the wrapped positions `v(c)` of the contact set by §4.4.1, then fit a
   per-axis scale `s = (sx, sy, sz)` about the anchor `a` and a translation `t`
   that minimise `Σ |diag(s)·(v − a) + a + t − v(c)|²`. The problem separates:
   with `x = v − a` and `y = v(c) − a` per axis, `s_i = Σ(x_j − x̄)(y_j − ȳ) /
   Σ(x_j − x̄)²` and `t_i = ȳ − s_i·x̄`, solved in closed form in float64 (no
   LAPACK). Axes not in the fit policy are held at scale 1; an axis in the policy
   whose contact-set rest extent (`max − min` of `x_i`) is below **0.040 m** is
   held at scale 1 too, and T-GAR-06 reports it. Translation is always fitted on
   all three axes. `scale_uniform` solves the pooled one-parameter problem.
4. Apply that transform to **every** vertex of the piece and take
   `Δ_k = v_k − v_0` as for soft pieces; the corner residual rule applies.

Fit policies: `scale_xz` (default: width and depth grow, height does not — a
bigger chest makes a wider, deeper cuirass, not a taller one), `scale_xyz`,
`scale_x`, `scale_uniform`, `translate`. **The build never clamps.** A piece
whose fitted scale on any fitted axis lies outside **[0.8, 1.9]** at any key
corner fails T-GAR-07; the artist fixes the contact set or overrides the policy.

Because every rigid target is an affine transform of the piece, the piece keeps
its shape: T-GAR-08 asserts, per rigid piece and per target, that the target is
an affine transform of the rest piece (residual ≤ 0.5 mm) and that the anisotropy
over the fitted axes, `max(s)/min(s)`, is ≤ **1.50** — which is what "not wobbly"
means numerically, and admits the full §3.4.5 chest band with height held at 1.

#### 4.4.3 Hang

For every vertex of a hang piece define `λ = clamp((|d| − 0.060) / 0.100, 0, 1)`.
The piece's **collar fit** is the §4.4.2 affine with policy `scale_x` over the
vertices with `λ = 0`. Bound position: `v(c) = (1 − λ)·v_soft(c) + λ·v_affine(c)`,
where `v_soft` is §4.4.1 and `v_affine` the collar fit applied to `v`; targets
follow as in §4.4.1. Skin weights: `(1 − λ)·(soft weights per §4.4.4) + λ·(weight
1 to the chain joint)`, where the chain joint is the joint at the top of the
nearest segment among `[cape_01 → cape_02]`, `[cape_02 → cape_03]` and
`[cape_03 → cape_03 − (0, 0.32, 0)]`, then top four, renormalised.

#### 4.4.4 Skin weights

- Soft vertices: the barycentric interpolation of the body's weights at `q`,
  truncated to the four largest, then renormalised to sum 1.
- Rigid vertices: weight 1.0 to the anchor joint.
- Hang vertices: the λ-blend of §4.4.3.

The source never carries a skin (§4.2); the build's weights are the only weights.

#### 4.4.5 Build output

`<id>.glb` contains one mesh with one primitive per (piece, material), the skin,
one morph target per body key (named; T-GAR-13), and `extras.ironroad` recording
the contract version, the piece table with resolved anchors, fits and held axes,
the coverage measured (§4.5), the hidden vertex set (§4.6), the transmission
measured (§4.7), and the recorded result of the animation validity check
(§8.4).

### 4.5 Coverage

The spec declares what body regions the garment covers, in three grades:

| grade | meaning | measured fraction of the region's body vertices whose normal ray hits the garment within 0.15 m |
|---|---|---|
| `none` | region not covered | [0, 0.25) |
| `partial` | some of the region shows | [0.25, 0.90) |
| `full` | region hidden | [0.90, 1] |

Rays start at the body vertex along its stored vertex normal (§3.4.1); "the hit"
is the nearest garment intersection with `t > 0`, regardless of facing.
Undeclared regions are `none`. The build measures coverage on the source at
channel zero and the declaration MUST agree with the measurement (T-GAR-09).
Declared coverage is what the occlusion resolver (§5) uses; it is declared rather
than only measured so that a garment cannot silently change what it hides.

### 4.6 What a garment hides

- `hides_body`: regions of skin not drawn while the item is worn. Every id in
  `hides_body` MUST be declared `full` in `coverage`; every region declared
  `full` MUST be in `hides_body` or pass the clearance test at every grid sample
  (T-GAR-10).
- **Hidden vertex set.** For each `hides_body` region the build records the body
  vertices whose §4.5 ray hit the garment at channel zero; the union is
  `extras.ironroad.hidden_vertices`. A body triangle is not rendered iff all three
  vertices are hidden (§5.1). The uncovered remainder of a hidden region must pass
  clearance, so a neckline never opens a hole into the body.
- **Clearance.** For every covered body vertex (a `partial` region, or the
  unhidden remainder of a `full` region) whose ray hit the garment at channel
  zero, record the hit `(garment triangle, barycentric)`; at every grid sample
  require `(g(c) − p(c)) · n_body(c) ≥ 0.002 m`, where `g(c)` is that garment
  point after §4.4 and `p(c)`, `n_body(c)` the morphed body vertex and normal
  (T-GAR-10). A negative value is the body outside its garment. A rigid piece
  that scales less than the body under it fails here, which is the intended
  signal: add the region to `hides_body` or fit the piece.
- `occludes`: features from §2.9 the item hides. Only the slots §2.9 lists may
  declare a feature (T-GAR-11).

### 4.7 Transmission: armour must not hide the arc

Every garment vertex carries the region of its binding triangle `t` (§4.4.1) under
the §2.7 triangle rule. For garments in the `body` and `legs` slots the build
computes, at the `chest` loop for body and the `thigh` loops for legs:

```
T = (W_worn(c_max) − W_worn(c_0)) / (W_body(c_max) − W_body(c_0))
```

where `W_body` is the x extent of the loop's body section (§2.13) and `W_worn` is
the x extent of the union of (a) the loop's body section **excluding vertices in
the garment's hidden set** and (b) the section of garment triangles whose region
equals the loop's region, evaluated by the composed targets; `c_0` is channel
zero and `c_max` the relevant mass channel at 1000. A garment with no triangle in
the loop's region has `W_worn = W_body` and `T = 1`. A conforming garment has
`T ≥ TRANSMISSION_MIN` (T-GAR-12), a contract parameter whose default is **0.35**
(**Decided**, §13.13). Cloth on a `soft` piece transmits close to 1.0 by
construction; a `translate`-only plate over a hidden torso scores 0 and is
rejected. The spec MAY raise its own threshold; it MAY NOT lower it below the
parameter.

This is the enforceable form of the design's "full plate must not conceal it
entirely". Plate conceals *detail* (definition never shows through steel) and
transmits *bulk*; that is the concealment the design wants to be a real choice.

### 4.8 Props

A prop is authored in its socket's local frame (§2.6): the socket is the origin,
+Y and +Z as the table gives. A prop MUST carry no skin and no morph targets and
MUST stay inside its socket-space envelope (§2.8, §2.14) (T-PRP-01). The build
attaches it to the socket and copies it through with its metadata. A prop MAY
declare `occludes` where §2.9 allows. Props are not subject to T-GAR-03 (a grip
passes through the palm) nor to the self-intersection rule (§8.9).

Props do not respond to channels. A weapon is the same size in every hand, which
is true of weapons. From camp state `seated` onward the weapon and shield are not
rendered (§2.11), so T-ENV-02 evaluates props on clips 0–4 only.

### 4.9 Layering across slots

When two garments are worn together, each was fitted to the bare body, so they
can interpenetrate at shared regions (a tunic hem and a belt). Resolution is by
`hides_body` and the depth biases of §2.8; the contract does not fit garments to
garments. A garment SHOULD keep its hem and cuffs at least 5 mm above the skin so
the neighbouring slot's item reads through the bias (not tested; it is the one
place taste is required).

---

## 5. Occlusion resolution

Given a worn set `W` (at most one item per slot), the aura tier, the camp state,
and the body:

1. **Body hiding.** `H = ∪ hidden_vertices(i) for i ∈ W`. A body triangle whose
   three vertices are all in `H` is not rendered.
2. **Feature occlusion.** The halo is rendered only at aura tier 4, only when
   `W[head]` is empty, and only when no `i ∈ W` lists `halo` in `occludes`.
3. **Camp prop hiding.** `pack_worn` is not rendered when `W[cape]` is occupied.
   Weapon and shield are not rendered from camp state `seated` onward.
4. **Coverage report.** For the app and the compendium, the effective coverage of
   region `r` is the maximum grade declared by any worn item over `r`. This is
   informational; it drives no rendering.
5. **Depth.** Meshes are rendered with a z-buffer. Each item's surface is offset
   toward the camera by its slot's `depth` bias in millimetres (§2.8, §2.14); the
   body is at 0. Biases are strictly ordered for every pair of slots whose
   envelopes intersect (T-REG-05), so a coincident surface is always resolved by
   slot.
6. **Order among slots is not needed.** Everything above is set-valued; no rule
   depends on which slot was equipped first.

The resolver is a pure function `(W, tier, state) → (hidden vertices, halo
visible, hidden props)` and is implemented once, in
`ironroad_character.occlusion`, with test vectors (T-OCC-01..04).

---

## 6. Prayer: aura and halo

Prayer has no body expression. It is light, in five tiers (§2.12), and within a
tier it grows continuously with the prayer channel: `a = display(prayer) / 1000`
(§9.2). Sizes below are contract defaults marked as product parameters.

- **Pool** (all tiers): an ellipse on the ground at `socket_ground`, radii
  `(0.36, 0.48) × (1 + 0.5·a)` (minor along z, major along x; sized so a seated
  character at full lower mass still covers under half of it, §13.20). It is never
  smaller than `(0.36, 0.48)`, never hidden, and is the readability floor the
  product design requires. It is composited after the ground and every camp prop
  and before the body and worn items, so only the character's own silhouette can
  overlap it; at frame 0 of every §2.11 idle, at channel zero and at the corners,
  the character's projection onto the ground covers no more than 50 % of the pool
  standing (`idle_stand`, `idle_restless`) and no more than 60 % of it seated (a
  cross-legged sit is wide; the glow must still ring it)
  (T-AUR-01).
- **Rim**: the silhouette of the composed character — the body after §5 hiding
  plus every worn item — outlined, intensity `a`.
- **Motes**: `12 + 48·a` particles within the character's bounding volume; under
  Reduce Motion a static distribution fixed by the appearance key, so tier 2
  differs from tier 1 in a still frame.
- **Cast**: light on the ground within `0.45 + 0.50·a` m of `socket_ground`
  (never beyond 0.95 m, inside §1.6).
- **Halo**: a **flat disc billboard**, radius **0.26 m**, centred on
  `socket_halo`, always facing the camera, drawn **before** the character with
  the depth test on (so it sits behind the head). A three-dimensional torus is
  not permitted (§13.6).

The halo is hidden by §5 step 2 and by nothing else. Every layer follows
*current* prayer level (it is a mirror), so it is derived from the channel input
of §9 and never stored.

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
quaternion with `w ≥ 0`, `LINEAR` interpolation. `root` may additionally carry a
translation channel along z (locomotion) and `hips` one along y (camp and locomotion clips)
(§2.10); no other joint carries translation or scale (T-ANM-01).

A clip's rotation for joint `j` at frame `f` is

```
q_j(f) = W_p(f)⁻¹ · W_j(f)
```

the rotation carrying the parent's posed frame to the joint's posed frame
(`W_p = I` for `root`). At rest every `W` is the identity, so `q_j(rest) = I`, and
because rest frames coincide with the canonical axes a knee bend is a rotation
about the thigh's +X. This is the glTF local rotation and it needs no bone-roll
convention. Products use the column-vector convention of §1.1; a factor to the
right of `q_clip` in §8.6 acts in the joint's own posed frame.

**Importing from a DCC.** A tool that exports its own rest orientations (Blender
gives every bone a Y-along-bone frame) is imported by the build with: for each
joint `j` and frame `f`, `D_j(f) = W'_j(f) · R_j⁻¹` (the world delta from the
tool's rest, `W'` the tool's posed world rotation and `R` its rest world
rotation); the committed rotation is `q_j(f) = D_p(j)(f)⁻¹ · D_j(f)`, with the
parent term the identity for `root`. Equivalently, from the tool's local
rotations `L'_j`: `q_j(f) = R_p · L'_j(f) · L'_j(rest)⁻¹ · R_p⁻¹`.
`ironroad_character.animation.import_clip` implements this. The committed clip
never depends on the tool's conventions.

### 8.2 Clip rules

- **Frame counts** are exactly those of §2.10 (T-ANM-01).
- **Loops** close: for every joint, the angular step from the last frame to frame
  0 is at most twice that joint's median per-frame step over the clip, plus 2°
  (T-ANM-02).
- **Once clips** chain per §2.11: each enter clip starts within 2° per joint of
  `idle_<after>` frame 0 and ends within 2° of `idle_<state>` frame 0; each rise
  clip from `idle_<state>` frame 0 to `idle_stand` frame 0 (T-ANM-03). The player
  crossfades over 0.2 s from wherever a loop is into a once clip's first frame.
- **Contact markers** mean something (T-ANM-04): at `contact_L` (frame 0)
  `foot_L` is at its lowest height in the cycle (within 5 mm) and at its greatest
  z relative to `root` (within 2 frames); at `passing_L` (frame 8) `foot_L` is the
  stance foot — `foot_L.z − root.z` falls through zero (within 2 frames; the
  swinging foot's rise through zero is the other crossing and does not count) —
  and `foot_R` is at its greatest height (within 2 frames); likewise `contact_R`
  and `passing_R` with the feet swapped. From its contact to the other foot's, the
  stance foot keeps its place on the road: `foot.z` with the root motion added
  stays within 5 mm, for the three clips and for every §8.3 mixture of them.
- **Camp markers** (T-ANM-12): at `pack_down` and `pack_up` a hand joint is
  within 0.45 m of `socket_pack_ground`; at `fire_on` and `fire_out` within
  0.45 m of `socket_fire`; at `bedroll_out` and `bedroll_in` within 0.55 m of
  `socket_bedroll` (sockets follow `root`, so its translation counts). A
  gesture toward the prop is what the pixel art needs; a grasp is not.
- **Ground**: no joint goes below y = −0.01 in any frame of any clip
  (T-ANM-05); a seated `hips` sits at about 0.21 m.
- **Range**: no joint rotates more than 175° from rest (T-ANM-06).
- **Facing**: in every frame of every clip the world-space +Z axis of the `head`
  joint has a positive z component — the character never turns its face toward
  the camera behind it (T-ANM-10; the design's "never looks at camera").
- **Reserved joints**: clips MUST NOT key `cape_01..03` (T-ANM-09); they are
  driven procedurally (§8.7).

### 8.3 Gait: additive variants

`walk` is the base cycle. `walk_heavy` and `walk_light` are authored as complete
cycles on the same 32 frames with the same markers; the build stores them as
authored and also derives their **additive deltas** against `walk`:

```
δ_variant(j, f) = q_walk(j, f)⁻¹ · q_variant(j, f)        normalised to w ≥ 0
```

At runtime the locomotion pose is

```
q(j, f) = q_walk(j, f) · slerp(I, δ_heavy(j, f), w_heavy) · slerp(I, δ_light(j, f), w_light)
w_heavy = (6·mu + 4·ml) / 10
w_light = le · (1 − w_heavy)
Z       = Z_walk + w_heavy · (Z_heavy − Z_walk) + w_light · (Z_light − Z_walk)
hips.y  = the same mixture of the three clips' `hips` translations
```

with `slerp` taking the shortest arc. A heavy character covers less ground per
cycle at the same cadence. This is the design's "gait varies with training": the
heavy walk carries weight through the hips and shortens the stride and the swing of
the arms; the light walk lengthens both.

**A weapon in hand.** While the weapon slot is filled, the arm that carries it does
not swing in `walk`: these turns stand in for `q_walk` and its deltas on the three
joints, about +X first, then +Y, then +Z. Every layer still composes on top.

| joint | +X | +Y | +Z |
|---|---|---|---|
| upper_arm_R | 0 | 0 | 12 |
| lower_arm_R | −3 | 62 | 17 |
| hand_R | 29 | 26 | 7 |

The forearm points ahead and down, and the weapon stands nearly upright, leaning a
little out and forward, so that a heavy body's clearance does not bring it to the
head.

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
- the **validity test** (T-ANM-07). The **posed configuration** it evaluates is
  the §8.6 composition with: gait weights from the sample's `(mu, ml, le)` per
  §8.3 (`walk` is tested as that blend; `walk_heavy` and `walk_light` are not
  tested on their own); bearing at the sample's `b`; clearance at the sample's
  `mu, ml`; `cape_01..03` at the identity; `root` translation zeroed. Samples are
  the corners of §3.4.7. Frames are `{0, last, every eighth, every marker}` of
  every clip. The **suite** tests the bare body over that matrix. **Garments**
  are tested over the same matrix, against the body with their hidden triangles
  excluded and with their own pieces included, once, by `build`/`validate` of
  that garment; the garment manifest records `conformance.T-ANM-07 = "pass"`
  together with the hashes of `clips.glb` and `base_body.glb` in `inputs`, so
  T-MAN-01 fails the recorded pass when either changes. T-ENV-02 samples the same
  configurations.

A clip that fails at a corner is fixed by editing the clip, the clearance angles,
or the clip's `contact_pairs` (§8.9), never by constraining the body. The suite's
body run SHOULD complete in 20 minutes and a garment build in 30 minutes on the
reference machine.

### 8.5 Bearing layer

Bearing is a pose channel. With `b` the continuous bearing weight, the additive
layer applies to each listed joint a rotation about the given axis of
`degrees × (1 − b)`:

| joint | axis | degrees at b = 0 |
|---|---|---|
| spine_01 | +X | 4 |
| spine_02 | +X | 3 |
| spine_03 | +X | 2 |
| neck | +X | −3 |
| head | +X | −4 |
| shoulder_L | +Y | −6 |
| shoulder_R | +Y | 6 |

At `b = 1` the layer is the identity and the character stands as authored. At
`b = 0` the spine rounds a little, the head comes up to keep looking down the
road, and the shoulders roll in. **Decided:** the `b = 0` pose is unpractised,
not slumped — the level-1 character must read as eager, not as a before-photo
(§13.18): the eye line drops no more than 0.03 m and the head joint moves
0.03–0.08 m further along +Z at `b = 0` than at `b = 1` in `idle_stand` frame 0
(T-ANM-08).

### 8.6 Clearance layer, camp props and Reduce Motion

The clearance layer is additive, scaled by the mass channels:

| joint | axis | degrees at channel 1000 | scaled by |
|---|---|---|---|
| upper_arm_L | +Z | 10 | mu |
| upper_arm_R | +Z | −10 | mu |
| upper_leg_L | +Z | 4 | ml |
| upper_leg_R | +Z | −4 | ml |

Layers compose in this order, all in joint-local space:
`q = q_clip · q_gait · q_bearing · q_clearance`.

**Camp props** (§2.14) are shown by state per §2.11 and change at the marker
frames of §2.10: before the marker the props of the state being left are shown,
from it those of the state being entered. A prop is never carried between
sockets; the once clip is authored so the hand is at the socket on the marker
frame (T-ANM-12). At a campfire node of the world contract the node's fire and
bedroll stand on the same points, and the character's own are suppressed there.

**Reduce Motion.** The player pins `idle_stand` frame 0 (with the bearing and
clearance layers, which are poses, not motion), applies camp states as their
idle's frame 0 without transitions, holds `cape_01..03` at rest, renders the
motes as a static distribution, places the character at its destination without
the walk cycle, and does not play the pet's lead.

### 8.7 The drape chain

`cape_01..03` are driven procedurally by the player: each link rotates about +X
(swing; positive is away from the back) and about +Z (sway), with the chain's
cumulative swing within **[−3°, +45°]** and cumulative sway within **±20°**,
following root acceleration and a sinusoid locked to the walk phase. The driver
is a runtime concern; the contract fixes only the joint names, their rest
positions, the limits and the rule that clips never key them. Every hang garment
is tested at the corners with the chain at rest and at the four cumulative limit
combinations (distributed equally over the links) on `idle_stand` frame 0 and
`walk` frames 0, 8, 16, 24 (T-ANM-11), which is what makes "valid under any
in-limit driver" true.

### 8.8 The pet

The pet follows the trail of `root`: its anchor is the point 0.90 m back along
the path the character has walked, offset 0.35 m to the character's left, and at
rest it stands on `socket_pet`. The pet is the app's **active pet** (the app spec:
"one can be set active"); the anchor is empty when none is set (**Decided**,
§13.19). Its camp state mirrors the character's (§2.11) and on the return it
rises **0.4 s before** the character's `rise_*` begins. The pet's own rig is a
separate contract (reserved prefix `pet_`); this one fixes the anchor, the lag,
the offset and the state mirror so that the character and the pet can be baked
separately and composited.

### 8.9 The self-intersection rule

Given a set of posed triangle meshes — the body after §5 hiding, plus every worn
garment — a pair of intersecting triangles is a **violation** unless one of the
following holds. A garment triangle **takes the region of its binding** (§4.4)
and is judged as that skin throughout: rules 1, 2 and 5 read "belongs to the
body" as "belongs to the body, or is a garment triangle bound to that region",
and every joint position is the *posed* one.

1. **Adjacent body regions near their joint.** Both triangles belong to the body;
   their regions are adjacent in §2.7, or equal; and the midpoint of the
   intersection segment lies within `r` of the posed position of a joint the two
   regions share — for equal regions any joint that derives the region; for
   adjacent pairs the shared joint is `head` for head/neck, `neck` for
   neck/torso_upper, `spine_02` for torso_upper/torso_lower, `spine_01` for
   torso_lower/pelvis, the `upper_arm_*` joint for torso_upper/upper_arm_*, and
   the child region's joint otherwise. `r = 0.25 m` for the torso_upper/upper_arm
   pairs and `0.08 m` otherwise.
2. **Stance pairs.** Both belong to the body, the regions are `{thigh_L, thigh_R}`
   within 0.30 m of `hips`, or `{shin_L, shin_R}` within 0.20 m of either
   `lower_leg_*` joint.
3. **Declared contact.** The clip declares the region pair (or the equal region)
   in `contact_pairs` in `clips.spec.json` (Appendix B); declared pairs are
   intentional contact — a cross-legged sit rests each foot under the opposite
   leg — and are reported, not failed. The reference clips declare, for clips
   5–16, `{shin_L, shin_R}`, `{foot_L, foot_R}`, `{thigh_L, shin_L}`, `{thigh_R, shin_R}`,
   `{foot_L, thigh_R}`, `{foot_R, thigh_L}`,
   `{foot_L, shin_R}`, `{foot_R, shin_L}`, `{hand_L, thigh_L}`, `{hand_R, thigh_R}`,
   `{torso_lower, thigh_L}`, `{torso_lower, thigh_R}`, `{torso_upper, thigh_L}`,
   `{torso_upper, thigh_R}`, `{forearm_L, thigh_L}`, `{forearm_R, thigh_R}`,
   `{hand_L, shin_L}`, `{hand_R, shin_R}`, `{pelvis, shin_L}`, `{pelvis, shin_R}`,
   `{pelvis, torso_lower}` — a cross-legged sit rests the trunk and forearms on
   the thighs and the hands on the shins, crosses the shins against the pelvis,
   folds each calf against its own hamstring beyond the knee radius and the
   trunk onto the pelvis on the way up, and the feet cross each other on the
   way down.
4. **Grazing.** The total length of intersection segments for the pair's region
   pair (garment pieces take the region of their binding) is ≤ 0.05 m over the
   whole configuration.
5. **Own-region creases of the seated body.** In clips 5–16 (the camp states)
   both triangles belong to the body and to the *same* region. A linear-blend
   skin folds a region against itself where a joint flexes deeply — the thigh
   at the knee, the belly at the hips, the chest at the shoulders of a
   cross-legged sit — and the body carries no pose-space corrective (§3.4.6's
   correctives are keyed to the mass channels). A garment triangle bound to
   that region follows the skin into the same fold and is the same crease.
   Such creases are counted and reported per clip, not failed. Every
   cross-region pair is held to rules 1–4 unchanged, in the camp clips as
   elsewhere.

Triangles from two *different* worn items are not tested against each other
(§4.9); pairs from the same worn item are not tested either (plates over
leather are layered by construction). Garment-against-body pairs are tested,
with hidden body triangles excluded; the body's own pairs are the body's row
(T-ANM-07 "body (suite)"), not re-tested for every garment. Props are not
tested. Coplanar touching (shared edge or vertex only) is not an intersection.

---

## 9. Determinism and replay

The character's appearance is a pure function. There is no stored appearance
state anywhere: not on the server, not on the phone, not in a sprite cache's
name. Everything below is integer arithmetic or a hash of integers.

### 9.1 Levels to channels

Input: the fifteen current levels, integers in [1, 99], from the projection the
app already computes over the append-only ledger. Output: the six channels. `//`
is floor division throughout; every operand below is non-negative, so truncating
division gives the same result.

```
u(s)        = ((level(s) − 1) × 1000) // 98            // 0 at level 1, 1000 at 99
mean(S)     = (Σ_{s∈S} u(s)) // |S|

mass_upper  = mean({chest, back, shoulders, biceps, triceps, forearms})
mass_lower  = mean({quads, hamstrings, glutes, calves})
lean        = mean({endurance, conditioning})
bearing     = mean({core, flexibility})
weathering  = u(endurance)
prayer      = u(prayer)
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
`(474, 167, 525, 295, 704, 1000)` and axes mass 351, leanness 525, proportion 653,
bearing 295, weathering 704. These are golden vectors (T-DET-01).

The aura tier is the §2.12 band containing the current prayer level.

### 9.2 Display quantisation

Before use, each channel is quantised to the **display step** of 25:

```
display(c) = (c // 25) × 25           // 41 values: 0, 25, …, 1000
```

so that an appearance changes at most every 2.45 levels of the mean skill and a
sprite cache is reused across sessions that do not move the body visibly. The
step is a contract constant; changing it bumps the key schema (§9.3).

### 9.3 The appearance key

```
key = lowercase_hex( SHA-256( canonical_json({
    "key_schema": 1,
    "channels": [display(mass_upper), display(mass_lower), display(lean),
                 display(bearing), display(weathering), display(prayer)],
    "worn":     [item id or null, for each slot in §2.8 order],
    "aura":     tier
}) ) )
```

`canonical_json` is JSON with object keys sorted by byte value, separators `,`
and `:` with no whitespace, no trailing newline, integers in decimal, strings
unescaped ASCII (ids are §1.4 identifiers), the literal `null` for an empty slot,
UTF-8. The key is the lowercase hexadecimal digest (64 characters). `key_schema`
is an integer bumped only when a field is added to the key or the display step
changes (both MINOR); a PATCH never changes any key.

The key names **player state**: two players with the same levels and gear have
the same key; one player's key changes exactly when the ledger projection moves a
display channel, their loadout, their aura tier, or the key schema. Golden
vectors in T-DET-02 and Appendix A.

### 9.4 Byte determinism of assets

- Positions and deltas are quantised to 0.1 mm before writing (§1.5), half away
  from zero. The build calls no LAPACK routine; the §4.4.2 fit is separable per
  axis and is solved in closed form in float64.
- The build uses no randomness, no timestamps, and no iteration over unordered
  containers.
- Byte identity is guaranteed for the platform tuple recorded in the manifest
  (§11.5): building twice from a clean state on that platform yields identical
  files (T-DET-03). Across platforms it is a SHOULD: quantisation absorbs almost
  every last-bit difference, and a mismatch on another platform means "rebuild
  there and compare previews", not "the asset is wrong".

### 9.5 The bake is per appearance key

A pre-baked grid is impossible, and this contract says so rather than letting
someone discover it. The registry's clips total 1 541 frames. Even a coarse grid
of 5 × 5 × 3 × 3 body samples at 8 yaws is 225 × 8 × 1 541 ≈ 2.8 million sprites
**per garment**. Therefore:

- A bake takes an **appearance key** and a **bake profile** (§11.4) and renders
  the composed character — body morphed by the key's channels, worn items bound
  by §4, occlusion by §5, aura by §6, camp props by §2.14 for the camp clips —
  for the profile's yaws and frames: on the order of 12 300 sprites per key at
  8 yaws, which a phone or the server produces in seconds. Mirrored yaws are not
  permitted: the rig is asymmetric (the weapon is in the right hand) and a
  mirrored walk frame is half a cycle out of phase.
- A bake is identified by

  ```
  bake_id = lowercase_hex( SHA-256( key ‖ sha256(profile file)
            ‖ fingerprint(base_body.manifest.json) ‖ fingerprint(clips.manifest.json)
            ‖ fingerprint(<id>.manifest.json) for each non-null entry of worn, in slot order
            ‖ fingerprint(<camp prop>.manifest.json) for each §2.14 prop, in order ) )
  ```

  the hex strings concatenated without separators (T-DET-05). The bake output is
  cached by `bake_id` and regenerated when it changes and never otherwise, so a
  rebuilt garment or a changed profile can never serve a stale sprite.
- Two bakes of the same `bake_id` by the same renderer build SHOULD be
  byte-identical. Bakes from different renderers are interchangeable and never
  compared by hash; no manifest hashes sprite bytes. The renderer is not
  specified; its inputs are.

This is why every rule above is a rule about the 3D assets and none is a rule
about pixels: the pixels are a function of the assets and the key.

### 9.6 Camp state from the ledger

```
idle_days = max(0, floor((now − last_session_end) / 86 400))     // 0 with no session
state     = the state with the greatest threshold ≤ idle_days      (§2.11)
```

`last_session_end` comes from the ledger; `now` from the same clock the app uses
for grace periods. The pause toggle's effect on `idle_days` is the app's decision
(the product design leaves it open); the contract consumes `idle_days` and
nothing else.

**Transitions.** Let `s` be the displayed state and `s′` the new one (§2.11
ordinals). If `s′ > s`: play the enter clip of each state `s+1 … s′` in order (the
crossfade for `restless`), chained directly with no intermediate idle, which
T-ANM-03 makes seamless. If `s′ < s`: play `s`'s rise clip (the crossfade for
`restless`; nothing for `standing`), then, if `s′ > standing`, descend from
`standing` as above. The pet's 0.4 s lead (§8.8) applies only when `s′ < s`. On
the first frame of a render session the current state's idle is applied directly
at frame 0 with no transition; once clips play only for a state change observed
while rendering (the clock crossing a threshold, or a replayed session moving
`last_session_end`). The player remembers the last displayed state as a UI
convenience; it is not appearance state. Vectors in T-DET-04.

---

## 10. Versioning and forward compatibility

### 10.1 Version numbers

The contract carries a semantic version. Every asset, spec and manifest records
the contract version it was built against.

| bump | when | what happens to existing assets |
|---|---|---|
| PATCH | a clarification; a tolerance loosened; a test bug fixed that rejects no committed asset | nothing; they remain valid; no appearance key changes |
| MINOR | a registry gains an entry (a channel, a shape key, a deforming joint with its region and shared-joint row, a socket, a slot, a clip, a state, a feature, a tier, a loop, a camp prop); the display step or key schema changes; a tolerance tightened, or a test fix that rejects a committed asset; an entry deprecated | sources are untouched; every built output is **rebuilt** and re-validated in the same change; manifests are re-pinned; an asset that cannot pass is re-authored or deprecated (T-CMP-01) |
| MAJOR | anything renamed, removed, reordered or given a new meaning; a region added or split; a channel-zero joint position changed; the rest pose changed; the frozen body's rest surface or any required key delta changed (§3.0); a skill or axis appended that changes an existing channel's derivation | every asset is re-authored; this is the "every garment breaks at once" event the contract exists to prevent |

Sources authored against `1.a` build and validate under every `1.b`, `b ≥ a`
(T-CMP-01, a fixture garment committed under 1.0.0); built outputs are rebuilt on
every MINOR.

### 10.2 Registry rules

Registries (§2) are **append-only**. An entry is never renamed, reordered or
deleted. An entry no longer wanted is flagged `deprecated` and keeps its ordinal:
it remains in every registry, every serialised structure and every exact-set
test — the body still ships a deprecated key (zero weight function), `clips.glb`
still carries a deprecated clip, a deprecated slot still serialises `null`. New
specs MUST NOT reference a deprecated entry (T-REG-01 warns). Each released
registry set is frozen as `tools/character/ironroad_character/snapshots/
contract_<version>.json`, and every entry of every prior snapshot MUST exist in
the current registry with the same name and ordinal (T-REG-04).

The `_IR_REGION` attribute, the appearance key's channel and slot arrays, and the
bake cache all serialise ordinals, which is why order is contract.

### 10.3 Reserved extension points

- **A sixth growth channel.** Append to §2.3 with a type. If `geometry`: append
  its key(s) to §2.4 with a weight function and support; the sculpted body's
  source gains the key (the channel-zero body is unchanged, T-BDY-03); every
  garment gains it on its next build with no source edit (§4.4.1); the grid and
  corners grow automatically (§3.4.7) and every grid/corner test is re-run on
  every committed asset in the same MINOR. A new key composes linearly with every
  existing key; a corrective against an existing key exists only if the MINOR
  appends it, named `ir_<new>_x_<old>`, with the §3.4.6 residual rule at its
  corner and a `src_corner_<new>_<old>` source shape. If `pose`: append a layer
  like §8.5. If `material` or `light`: append an input like §3.7 or §6. All MINOR.
- **A twelfth slot.** Append to §2.8 with kind, sockets, silhouette, a depth
  distinct from every slot whose envelope it intersects (T-REG-05), budget and
  envelope; append its socket(s) to §2.6; state in §2.9 which features it may
  occlude; state whether §4.7 applies and at which loop. A slot MUST NOT use a
  §2.14 socket; if its envelope contains `socket_pack`, the §2.14 row for
  `pack_worn` MUST state that an item in the new slot replaces it. Existing
  loadouts serialise `null` for it; the key schema bumps. MINOR.
- **Joint offsets.** A key MAY, in a future MINOR, carry per-joint translations at
  full weight, authored in the body spec's `joint_offsets` block (Appendix B) and
  copied into `extras.ironroad`; skinning applies `Σ_k w_k(c)·o_{k,j}` (§3.4.2);
  sockets follow their joints. A MINOR that adds a joint-moving channel MUST
  widen every §2.8 envelope and the §1.6 render volume by the maximum offset
  before rebuilding (widening is a loosened tolerance); loops are joint-relative
  already (§2.13). Such a channel MUST pass T-ANM-07 like any other.
- **In-between keys** (§3.4.3) are already defined so they can appear without a
  bump.
- **Front and side drape chains** (`skirt_F_01..`, `skirt_L/R_01..` under `hips`)
  for hang skirts and tabards: append the joints and let a hang piece select its
  chain by anchor. MINOR.
- **Hair.** A separate skinned mesh `assets/character/body/hair.glb`, built by
  §4.4 as a head-slot garment with empty declarations and rendered as a §2.9
  feature `hair` that head and cape items may occlude. MINOR when appended.
- **Pet rig.** Reserved prefix `pet_` for joints and clips.

### 10.4 What is deliberately not extensible

The canonical space (§1.1), the rest pose (§1.3), the base figure's height and
channel-zero joint positions (§1.2, §2.5), the identifier grammar (§1.4) and the
interchange format (§1.5). Changing any of these is a new contract, not a new
version.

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
    ironroad_character/                the package (build, validate, contract data, snapshots/)
    tests/                             the conformance suite (pytest) and compat fixtures
assets/character/
    specs/
        body/base_body.spec.json
        clips/clips.spec.json
        garments/<id>.spec.json
        props/<id>.spec.json           equipment props and camp props
    body/
        base_body.glb                  built body
        base_body.manifest.json
        clips.glb                      built clip set
        clips.manifest.json
    garments/<id>/                     <id>.source.glb, <id>.glb, <id>.manifest.json
    props/<id>/                        <id>.source.glb, <id>.glb, <id>.manifest.json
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

Order: body, then clips, then garments and props; garments read the built body
and the built clips. For a sculpted body the spec names a source `.glb` carrying
keys `ir_mass_upper`, `ir_mass_lower`, `ir_lean` and the two **corner shapes**
`src_corner_upper_lean` and `src_corner_lower_lean` (the whole body at each
corner), from which the build derives the correctives (§3.4.6); the `ir_` prefix
rule and T-KEY-01 apply to built bodies, not sources. The reference body is
procedural and needs no source.

A sculpted source carries one mesh primitive; a skin on the §2.5 joints at the
registry's rest positions (within 2 mm and 0.5°) with at most four influences
per vertex; the five targets above; optionally `_IR_REGION` (else regions
derive from the dominant joint, §2.7); and optionally `TEXCOORD_0` with
textures (§13.21). The build keeps a sculpted key exactly as authored inside
its support and its feather, zeroes it beyond the feather, reports the largest
magnitude removed, and fails past 5 mm; it derives each corrective from its
corner shape by the same rule (§3.4.6) and never smooths, repairs or projects
a sculpt. A source that fails §3.4.7 is returned to the artist with T-KEY-06's
finding (§13.22).

`build` always ends by running `validate` on what it wrote and fails if the
asset does not conform; an asset that fails validation is never committed.

### 11.4 Bake profile

A JSON file naming: the yaws (degrees), the elevation, pixels per metre, the
frames to render per clip (all, or a stride), and whether Reduce Motion applies.
The canvas size is derived from the §1.6 render volume and the pixels-per-metre,
so no profile can crop a conforming asset. Schema in Appendix E. No profile is
shipped by this contract; the journey view's is a product decision.

### 11.5 Manifest

```json
{
  "contract": "1.0.0",
  "kind": "garment",
  "spec": {"path": "...", "sha256": "..."},
  "inputs":  [{"path": "...", "sha256": "..."}],
  "outputs": [{"path": "...", "sha256": "..."}],
  "previews": ["..."],
  "conformance": {"T-ANM-07": "pass"},
  "toolchain": {"python": "3.11", "numpy": "2.4.6", "scipy": "1.17.1", "scikit-image": "0.26.0",
                "platform": {"os": "darwin", "arch": "arm64", "blas": "accelerate"}},
  "fingerprint": "..."
}
```

`inputs` always includes the spec (exactly once; the `spec` field is a
convenience copy), every source file, `tools/character/requirements.txt`, every
module of `ironroad_character` (so a builder change invalidates every asset it
built, which is the point), and — for garments, props and clips — the built body
`base_body.glb`; for garments and props also `clips.glb`. Paths are
repository-relative POSIX paths. `fingerprint` is the lowercase-hex SHA-256 of
the UTF-8 concatenation, without separators, of the lowercase-hex `sha256`
values of every `inputs` entry, ordered by the byte-wise ordering of their paths,
followed by the canonical JSON of the `toolchain` block. `outputs` do not enter
the fingerprint. Previews are listed by path only, carry no hash, and are for
people, not for the fingerprint.

The test suite recomputes every hash from disk and fails on any difference
(T-MAN-01). T-MAN-02 fails unless the installed toolchain equals the pin and the
pin equals the `toolchain` block of every manifest (packages on exact version,
Python on major.minor), because a different numpy is a different builder.

### 11.6 Toolchain

Python 3.11, numpy, scipy, scikit-image and pytest at the exact versions in
`tools/character/requirements.txt`. The build imports nothing else: the packages
those pull in transitively are never imported by any module of
`ironroad_character` (T-MAN-02 checks the import graph). Blender is not required
by any step (§13.1). Install with `uv venv && uv pip install -r
tools/character/requirements.txt` or the equivalent.

---

## 12. Conformance tests

Every MUST above names one of these. The suite is `tools/character/tests/` and
each id is a pytest node. "Grid" and "corners" are the samples of §3.4.7;
"sampled frames" the frames of §8.4; "posed configuration" the composition of
§8.4.

| id | subject | checks | threshold |
|---|---|---|---|
| T-REG-01 | contract.py | registries and constants in this document match the code; names unique per registry; `PhoneWornSlot` order; new specs reference no deprecated entry | exact |
| T-REG-02 | body | region derivation; every region non-empty | — |
| T-REG-03 | body | torso upper/lower boundary | 1.10 ≤ L ≤ U ≤ 1.14 |
| T-REG-04 | snapshots | every prior snapshot entry present with the same name and ordinal | exact |
| T-REG-05 | §2.8, §2.14 | depth biases distinct and ordered for intersecting envelopes; socket-space envelopes inside the render volume at rest and under clearance | exact |
| T-SKL-01 | skeleton | joint names and parents are exactly §2.5 | exact |
| T-SKL-02 | skeleton | rest positions; rest orientations identity | ±2 mm, ±0.1° |
| T-SKL-03 | skeleton | sockets present, positions, axes | ±2 mm, ±0.5° |
| T-BDY-01 | body | triangle count | ≤ 30 000 |
| T-BDY-02 | body | closed, manifold, one component, outward, no degenerate triangles | exact |
| T-BDY-03 | body | crown, soles, facing | ±10 mm, ±3 mm, z > 0.06 |
| T-BDY-04 | body | mirror symmetry | ≤ 3 mm |
| T-BDY-05 | body | hash equals `BODY_SHA256` when set | exact |
| T-SKN-01 | body, garment | ≤ 4 influences; deforming joints only (hang pieces may add `cape_*`) | exact |
| T-SKN-02 | body, garment | weights normalised | 1e-5 |
| T-KEY-01 | body | key set exact; no pose/material/light keys | exact |
| T-KEY-02 | body | support (including derived correctives) | < 0.5 mm outside |
| T-KEY-03 | body | lean is volume- and width-neutral | ±4 %, ±5 % |
| T-KEY-04 | body | growth magnitudes per axis | §3.4.5 bands |
| T-KEY-05 | body | widths monotone in mu, ml | within 1 mm, grid |
| T-KEY-06 | body | no self-intersection, inversion, stretch at grid | §3.4.7 |
| T-ENV-01 | garment | inside slot envelope | grid |
| T-ENV-02 | body, garment, prop (clips 0–4), aura | inside render volume, root zeroed | corners × sampled frames |
| T-GAR-01 | garment source | canonical, static, no skin/morphs/armature/body | — |
| T-GAR-02 | garment source | piece naming; hang only in cape | grammar |
| T-GAR-03 | garment source | clearance from the skin | ≥ −1 mm hidden, ≥ +2 mm elsewhere |
| T-GAR-04 | garment source | triangle budget; no degenerate triangles | §2.8 |
| T-GAR-05 | garment | soft offsets | ≤ 0.060 m |
| T-GAR-06 | garment | rigid contact set size; held axes (warns) | ≥ 8; extent ≥ 0.040 |
| T-GAR-07 | garment | fitted rigid scales at key corners | [0.8, 1.9] |
| T-GAR-08 | garment | rigid targets affine; anisotropy over fitted axes | ≤ 0.5 mm; ≤ 1.50 |
| T-GAR-09 | garment | coverage declaration matches measurement | §4.5 grades |
| T-GAR-10 | garment | hides_body ⊆ full; clearance at grid via tracked hits | ≥ 2 mm |
| T-GAR-11 | garment, prop | occludes permitted for slot | §2.9 |
| T-GAR-12 | garment (body, legs) | transmission | ≥ TRANSMISSION_MIN |
| T-GAR-13 | garment | morph target names equal the body's | exact |
| T-GAR-14 | garment, prop | materials, texture size, UVs under textures, file size | §4.2 |
| T-GAR-15 | garment | composed targets vs wrap at grid | ≤ 5 mm |
| T-OCC-01..04 | occlusion | resolver vectors: union of hidden vertices; halo hidden by any head item or by a cape declaring it; halo tier gate; worn pack hidden under a cape | exact |
| T-ANM-01 | clips | clip set, frame counts, keyed every frame, channels, root motion profile, markers present | exact, ±5 mm |
| T-ANM-02 | clips | loop continuity | 2× per-joint median + 2° |
| T-ANM-03 | clips | once-clip endpoints per §2.11 | ≤ 2° per joint |
| T-ANM-04 | clips | contact and passing markers | 5 mm, 2 frames |
| T-ANM-05 | clips | joints above ground | y ≥ −0.01 |
| T-ANM-06 | clips | rotation range | ≤ 175° |
| T-ANM-07 | body (suite); garments (build) | self-intersection rule on posed configurations | corners × sampled frames |
| T-ANM-08 | bearing layer | head z shift, eye-line drop; identity at b = 1 | 0.03–0.08 m, ≤ 0.03 m |
| T-ANM-09 | clips | cape joints never keyed | exact |
| T-ANM-10 | clips | head never faces the rear camera | head +Z has z > 0 |
| T-ANM-11 | hang garments | chain limit poses pass §8.9 | corners × 5 frames × 5 poses |
| T-ANM-12 | clips | hand near socket at camp markers | §8.2 distances |
| T-PRP-01 | prop | no skin, no morphs, in socket envelope, budget | exact |
| T-AUR-01 | body, clips | character covers ≤ 50 % of the pool at every standing idle frame 0, ≤ 60 % seated | corners |
| T-DET-01 | appearance | level → channel golden vectors | exact |
| T-DET-02 | appearance | appearance key golden vectors | exact |
| T-DET-03 | build | rebuild yields identical bytes (same platform) | exact |
| T-DET-04 | camp | idle_days → state vectors; thresholds strictly increasing | exact |
| T-DET-05 | bake | bake_id golden vectors | exact |
| T-CMP-01 | compat fixture | the 1.0.0 fixture garment builds and validates under the current suite | pass |
| T-MAN-01 | manifests | every hash recomputes; fingerprint recomputes | exact |
| T-MAN-02 | manifests | installed toolchain = pin = manifest; import graph closed | exact |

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
pinned numpy is byte-reproducible on a pinned platform; Blender is not. Blender
remains the artist's tool; `garment-authoring-guide.md` is written for it.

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
well-formed over the whole space, and T-KEY-02..06 check exactly the properties
the scheme relies on.

**13.4 Garments never author shape keys.** Hand-sculpted garment keys are where
"binds on the second attempt, not the first" comes from: an artist matches five
keys by eye and misses one. Deriving them from the body through a fixed binding
makes conformance a property of the mesh alone, and gives forward compatibility
for free: a new body key is a garment rebuild, not a garment edit. The binding
stores the full offset vector in the triangle's frame so that the source is
reproduced exactly at channel zero; the review found the earlier normal-only
offset discarded the tangential component.

**13.5 Rigid pieces are fitted affines, never clamped.** The alternative —
measuring named loops and scaling by their ratio — needs the artist to place and
name loops. Fitting a per-axis scale to what the soft binding would have done
needs nothing from the artist but a name prefix and gives the right answer for
any piece shape. Thin axes are held rather than fitted (a flat plate has no
depth to regress on), and a bad fit is rejected (T-GAR-07) rather than clamped,
because a clamp would silently break the linear composition the targets rely on.

**13.6 A billboard nimbus.** A torus seen from the low rear camera foreshortens
to a sliver and clips the skull. A disc that always faces the camera reads at any
angle and any distance. The product design chose the form for iconographic
reasons; the contract fixes it for geometric ones.

**13.7 Per-key bake, identified by bake_id.** §9.5. The number is 2.8 million
sprites per garment for a coarse grid; the arithmetic ends the discussion. The
appearance key names player state; the bake id adds asset and profile identity so
a rebuilt garment can never serve a stale sprite.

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
exporters drop them; names survive everything). Mirrored bake yaws (the rig is
chiral). A hair feature with no hair mesh (deferred to §10.3).

**13.11 Mass from ten skills.** Core has no regional volume the two mass keys can
express; it feeds bearing, where it belongs. The max-hit identity the design
mentions holds to within `u(core)/11`, which no player will see.

**13.12 The head slot hides the halo.** The design's trade-off — show your helm
or show what you have become — only exists if it is unconditional. A cape item
may additionally declare it so a hood behaves like a helm.

**13.13 Transmission default 0.35.** The design left the floor open. Cloth
transmits ≈ 1; the reference cuirass under `scale_xz` measures in the 0.6–0.8
band; 0.35 is low enough to admit deliberately heavy plate and high enough that
the chest still visibly grows under it. It is a parameter so the number can move
without touching the mechanism.

**13.14 The worn pack hides under a cape.** The drape chain hangs through the
pack's socket; a cape over a pack would clip by construction. Hiding the pack is
what a cape does in life, and moving the chain later would be MAJOR.

**13.15 Weathering has a non-colour correlate.** Invariant 20 forbids state by
colour alone; a roughness and freckling mask makes the endpoints differ in
luminance too.

**13.16 The weapon stands upright.** Continuing the line of the arm put the tip of
any weapon over 0.5 m outside the render volume. An upright weapon reads as a
silhouette from behind, which is what the design wants weapon length for, and it
keeps a 1.0 m blade inside the volume through the walk cycle.

**13.17 Growth bands and the stance.** At a 0.20 m stance the thighs can grow by
about 45 % before they meet; the bands were capped there, and the stance and
armpit pairs were given explicit exemptions and radii so that the extremes the
bands mandate are the extremes the intersection rule admits. The shoulders band
and the bideltoid width were likewise re-derived from the frozen skeleton after
the reference build showed the first numbers could not be met by any body whose
joints do not move.

**13.18 Low bearing is unpractised, not slumped.** The level-1 character has
bearing 0. The design insists it read as eager, not as a before-photo, so the
layer's magnitudes were halved and bounded by T-ANM-08.

**13.20 Sitting lowers `hips`, not `root`; the corrective gate bounds what is
left outside the support, not the corrective.** The first draft let camp clips
translate `root`, which would have taken the fire, bedroll and pack sockets
underground with the pelvis; the pelvis is `hips`, and `root` stays the ground.
The first reference body read the 5 mm gate as a bound on the corrective's own
size and despiked a 70 mm armpit correction down to nothing, leaving the
mass-and-lean corner creased; the gate bounds the residual *outside* the
support, and the corrective inside it is whatever closes the crease. The same
pass found the pool at
`(0.30, 0.42)` 52 % covered by a seated body at full lower mass and the walk's
passing marker ambiguous between the two feet's crossings of `root`; the pool
grew to `(0.36, 0.48)` with a 60 % seated allowance, and the marker now names
the stance foot's falling crossing. A real cross-legged sit also folds the
linear-blend skin against itself at the knee, hips and shoulders; §8.9 rule 5
reports those own-region creases instead of failing every garment for the
body's own skinning, and keeps every cross-region and garment pair strict. The
same run showed the demonstration plates hung from `spine_03` cutting into the
belly at slumped bearing; they now hang from `spine_02` and stop below the
collarbone (§4.4.3), and a garment triangle is judged as the skin it is bound
to (§8.9).

**13.19 The pet is the active pet.** The app already has the notion; the world
contract's stages assume one companion. Which pet, and whether more than one can
walk, are product questions the anchor does not prejudge.

**13.21 Texture coordinates are carried, not authored.** The 1.0.0 codec
dropped `TEXCOORD_0` on both read and write, so a material could embed a PNG
that no build could ever map onto a piece. The smallest rule that makes a
texture meaningful: UVs pass through the codec and the builds verbatim (the
wrap binds positions, never UVs, so a built piece's UVs are the artist's, row
for row), a textured material may be used only by pieces that carry them, and
the UV range is reported rather than gated because §3.1 fixes [0, 1] for the
body alone. The demonstration sources carry a planar projection and the tunic
a 64 × 64 weave so the committed assets exercise the path; that is plumbing,
not art, and the proof renderer does not sample it.

**13.22 A sculpt is kept, not corrected.** The procedural build smooths,
repairs and projects its own keys because the level-set field is its to fix;
an artist's sculpt is not. The sculpted loader zeroes a key only beyond the
support feather and gates what it removed at 5 mm, the gate §3.4.6 already sets
for a corner, so the built keys are the artist's bytes wherever the contract
lets them act and nothing where it does not. Re-applying the feather ramp would
have altered a sculpt inside its own support by up to 3 mm on re-export, which
is how the rule was found. Regions for a source without `_IR_REGION` follow the
dominant joint; the procedural body cannot serve as that rule's fixture because
its neck and head share one bone segment, so the rule is tested on a synthetic
mesh and an artist's body is judged by T-REG-02 and T-REG-03.

**13.23 How the art is made is fixed elsewhere.** This contract says what a
body, a garment or a clip must be; it never said how one comes to exist, and
the reference body was built as a machine with no look chosen, which is how
the 2026-09-04 mannequin shipped. `docs/art/art-pipeline-contract.md`
(ratified 2026-09-05, AD-008) fixes that: a person chooses the look from
generated concepts, geometry is a Blender script whose export is the §11.3
source, the in-game camera is the only evidence, and every look decision is
logged with its author. Nothing here changed; §11.3 already provided for a
sculpted source, and the pipeline contract is the way one is made.

**13.24 (2026-09-06, grill decisions 11, 13, 37).** Style is painterly over
the 3D-authored geometry, applied through material and post (decision 11).
The app renders the character live in RealityKit from the same assets, under
two treatments on one mesh: the open world's perspective follow-camera with
hourly light and cloth, and the fight's orthographic, flat, heavily outlined
card (decisions 13, 37). Nothing here is a withdrawal — §13.2 already
anticipates "a runtime path" being built from the committed glTF; this
decides that it is, and that it carries two treatments rather than one. The
bake remains the source of every still frame (widget, complication,
notifications, share cards). Creature blockouts share the fight treatment's
camera, so perspective, proportion and line weight agree with the
flat-rendered character exactly. Nothing in §3 to §12 changes.

**13.25 (2026-10-15 reconciliation of the 2026-09-08 source requirement):
independent lower-muscle growth remains required.** Calves, quads, hamstrings
and glutes must respond independently to their existing skills, with fixed
stature and skeleton. A source study with four artist controls does not
change the executable registries, appearance identity, cache schema or
production assets. Their versioned migration still follows §10, preserving
legacy semantics and requiring explicit compatibility evidence.

**13.26 (2026-10-15 reconciliation of the 2026-09-09 source requirement):
preserve prominent local growth.** The accepted comparison retains the
stronger quad/hamstring/glute range and unchanged calf field. Added local
muscle volume is distinct from whole-limb scaling. Neutral-clay stills and a
100 pt orthographic size proxy do not prove readability under garments or in
the actual map/fight cameras, and no numerical growth/collision gate is relaxed.

**13.27 (2026-10-15 reconciliation of the rounded source requirement):
retain rounded anatomy.** Full rounded glutes and continuous quad/hamstring
transitions replace the rejected angular source shapes. The v4 basis change
is declared and measured in its original receipts; it does not authorise an
unversioned replacement of the frozen/runtime body, rig or legacy buffers.

**13.28 (2026-10-15 preservation of the 2026-09-09 scoped acceptance):
rounded-v4 source shape is accepted.** Preserve source
`8b7c7c081cb6b5da27d0b1b64c6f9f365fcfd02327ea06117a1df6bf8618808a`
and its exact author/reviewed image pins in
[the original approval](../../design/authoring/2026-09-09-rounded-muscles-v4/approval.md).
This is lower-muscle source-shape acceptance only: production channels,
appearance identity, mixed growth/definition and pose checks, garment fit,
materials, motion and live map/fight presentation remain open. Historical
capture-time `art_approved: false` receipts retain their original meaning.
The source branch's character-decision AD-023–AD-027 labels are historical;
they do not replace the current art decision log's separate AD namespace or
[approved visual authority](../art/visual-standard.md). See
[the preservation receipt](../operations/2026-10-15-rounded-v4-source-preservation.md).

**13.29 (decided by Claude, 2026-12-29): the hips move in a walk, and the upper
body answers the legs.** The walks of 1.0.0 kept the hips at one height, and a
standing foot covered 0.20 m while the road covered 0.64 m, so it slid 0.44 m a
step. A leg of 0.86 m under a hip at 0.94 m cannot reach 0.32 m ahead to an ankle
at 0.08 m. The September study measured this and left the cure for approval. The
rule that only camp clips move `hips` was written before a walk had a full stride.
The hips now come down 20 mm as one foot passes the other and 63 to 81 mm when
both are on the ground. No thigh comes up past 37°, so the skin no longer folds
at the groin, as it did by up to 0.11 m.

The arms hung in the rest pose, 45° from the sides, and nothing above the hips
moved. Now the hips turn 3° and the chest 4° against them, the head takes the
turn back and stays level, and the arms swing against the legs. **The arms'
angle is not decided.** The 12° for the upper arms and 23° for the forearms in the
code break T-ANM-07, because the skin of the chest's top corners follows the upper
arm: see [the measurements](2026-12-29-chest-corner-weights.md). An arm with a weapon in it does not
swing: it holds the weapon nearly upright (§8.3). The joints, the frame counts, the
markers and the distance of each cycle stay as they were. `idle_stand` still holds
the arms at 45°, so they come down as the traveller sets off and go up as they stop.

---

## Appendix A. Worked derivation and golden vectors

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
prayer     = 1000

mass       = (6×474 + 4×167) // 10        = 3512 // 10 = 351
proportion = (1000 + 474 − 167) // 2      = 1307 // 2  = 653
aura tier  = 4 (prayer 99)

display channels = (450, 150, 525, 275, 700, 1000)
```

Appearance key input, nothing worn:

```
{"aura":4,"channels":[450,150,525,275,700,1000],"key_schema":1,"worn":[null,null,null,null,null,null,null,null,null,null,null]}
```

The suite freezes the hex digest of that exact byte string as the T-DET-02 golden
vector; `tools/character/README.md` prints it.

## Appendix B. Body and clips specs

```json
{
  "contract": "1.0.0",
  "kind": "body",
  "id": "base_body",
  "generator": "procedural",                    // or "sculpted"
  "source": null,                               // sculpted: path to the .glb with keys and src_corner_* shapes
  "resolution_m": 0.018,                        // procedural: marching-cubes cell size
  "joint_offsets": {},                          // reserved (§10.3); empty in 1.0
  "outputs": {"glb": "assets/character/body/base_body.glb",
              "manifest": "assets/character/body/base_body.manifest.json",
              "previews": "assets/character/previews/base_body"}
}
```

```json
{
  "contract": "1.0.0",
  "kind": "clips",
  "id": "clips",
  "generator": "procedural",                    // or "imported", with "sources": {"walk": "path.glb", ...}
  "contact_pairs": {"idle_seated": [["shin_L", "shin_R"], ["foot_L", "foot_R"], ["thigh_L", "shin_L"], ["thigh_R", "shin_R"], ["foot_L", "thigh_R"], ["foot_R", "thigh_L"],
                                    ["foot_L", "shin_R"], ["foot_R", "shin_L"], ["hand_L", "thigh_L"], ["hand_R", "thigh_R"]],
                    "sit_down": "as idle_seated", "...": "..."},
  "outputs": {"glb": "assets/character/body/clips.glb",
              "manifest": "assets/character/body/clips.manifest.json"}
}
```

## Appendix C. Garment and prop specs

```json
{
  "contract": "1.0.0",
  "kind": "garment",
  "id": "cuirass_iron",
  "slot": "body",
  "source": "assets/character/garments/cuirass_iron/cuirass_iron.source.glb",
  "body": "assets/character/body/base_body.glb",
  "clips": "assets/character/body/clips.glb",
  "pieces": {                                   // optional; keys are piece node names
    "rigid_breastplate": {"anchor": "spine_02", "fit": "scale_xz"},   // §4.4.3: hang a torso plate from the base of its region
    "soft_strap_L":      {"bind_regions": ["torso_upper"]}
  },
  "coverage": {"torso_upper": "full", "torso_lower": "full",
               "upper_arm_L": "partial", "upper_arm_R": "partial"},
  "hides_body": ["torso_upper", "torso_lower"],
  "occludes": [],
  "transmission_min": 0.35,                     // optional; may only raise the contract parameter
  "outputs": {"glb": "assets/character/garments/cuirass_iron/cuirass_iron.glb",
              "manifest": "assets/character/garments/cuirass_iron/cuirass_iron.manifest.json",
              "previews": "assets/character/previews/cuirass_iron"}
}
```

Field rules: `slot` is a §2.8 id and its `kind` must match; `coverage` keys are
§2.7 ids and values are `none | partial | full`; `hides_body` is a list of §2.7
ids, each declared `full`; `occludes` is a list of §2.9 ids permitted for the
slot; `pieces.*.anchor` is a §2.5 joint; `pieces.*.fit` is `scale_xz | scale_xyz
| scale_x | scale_uniform | translate`; `pieces.*.bind_regions` is a list of §2.7
ids restricting the §4.4.1 search. A prop spec names either `slot` (a §2.8 prop
slot) or `camp_prop` (a §2.14 id), and omits `body`, `clips`, `pieces`,
`coverage`, `hides_body` and `transmission_min`.

## Appendix D. Manifest

See §11.5. `outputs` lists every built file; `previews` lists preview paths
without hashes.

## Appendix E. Bake profile

```json
{
  "contract": "1.0.0",
  "kind": "bake_profile",
  "id": "journey",
  "yaws_deg": [180, 225, 270, 315, 0, 45, 90, 135],
  "elevation_deg": 20,
  "pixels_per_metre": 64,
  "frames": {"stride": 2},                      // or {"all": true}
  "reduce_motion": false,
  "canvas": "derived"                           // from §1.6 and pixels_per_metre; never authored
}
```

## Appendix F. Glossary

| term | meaning |
|---|---|
| axis | one of the five product-facing growth quantities (§2.2) |
| channel | one asset-facing input in [0, 1000] (§2.3) |
| channel vector | the channels together; `c` |
| channel zero | all channels 0: the base figure |
| grid | `{0, 0.5, 1}^G` over the geometry channels (§3.4.7) |
| corners | `{0, 1}^(G+P)` plus the centre (§3.4.7) |
| posed configuration | a clip frame composed with gait, bearing and clearance at a sample (§8.4) |
| key | a shape key / glTF morph target (§2.4) |
| piece | one named mesh node of a garment with a deformation mode (§4.3) |
| binding | a garment vertex's `(triangle, barycentric, local offset)` on the body (§4.4.1) |
| contact set | a rigid or hang piece's vertices within 6 cm of the body |
| anchor | the joint a rigid piece scales about |
| loop | a measurement cross-section (§2.13) |
| region volume | the signed-tetrahedra sum of a region's triangles about its first joint (§3.4.5) |
| transmission | how much of the body's width change a garment passes through (§4.7) |
| appearance key | the hash naming one player appearance (§9.3) |
| bake id | the hash naming one rendered sprite set (§9.5) |
| display step | the channel quantisation, 25 (§9.2) |
