# Ironroad World Contract

**Version:** 1.0.0 · **Date:** 2026-09-03 · **Status:** Proposed, decide-once.

This is the companion to `docs/character/character-contract.md`. That document
fixes the character; this one fixes **everything the character walks through**:
the region graph the game runs on, the road, the nodes (campfire, merchant,
treasure, event, boss) and their stages, the bosses, the procedural generation of
regions from the skill vector, the composition of the journey view, the route
map, and the pipeline for world assets. It is written so that a biome, a prop, a
node stage, a boss or a region authored later fits first time, and so that a
generated region is a deterministic projection over the ledger that two
implementations (the Python reference and the app's Swift) reproduce byte for
byte.

It serves `docs/product/2026-09-02-world-map-and-journey-progression.md` (the
mechanics: Move Points, legs, nodes, bosses, death, shortcuts, the twenty-one
invariants) and `docs/product/2026-09-03-journey-view-and-living-world.md` (the
journey view, the route map, the living world, bosses with weaknesses). It
changes neither. Where it decides something they left open, the decision is
marked **Decided** and reasoned in §13. It never touches XP, levels or the ledger:
the world is a projection (invariant 14) and this contract cannot make it
otherwise.

MUST / SHOULD / MAY as in RFC 2119. Every MUST names a test in §12.

---

## 0. How to use this document

| You are | Read |
|---|---|
| Authoring a biome, prop or landmark | §1, §2.3–§2.6, §6, §11 |
| Authoring a node stage or an NPC | §2.2, §2.7, §5, §9.4 |
| Authoring a boss | §2.8, §7, §9.4 |
| Hand-writing a region | §3, §11.2, Appendix B |
| Porting the generator to Swift | §4, §8, §10, Appendices A–C, every golden file |
| Building the journey renderer or the route map view | §1, §5, §6, §8 |
| Changing this contract | §10 |

The registries in §2 are mirrored in `tools/world/ironroad_world/contract.py`;
a test fails if they drift (W-REG-01). The generator in `tools/world/` is the
reference implementation and its committed outputs are the golden files any
other implementation must reproduce (W-DET-02).

---

## 1. Space, the road and road coordinates

### 1.1 One space

The world uses the character contract's canonical space unchanged: metres,
right-handed, +Y up, ground at y = 0 where the road is flat. Everything the
character contract says about units, identifiers (`[a-z][a-z0-9_]*`), glTF
interchange, quantisation to 0.1 mm and the render volume applies to world
assets. This document adds no second convention.

### 1.2 The road is the spine

A region's physical form is its **road**: one 3D centreline per leg, joined at
nodes. The road is parameterised by arc length `s` in metres from the region's
entrance along the path the player has actually taken. Everything in the world is
placed in **road coordinates**:

| coordinate | meaning |
|---|---|
| `s` | metres along the current leg's centreline from the leg's start node |
| `u` | lateral offset in metres; **positive is the character's left** when facing along the road (+X in the road frame) |
| `h` | height above the road surface at `(s, u)` |

The **road frame** at `s` is: origin on the centreline, +Z the unit tangent
(direction of travel), +Y world up, +X = Y × Z. Road coordinates convert to world
by `world = origin(s) + u·X(s) + h·Y(s)`. Because the character faces +Z in its
own space, placing the character at `(s, 0, 0)` with its root aligned to the road
frame is the identity transform: the character contract's sockets (`socket_fire`
at (0.55, 0, 0.30), `socket_pet` at (0.35, 0, −0.90)) land in road coordinates
unchanged. **This is the reason road coordinates exist**: a campfire node's fire
is the character's own camp fire, at the same point, with no transform.

### 1.3 Centrelines

A leg's centreline is a **centripetal Catmull-Rom spline** through its integer
control points (§3.4), sampled by the road-frame function
`ironroad_world.road.frame(leg, s)`. Control points are in **millimetres** as
integers so that a region file is exact and two implementations agree (§8).
The spline's tangent is continuous within a leg; at a node the incoming and
outgoing tangents MAY differ (a bend at a landmark reads as intended).

The road surface is flat across `u ∈ [−1.2, 1.2]` (the carriageway, 2.4 m wide)
and follows the terrain beyond it. Grades: the centreline rises or falls by at
most **0.15 m per metre** of `s` (W-ROAD-01), so the follow camera's horizon is
stable and a walk cycle authored on the flat still reads.

### 1.4 The camera

The journey view camera is a **bake profile** in the character contract's sense
(§1.6 there): yaw 180° relative to the character (behind), elevation about 20°,
orthographic. The world contract fixes only what the camera must be able to see:
the **vista** (§6.1), which is the road ahead for 60 m and terrain to 300 m. A
renderer MAY be perspective; the composition rules are written in road metres
and hold either way.

---

## 2. Registries

Ordered, append-only, ordinal-stable (see §10). The ordinals are serialised in
region files and in the PRNG stream names (§8), which is why order is contract.

### 2.1 Node kinds

The app's `WorldMapNode.Kind`, extended by nothing. A region has exactly one
`boss`, which is the sink of the graph, and its entrance is the unique node with
no incoming leg (it is a `waypoint`).

| # | id | what happens there | stage (§5) |
|---|---|---|---|
| 0 | waypoint | nothing; a place on the road with a name | `stage_waypoint` |
| 1 | campfire | restore Energy, upgrade equipment, set the respawn point | `stage_campfire` |
| 2 | merchant | sell loot for coins; buy gear; one reforge service | `stage_merchant` |
| 3 | treasure | a guaranteed drop | `stage_treasure` |
| 4 | event | a clue scroll or a lamp | `stage_event` |
| 5 | boss | the region's encounter | `stage_boss` |

### 2.2 Leg kinds

| # | id | cost | traversal | shows as |
|---|---|---|---|---|
| 0 | road | `cost_mp` from §4.4 | always | the road |
| 1 | shortcut | `cost_mp`, less than the route it bypasses | gated on `gate` (§2.9) | a faded chalk path with a padlock at its start until unlocked |

A shortcut MUST connect two nodes that are also connected by a road path, and
that road path MUST contain no `campfire`, `merchant`, `treasure`, `event` or
`boss` node (W-GRAPH-05: shortcuts skip travel, never reward nodes and never a
boss). Once unlocked, a shortcut is unlocked for the player forever, in every
region: the unlock is `(skill, level)` on the player, not the leg.

### 2.3 Biomes

A biome is a look for a stretch of road. Each has an **affinity** over the
fifteen skills (the character contract's §2.1 order), a **floor** weight, a
palette, a prop table, a sound set and a name vocabulary. Selection is §4.3.
`affinity` lists the skills that raise the biome's weight; every biome has a
floor so that **every biome is reachable from every skill vector** (W-BIO-01).
Variety is not a hierarchy: no biome is the "good" one, and no rule in this
document ranks them.

| # | id | affinity (skills) | floor | terrain profile | road style |
|---|---|---|---|---|---|
| 0 | lowland_moor | — (the default) | 1.00 | rolling, 0.04 amplitude | packed earth, trail stones |
| 1 | basalt_quarry | chest, back, shoulders, quads, glutes | 0.35 | stepped, 0.12 amplitude | cut stone, sleepers |
| 2 | pine_scarp | quads, calves, hamstrings | 0.35 | steep, 0.15 amplitude | switchback earth |
| 3 | flooded_causeway | endurance, conditioning | 0.35 | flat, water at h = −0.05 | raised causeway |
| 4 | shingle_coast | endurance, conditioning | 0.35 | flat, water on one side | shingle |
| 5 | still_grove | prayer, flexibility | 0.35 | gentle, 0.03 amplitude | mossed flags |
| 6 | forge_road | chest, triceps, shoulders, forearms | 0.35 | flat, cinders | iron-shod road |
| 7 | high_fell | core, flexibility, endurance | 0.35 | ridge, 0.10 amplitude | sheep track |

Terrain profile amplitudes are in metres per metre of `u` across the band,
smoothed by the terrain function (§6.3).

### 2.4 Weather states

| # | id | visibility (m) | precipitation | wind |
|---|---|---|---|---|
| 0 | clear | 300 | none | still |
| 1 | overcast | 300 | none | light |
| 2 | drizzle | 220 | light | light |
| 3 | rain | 160 | heavy | gusting |
| 4 | mist | 90 | none | still |
| 5 | wind | 300 | none | strong |

Weather is selected per **world day** (§4.6). `visibility` caps the far band.

### 2.5 Light rigs

| # | id | local hours | sun elevation (°) | key |
|---|---|---|---|---|
| 0 | dawn | 05–08 | 8 | warm low, long shadows |
| 1 | day | 08–17 | 45 | neutral |
| 2 | dusk | 17–20 | 6 | warm low from the other side |
| 3 | night | 20–05 | −20 | cool, aura at full effect |
| 4 | storm | any, when weather is rain | 30 | flat, desaturated |

The light rig follows the device's local time (the one thing in the world the
ledger does not decide); §8.4 says how that stays deterministic.

### 2.6 Prop classes and bands

A prop is a world asset (a tree, a rock, a ruin, a cart, a shrine). Its **class**
says what it is for; its **band** says how far from the road it may stand.

| # | class | footprint radius (m) | bands allowed | notes |
|---|---|---|---|---|
| 0 | tree | 0.4–2.0 | near, mid, far | framing candidates |
| 1 | rock | 0.3–3.0 | near, mid, far | |
| 2 | ruin | 1.0–6.0 | mid, far | landmark candidates |
| 3 | water | — | mid, far | a plane at `h` in the terrain, never a prop mesh |
| 4 | structure | 1.0–8.0 | near, mid, far | carts, stalls, gates, shrines |
| 5 | marker | 0.1–0.5 | near | trail stones, cairns, signs |
| 6 | light | 0.1–1.0 | near, mid | fires, lanterns; emissive |
| 7 | creature | 0.2–1.5 | mid, far | wildlife; animated; never on the carriageway |

Bands, in road coordinates:

| band | `|u|` (m) | depth from camera (m) | purpose |
|---|---|---|---|
| near | 1.2–8 | 0–15 | framing, markers, the stage |
| mid | 8–40 | 15–60 | texture, the focal landmark |
| far | 40–300 | 60–300 | silhouettes, the horizon |
| sky | — | ∞ | light rig, weather |

No prop's footprint may intrude on the carriageway `|u| < 1.2` except props a
stage places on purpose (W-COMP-02).

### 2.7 NPC roles

| # | id | at node kind | faces |
|---|---|---|---|
| 0 | pedlar | merchant | the character mark |
| 1 | smith | campfire (when upgrade is offered) | the anvil |
| 2 | pilgrim | event | the road ahead |
| 3 | sentry | boss (the gate keeper) | the character mark |

NPC copy is governed by §9.4: no NPC ever names a skill, a muscle group, a
modality or a session.

### 2.8 Bosses

A boss has a statistic **lean** (which of the three combat statistics matters
more against it) and a weapon **weakness**. Both are declared here so that the
compendium renders from the registry (§9.5).

| # | id | name | tier | lean | weakness | stage radius (m) |
|---|---|---|---|---|---|---|
| 0 | anvil | The Anvil | 1 | max_hit | crush | 8 |
| 1 | warden | The Drowned Warden | 1 | defence | pierce | 8 |
| 2 | ash_king | The Ash King | 2 | accuracy | fire | 10 |
| 3 | cairn_wight | The Cairn Wight | 2 | defence | crush | 8 |
| 4 | reeve | The Iron Reeve | 3 | max_hit | slash | 10 |
| 5 | pale_hart | The Pale Hart | 3 | accuracy | pierce | 12 |

Leans are `max_hit | accuracy | defence`; weaknesses are
`crush | pierce | slash | fire`. Neither may be a skill, a muscle group or a
modality, and no boss carries any term keyed to a kind of training (W-BOSS-01,
the mechanical form of the design's "surfaces name statistics, never training").

### 2.9 Traversal verbs (gates)

One verb per skill, from the world map design. A shortcut's gate is
`(skill, level)`; its verb is looked up here and is the only thing the gate
says.

| skill | verb | gate glyph |
|---|---|---|
| quads, calves | climb | rock face |
| back, biceps | haul | rope |
| chest, triceps | force | jammed door |
| shoulders | lift | portcullis |
| glutes, hamstrings | leap | chasm |
| core | balance | beam |
| forearms | grip | chain |
| endurance | cross | moor |
| conditioning | sprint | timed gate |
| flexibility | squeeze | grate |
| prayer | walk_on_water | consecrated ford |

### 2.10 Node states and glyphs

A node's marker on the route map and its stage in the world differ by **glyph**,
never by colour alone (invariant 20).

| state | meaning | glyph |
|---|---|---|
| hidden | beyond the reveal radius | not drawn |
| revealed | visible, not yet reached | outline |
| reached | the character has stood here | filled |
| spent | its interaction is used up (treasure taken, event resolved) | filled with a bar |
| respawn | the campfire the player respawns at | filled with a flame |

### 2.11 Music sets

| # | id | driven by |
|---|---|---|
| 0 | weight | mean of the lifting skills |
| 1 | drone | prayer |
| 2 | tempo | endurance, conditioning |
| 3 | air | flexibility |

A music set is a layer with a gain in [0, 1]; §4.7 gives the gains. Ids only:
the audio itself is a product asset.

---

## 3. The region graph

### 3.1 Definition

A region is a **directed acyclic graph**. Nodes are §2.1 kinds; legs are §2.2
kinds. Exactly one node has no incoming leg (the **entrance**, a `waypoint`) and
exactly one node has no outgoing leg (the **boss**). Every node is reachable from
the entrance and reaches the boss (W-GRAPH-01).

A node's **depth** is the number of legs on the longest road path from the
entrance to it. The boss has the greatest depth (W-GRAPH-02). The app's
`legIndex` is depth; a linear region (one outgoing road leg per node) is a graph
with `depth = legIndex`, which is how the authored `lowlands` region reads under
this contract without change.

### 3.2 Branches

A node with two outgoing road legs is a **fork**. A fork's two branches either
**rejoin** at a later node or run separately to the boss. Taking a branch
forecloses the other for the region, as the design requires; the contract
represents that by the graph alone (the player's position is on one branch) and
needs no extra state.

Constraints (W-GRAPH-03):

- at most **2 forks** per region; a fork has exactly 2 outgoing road legs;
- branches differ in destination nodes, landmarks and loot, **never** in
  required training: no leg, node or branch carries any skill term except a
  shortcut's gate;
- both branches of a fork contain at least one non-waypoint node, so the choice
  is between things and not between lengths.

### 3.3 Nodes

Every region MUST have (W-GRAPH-04):

- a `campfire` within the first 3 legs of the entrance on every path, and no
  stretch of more than 5 road legs without a campfire on any path (the respawn
  point is never far);
- between 1 and 2 `merchant`, 1 and 3 `treasure`, 1 and 3 `event` nodes;
- between 9 and 15 legs on its longest path;
- node ids unique, identifiers per the character contract §1.4, generated by
  §9.2.

### 3.4 Region file

The generator emits, and a hand author writes, one JSON document per region
(Appendix B). Its shape is the app's `WorldMapRegion` plus what a graph needs:

```json
{
  "contract": "1.0.0",
  "generator": "1.0.0",
  "id": "region_000000000000002a",
  "name": "The Lowlands",
  "seed": "000000000000002a",
  "levels": [12, 9, 11, 8, 8, 5, 6, 4, 7, 3, 10, 22, 14, 6, 30],
  "biome_bands": [{"from_depth": 0, "to_depth": 5, "biome": "lowland_moor"}, ...],
  "nodes": [
    {"id": "gate", "kind": "waypoint", "depth": 0, "position": {"x": 512, "y": 1360},
     "name": "Gate of the Lowlands", "road": {"x_mm": 0, "y_mm": 0, "z_mm": 0}}
  ],
  "legs": [
    {"id": "gate_banner", "from": "gate", "to": "banner", "kind": "road", "cost_mp": 10,
     "length_m": 120, "control_mm": [[0,0,0],[300,0,40000],[-500,200,80000],[0,0,120000]]},
    {"id": "scarp_moor_short", "from": "scarp", "to": "moor", "kind": "shortcut", "cost_mp": 4,
     "length_m": 48, "gate": {"skill": "quads", "level": 70}, "control_mm": [...]}
  ],
  "boss": {"id": "anvil", "node": "anvil"},
  "content_size": {"width": 1024, "height": 1664}
}
```

`position` is the route-map chart position (§7) in the app's plate convention:
origin top-left, `y` down, `content_size` as the app's `contentSize`. `road` is
the node's world position in millimetres. `control_mm` are the leg's Catmull-Rom
control points in millimetres in world space; the first equals the from-node's
`road` and the last the to-node's. Every number in the file is an integer
(W-DET-01) except nothing: `length_m` is an integer number of metres.

---

## 4. Generation

Generation is a pure function:

```
generate(seed: u64, levels: [15 × int in 1..99], params) → region document
```

`seed` and `levels` are the **generation input**. The app captures the input at
region start and records it in the spend log (an append-only fact: "region n
started with input X"), so replaying the ledger regenerates exactly this region,
and a late workout that changes the level projection cannot change a region in
progress (§8.3). `params` are the generation parameters of Appendix A, with
contract defaults; a product may tune them, and the tuned values are part of the
recorded input.

The generator is specified step by step below so that a second implementation
matches the golden files (W-DET-02). Every random choice draws from a named
**stream** (§8.1) in the order written here.

### 4.1 Skeleton of legs

1. `n_legs = draw("length", params.legs_min, params.legs_max)` — the longest
   path length.
2. Build the main path: nodes `n_0 … n_{n_legs}`, all `waypoint`, connected by
   road legs.
3. Forks: `n_forks = draw("forks", 0, params.forks_max)`. For each fork `k`,
   choose a fork depth `a = draw("fork_at", 2, n_legs − 4)` and a rejoin depth
   `b = a + draw("fork_len", 2, 3)`, `b ≤ n_legs − 1`; insert a branch of
   `b − a` legs with `b − a − 1` new waypoint nodes between `n_a` and `n_b`. A
   fork depth already used, or overlapping an existing branch, is redrawn (up to
   8 times, then the fork is skipped).

### 4.2 Node kinds

4. The boss: `n_{n_legs}` becomes `boss`, id from §4.5.
5. Campfires: `n_{draw("camp_first", 1, 3)}` becomes `campfire`; then, walking
   every path, whenever 5 legs have passed since the last campfire on that path,
   the node at that point becomes `campfire` (the boss never does; if it would,
   the node before it does). On a branch, its own campfire counts for its own
   path.
6. Merchants, treasures, events: for each of `merchant` (count
   `draw("n_merchant", 1, 2)`), `treasure` (`draw("n_treasure", 1, 3)`), `event`
   (`draw("n_event", 1, 3)`), in that order, assign to
   `draw("place_<kind>", …)` a uniformly chosen **remaining waypoint** that is
   not the entrance, not adjacent to the boss, and not on depth 0 or 1; if none
   remain, stop. Both branches of every fork MUST end with at least one
   non-waypoint node; if a branch has none after this step, its first waypoint
   becomes `event` (a branch is a choice between things, §3.2).

### 4.3 Biome bands

7. Compute biome weights from `levels`:
   `w_b = floor_b + Σ_{s ∈ affinity_b} u(level_s)` with
   `u(l) = ((l − 1) × 1000) // 98` as in the character contract; weights are
   integers ×1000 (floor 0.35 → 350). The default biome's weight is 1000.
8. Bands: the longest path is divided into `n_bands = draw("bands", 2, 4)`
   contiguous bands of at least 2 legs each (boundaries drawn by
   `draw("band_cut", …)` without replacement). Each band draws a biome by
   weighted choice from `w` (`draw_weighted("biome", w)`), **without repeating
   the previous band's biome**. Branch legs take the band of their fork depth.

### 4.4 Costs and lengths

9. Each road leg: `cost_mp = draw("cost", params.leg_cost_min, params.leg_cost_max)`
   (defaults 8 and 15). Length `length_m = cost_mp × params.metres_per_mp`
   (default 12: a 10-point leg is 120 m, about a hundred seconds at walking
   pace, long enough for a vista to change).
10. Reveal guard: `params.reveal_legs > params.largest_single_spend // params.leg_cost_min`
    MUST hold (defaults 3 > 18 // 8 = 2) or generation fails (W-GRAPH-06).

### 4.5 Shortcuts, gates and the boss

11. Shortcuts: `n_short = draw("n_shortcut", 0, params.shortcuts_max)` (default
    max 2). For each, choose a road path segment of 2–3 legs
    (`draw("short_at")`, `draw("short_len")`) containing only waypoints between
    its endpoints (redraw up to 8 times); add a `shortcut` leg from its first to
    its last node with `cost_mp = max(1, round(0.4 × Σ cost))` and length
    likewise scaled; gate skill `draw_weighted("gate_skill", weights)` where the
    weights are 2 for prayer, flexibility, conditioning, core and 1 for every
    other skill (the design's gate distribution); gate level
    `min(99, level_skill + draw("gate_delta", params.gate_delta_min,
    params.gate_delta_max))` (defaults 3 and 12).
12. Boss: the region's index in the player's history is `region_index =
    params.region_index`. The boss is chosen by **rotation**: from the bosses of
    tier `min(3, 1 + region_index // 3)`, pick the one whose lean has appeared
    least often in the previous regions' recorded bosses (ties by
    `draw("boss")`), so that any three consecutive regions cover all three leans
    when the tier has three (W-BOSS-02).

### 4.6 Weather

Weather is per world day: `day = floor(now_local / 86 400)` in the device's
calendar. `weather = draw_weighted("weather", weights, day)` where the weights
are the §2.4 base (1000 each) plus `u(level_endurance)/2 + u(level_conditioning)/2`
on `drizzle`, `rain` and `mist`, plus `u(level_prayer)` on `mist` at dawn hours,
plus `u(level_endurance)/2` on `wind`. The stream is keyed by `(seed, day)`, so a
day's weather is the same on every launch and in every replay for that day.

### 4.7 Music gains

`gain_weight = mean(u(lifting))/1000`, `gain_drone = u(prayer)/1000`,
`gain_tempo = mean(u(endurance), u(conditioning))/1000`,
`gain_air = u(flexibility)/1000`, each then `max(0.15, …)`: every layer is always
faintly present, so a change of training is a change of mix, never a switch.

### 4.8 What generation never does

- It never reads or writes XP, awards or levels other than the recorded input.
- It never produces a leg, node, branch, biome or copy that depends on a skill
  except through the weights above, all of which are additive over a floor.
- It never emits a string containing a skill id, muscle group, modality or
  session word (§9.4, W-COPY-01).

---

## 5. Node stages

A **stage** is what a node looks like in the world. It is defined in the
**character's frame at the node's character mark**: the origin is where the
character stands, +Z is the road direction, +X the character's left. This makes
every stage socket a character-contract socket by construction.

| stage | socket | position (x, y, z) m | what goes there |
|---|---|---|---|
| all | `character_mark` | (0, 0, 0) | the character stops here, facing +Z |
| all | `pet_mark` | (0.35, 0, −0.90) | the pet (= `socket_pet`) |
| stage_waypoint | `marker` | (0.90, 0, 0.60) | a trail stone (`marker` class) |
| stage_campfire | `fire` | (0.55, 0, 0.30) | the fire (= `socket_fire`) |
| stage_campfire | `bedroll` | (−0.60, 0, −0.10) | the bedroll (= `socket_bedroll`) |
| stage_campfire | `anvil` | (−1.80, 0, 1.20) | the smith's anvil when upgrade is offered |
| stage_campfire | `npc` | (−2.30, 0, 1.40) | the smith, facing the anvil |
| stage_merchant | `stall` | (−2.20, 0, 1.60) | the cart or stall (`structure`) |
| stage_merchant | `npc` | (−1.60, 0, 1.30) | the pedlar, facing `character_mark` |
| stage_treasure | `chest` | (0.80, 0, 1.00) | the chest; opens on `spent` |
| stage_event | `cairn` | (0, 0, 1.80) | the cairn or sign; the pilgrim at (1.2, 0, 1.6) |
| stage_boss | `boss_mark` | (0, 0, 6.00) | the boss, facing −Z |
| stage_boss | `pile_mark` | (1.20, 0, 4.00) | the dropped pile after a death |
| stage_boss | `sentry` | (−1.50, 0, 2.00) | the gate keeper NPC |
| stage_shortcut | `gate` | (0, 0, 2.00) | the padlocked gate across the shortcut's start |

Rules:

- A stage's props are placed by the stage, not by the composer; the composer
  keeps its own props out of the stage's **stage radius** (4 m for every kind
  except boss, whose radius is the §2.8 value) (W-COMP-03).
- At a `campfire` node the character's own camp props (`socket_fire`,
  `socket_bedroll`, `socket_pack_ground` in the character contract §8.6) are
  **suppressed** and the stage's are used; because the positions coincide, the
  camp animations play unchanged (W-STAGE-01 checks the coincidence).
- The character mark is on the centreline at the node's `road` position; the
  road frame there is the stage frame.
- `boss_mark` faces the character; the encounter camera is a bake profile (the
  design's open question of a third surface is not decided here — both a
  front-facing full-bleed camera at yaw 0 and the journey camera see the same
  stage).

Node markers on the route map use §2.10 glyphs. In the world, the marker prop's
state is the same registry.

---

## 6. Composition of the journey view

The world is composed, not painted. The composer is a pure function
`compose(region, leg, s, weather, light, seed) → vista`, deterministic and
continuous in `s`, so it serves a continuously scrolling camera and a
vista-by-vista camera alike (the design's open question is thereby dissolved:
both are the same function sampled differently).

### 6.1 The vista

The vista is the road from `s` to `s + 60` and the terrain to 300 m within the
camera's frustum. It has:

- **the road** and its markers (§2.6 `marker` props every 6 ± 2 m at
  `u = ±0.9`, alternating sides);
- **framing**: 1–2 `tree` or `rock` props of the biome's table in the near band
  on each side, chosen so that the nearest is within 3–6 m ahead and never
  covers the road's centre in the near band (W-COMP-01);
- **the focal landmark**: exactly one `ruin`, `structure` or large `tree` placed
  on the centreline's far point (`s + 60`, or the next node's stage if it is
  nearer) at `|u| ≤ 3`, so the vanishing point always has something on it;
- **texture**: mid-band props at a density from the biome table
  (`per_100m` per class), placed by the stretch rule below;
- **silhouettes**: far-band props at the biome's far density, cut by the
  weather's visibility;
- **the sky** from the light rig and weather.

### 6.2 Stretch placement

Props that are not framing or focal are placed per **stretch**: the road is
divided into 20 m stretches by `floor(s / 20)`; each stretch's props are drawn
from stream `("props", leg_ordinal, stretch)` and are therefore the same every
time that stretch is visible, from either direction, on every device (W-DET-03).
Within a stretch, candidates are rejected if their footprint overlaps an already
placed prop's footprint, the carriageway, or a stage radius.

### 6.3 Terrain

Terrain height at road coordinates `(s, u)` is
`h(s, u) = amplitude · noise2(s / 18, u / 18) · ramp(|u|)` where `noise2` is the
integer-lattice value noise of §8.2, `amplitude` is the biome's, and
`ramp(|u|)` is 0 on the carriageway, rising linearly to 1 by `|u| = 4`.
`water` biomes set `h = −0.05` (a plane) wherever `h` would be lower than the
water level on the water side. The road surface itself is the centreline's `y`.

### 6.4 Continuity across bands and legs

At a biome band boundary the two biomes' prop tables are mixed linearly over the
40 m either side (a stretch draws from biome A with probability `t` and B with
`1 − t`). Terrain amplitude interpolates over the same distance. At a node the
road frame may bend; props are placed in the frame of the leg they belong to,
and a node's stage owns its radius, so no prop belongs to two legs.

### 6.5 What the composer must guarantee

- The carriageway is never obstructed (W-COMP-02).
- Every vista has a focal landmark (W-COMP-04).
- Framing never hides the road within 15 m (W-COMP-01).
- Prop counts per band stay within the biome table's budget so the renderer has
  a known worst case (W-COMP-05): near ≤ 12, mid ≤ 40, far ≤ 80 props in any
  vista.
- Composition is a function of `(region, leg, s, weather, light, seed)` and of
  nothing else — not the player's gear, not the time since the last session, not
  the levels beyond what the region already encodes (W-DET-03).

---

## 7. The route map

The route map is a **projection** of the region graph onto a parchment chart,
bottom to top, in the app's plate coordinates (origin top-left, y down).

Layout (`ironroad_world.layout.chart(region) → positions`):

1. **Rows by depth**: node `y = margin_top + (max_depth − depth) × row_pitch`
   with `row_pitch = 130` and `margin_top = 95`; `content_size.height =
   margin_top × 2 + max_depth × row_pitch` (the authored `lowlands` plate is
   1 024 × 1 536 with 11 legs: 95 + 11 × 130 + 95 = 1 620; the plate art
   overhangs; the contract fixes the formula, not the art).
2. **Lanes by branch**: the main path is lane 0 at `x = 512`; a fork's first
   branch (by node id order) is lane +1 at `x = 512 + 150`, the second lane −1;
   nested branches are not permitted (§3.2), so three lanes suffice.
3. **Jitter**: `x += draw("chart_jitter", −40, 40)` per node so the route reads
   as drawn, not plotted; the seed makes it stable.
4. **Shortcuts** are drawn as dashed chords between their endpoints with the
   gate glyph at the lower end.
5. **Reveal**: the chart shows every node with `depth ≤ player_depth +
   reveal_legs` **that is reachable from the player's node**, and every leg
   between shown nodes; on a branch the other branch is shown only up to the
   fork (it is foreclosed). At least three legs and every branch within them are
   always visible (W-MAP-01), which restates the design's requirement in graph
   terms.

The chart is consulted, not lived in; nothing about it needs the world's
geometry, and nothing about the world needs the chart.

---

## 8. Determinism

### 8.1 The PRNG and streams

The generator uses **SplitMix64** and nothing else:

```
next(x): x += 0x9E3779B97F4A7C15
         z = x; z = (z ^ (z >> 30)) × 0xBF58476D1CE4E5B9
         z = (z ^ (z >> 27)) × 0x94D049BB133111EB
         return z ^ (z >> 31)                   (all mod 2^64)
```

A **stream** is a SplitMix64 state seeded by
`fnv1a64(seed_bytes ‖ name ‖ ordinals…)` where `seed_bytes` is the region seed as
8 big-endian bytes, `name` is the stream name in UTF-8, and each ordinal is 8
big-endian bytes. `draw(name, lo, hi, *ordinals)` returns
`lo + (next() mod (hi − lo + 1))`; `draw_weighted(name, w, *ordinals)` returns
the index `i` with `Σ_{j<i} w_j ≤ next() mod Σ w < Σ_{j≤i} w_j`. Modulo bias is
accepted and is part of the contract (it is deterministic). Every draw in §4 is
in a fixed order; a stream is used for exactly one purpose; a purpose that
repeats (per fork, per stretch) passes its ordinal.

### 8.2 Noise

`noise2(x, y)` is value noise on the integer lattice: at lattice point `(i, j)`
the value is `draw("noise", 0, 65535, i, j) / 65535`, interpolated with the
quintic `6t⁵ − 15t⁴ + 10t³` in each axis. Inputs and outputs are `float64`;
implementations agree to 1e-9, and every use of `noise2` in this contract is
quantised to millimetres before it is stored or compared.

### 8.3 Replay

The world is a projection over the ledger and the spend log (invariant 14):

- **Region generation input** `(seed, levels, params, region_index,
  generator_version)` is recorded in the spend log at region start. Regeneration
  from that record is exact. The seed itself is derived by the app from the
  ledger (the recommended derivation is `fnv1a64` of the region-start event's
  id) but the contract takes it as given.
- **Position** derives from spends (which leg, how far along it: `s = length_m ×
  spent / cost_mp`, integer metres).
- **Node states** (§2.10) derive from spends and the app's own records of
  interactions; the contract does not store them.
- A late workout reconciles Move Points and therefore position; nothing in the
  world needs to be "undone", because nothing in the world was stored.

### 8.4 The clock

Weather (§4.6) and light (§2.5) read the device clock. They are the only
non-ledger inputs, and both are quantised (per day, per hour band) and keyed to
the region seed, so two launches on the same day agree and a replay on a later
day differs only in weather and light — never in the road, the nodes, the
biomes, or anything that is spent on.

### 8.5 Golden files

`assets/world/regions/` holds generated regions for fixed inputs, with
manifests. The Python reference generated them; any port must reproduce them
byte for byte (W-DET-02). `assets/world/vistas/` holds composer outputs at fixed
`(region, leg, s)`.

---

## 9. Copy, names and the no-instruction rule

### 9.1 What the world says

Every string the world emits — node names, landmark names, biome names, boss
names, gate copy, NPC lines, node descriptions, death copy — is either from a
registry or generated by §9.2, and every one is subject to §9.4.

### 9.2 Name generation

A biome has a **vocabulary**: lists of `heads` and `tails`. A node name is
`draw("name_head") + " " + draw("name_tail")` from the band's biome, with a
kind-specific tail list for non-waypoints (campfire: hearth, rest, stones;
merchant: pedlar, stall, cart; treasure: cache, hoard; event: cairn, sign;
boss: the boss's registry name). Node ids are the name in identifier form
(lower-case, underscores) with a numeric suffix on collision.

### 9.3 Gate copy

A locked gate shows its verb and the level it wants, from §2.9 and the gate:
"Climb · 70". It never names the skill in words the player trains by (the verb
is the name), never says what to do about it, and never changes wording with the
player's level.

### 9.4 The banned vocabulary

No emitted string may contain, case-insensitively, as a whole word: any skill id
of the character contract §2.1; `muscle`, `cardio`, `lift`, `lifting`, `run`,
`running`, `train`, `training`, `workout`, `session`, `set`, `rep`, `reps`, `gym`,
`exercise`, `stretch`, `meditate`, `meditation`, `rest day`; or any Hevy muscle
group name. The reference implementation carries the list in
`ironroad_world.copy.BANNED` and W-COPY-01 scans every string in every golden
file. Retrospective influence is allowed by the design; this rule is how the
world stays on the right side of the line without a reviewer.

### 9.5 The compendium reads the registry

Boss cards render §2.8 fields: name, tier, lean ("favours accuracy"), weakness
("vulnerable to crush"), and the app's attempt and kill counts. Reveal states
(undiscovered, encountered, killed, killed n times) are the app's; what is
revealed at `encountered` is exactly the lean and the weakness.

---

## 10. Versioning

The same rules as the character contract §10: semantic version; registries
append-only, never renamed, reordered or removed; MINOR for an added entry
(biome, boss, weather, prop class, NPC role, music set, stage socket), PATCH for
clarifications and tolerances, MAJOR for anything else.

Two additions:

- **Generator version.** The generator carries its own version, recorded in the
  region file and in the spend-log input. A change to any step of §4 or §8 is a
  generator MINOR bump if it changes any golden file, and the golden files are
  regenerated in the same change. A region in progress keeps the document it
  started with (§8.3); the app persists the emitted region document as a cache
  keyed by its hash and never regenerates an in-progress region with a newer
  generator.
- **Region files are forward-readable.** A reader ignores unknown fields.
  Unknown registry ids are an error, never a fallback.

---

## 11. Pipeline

### 11.1 Layout

```
docs/world/world-contract.md
tools/world/
    README.md, requirements.txt
    ironroad_world/       contract, rng, noise, graph, layout, road, biomes,
                          stages, composer, copy, bosses, validate, manifest, cli
    tests/                the conformance suite
assets/world/
    specs/regions/<name>.spec.json           generation inputs
    regions/<name>.region.json               golden outputs + manifests
    vistas/<name>.vista.json                 golden composer outputs + manifests
    previews/<name>.png                      chart and vista previews
    props/<id>/<id>.glb, <id>.spec.json      world props (glTF, per §11.3)
```

### 11.2 Region spec

```json
{"contract": "1.0.0", "kind": "region", "id": "lowlands_seed_42",
 "seed": "000000000000002a", "levels": [ …15 ints… ], "region_index": 0,
 "params": { … Appendix A overrides … },
 "outputs": {"region": "assets/world/regions/lowlands_seed_42.region.json",
             "manifest": "…", "preview": "…"}}
```

`python -m ironroad_world build <spec>` generates, validates, previews and
writes the manifest; `validate <region.json>` runs the suite on any region
document, including hand-written ones; `verify` checks every manifest;
`compose <region.json> <leg id> <s> <weather> <light>` writes a vista document.

### 11.3 World props

A prop is a glTF per the character contract's encoding, authored with its
ground anchor at the origin, +Y up, its front toward +Z, in metres. Its spec
declares `class`, `footprint_m`, `bands`, `biomes`, `silhouette` (`spire`,
`mass`, `spread`, `low`) and a triangle budget by class: tree 1 500, rock 800,
ruin 4 000, structure 3 000, marker 200, light 300, creature 1 200 (W-PROP-01).
Props bake like garments: per bake profile, at the profile's yaws, once, because
they do not deform. The character contract's manifest and toolchain rules apply.

### 11.4 Manifests

As the character contract §11.5: spec, inputs (spec, every module of
`ironroad_world`, `requirements.txt`), outputs, toolchain, fingerprint. A test
recomputes them (W-MAN-01).

---

## 12. Conformance tests

| id | subject | checks |
|---|---|---|
| W-REG-01 | contract.py | registries in this document match the code |
| W-ROAD-01 | region | every leg's centreline grade ≤ 0.15 m/m |
| W-ROAD-02 | region | leg control points start and end on their nodes; `length_m` within 10 % of the spline's arc length |
| W-GRAPH-01 | region | one entrance, one boss sink, all nodes connected both ways, acyclic |
| W-GRAPH-02 | region | boss has the greatest depth; depths consistent |
| W-GRAPH-03 | region | ≤ 2 forks, 2 branches each, both branches carry a non-waypoint, no nesting |
| W-GRAPH-04 | region | campfire within 3 legs on every path; never 5 legs without one; kind counts; longest path 9–15 |
| W-GRAPH-05 | region | every shortcut bypasses a road path with no reward node or boss and costs less |
| W-GRAPH-06 | params | reveal guard holds |
| W-BIO-01 | contract | every biome has a floor > 0; from any skill vector every biome has non-zero weight |
| W-BIO-02 | region | bands contiguous, ≥ 2 legs, no adjacent repeats |
| W-BOSS-01 | contract | leans and weaknesses drawn from the closed vocabularies; no training term |
| W-BOSS-02 | generator | any 3 consecutive region indices with the same tier cover all three leans |
| W-STAGE-01 | contract | campfire stage sockets coincide with the character contract's camp sockets |
| W-COMP-01 | vista | framing never covers the road within 15 m |
| W-COMP-02 | vista | no non-stage footprint on the carriageway |
| W-COMP-03 | vista | no composer prop inside a stage radius |
| W-COMP-04 | vista | exactly one focal landmark |
| W-COMP-05 | vista | band budgets |
| W-MAP-01 | chart | reveal shows ≥ 3 legs and every branch within them; foreclosed branches hidden past the fork |
| W-MAP-02 | chart | positions inside content_size; rows by depth; lanes ≤ 3 |
| W-COPY-01 | all outputs | no banned word in any string |
| W-DET-01 | region | every number is an integer; file is canonical JSON |
| W-DET-02 | generator | golden files reproduce byte for byte |
| W-DET-03 | composer | same `(region, leg, s, weather, light)` → same vista; two adjacent `s` share every stretch prop they both see |
| W-PROP-01 | prop | budget, anchor, spec fields |
| W-MAN-01 | manifests | hashes recompute; toolchain pinned |

---

## 13. Decisions and reasons

**13.1 Road coordinates.** Everything placed relative to the road is placed
relative to the character, because the character stands on the road facing along
it. That single identity — the character's frame is the road frame at its `s` —
is what makes the campfire's fire the same fire the camp animation lights, with
no transform to get wrong.

**13.2 A graph, not a list.** Branches and shortcuts are the design's, and a
list cannot hold them. Depth reproduces the app's `legIndex` exactly on linear
regions, so the authored region and its tests survive unchanged.

**13.3 Generation specified as steps with named streams.** The app will run the
generator in Swift. Without an exact PRNG and an exact draw order, "the same
seed" means nothing across languages, and a region would change when the app
updated. SplitMix64 is twenty lines and has no floating point.

**13.4 Weights over a floor.** The living-world design says variety is not a
hierarchy. A floor makes every biome reachable from every skill vector; affinity
only tilts. Nothing here can lock a biome behind a training pattern, and a test
proves it (W-BIO-01).

**13.5 Banned vocabulary as a test.** Invariant 18 ("no surface instructs the
user what to train") is a rule about copy, and copy is what a generator will
produce most of. A word list is crude and it is enforceable; a reviewer's
judgement is neither reliable nor mechanical.

**13.6 Boss rotation, not per-region roster.** The design's "roster covers the
spread" cannot be met inside a region that has one boss; the rotation across
consecutive regions is what actually prevents a training pattern being
systematically favoured, and it is testable.

**13.7 Weather and light off the ledger.** The design wants the aura at its most
striking at night and in weather; that needs the clock. Quantising to a day and
keying to the seed keeps it deterministic within a day and keeps it out of
everything that costs Move Points.

**13.8 Composition as a function of `s`.** The design left open whether the
journey scrolls continuously or moves between composed vistas. A composer that
is continuous in `s` and deterministic per stretch serves both, so the question
becomes a camera choice and stops being an architecture choice.

**13.9 Rejected.** Storing a generated region's node states in the region file
(they are the app's, derived from spends). A per-branch training requirement
(invariant 2). Weather from the skill vector alone (it would never change).
Float coordinates in region files (two implementations would drift). Nested
forks (three lanes are the most a phone-width chart reads).

---

## Appendix A. Generation parameters

| name | default | constraint |
|---|---|---|
| legs_min, legs_max | 9, 15 | 9 ≤ min ≤ max ≤ 15 |
| forks_max | 2 | ≤ 2 |
| shortcuts_max | 2 | |
| leg_cost_min, leg_cost_max | 8, 15 | min ≥ 1 |
| metres_per_mp | 12 | |
| largest_single_spend | 18 | the design's four-hour hike |
| reveal_legs | 3 | must satisfy §4.4 step 10 |
| gate_delta_min, gate_delta_max | 3, 12 | |
| region_index | 0 | the region's ordinal in the player's history |
| camp_gap_max | 5 | legs |
| camp_first_max | 3 | legs |

## Appendix B. Region document schema

Fields, all required unless marked:

- `contract`, `generator`: version strings.
- `id`, `name`, `seed` (16 hex chars), `levels` (15 ints).
- `biome_bands`: list of `{from_depth, to_depth, biome}` covering 0..max_depth
  contiguously.
- `nodes`: list of `{id, kind, depth, position{x,y}, name, road{x_mm,y_mm,z_mm},
  state?}`; `state` is never written by the generator.
- `legs`: list of `{id, from, to, kind, cost_mp, length_m, control_mm,
  gate?{skill, level}}`; `gate` only on shortcuts.
- `boss`: `{id, node}` with `id` a §2.8 boss and `node` the sink.
- `content_size`: `{width, height}`.
- `music`: `{weight, drone, tempo, air}` gains ×1000 as integers.

Serialised as canonical JSON (sorted keys, no whitespace) when hashed; the
committed file MAY be pretty-printed with 2-space indent and sorted keys, and
that is what the golden files use.

## Appendix C. Vista document schema

```json
{"contract": "1.0.0", "region": "…", "leg": "…", "s_m": 240, "weather": "mist", "light": "dawn",
 "road": [{"s_m": 240, "x_mm": …, "y_mm": …, "z_mm": …, "tx": …, "tz": …}, … every 2 m to s + 60],
 "focal": {"class": "ruin", "asset": "…", "x_mm": …, "y_mm": …, "z_mm": …, "yaw_deg": …},
 "props": [{"band": "near", "class": "tree", "asset": "…", "x_mm": …, "y_mm": …, "z_mm": …, "yaw_deg": …, "stretch": 12}, …],
 "stage": {"node": "…", "kind": "campfire", "sockets": {"fire": {…}, …}} | null,
 "terrain": {"amplitude_mm": …, "water_mm": … | null, "biome": "…"},
 "sky": {"light": "dawn", "weather": "mist", "visibility_m": 90}}
```

## Appendix D. Glossary

| term | meaning |
|---|---|
| region | a DAG of nodes and legs with one entrance and one boss |
| leg | a road or shortcut between two nodes, priced in Move Points |
| depth | longest road path from the entrance, in legs; the app's `legIndex` |
| road coordinates | `(s, u, h)`: along, across (left positive), up |
| stage | a node's set of sockets in the character's frame at its mark |
| vista | the composed view ahead from a road position |
| stretch | a 20 m unit of road that owns its props |
| band | near / mid / far / sky depth bands |
| stream | a named, seeded SplitMix64 sequence used for one purpose |
| golden file | a committed generator output any port must reproduce |
