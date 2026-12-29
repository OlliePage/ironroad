# Ironroad World Contract

> **Current visual authority (2026-09-08):** `docs/art/visual-standard.md`
> and `design/style/approved-visuals.json` record the approved character/fight
> look and Closer map framing. `docs/product/2026-09-08-intent-only-combat.md`
> makes intent-only binding. These supersede conflicting presentation guidance
> below, not mesh/generator schemas or combat balance. Read them before visual
> work; run `python3 tools/art/validate_art.py` before handing it off.

**Version:** 1.1.0 · **Generator:** 1.1.0 (1.0.0 still runs) · **Date:** 2026-12-28 · **Status:**
Proposed, decide-once. Revised after an eight-lens adversarial review; the
findings and their resolutions are in §13.

This is the companion to `docs/character/character-contract.md`. That document
fixes the character; this one fixes **everything the character walks through**:
the region graph the game runs on, the road, the nodes (campfire, merchant,
treasure, event, boss) and their stages, the bosses, the procedural generation of
regions from the skill vector, the composition of the journey view, the route
map, and the pipeline for world assets. It is written so that a biome, a prop, a
node stage, a boss or a region authored later fits first time, and so that a
generated region is a deterministic projection over the ledger that two
implementations — the Python reference and the app's Swift — reproduce byte for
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
| Authoring a biome, prop or landmark | §1, §2.3, §2.6, §6, §11, Appendix E |
| Authoring a node stage or an NPC | §2.1, §2.7, §5, §9 |
| Authoring a boss | §2.8, §7, §9 |
| Hand-writing a region | §3, §11.2, Appendix B |
| Porting the generator or composer to Swift | §4, §6, §7, §8, Appendices A–C, every golden file |
| Building the journey renderer or the route map view | §1, §5, §6, §7 |
| Changing this contract | §10 |

The registries in §2 and Appendix E are mirrored in
`tools/world/ironroad_world/contract.py`; a test fails if they drift (W-REG-01).
The generator in `tools/world/` is the reference implementation and its
committed outputs are the golden files any other implementation must reproduce
(W-DET-02).

**Platform scope.** No region document, vista or chart is ever rendered on
watchOS (invariant 21). The region-document model, W-GRAPH-01/02 validation and
the §7 step 5 reveal rule are data and live in `app/sources/Shared` (which compiles into
the Watch but renders nothing there); the generator, road sampler, composer and
chart layout live in an iOS-only target.

---

## 1. Space, the road and road coordinates

### 1.1 One space

The world uses the character contract's canonical space unchanged: metres,
right-handed, +Y up, ground at y = 0 where the road is flat. Everything the
character contract says about units, identifiers (`[a-z][a-z0-9_]*`), glTF
interchange, quantisation and the render volume applies to world assets. This
document adds no second convention. Integer millimetres are the unit of every
stored coordinate.

### 1.2 The road is the spine

A region's physical form is its **road**: one centreline per leg, joined at
nodes. Every leg has its own arc-length parameter `s`, in millimetres from the
leg's `from` node. Everything in the world is placed in **road coordinates**:

| coordinate | meaning |
|---|---|
| `s` | millimetres along the current leg's centreline from the leg's `from` node |
| `u` | lateral offset in millimetres; **positive is the character's left** when facing along the road (+X in the road frame) |
| `h` | height above the road surface at `(s, 0)`; in world terms `h = y − origin(s).y` |

The **road frame** at `s` is a rotation about +Y: let `T` be the centreline
tangent (§1.3) and `T_h = normalise(T.x, 0, T.z)`; then `+Z = T_h`,
`+Y = (0, 1, 0)`, `+X = Y × Z = (T_h.z, 0, −T_h.x)`. The frame is orthonormal by
construction; `world = origin(s) + u·X + h·Y`. `T_h` is never degenerate because
W-ROAD-01 bounds the grade and W-ROAD-03 keeps consecutive road samples apart in
XZ. Because the character faces +Z in its own space, placing the character at
`(s, 0, 0)` with its root aligned to the road frame is the identity transform:
the character contract's sockets (`socket_fire` at (0.55, 0, 0.30), `socket_pet`
at (0.35, 0, −0.90)) land in road coordinates unchanged. **This is the reason road
coordinates exist**: a campfire node's fire is the character's own camp fire, at
the same point, with no transform.

### 1.3 Centrelines

A leg's centreline is defined by its integer control points `P_0 … P_{n−1}`
(`control_mm`, `n ≥ 2`; §3.4) and is **the polyline of road samples** produced by
this procedure, which every implementation follows exactly:

1. For `n = 2` the road samples are `mm(lerp(P_0, P_1, i/64))`, `i = 0 … 64`;
   skip to step 5.
2. Phantom end points `P_{−1} = 2P_0 − P_1` and `P_n = 2P_{n−1} − P_{n−2}`
   (integers). Knot distance `d(A, B) = sqrt(sqrt(dx·dx + dy·dy + dz·dz))` in
   `float64` (IEEE `sqrt` is correctly rounded on every platform; `pow` is not
   used). Knots: `t_0 = 0`; `t_{i+1} = t_i + d(P_i, P_{i+1})` for `i = 0 … n−2`;
   `t_{−1} = 0 − d(P_{−1}, P_0)`; `t_n = t_{n−1} + d(P_{n−1}, P_n)` (the phantom
   points make these equal to `−d(P_0, P_1)` and `t_{n−1} + d(P_{n−2}, P_{n−1})`).
3. Segment `k` (`k = 0 … n−2`) runs `P_k → P_{k+1}` using `P_{k−1} … P_{k+2}` and
   is evaluated at `t = t_k + (t_{k+1} − t_k) · (i / 64)`, `i = 0 … 64` (the last
   sample of one segment is the first of the next), by the Barry–Goldman
   recursion, each line evaluated left to right in `float64`, per coordinate:

   ```
   A1 = ((t1 − t) / (t1 − t0)) · P0 + ((t − t0) / (t1 − t0)) · P1
   A2 = ((t2 − t) / (t2 − t1)) · P1 + ((t − t1) / (t2 − t1)) · P2
   A3 = ((t3 − t) / (t3 − t2)) · P2 + ((t − t2) / (t3 − t2)) · P3
   B1 = ((t2 − t) / (t2 − t0)) · A1 + ((t − t0) / (t2 − t0)) · A2
   B2 = ((t3 − t) / (t3 − t1)) · A2 + ((t − t1) / (t3 − t1)) · A3
   C  = ((t2 − t) / (t2 − t1)) · B1 + ((t − t1) / (t2 − t1)) · B2
   ```

   with `(P0, P1, P2, P3) = (P_{k−1}, P_k, P_{k+1}, P_{k+2})` and
   `(t0, t1, t2, t3)` their knots.
4. Each sample is quantised to millimetres (§8.2). The **road samples** are the
   resulting integer points; the road is the polyline through them.
5. The **arc table** is the cumulative chord length of that polyline in
   millimetres (integer sums of `mm(sqrt(dx²+dy²+dz²))` per chord, the sum of
   squares in integers); its last entry is the leg's **arc length** `L`, stored as
   `arc_mm`.

`frame(leg, s)` is defined for `0 ≤ s ≤ L` (callers clamp or reject outside it):
find the polyline interval containing `s` by the arc table (the first interval
whose cumulative end ≥ `s`), position `mm()` of the linear interpolation between
its two samples (`float64`, `p = a + (b − a) · ((s − s_a) / (s_b − s_a))`),
tangent `T` the integer chord of that interval.
The road surface is flat across `|u| ≤ 1 200` (the carriageway, 2.4 m wide) and
follows the terrain (§6.3) beyond it. Grades: consecutive road samples rise or
fall by at most **0.15 mm per mm** of horizontal distance (W-ROAD-01), and are
at least 100 mm apart in XZ (W-ROAD-03).

### 1.4 The camera

**Decided:** the world camera is a **perspective** camera. In the road frame at
the character's `s` it stands at `(u, h, Δs) = (0, 3 500, −5 000)` mm and aims at
`(0, 1 200, +1 500)`, vertical field of view 40°, portrait; that is an elevation
of about 19.5°, matching the character sprite's orthographic bake at 20°. The
character sprite is composited at the depth of `s`. Every composition rule and
W-COMP-01 assume this camera (§13.9). An orthographic world camera cannot show a
vanishing point, and the design's reason for the journey view is that a
receding road shows the horizon.

---

## 2. Registries

Ordered, append-only, ordinal-stable (see §10). The ordinals are serialised in
region files and in the PRNG stream names (§8), which is why order is contract.

### 2.1 Node kinds

The app's `WorldMapNode.Kind` and the server's `JourneyNodeKind`, which carry
the same raw values. A region has exactly one `boss`, which is the sink of the
graph, and its entrance is the unique node with no incoming leg (a `waypoint`).

| # | id | what happens there | stage (§5) |
|---|---|---|---|
| 0 | waypoint | nothing; a place on the road with a name | `stage_waypoint` |
| 1 | campfire | restore Energy, upgrade equipment, set the respawn point | `stage_campfire` |
| 2 | merchant | sell loot for coins; buy gear; one reforge service | `stage_merchant` |
| 3 | treasure | a guaranteed drop | `stage_treasure` |
| 4 | event | a clue scroll or a lamp | `stage_event` |
| 5 | boss | the region's encounter | `stage_boss` |
| 6 | den | one species, fought as often as the player likes | `stage_den` |
| 7 | gather | one yield per arrival from the node's gather table | `stage_gather` |

**Decided:** a campfire becomes the respawn point when the character stands on
it; before any, the entrance (§13.10).

> **Amended 2026-09-23 (fights design, `fi-world-amendments`).** `den` and
> `gather` are appended from
> `docs/product/2026-09-03-fights-monsters-and-loot.md` ("Dens", "Gathering
> nodes"); the app and the server already carry both. A den names its species
> and a gather node its gather table (the app's `WorldMapNode.speciesID` and
> `gatherTableID`). Generator 1.0.0 places neither: its node-kind prefix is
> #0–#5 (§10). Generator 1.1.0 places both, by §4.10.

### 2.2 Leg kinds

| # | id | cost | traversal | shows as |
|---|---|---|---|---|
| 0 | road | `cost_mp` from §4.4 | always | the road |
| 1 | shortcut | `cost_mp` from §4.5, less than the road path it bypasses | gated on `gate` (§2.9) | a faded chalk path with a padlock at its start until unlocked |

A shortcut connects two main-path nodes (§4.5): its interior road path contains
only `waypoint` nodes that are neither forks nor rejoins, it never ends at the
boss, and no two shortcuts share a node (W-GRAPH-05: shortcuts skip travel,
never reward nodes and never a boss). A gate `(skill, level)` is **open** when the
player's **peak** level in `skill` (the projection the app's pets read) is
≥ `level`; decay never re-locks it, and nothing is stored (§8.3). Gate levels are
drawn from a fixed ladder independent of the player's levels (§4.5), which is
what makes "unlocked forever, in every region" real.

### 2.3 Biomes

A biome is a look for a stretch of road. Its full record (Appendix E) has an
**affinity** over the fifteen skills, a **floor** weight, terrain numbers, a
water side, a road style, a palette, prop tables per band, focal classes, a
sound set and a name vocabulary. Selection is §4.3. Every biome has a floor so
that **every biome is reachable from every skill vector**, and a fully trained
affinity adds the same tilt to every biome (W-BIO-01). Variety is not a
hierarchy: no biome is the "good" one, and no rule in this document ranks them.

| # | id | affinity (skills) | floor (‰) | amplitude (mm) | base (mm) | water (mm) | water side | road style |
|---|---|---|---|---|---|---|---|---|
| 0 | lowland_moor | — | 1000 | 1500 | 0 | — | none | packed earth, trail stones |
| 1 | basalt_quarry | chest, back, shoulders, quads, glutes | 350 | 4000 | 0 | — | none | cut stone, sleepers |
| 2 | pine_scarp | quads, calves, hamstrings | 350 | 8000 | 0 | — | none | switchback earth |
| 3 | flooded_causeway | endurance, conditioning | 350 | 300 | −350 | −50 | both | raised causeway |
| 4 | shingle_coast | endurance, conditioning | 350 | 600 | −400 | −50 | right | shingle |
| 5 | still_grove | prayer, flexibility | 350 | 1200 | 0 | — | none | mossed flags |
| 6 | forge_road | chest, triceps, shoulders, forearms | 350 | 400 | 0 | — | none | iron-shod road |
| 7 | high_fell | core, flexibility, endurance | 350 | 6000 | 0 | — | none | sheep track |

`amplitude` and `base` are the terrain field's (§6.3); `water` is the water
plane's height where `water side` covers the sign of `u` (`right` is `u < 0`).

### 2.4 Weather states

| # | id | visibility (mm) | precipitation | wind |
|---|---|---|---|---|
| 0 | clear | 300 000 | none | still |
| 1 | overcast | 300 000 | none | light |
| 2 | drizzle | 220 000 | light | light |
| 3 | rain | 160 000 | heavy | gusting |
| 4 | mist | 90 000 | none | still |
| 5 | wind | 300 000 | none | strong |

Weather is selected per **world day** (§4.6). `visibility` caps the far band.

### 2.5 Light rigs

| # | id | local hours (half-open) | sun elevation (°) | key |
|---|---|---|---|---|
| 0 | dawn | [05, 08) | 8 | warm low, long shadows; `mist` visibility reads 60 000 |
| 1 | day | [08, 17) | 45 | neutral |
| 2 | dusk | [17, 20) | 6 | warm low from the other side |
| 3 | night | [20, 05) | −20 | cool, aura at full effect |
| 4 | storm | replaces dawn, day and dusk when the weather is `rain`; never night | 30 | flat, desaturated |

The light rig is a pure function of the device's local hour and the day's
weather (§8.4).

### 2.6 Prop classes and bands

A prop is a world asset. Its **class** says what it is for; its **band** is
fixed at placement by `|u|` alone.

| # | class | footprint radius (mm) | bands allowed | notes |
|---|---|---|---|---|
| 0 | tree | 400–2000 | near, mid, far | framing candidates |
| 1 | rock | 300–3000 | near, mid, far | |
| 2 | ruin | 1000–6000 | mid, far | landmark candidates |
| 3 | water | — | mid, far | a plane at the biome's water height, never a prop mesh |
| 4 | structure | 1000–8000 | near, mid, far | carts, stalls, gates, shrines |
| 5 | marker | 100–500 | near | trail stones, cairns, signs |
| 6 | light | 100–1000 | near, mid | fires, lanterns; emissive |
| 7 | creature | 200–1500 | mid, far | wildlife; animated; never on the carriageway |
| 8 | boss | 2000–6000 | stage only | the boss mesh at `boss_mark`, authored facing +Z |

Bands are by `|u|` of the prop's **centre**, fixed when the prop is placed; a
prop's footprint disc must also clear the carriageway (`|u| − r ≥ 1 200`) unless a
stage places it on purpose (W-COMP-02):

| band | `|u|` (mm) | vista window along `s` (mm from the character) | purpose |
|---|---|---|---|
| near | 1 200–8 000 | [−12 000, +15 000] | framing, markers, the stage |
| mid | 8 000–40 000 | [−12 000, +60 000] | texture, the focal landmark |
| far | 40 000–300 000 | [−12 000, +visibility] | silhouettes, the horizon |
| sky | — | ∞ | light rig, weather |

The window says which props of a band a vista at `s` contains (§6.1); W-COMP-05
counts table-row props only (§6.2 step 3), since markers, framing slots and
stations are bounded by construction.

### 2.7 NPC roles

| # | id | at node kind | faces |
|---|---|---|---|
| 0 | pedlar | merchant | the character mark |
| 1 | smith | campfire (when upgrade is offered) | the anvil |
| 2 | pilgrim | event | the road ahead |
| 3 | sentry | boss (the gate keeper) | the character mark |

NPC copy is governed by §9.4 and NPC reactions by §5.1: no NPC ever names a
skill, a muscle group, a modality or a session, and no reaction is keyed to the
absence of anything.

### 2.8 Bosses

Every tier carries all three leans, so the rotation of §4.5 covers the spread
(W-BOSS-03). Leans are `max_hit | accuracy | defence`; weaknesses
`crush | pierce | slash | fire`. Neither may be a skill, a muscle group or a
modality (W-BOSS-01).

> **Amended 2026-09-23 (fights design, `fi-world-amendments`).** Bosses are
> species. The **species registry** (`game/sources/IronroadCore/SpeciesRegistry.swift`)
> is the one record of every species, bosses and lesser species alike: id,
> name, kind, tier, biomes, lean, weakness, resistances, statistics, moves and
> their tells, pattern, escape threshold, art, drop table and the boss flag. The
> fight, the species card and the compendium all render from it. A boss is a
> species with the boss flag set, and bosses keep the ids and tiers below.
>
> The table below is the world's read of the registry's bosses: the fields
> generation (§4.5 step 21, §9.2), validation (W-BOSS-01) and composition (§5)
> use, and nothing else. Each row MUST agree with the registry's entry of the
> same id, in the same order, and the registry MUST hold no other boss
> (W-BOSS-04). The former `drops` column is retired: the registry carries each
> species' drop table itself, and the `drops_*` ids it named never existed in
> the app. `stage radius` stays here, since it is a fact about the world, not
> the fight. Lesser species appear in the world only through dens and wild
> encounters (§4.10), which read the registry's `tier`, `biomes` and boss flag.

| # | id | name | tier | lean | weakness | stage radius (mm) | art |
|---|---|---|---|---|---|---|---|
| 0 | anvil | The Anvil | 1 | max_hit | crush | 8 000 | boss_anvil |
| 1 | warden | The Drowned Warden | 1 | defence | pierce | 8 000 | boss_warden |
| 2 | ash_king | The Ash King | 2 | accuracy | fire | 10 000 | boss_ash_king |
| 3 | cairn_wight | The Cairn Wight | 2 | defence | crush | 8 000 | boss_cairn_wight |
| 4 | reeve | The Iron Reeve | 3 | max_hit | slash | 10 000 | boss_reeve |
| 5 | pale_hart | The Pale Hart | 3 | accuracy | pierce | 12 000 | boss_pale_hart |
| 6 | moss_witch | The Moss Witch | 1 | accuracy | fire | 8 000 | boss_moss_witch |
| 7 | quarry_king | The Quarry King | 2 | max_hit | slash | 10 000 | boss_quarry_king |
| 8 | drowned_abbot | The Drowned Abbot | 3 | defence | crush | 10 000 | boss_drowned_abbot |

`art` is the silhouette/art asset id the compendium renders. A boss mesh is a
§2.6 `boss` prop under `design/assets/world/bosses/<id>/`, budget 6 000 triangles,
authored facing +Z.

### 2.9 Traversal verbs (gates)

One verb per skill. A shortcut's gate is `(skill, level)`; its verb and display
form are looked up here and are the only thing the gate says. Display strings
are scanned by W-COPY-01 like every other emitted string.

| skill | verb | display | gate glyph |
|---|---|---|---|
| quads, calves | climb | Climb | rock face |
| back, biceps | haul | Haul | rope |
| chest, triceps | force | Force | jammed door |
| shoulders | hoist | Hoist | portcullis |
| glutes, hamstrings | leap | Leap | chasm |
| core | balance | Balance | beam |
| forearms | grip | Grip | chain |
| endurance | cross | Cross | moor |
| conditioning | sprint | Dash | timed gate |
| flexibility | squeeze | Squeeze | grate |
| prayer | walk_on_water | Walk on water | consecrated ford |

> **Amended 2026-12-29 (`wd-shortcuts`).** Since decision 1 a gate may name the
> skill as well as the verb, so it reads "Haul · Back 60". The same decision's
> vocabulary list keeps "sprint" off every screen, so that gate says "Dash".

### 2.10 Node states and glyphs

A node's marker on the route map and its stage in the world differ by **glyph**,
never by colour alone (invariant 20).

| # | state | meaning | glyph |
|---|---|---|---|
| 0 | hidden | beyond the reveal | not drawn |
| 1 | revealed | visible, not yet reached | outline |
| 2 | reached | the character has stood here | filled |
| 3 | spent | its interaction is used up | filled with a bar |

Two boolean **overlays** are drawn over the base glyph: `respawn` (a flame; the
campfire the player respawns at) and `pile` (a sack; the boss or den node while
the player's dropped pile lies there). *Den added 2026-09-23 with §2.1's den; a
pile left by a wild encounter lies on a leg, not a node, and how the chart
shows it is left to the app.*

Shortcut legs draw locked (dashed chord, padlock glyph, gate copy) or unlocked
(solid chord, no padlock).

### 2.11 Music sets

| # | id | driven by (integer per-mille gain, §4.7) |
|---|---|---|
| 0 | weight | mean of the ten lifting skills (character contract §2.1 #0–#9) |
| 1 | drone | prayer |
| 2 | tempo | endurance, conditioning |
| 3 | air | flexibility |

Ids only: the audio itself is a product asset.

---

## 3. The region graph

### 3.1 Definition

A region is a **directed acyclic graph**. Nodes are §2.1 kinds; legs are §2.2
kinds. Exactly one node has no incoming leg (the **entrance**, a `waypoint`) and
exactly one node has no outgoing leg (the **boss**). Every node is reachable from
the entrance and reaches the boss (W-GRAPH-01).

A node's **depth** is the number of legs on the longest road path from the
entrance to it. The boss has the greatest depth (W-GRAPH-02). On a linear region
depth equals the app's `legIndex`.

**Decided:** the app's `WorldMapRegion` is the linear special case. To consume
forked regions it gains a `legs` array and derives depth from it; its
`validate()` replaces `duplicateLegIndex` and `legIndexGap` with W-GRAPH-01/02;
`node(atLegIndex:)` is removed; `WorldMapReveal.revealedNodes` takes the graph
and the spend log and implements §7 step 5; `MapPoint` decodes from integers
(§13.2). Until that lands, the generator profile `forks_max = 0,
shortcuts_max = 0` emits regions the current app accepts, and the linear golden
region passes the current validator's rules (W-APP-01). *From 2026-12-29
(`wd-shortcuts`) the app also takes shortcuts: a region a beaten boss opens
tries for one at up to eight places on each road, and up to twelve roads, and
leaves `largest_single_spend` one leg under the reveal, since a shortcut has to
fit inside it (§4.5 step 20). Without that, no road at 2 or 4 Move Points a leg
could hold one, and one road in ten at 7 or 10. It shows every node up to the
furthest one step 5 of §7 reaches. Later the same day (`wd-route-forks`) it took
forks too, two at the most, and counts legs by depth: both branches of a fork are
as long as each other, so once one is taken the road is a line again. The journey
has both branches of an undecided fork beside the line, and the main one in it.*

### 3.2 Branches

A node with two outgoing road legs is a **fork**; the node where its two branches
meet again is its **rejoin**. Both branches of a fork **rejoin** before the boss.
A fork's outgoing road leg is **foreclosed** when the spend log contains a spend
on the fork's other outgoing road leg: foreclosed legs are not traversable, and
the chart treats them and everything reachable only through them as absent
(§7). A respawn at a campfire before a taken fork therefore cannot reopen the
untaken branch.

Constraints (W-GRAPH-03):

- at most **2 forks** per region; a fork has exactly 2 outgoing road legs; forks
  never nest; two forks may share a node only as one's rejoin and the other's
  fork;
- branches differ in destination nodes, landmarks and loot, **never** in
  required training: no leg, node or branch carries any skill term except a
  shortcut's gate;
- both branches of a fork **contain** at least one non-waypoint node in their
  interior, so the choice is between things and not between lengths.

*Amended 2026-12-29 (`wd-route-forks`), for the regions a beaten boss opens. The
generator and its documents are as they were.*

- *One branch is the **harder**: the one with more dens, and the inserted one when
  they have as many. On each of its legs, the one into the rejoin with them, wild
  encounters are three times as likely, and whatever is beaten there leaves three
  times over what it would elsewhere. Where that makes no difference, in country
  where nothing of the region's tier lives and with no more dens, neither is
  harder; such a road is opened only if no seed gives a better.*
- *The odds are on the chart before the choice, a line for each branch: the chance
  that something steps out along it, and how many times over it pays. The chart
  also says that the other closes for good.*
- *A walk names the branch it takes at every fork it is the first into, in one
  request with the walk, and is refused if it leaves one out, names one that is
  closed, or names one it does not reach. The spend log keeps it (`ways`). A walk
  through a fork that names none is on the main branch.*
- *No shortcut touches the inside of a fork in an opened region, and a former self
  never stands there: neither is for somebody who took the other branch to miss.*

### 3.3 Nodes

Every region MUST have (W-GRAPH-04):

- a `campfire` within the first `camp_first_max` (3) legs of the entrance on
  every path, and no stretch of more than `camp_gap_max` (5) road legs without a
  campfire on any path (from generator 1.1.0, also no campfire within
  `boss_camp_gap_min` road legs of the boss, §4.10);
- between 1 and 2 `merchant`, 1 and 3 `treasure`, 1 and 3 `event` nodes;
- between `legs_min` (9) and `legs_max` (15) legs on its longest path;
- node ids unique, identifiers per the character contract §1.4, generated by
  §9.2.

### 3.4 Region file

The generator emits, and a hand author writes, one JSON document per region
(Appendix B). Arrays `nodes` and `legs` are in **creation order** (§4.0); that
order is the `node_ordinal` and `leg_ordinal` every stream uses.

```json
{
  "contract": "1.0.0",
  "generator": "1.0.0",
  "id": "region_000000000000002a",
  "name": "The Moor",
  "seed": "000000000000002a",
  "levels": [12, 9, 11, 8, 8, 5, 6, 4, 7, 3, 10, 22, 14, 6, 30],
  "params": {"...": "the Appendix A values used"},
  "biome_bands": [{"from_depth": 0, "to_depth": 5, "biome": "lowland_moor"}, {"from_depth": 5, "to_depth": 11, "biome": "pine_scarp"}],
  "nodes": [
    {"id": "moor_gate", "kind": "waypoint", "depth": 0, "lane": 0, "position": {"x": 517, "y": 1525},
     "name": "Moor Gate", "road": {"x_mm": 0, "y_mm": 0, "z_mm": 0}}
  ],
  "legs": [
    {"id": "moor_gate_grey_cairn", "from": "moor_gate", "to": "grey_cairn", "kind": "road", "cost_mp": 10,
     "length_m": 120, "arc_mm": 120610, "control_mm": [[0,0,0],[1712,0,40000],[-2130,0,80000],[0,0,120000]]},
    {"id": "grey_cairn_grey_ford_short", "from": "grey_cairn", "to": "grey_ford", "kind": "shortcut", "cost_mp": 8,
     "length_m": 96, "arc_mm": 231000, "gate": {"skill": "quads", "level": 70}, "control_mm": [[0,0,120000],[…]]}
  ],
  "boss": {"id": "anvil", "node": "the_anvil"},
  "content_size": {"width": 1024, "height": 1620},
  "music": {"weight": 150, "drone": 295, "tempo": 173, "air": 150}
}
```

(The example is illustrative — keys are shown in reading order, and the file on
disk is the committed form of Appendix B; the committed golden files are the
authority.) `position` is the route-map chart position (§7) in the app's plate
convention: origin top-left, `y` down. `road` is the node's world position in
millimetres.
`control_mm` are the leg's control points in millimetres in world space; the
first equals the from-node's `road` and the last the to-node's (W-ROAD-02).
`length_m` is the leg's nominal length in metres (`cost_mp × metres_per_mp`,
display copy); `arc_mm` is the arc length of §1.3 and is what position uses
(§8.3). Every number in the file is an integer (W-DET-01). A hand-authored
region sets `"generator": "hand"`, chooses its own 16-hex `seed`, omits `levels`
and `params`, and keeps its own chart positions (§7).

---

## 4. Generation

Generation is a pure function:

```
generate(seed: u64, levels: [15 × int in 1..99], params: Appendix A) → region document
```

`seed`, `levels` and `params` (which include `region_index`) are the
**generation input**. The app captures the input at region start and records it
in the spend log together with the emitted document's canonical hash (§8.3), so
replaying the ledger regenerates exactly this region and a late workout that
changes the level projection cannot change a region in progress. The generator
MUST succeed for every seed under the default parameters (W-GEN-01: 200
consecutive seeds generate and validate); the steps below are designed so that
no draw can leave a constraint unsatisfiable.

> **Amended 2026-09-06 (grill decision 33).** The generator's input is not
> lifetime `levels[15]`: it is the last ninety days of XP by skill, normalised
> to the same 0 to 1000 channel range, so a maxed grid still has shape and a
> season of different training visibly changes what generates next. The
> region-start record stores this vector alongside the document hash. This is
> a specification amendment only; the reference implementation's Python is out
> of scope for this pass and is not touched here.
>
> *How it is normalised, 2026-12-28 (chosen by Claude as a stand-in; question
> 37 is still Ollie's to settle).* Each skill's earned XP over the ninety days
> before the region starts is measured against the busiest skill's:
> `level_s = 1 + round(98 × xp_s / max xp)`, and 1 throughout when nothing was
> earned. Those fifteen numbers are the `levels` input, so every step below,
> every golden file and every recorded region stays as it is. XP from lamps is
> left out: the player picks where it goes. (`WorldTraining`.)

> **Amended 2026-09-22 (Ollie: reseed on refusal).** The steps below do not
> always keep every constraint satisfiable: in about one region in two hundred,
> two forks and the campfire-gap rule leave no candidate for an event (§4.2
> step 11), and the region fails W-GRAPH-04. Such an attempt is never emitted;
> §4.8 step 25 retries it under a derived seed. A region that passes on its
> first attempt is unchanged, so no golden file and no recorded region
> changes, and the generator stays 1.0.0 (§10); an input that used to be
> refused now yields a region.

### 4.0 Draw discipline

Every random choice draws from a named **stream** (§8.1). A stream is identified
by `(name, ordinals…)`; it is created on its first draw with the state
`fnv1a64(seed ‖ name ‖ ordinals)` and **persists for the rest of the `generate`
(or `compose`) call**; every `draw` on it advances it exactly once. A "redraw" is
the next draw on the same stream. Every repeated purpose passes the ordinal of
the thing it is drawing for, so iteration order never matters between streams;
within a stream the order is the order written here.

- `node_ordinal`: the order nodes are created — the main path `n_0 … n_{n_legs}`
  (ordinals `0 … n_legs`), then each placed fork's branch nodes in fork order,
  from the fork outward.
- `leg_ordinal`: the order legs are created — main-path road legs by from-depth
  (ordinal `j` for `n_j → n_{j+1}`), then each placed fork's branch legs in fork
  order from the fork outward, then shortcuts in creation order.
- Candidate lists are always in ascending `node_ordinal`.
- `draw(name, lo, hi, *ordinals)` with `lo > hi` is an error; every step below
  guarantees `lo ≤ hi` or says what to do.

### 4.1 Skeleton of legs

1. `n_legs = draw("length", params.legs_min, params.legs_max)`.
2. Main path: nodes `n_0 … n_{n_legs}` (kind `waypoint`, depth `i`, lane 0) and
   road legs `n_i → n_{i+1}`.
3. First campfire: `c = draw("camp_first", 1, params.camp_first_max)`; `n_c`
   becomes `campfire`.
4. Forks: `n_forks = draw("forks", 0, params.forks_max)`. For `k = 0 …
   n_forks − 1`, up to 8 attempts, each attempt drawing on the streams
   `("fork_len", k)` then `("fork_at", k)`: `len = draw("fork_len", 2, 3, k)`,
   `a = draw("fork_at", max(3, c), n_legs − 4, k)` (if `max(3, c) > n_legs − 4`
   the fork is skipped without drawing), `b = a + len`. Accept iff for every
   accepted fork `(a′, b′)`: `b ≤ a′` or `a ≥ b′` (a branch may begin at another's
   rejoin node, never elsewhere inside it). After 8 rejected attempts the fork is
   skipped. On accept: create branch nodes `br_{a+1} … br_{b−1}` (kind `waypoint`,
   depth `a+i`, lane `+1` for even `k`, `−1` for odd `k`) and branch legs
   `n_a → br_{a+1} → … → br_{b−1} → n_b`. `n_a` is the fork, `n_b` the rejoin.
   Because `a ≥ c`, the first campfire lies on the shared prefix of every path.

### 4.2 Node kinds

5. Campfire gaps: enumerate every entrance→boss path (depth-first, taking
   outgoing legs in creation order). Walking each path from the entrance,
   whenever `params.camp_gap_max` legs have passed since the last campfire on
   that path (the entrance counts as depth 0), the node at that point becomes
   `campfire`; if it is `n_{n_legs}` (the boss), the node before it on that path
   does. A node already a campfire simply resets the count.
6. The boss: `n_{n_legs}` becomes `boss`.
7. Counts: `n_merchant = draw("n_merchant", 1, 2)`, `n_treasure = draw("n_treasure", 1, 3)`,
   `n_event = draw("n_event", 1, 3)`.
8. **Candidates** are `waypoint` nodes with `2 ≤ depth ≤ n_legs − 2` that are
   neither a fork nor a rejoin node, in ascending `node_ordinal`.
9. **Choosing a kind.** Whenever a placement is made, the kind is: a kind with
   remaining count > 0 that has **no node yet**, in the order merchant, treasure,
   event; otherwise the kind with the largest remaining count (ties in that
   order); if every count is zero, `event` (this happens only for counts
   (1, 1, 1) with four branches and yields a second event, so the event total is
   never above 3).
10. **Forced placements.** For each placed fork in order, for each of its two
    branches (main-path segment `n_{a+1} … n_{b−1}` first, then the inserted
    branch): if the branch has an interior `waypoint`, its lowest-depth interior
    waypoint receives the kind of step 9 and that count is decremented (unless it
    was already zero). If the branch has no interior waypoint (step 5 made its
    interior campfires), no placement is made and no count is decremented; the
    campfire already satisfies W-GRAPH-03.
11. **Free placements.** While some kind has remaining count > 0 and candidates
    remain: choose the kind `K` by step 9; let `C` be the remaining candidates;
    the `i`-th free placement of `K` (`i` from 0, counted per kind) takes
    `C[draw("place_" + K, 0, |C| − 1, i)]` — the stream is literally
    `place_merchant`, `place_treasure` or `place_event`. Because a kind with no
    node is always placed first and `legs_min = 9` leaves at least four
    candidates after campfires, forks and rejoins, every kind receives at least
    one node (W-GEN-01).

### 4.3 Biome bands

12. Weights: for each biome `b` in the registry prefix of this generator version
    (§10; 1.0.0: #0–#7), `w_b = floor_b + (params.affinity_gain × Σ_{s ∈
    affinity_b} u(level_s)) // (1000 × |affinity_b|)` with `u(l) = ((l − 1) ×
    1000) // 98` (the character contract's) and `w_b = floor_b` when
    `affinity_b` is empty. A fully trained affinity therefore adds exactly
    `affinity_gain` (default 1000) to any biome.
13. Bands: `n_bands = draw("bands", 2, 4)`. Cuts: for `j = 0 … n_bands − 2`, let
    `V` be the depths `p` in `2 … n_legs − 2` with `|p − c′| ≥ 2` for every
    accepted cut `c′`, ascending; if `V` is empty, `n_bands = j + 1` and stop;
    else `c_j = V[draw("band_cut", 0, |V| − 1, j)]`. Sort the cuts. With
    `c_{−1} = 0` and `c_last = n_legs`, band `m` is `{from_depth: c_{m−1},
    to_depth: c_m}` and owns the legs whose from-node depth `d` satisfies
    `c_{m−1} ≤ d < c_m` (branch legs by their own from-node depth); a node belongs
    to the band of its depth (the boss, at depth `n_legs`, to the last band).
    Bands have ≥ 2 legs by construction (W-BIO-02).
14. Biome per band: `w′ = w` with the previous band's biome set to 0 (for
    `m ≥ 1`); band `m`'s biome is `draw_weighted("biome", w′, m)`.

### 4.4 Costs, lengths and geometry

15. Costs: for each road leg in `leg_ordinal` order,
    `cost_mp = draw("cost", params.leg_cost_min, params.leg_cost_max, leg_ordinal)`,
    `length_m = cost_mp × params.metres_per_mp`.
16. **Main-path geometry.** `n_0.road = (0, 0, 0)`; heading `θ_0 = 0`. For
    main-path leg `j` (`n_j → n_{j+1}`): `θ_{j+1} = clamp(θ_j +
    draw("heading", −25, 25, j), −60, 60)`, an integer number of degrees about
    +Y (positive turns toward +X). With `L = length_m × 1000` and the integer
    tables `SIN_E9[θ]` and `COS_E9[θ]` of `contract.py` (`round(sin(θ°) × 10⁹)`
    for `θ ∈ [−60, 60]`, committed and checked by W-REG-01):
    `x = n_j.x + (L × SIN_E9[θ] + sgn · 500 000 000) // 1 000 000 000`,
    `z = n_j.z + (L × COS_E9[θ] + 500 000 000) // 1 000 000 000` (`sgn` the sign
    of `SIN_E9[θ]`, integer arithmetic throughout),
    `y = n_j.y + draw("climb", −g, g, j)` with `g = 100 × length_m` (grade
    ≤ 0.10). No trigonometric library function is called.
17. **Main-path control points and samples.** For main-path leg `j`:
    `[from.road, P_1, P_2, to.road]` with `P_i = lerp(from.road, to.road, i/3) +
    draw("wiggle", −3000, 3000, j, i) · X_leg` for `i = 1, 2`, where `X_leg` is
    the unit left-perpendicular of the leg's chord in XZ (`dx, dz` the chord's
    integer components, `len = sqrt(dx·dx + dz·dz)` in `float64`,
    `X_leg = (dz / len, 0, −dx / len)`), each coordinate `mm()`-quantised
    (`lerp` in `float64`, `p = a + (b − a) · (i / 3)`). Then the road samples and
    `arc_mm` per §1.3. A main-path road leg's `arc_mm` is within 15 % of
    `length_m × 1000` (W-ROAD-02).
18. **Branch geometry.** For fork `(a, b)` with lane sign `σ`, for
    `i = 1 … b − a − 1`: `br_{a+i}.road = n_{a+i}.road + σ · 20 000 · X_{a+i}`
    where `X_{a+i}` is the unit left-perpendicular (as in step 17) of the chord
    `n_{a+i−1}.road → n_{a+i+1}.road`, y unchanged, `mm()`-quantised. The branch
    runs beside the main path at 20 m, never across it. A branch leg's control
    points are `[from.road, lerp(from, to, 1/3), lerp(from, to, 2/3), to.road]`
    with **no wiggle** (its samples and `arc_mm` per §1.3, exempt from the
    15 % check), so its separation from the main path is the deterministic
    offset alone. **Separation rule** (W-ROAD-04): road samples of two
    different legs are ≥ 4 000 mm apart in XZ, except for a pair of samples
    that both lie within the half of their own leg (by arc) nearest a node the
    two legs share. This holds by construction: beyond a leg's midpoint a
    branch or shortcut sample is at least half its offset from the main path's
    chord, and the main path's wiggle is ±3 000 mm.

### 4.5 Shortcuts and the boss

19. `n_short = draw("n_shortcut", 0, params.shortcuts_max)`. For `k = 0 …
    n_short − 1`, up to 8 attempts on `("short_len", k)` then `("short_at", k)`:
    `len = draw("short_len", 2, 3, k)`, `d = draw("short_at", 1, n_legs − len − 1, k)`;
    the segment is main-path nodes `n_d … n_{d+len}`. Accept iff every interior
    node is a `waypoint` with exactly one incoming and one outgoing road leg, no
    accepted shortcut shares a node with it (endpoints included), the reveal
    guard (step 20) still holds with it added, and the separation rule
    (W-ROAD-04) still holds with its samples added. After 8 rejected attempts
    the shortcut is skipped. On accept: leg `n_d → n_{d+len}` of kind
    `shortcut`, `cost_mp = max(params.leg_cost_min, (2 × Σ cost + 2) // 5)` over
    the bypassed road legs, `length_m = cost_mp × params.metres_per_mp`, control
    points `[n_d.road, n_{d+1}.road − 36 000 · X_{d+1}, …, n_{d+len−1}.road −
    36 000 · X_{d+len−1}, n_{d+len}.road]` (the bypassed nodes pushed 36 m to the
    right of the road, `X` as in step 18, y unchanged, no wiggle; a shortcut
    never crosses the road it bypasses and clears a right-hand branch by
    16 m), samples and `arc_mm` per §1.3 (exempt from the 15 % check), gate
    skill index `draw_weighted("gate_skill", params.gate_weights, k)` (weights in
    character contract §2.1 order), gate level `params.gate_ladder[draw(
    "gate_level", 0, |ladder| − 1, k)]`.
20. **Reveal guard** (W-GRAPH-06): for every node `v`, every path from `v` over
    road legs and shortcuts whose total `cost_mp` ≤ `params.largest_single_spend`
    ends at a node with `depth − depth(v) ≤ params.reveal_legs`. Road legs alone
    satisfy it when `reveal_legs > largest_single_spend // leg_cost_min`
    (defaults 4 > 18 // 8 = 2); a shortcut that would break it is rejected in
    step 19. This is invariant 15 in graph form.
21. Boss: `lean = [max_hit, accuracy, defence][params.region_index mod 3]`,
    `tier = min(3, 1 + params.region_index // 3)`; the boss is the lowest-ordinal
    §2.8 boss of that tier with that lean. No draw, no history (W-BOSS-02).

### 4.6 Weather

Weather is per world day. `day` is the number of civil days from 1970-01-01 to
the device's local calendar date (Python `date.toordinal() − date(1970,1,1).toordinal()`;
Swift via `Calendar.current`), ignoring the time of day. Weights, all integers,
over the weather prefix of this generator version (§10; 1.0.0: #0–#5), reading
the region's recorded `levels`:

```
w[state] = 1000 for every state
w[drizzle], w[rain], w[mist]  += (u(endurance) + u(conditioning)) // 2
w[mist]                       += u(prayer) // 2
w[wind]                       += u(endurance) // 2
weather = draw_weighted("weather", w, day)
```

The stream is keyed by `(seed, day)`, so a day's weather is the same on every
launch and in every replay for that day. Dawn mist is a light-rig visibility
change (§2.5), not a draw.

### 4.7 Music gains

Integers, per mille, stored as the document's `music`:

```
weight = max(150, mean(u(s) for s in skills #0–#9))
drone  = max(150, u(prayer))
tempo  = max(150, (u(endurance) + u(conditioning)) // 2)
air    = max(150, u(flexibility))
```

Every layer is always faintly present, so a change of training is a change of
mix, never a switch.

### 4.8 Names, ids, chart and output

22. Names and ids per §9.2 in `node_ordinal` order; leg ids per §9.2.
23. Chart positions per §7 with `draw("chart_jitter", −40, 40, node_ordinal)`.
24. `id = "region_" + seed` (16 lowercase hex, zero-padded); `content_size.width
    = 1024`; `generator` the generator version; `params` the values used.
25. Validate (§12). If every MUST passes, emit in committed form (Appendix B).
    If any fails, the attempt is discarded whole and steps 1–25 run again from
    a fresh stream set under the seed `seed_k = fnv1a64(seed ‖ "reseed" ‖ k)`
    for `k = 1, 2, …, 7` (the input seed as 8 big-endian bytes, the name as
    UTF-8, `k` as a signed 64-bit big-endian integer, as §8.1 seeds a stream),
    stopping at the first attempt that passes. The emitted document's `seed`
    and `id` are that attempt's seed, so generating from the document's own
    seed reproduces it on the first attempt. If all eight attempts fail, the
    generation input is refused (W-GEN-02).

### 4.9 What generation never does

- It never reads or writes XP, awards or levels other than the recorded input.
- It never produces a leg, node, branch, biome or copy that depends on a skill
  except through the additive-over-a-floor biome (§4.3) and weather (§4.6)
  weights, the gate skill weights (§4.5) and the music gains (§4.7); gate
  **levels** come from a fixed ladder.
- It never emits a display string containing a banned word (§9.4, W-COPY-01).

### 4.10 Generator 1.1.0: dens, gathers and the boss's campfire gap

> **Amended 2026-12-28 (`wd-region-tiers`).** Implemented, in the Python
> reference and in Swift, as generator 1.1.0, whose golden files are under
> `design/assets/world/regions/1.1.0/` and whose sweep is
> `design/assets/world/parity/1.1.0/generator-sweep.json` (§10). The rules come from
> `docs/product/2026-09-03-fights-monsters-and-loot.md` ("Dens", "Wild
> encounters", "Gathering nodes", "Campfires are far from bosses", invariants
> 30, 33 and 38). Steps 14a and 14b were revised on the sweep's evidence, below;
> 5′ was built as first written. Generator 1.0.0 follows none of them and reads none of their
> parameters, so every 1.0.0 document is unchanged (W-DET-02, W-GEN-03). The
> values in Appendix A's two 1.1.0 tables are still open calibration.

**The boss's campfire gap** (invariant 30: the nearest campfire to a boss is
at least the minimum gap away on every path). The gap is counted in road legs,
as `camp_gap_max` is (§3.3). Every road leg joins depth `d` to depth `d + 1`,
so a node at depth `d` is `n_legs − d` road legs from the boss on every road
path through it, and the rule is a depth bound: no campfire deeper than
`n_legs − params.boss_camp_gap_min`. A shortcut can still shorten the walk
back, as it shortens every walk; its gate is the price.

- **5′** (replaces the last clause of step 5). When the count reaches
  `camp_gap_max` at a node deeper than `n_legs − boss_camp_gap_min` (the boss
  included), the campfire goes instead to that path's node at depth
  `n_legs − boss_camp_gap_min`, and the count restarts from that node, so at
  the node the walk has reached it equals the legs between the two. Appendix
  A's constraints
  (`boss_camp_gap_min` < `camp_gap_max`, and room for the first campfire in
  front of it) put the moved campfire strictly after the previous one and
  leave fewer than `camp_gap_max` legs from it to the boss, so the walk
  reaches the boss without placing again and the rule never refuses.
- W-GRAPH-04 gains the depth bound. §5's recovery distance for a pile at the
  boss is therefore at least `boss_camp_gap_min` road legs.

**Dens and gathers** (after step 14, since what each holds depends on its
band's biome).
Let `tier = min(3, 1 + params.region_index // 3)`, the boss's tier (step 21).
A band's **eligible species** are the species registry's lesser species (boss
flag unset) whose `biomes` include the band's biome and whose `tier` ≤ `tier`,
in registry order.

- **14a.** `n_den = draw("n_den", params.den_min, params.den_max)`, then
  `n_gather = draw("n_gather", params.gather_min, params.gather_max)`. Let `P`
  be every node still a `waypoint` that is neither the entrance, a fork nor a
  rejoin, in `node_ordinal` order.
- **14b.** For `i = 0 … max(n_den, n_gather) − 1`, a den and then a gather:
  - if `i < n_den`: let `C` be the nodes of `P` that are still `waypoint` and
    whose band has at least one eligible species. If `C` is not empty, the
    `i`-th den takes `C[draw("place_den", 0, |C| − 1, i)]`, and its species is
    `E[draw("den_species", 0, |E| − 1, i)]` over that band's eligible species
    `E`. At tier 1 three biomes (basalt quarry, forge road, high fell) have no
    eligible species in today's registry, which is why the filter exists rather
    than a refusal.
  - if `i < n_gather`: let `C` be the nodes of `P` that are still `waypoint`.
    If `C` is not empty, the `i`-th gather node takes
    `C[draw("place_gather", 0, |C| − 1, i)]`, and its table is
    `T[draw("gather_table", 0, |T| − 1, i)]` over its band's biome's `gather
    tables` `T` (Appendix A, per-biome rates).

Dens and gathers take only what steps 10 and 11 leave, so they never displace
a merchant, treasure or event and never make a region unsatisfiable. They also
take waypoints a shortcut could have bypassed (step 19 bypasses only plain
waypoints).

> **Revised 2026-12-28 on the sweep's evidence (`wd-region-tiers`).** As first
> written, 14a placed every den and then 14b every gather, both among step 8's
> candidates, which steps 10 and 11 have usually filled. Over 2 000 regions a
> row that left 43 % of default regions at tiers 2 and 3 with no den and 68 %
> with no gather, and 89 % and 99 % on the shortest road, where one or two of
> each is the design; and it left shortcuts 18 % of the places they had. `P`
> adds the first and the last stop of the road, which nothing else fills and no
> shortcut can bypass, and the turns keep one place for a gather. The same
> regions now lack a den in 1 % and a gather in 15 % (0 % and 24 % on the
> shortest road), and shortcuts keep 33 %. At tier 1, 14 % still have no den,
> because nothing of that tier lives in the biomes they drew.

**The region document** (Appendix B) gains, on a `den` node, `"species": <id>`
and, on a `gather` node, `"gather_table": <id>`: the app's
`WorldMapNode.speciesID` and `gatherTableID`. W-GRAPH-04 gains: at most
`den_max` dens and `gather_max` gathers; every den's species is eligible for
its band at the region's tier; every gather's table is in its biome's list.
Den and gather names are §9.2's; generator 1.0.0 names neither, because it
places neither. `contract.py` mirrors the species registry's `id`, `tier`,
`biomes` and boss flag, with the same agreement check as §2.8's bosses
(W-BOSS-04).

**Wild encounters** are the app's roll, not the generator's: on a leg spent, one
roll per encounter window on the stream `("encounter:" + leg id, spend
ordinal)` under the region seed, as `WildEncounter.roll` does. The contract
fixes only the rate a roll uses: the `encounter ‰` of the leg's band's biome
(Appendix A), recorded per generator version so a region keeps the rates it
was generated under, and three times it on the harder branch of a fork (§3.2). The encounter window, in Move Points, is the app's and is
listed as open calibration in the fights document.

---

## 5. Node stages

A **stage** is what a node looks like in the world. It is defined in the
**character's frame at the node's character mark**: the origin is where the
character stands, +Z the road direction, +X the character's left. A node's stage
frame is the road frame of its **incoming** road leg at `s = arc_mm` (the
entrance: its outgoing road leg at `s = 0`; a rejoin: its main-path incoming leg).
`stage_shortcut` is expressed in the shortcut leg's own frame at `s = 0`, so its
gate stands on the chalk path; it coexists with the node's own stage.

| stage | socket | position (x, y, z) mm | yaw (°) | what goes there |
|---|---|---|---|---|
| all | `character_mark` | (0, 0, 0) | 0 | the character stops here, facing +Z |
| all | `pet_mark` | (350, 0, −900) | 0 | the active pet (= `socket_pet`) |
| stage_waypoint | `marker` | (900, 0, 600) | 0 | a trail stone (`marker`) |
| stage_campfire | `fire` | (550, 0, 300) | 0 | the fire (= `socket_fire`) |
| stage_campfire | `bedroll` | (−600, 0, −100) | 0 | the bedroll (= `socket_bedroll`) |
| stage_campfire | `anvil` | (−1800, 0, 1200) | 90 | the smith's anvil when upgrade is offered |
| stage_campfire | `npc` | (−2300, 0, 1400) | 90 | the smith, facing the anvil |
| stage_merchant | `stall` | (−2200, 0, 1600) | 90 | the cart or stall (`structure`, role `stall`) |
| stage_merchant | `npc` | (−1600, 0, 1300) | 129 | the pedlar, facing the character mark |
| stage_treasure | `chest` | (800, 0, 1000) | 180 | the chest; opens on `spent` |
| stage_event | `cairn` | (0, 0, 1800) | 0 | the cairn or sign |
| stage_event | `npc` | (1200, 0, 1600) | 0 | the pilgrim, facing the road ahead |
| stage_boss | `boss_mark` | (0, 0, 6000) | 180 | the boss, facing −Z (toward the character) |
| stage_boss | `pile_mark` | (1200, 0, 4000) | 0 | the dropped pile after a death |
| stage_boss | `sentry` | (−1500, 0, 2000) | 143 | the gate keeper NPC, facing the character mark |
| stage_shortcut | `gate` | (0, 0, 2000) | 0 | the padlocked gate across the shortcut's start; open or locked per the `gates` input (§6) |
| stage_den | `monster_mark` | (0, 0, 3000) | 180 | the den's species, facing −Z (toward the character) |
| stage_den | `pile_mark` | (1200, 0, 2000) | 0 | the dropped pile after a death at the den |
| stage_gather | `yield_mark` | (−600, 0, 800) | 180 | the orchard, spring, herb patch or warren the character reaches for |

`yaw` is about +Y, right-hand rule, zero = stage +Z; socket yaws in the vista are
relative to the stage frame. The pack is never a stage prop: it is the
character's, rendered by camp state (character contract §2.14). Rules:

- A stage's props are placed by the stage, not by the composer; the composer
  keeps its own props out of the stage's **stage radius** (4 000 mm for every
  kind except boss, whose radius is the §2.8 value) (W-COMP-03).
- A stage socket takes the lowest-id prop whose `role` (§11.3) matches the
  socket and whose `biomes` includes the band's biome, else the lowest-id such
  prop with empty `biomes`.
- At a `campfire` node the character's own fire and bedroll (`socket_fire`,
  `socket_bedroll` in the character contract §2.14) are **suppressed** and the
  stage's are used; because the positions coincide (W-STAGE-01: `fire`,
  `bedroll`, `pet_mark` within ±2 mm of the character sockets), the camp
  animations play unchanged. The pack stays the character's.
- The stage's state comes from the app: `node_state = {node, state: §2.10 base
  id, respawn: bool, pile: bool, upgrade_offered: bool}` is an input of
  `compose` (§6) and is recorded in the vista; so is `gates`, the open/locked
  state of every shortcut, from the peak-level projection (§2.2).
- **Decided:** the boss encounter is the journey view at a different bake
  profile — yaw 180 with elevation and pixels-per-metre a product choice — with
  the boss front-facing at `boss_mark`; a yaw-0 profile is not an option for this
  stage because it would show the boss from behind (§13.11).
- **Decided:** the death pile lies at `pile_mark`; its recovery distance is the
  graph distance from the respawn campfire, bounded by `camp_gap_max` (§13.10).

> **Amended 2026-09-23 (fights design, `fi-world-amendments`).** `stage_den`
> and `stage_gather` are appended with the two new node kinds (§2.1). A den
> fight is the journey camera, as the boss encounter is (§13.11 stands): the
> species faces the character at `monster_mark`, and a death there leaves the
> pile at the den's `pile_mark`. Both stages use the default 4 000 mm stage
> radius, which holds every socket above. Whether a species' `art` names a mesh
> or a drawing is the rendering document's call, so no prop class is added for
> it here. The socket positions are placeholders to be confirmed by the first
> den and gather stages built; no 1.0.0 region has either stage.

### 5.1 NPC reactions

An NPC's reaction (one clip and at most one line) is a pure function of the
character contract's appearance key — the `worn` array and the aura tier — and of
the compendium's kill counts; never of levels, `idle_days`, decay, Energy or the
skill vector. Reactions carry a valence from the closed set `{neutral,
admiring}`; no reaction is keyed to the absence of anything (W-NPC-01). A smith
impressed by your hammer is allowed; a shopkeeper disappointed in your programme
cannot be expressed.

---

## 6. Composition of the journey view

The world is composed, not painted. The composer is a pure function

```
compose(region, leg_id, s_mm, weather, light, node_state, gates) → vista document
```

with `gates` the app's `{shortcut leg id → "open" | "locked"}` from the
peak-level projection (§2.2). It is deterministic and continuous in `s`: every
prop is **world-fixed** (placed once per station or stretch), so a continuously
scrolling camera and a vista-by-vista camera see the same world (§13.8).

**Composition order is contract.** A region's props are placed leg by leg in
ascending `leg_ordinal`; within a leg, its focal stations first, then stretches
in ascending `j`; within a stretch, markers, then framing slots, then table rows.
Every draw is taken whether or not its candidate is kept, so stream consumption
is a function of the tables alone.

**The continuation path.** Distances along the road beyond the current leg
follow: ahead, the unique outgoing road leg at a non-fork node, both outgoing
road legs at a fork (each branch is followed with its own window; shortcuts are
never followed), and past the boss the **apron** (12 000 mm along the end
tangent, belonging to the boss's incoming leg); behind `s = 0`, the leg that
gives the from-node its stage frame (§5: the incoming road leg; at a rejoin its
main-path incoming leg), and behind the entrance an **entry apron** of 12 000 mm
along the start tangent belonging to leg 0. The distance ahead of a prop on
another leg is `(L − s) + Σ arc_mm of the legs between + s_p`; behind,
`s + (L′ − s_p)` for a prop at `s_p` on the previous leg of arc `L′`. Aprons
carry no props.

### 6.1 The vista

The vista at `s` contains:

- **the road**: samples from `s − 12 000` to `s + 60 000` mm at 2 000 mm steps
  along the continuation path, each carrying its leg id, in ascending distance;
  past a fork the lower `leg_ordinal` branch's samples come first;
- **markers**: `marker` props at `|u| = 1 700`, three per stretch: marker `k` of
  stretch `j` at `s = 20 000·j + 4 000 + 6 000·k + draw("marker", −1500, 1500,
  leg_ordinal, j, k)`, `k ∈ {0, 1, 2}`, side `(−1)^(j+k)` (left when even),
  asset `marker_<biome-word>_0[1 + draw("marker_asset", 0, 2, leg_ordinal, j, k)]`,
  yaw `draw("marker_yaw", 0, 359, leg_ordinal, j, k)`; a marker is subject to the
  rejection tests of §6.2 (draws taken regardless);
- **framing**: a selection, never a placement — on each side the nearest
  near-band `tree` or `rock` framing-slot or table-row prop with `s < s_p ≤ s +
  15 000` whose footprint disc, extruded to its `height_mm`, does **not**
  intersect any segment from the §1.4 camera to a road sample with
  `s′ − s ≤ 15 000`; `null` if none (W-COMP-01 holds by construction);
- **the focal landmark**: exactly one (W-COMP-04). **Focal stations** are
  world-fixed on each leg at `s_k = 60 000·k` for `k ≥ 1` with `s_k ≤ L −
  20 000`. Station `k` of leg `L` with band biome `B` (stations ignore step-1
  blending): `class = B.focal[draw("focal_class", 0, |B.focal| − 1,
  leg_ordinal, k)]`, `asset = assets(B, class)[draw("focal_asset", 0,
  |assets| − 1, leg_ordinal, k)]`, side `draw("focal_side", 0, 1, leg_ordinal,
  k)` (0 = left), `|u| = max(band_lo(class), 1 200 + ρ) + draw("focal_off", 0,
  1500, leg_ordinal, k)` with `ρ` its footprint radius and `band_lo` the lower
  `|u|` bound of the lowest band §2.6 allows the class (8 000 for `ruin` and
  `structure`, 1 200 for `tree` and `rock`), yaw `draw("focal_yaw", 0, 359,
  leg_ordinal, k)` (world yaw). The vista's focal is the first station along
  the continuation path with distance ≥ 20 000 mm ahead; if the to-node's
  character mark is nearer than that station (or there is none), the node's
  stage is the focal (`"focal": {"stage": "<node id>"}`) and no focal prop is
  used;
- **stretch props** of every band whose window (§2.6) contains them, by
  continuation-path distance;
- **the stage** of the node whose character mark is nearest within
  `[s − 12 000, s + 60 000]` along the continuation path (distance 0 included;
  ties to the node ahead), if any, with its sockets in world millimetres and its
  frame, plus the shortcut stages of every shortcut leaving that node;
- **terrain** and **sky** (§6.3, §2.4, §2.5).

### 6.2 Stretch placement

The road of leg `L` is divided into stretches `j = floor(s / 20 000)` (the last
may be shorter). Each stretch's props are drawn once from streams keyed by
`(leg_ordinal, j)` and are therefore the same every time the stretch is visible,
from either direction, on every device (W-DET-03).

**Rejection.** A candidate (marker, framing slot or table row) is rejected —
skipped, no retry, its draws taken — if any of: its `s` is outside `[0, L]`; in
world XZ its centre is nearer than `ρ_1 + ρ_2` to the centre of any prop in the
**placed set**; it intrudes on the carriageway (`|u| − ρ < 1 200`); its centre
lies within a stage radius of a node's `road` point; or it lies in an apron
(`0 < Δs ≤ 12 000` along the end tangent and `|u| ≤ 8 000`). A `creature` is
additionally rejected if `|u| − ρ < 3 000`. The placed set for stretch `j` of leg
`L` is: `L`'s focal stations; every prop kept so far in stretch `j`; every prop
of stretch `j − 1` of `L`; for `j = 0`, every prop of the last stretch of the leg
that gives `L`'s from-node its stage frame (§5); and for `L`'s last stretch,
every prop of stretch 0 of each road leg leaving `L`'s to-node that has a lower
`leg_ordinal` (already composed). No stretch ever tests a leg composed later.

Per stretch, in this order:

1. **Band blend.** If the stretch's midpoint `20 000·j + 10 000` is within
   40 000 mm along the road of a band-boundary node (the boundary between biome
   A before and B after), `p_B = clamp(((d + 40 000) × 1000) // 80 000, 0,
   1000)` with `d` the signed road distance from the midpoint to the node
   (negative on A's side); the stretch uses biome B's prop table and framing
   list iff `draw_weighted("blend", [1000 − p_B, p_B], leg_ordinal, j) = 1`,
   else A's. Otherwise the stretch uses its band's biome.
2. **Framing slots.** Six slots per stretch, three per side, at `s = 20 000·j +
   5 000 + 6 000·i` (`i ∈ {0,1,2}`), left side (`side = 0`) first then right,
   each a `tree` or `rock` from the biome's `framing` list: asset
   `draw("frame_asset", 0, |framing| − 1, leg_ordinal, j, side, i)`,
   `|u| = 1 500 + ρ + draw("frame_u", 0, 2500, leg_ordinal, j, side, i)`, yaw
   `draw("frame_yaw", 0, 359, leg_ordinal, j, side, i)`; subject to rejection.
   Outside stage radii these guarantee the framing selection of §6.1 a candidate
   within 15 000 mm; inside one, the stage is the frame and `framing` is null.
3. **Table rows.** For each row `r` (its index in the concatenation near, mid,
   far of the biome's Appendix E rows) in order: `n_j = (per_100m × 20 × (j + 1)
   + 50) // 100 − (per_100m × 20 × j + 50) // 100` candidates (cumulative
   rounding, so a density of 1 per 100 m places one candidate every fifth
   stretch); for `i = 0 … n_j − 1`, on streams `("prop_s" | "prop_u" |
   "prop_side" | "prop_yaw" | "prop_asset", leg_ordinal, j, r, i)` in that
   order: `s_mm = 20 000·j + draw(0, 19 999)`, `|u| = draw(band_lo, band_hi)`,
   `side = draw(0, 1)` (0 = left), `yaw = draw(0, 359)` (world yaw), `asset =
   row.assets[draw(0, |assets| − 1)]`; subject to rejection.

### 6.3 Terrain

Terrain is a **world-space field**. At world `(x, z)`, let the nearest road
sample of any leg (aprons included; a shortcut's samples count only within
8 000 mm of the shortcut) be at height `y_s`, at distance `d`, and let `(A,
base, water, side)` be the terrain numbers at that sample (§6.4). Then

```
h(x, z) = y_s + base + A · (2 · noise2(x / 18 000, z / 18 000) − 1) · ramp(d)
ramp(d) = clamp((d − 1 200) / 2 800, 0, 1)
```

with `noise2` the exact function of §8.2 on stream `("noise", i, j)` (world
space needs no leg term and repeats nowhere). Where the biome has a water height
and `(x, z)` is on the water side of its nearest sample (`both`, or `right` =
`u < 0`), `h = max(h, y_s + water)` and points at that height are water: the
water follows the road's height, so it is a plane only locally (grade ≤ 0.10).
The road surface itself is the centreline's `y`. A prop's ground anchor sits at
`h` of its `(x, z)`; the vista stores `y_mm = mm(h)`.

### 6.4 Continuity across bands and legs

At a band boundary node the two biomes' terrain numbers interpolate over
40 000 mm either side: `A(d) = A_prev + ((A_next − A_prev) × clamp((d + 40 000)
× 1000 // 80 000, 0, 1000)) // 1000`, likewise `base`, `d` the signed road
distance from the nearest sample to the node. A shortcut's samples interpolate
linearly along its arc between its endpoints' band numbers (`p = s × 1000 //
L`). Prop tables and framing lists mix per §6.2 step 1; stations use the leg's
band biome. At a node the road frame may bend; a node's stage owns its radius,
and the placed-set rule of §6.2 tests the legs already composed at either end,
so no prop belongs to two legs and none overlaps across a node.

### 6.5 What the composer must guarantee

- The carriageway is never obstructed (W-COMP-02).
- Every vista has exactly one focal, and every vista that selects station `k`
  reports the same world position (W-COMP-04).
- No framing prop's footprint disc, extruded to its `height_mm`, intersects the
  segment from the §1.4 camera to any road sample ahead of the character with
  `s′ − s ≤ 15 000` (W-COMP-01).
- Table-row props per band inside the vista window stay within budget: near
  ≤ 16, mid ≤ 40, far ≤ 80 (W-COMP-05).
- Composition is a function of `(region, leg, s, weather, light, node_state,
  gates)` and of nothing else — not the player's gear, not the time since the
  last session, not the levels beyond what the region already encodes
  (W-DET-03).

---

## 7. The route map

The route map is a **projection** of the region graph onto a parchment chart,
bottom to top, in the app's plate coordinates (origin top-left, y down).

Layout (`ironroad_world.layout.chart(region) → positions, content_size`):

1. **Rows by depth**: node `y = 95 + (max_depth − depth) × 130`;
   `content_size = {1024, 190 + max_depth × 130}` (11 legs → 1 620) (W-MAP-02
   on generated regions).
2. **Lanes**: the main path, including each fork's main-path segment, is lane 0
   at `x = 512`; a fork's inserted branch is lane `+1` (`x = 662`) for an even
   fork index and `−1` (`x = 362`) for an odd one. Three lanes suffice because
   forks never nest.
3. **Jitter**: `x += draw("chart_jitter", −40, 40, node_ordinal)` so the route
   reads as drawn, not plotted; the seed makes it stable.
4. **Shortcuts** are drawn as chords between their endpoints, locked or
   unlocked per §2.10, with the gate glyph and copy at the lower end. *Amended
   2026-12-29 (`wd-shortcuts`): the chord bows to the left, and the gate stands
   half way along it. A straight one would lie on the road, and at the lower end
   the names of the landmarks are in the way. A locked one is faint; its gate
   says what it wants and what the player has ("Haul · Back 60", "you have 54").*
5. **Reveal.** The player's node is the node the position fold of §8.3 last
   placed them at. The chart shows (a) every node ever reached, plus every node
   ever revealed that is still reachable from the player's node without crossing
   a foreclosed leg (§3.2), (b) every node reachable from the player's node over
   at most `reveal_legs` legs of either kind (a shortcut counts as one leg)
   through legs that are not foreclosed, and (c) every leg whose two ends are
   shown; a foreclosed branch stays shown only up to the fork. The shown set is
   monotone except that foreclosure removes the untaken branch beyond its fork.
   Ahead of the player, `min(reveal_legs, legs remaining to the boss)` legs and
   every branch within them are always visible (W-MAP-01), which restates the
   design's requirement in graph terms; with the guard of §4.5 step 20 no single
   spend can outrun it (invariant 15).

For hand-authored regions W-MAP-02 checks only that `y` strictly decreases with
depth and that every position lies inside the file's own `content_size`; the
pitch formula binds generated regions. The chart is consulted, not lived in;
nothing about it needs the world's geometry, and nothing about the world needs
the chart.

---

## 8. Determinism

### 8.1 The PRNG and streams

The generator and composer use two functions and nothing else: **SplitMix64**
for every draw and **FNV-1a 64** for stream seeding.

```
next(x): x = (x + 0x9E3779B97F4A7C15) mod 2^64
         z = x
         z = ((z ^ (z >> 30)) × 0xBF58476D1CE4E5B9) mod 2^64
         z = ((z ^ (z >> 27)) × 0x94D049BB133111EB) mod 2^64
         return z ^ (z >> 31)                          (state is the new x)

fnv1a64(bytes): h = 0xCBF29CE484222325
                for each byte b in order: h = ((h ^ b) × 0x00000100000001B3) mod 2^64
                return h
```

Reference values: SplitMix64 from state 0 yields `0xE220A8397B1DCDAF` then
`0x6E789E6AA1B965F4`; `fnv1a64(b"") = 0xCBF29CE484222325`.

A **stream** `(name, ordinals…)` has initial state
`fnv1a64(seed_bytes ‖ name_utf8 ‖ ordinal_bytes…)` where `seed_bytes` is the
region seed as 8 big-endian bytes and each ordinal is a signed 64-bit integer as
8 big-endian two's-complement bytes; seeding consumes no `next()`. The stream is
memoised by its key for the lifetime of one `generate`, `chart` or `compose`
call (§4.0). `draw(name, lo, hi, *ordinals)` returns `lo + (next() mod (hi − lo
+ 1))` and is an error if `lo > hi`; `draw_weighted(name, w, *ordinals)` returns
the index `i` with `Σ_{j<i} w_j ≤ next() mod Σw < Σ_{j≤i} w_j` and is an error if
`Σw = 0`. Modulo bias is accepted and is part of the contract.

### 8.2 Rounding, millimetres and noise

Wherever this document writes `round(x)` or `mm(x)` it means **half away from
zero**: `floor(x + 0.5)` for `x ≥ 0` and `−floor(−x + 0.5)` for `x < 0`;
`mm(v) = round(v)` applied to a value already in millimetres. Integer division
`//` floors. Implementations MUST be bit-exact for every float operation this
document specifies, in the order written, with no fused multiply-add
(W-DET-02, W-NOISE-01); the only float operations are `+ − × ÷` and `sqrt`,
which IEEE 754 rounds correctly on every platform — no `sin`, `cos`, `pow` or
`atan2` is ever called (the trigonometric values the generator needs are the
committed integer tables of §4.4 step 16).

`noise2(x, y)`: `i = floor(x)`, `j = floor(y)`, `fx = x − i`, `fy = y − j`;
`q(t) = t·t·t·(t·(t·6 − 15) + 10)`; lattice value `v(i, j) = draw("noise", 0,
65535, i, j) / 65535` (one draw per lattice point, memoised);
`lerp(a, b, w) = a + (b − a)·w`;
`noise2 = lerp(lerp(v(i,j), v(i+1,j), q(fx)), lerp(v(i,j+1), v(i+1,j+1), q(fx)), q(fy))`.
Golden lattice and interpolated values at fixed inputs are committed
(W-NOISE-01).

### 8.3 Replay

The world is a projection over the ledger and the spend log (invariant 14):

- **Region generation input** `(contract, generator_version, seed, levels,
  params)` is recorded in the spend log at region start, together with the
  emitted document's canonical SHA-256 (Appendix B). Regeneration MUST be
  performed by the generator version recorded; the app carries every generator
  MINOR version any recorded region references (`generate` dispatches on
  `generator_version`), and a regenerated document whose canonical hash differs
  from the recorded one is a replay error, never silently used (W-DET-04). The seed is
  derived by the app from the ledger (recommended: `fnv1a64` of the region-start
  event's id as UTF-8); the contract takes it as given. The recorded seed is
  the input seed; a document produced on a retry (§4.8 step 25) carries its
  attempt's seed instead, and both regenerate the same document.
- **Position** is a left fold over the app's append-only log of spends and
  deaths in time order: a spend of `n` on leg `ℓ` sets `(ℓ, spent += n)`;
  reaching `spent = cost_mp` moves the player to `ℓ.to` with `spent = 0`; a
  death moves the player to the respawn node with `spent = 0`. On a leg,
  `s = (arc_mm × spent) // cost_mp`; a fully spent leg ends exactly at the node's
  character mark (W-DET-04).
- **A campfire passed on a walk counts as reached**, even if a fight met earlier
  on that walk is then lost: the walk was paid for, and the fold goes by time
  (decided 22 December 2026 by Claude, Ollie may overrule).
- **Node states** (§2.10) derive from spends and the app's own records of
  interactions.
- **Unlocks** derive from the ledger's peak-level projection (§2.2).
- **A walk's row names the stops its shortcuts went round** (`wd-shortcuts`), so
  the log alone still says what it came to. A walk rolls once for each stop it
  comes to, under the id of the road leg that ends there. A shortcut rolls at the
  rate of the band it crosses, which like a road leg's is the band of the stop it
  leaves. Country it goes round is neither rolled for nor counted as walked.
- **Foreclosure** derives from the spend log (§3.2).
- **A region ends when its boss falls** (`wd-region-lifecycle`, 29 December
  2026). The win is a checkpoint like a campfire, and also closes the region: the
  fold starts again at the next region's entrance, nothing behind is walked again,
  and a pile left on the old road is lost. What is behind is kept as a record and
  never regenerated.
- A late workout reconciles Move Points and therefore position; nothing in the
  world needs to be "undone", because nothing in the world was stored.

### 8.4 The clock

Weather (§4.6) and light (§2.5) read the device clock. They are the only
non-ledger inputs: weather is quantised per day and keyed to the region seed and
the day; light is a pure function of the local hour and the day's weather. Two
launches on the same day agree, and a replay on a later day differs only in
weather and light — never in the road, the nodes, the biomes, or anything that
is spent on.

### 8.5 Golden files

`design/assets/world/regions/<generator_version>/` holds generated regions for fixed
inputs, with manifests, and `design/assets/world/vistas/<generator_version>/` composer
outputs at fixed `(region, leg, s, weather, light, node_state)`. The Python
reference generated them; any port must reproduce their canonical form byte for
byte (W-DET-02). Golden files of an earlier generator version are never modified
or deleted (§10).

---

## 9. Copy, names and the no-instruction rule

### 9.1 What the world says

Every display string the world emits — region names, node names, landmark names,
boss names, gate copy, NPC lines, node descriptions, death copy — is either from
a registry or generated by §9.2, and every one is subject to §9.4.

### 9.2 Name generation

A biome has a vocabulary of `heads` and `tails` (Appendix E; entries match
`[A-Za-z][A-Za-z' -]*`). Nodes are named in `node_ordinal` order. Node `i` of
kind `K` in band biome `B` is named
`B.heads[draw("name_head", 0, |heads| − 1, i)] + " " + tails[draw("name_tail", 0, |tails| − 1, i)]`
where `tails` is `B.tails` for a waypoint and the kind list otherwise: campfire
`Hearth | Rest | Stones`, merchant `Pedlar | Stall | Cart`, treasure
`Cache | Hoard`, event `Cairn | Sign`, and from generator 1.1.0 den
`Den | Lair | Haunt`. A gather node's list is the one name of its own gather
table (`Orchard`, `Spring`, `Herb Patch` or `Warren`), so a stop never promises
what it does not hold; its tail is still drawn, over that one. The boss node's name is exactly the boss's
registry name and its id the boss id prefixed `the_` only if the registry name
starts with "The" (`the_anvil`). Other ids are the name lower-cased with every
run of characters outside `[a-z0-9]` replaced by `_`, trimmed; on collision with
an earlier id append `_2`, `_3`, …. Road leg ids are `<from>_<to>`, shortcuts
`<from>_<to>_short`, with the same collision rule. The region name is
`"The " + B_0.heads[draw("region_name", 0, |heads| − 1)]` from band 0's biome.

### 9.3 Gate copy

A locked gate shows its verb's display form and the level it wants: "Climb · 70".
It never names the skill in the words the player trains by (the verb is the
name), never says what to do about it, and never changes wording with the
player's level.

### 9.4 The banned vocabulary

W-COPY-01 scans **display strings** — region `name`, every node `name`, boss
`name`, biome `heads` and `tails`, NPC lines, gate copy and the §2.9 display
column — never structural identifiers (`kind`, `biome`, `gate.skill`, `boss.id`,
asset ids, JSON keys). No display string may contain, case-insensitively, as a
whole word: any skill id of the character contract §2.1; `muscle`, `cardio`,
`lift`, `lifting`, `run`, `running`, `train`, `training`, `workout`, `session`,
`set`, `rep`, `reps`, `gym`, `exercise`, `stretch`, `meditate`, `meditation`,
`rest day`; or any Hevy muscle-group name of Appendix D. The reference
implementation carries the list in `ironroad_world.copy.BANNED`, W-REG-01
checks it equals §9.4 ∪ Appendix D, and W-COPY-02 checks every §2.9 display
form is clear of it. Retrospective influence is allowed by the design; this rule
is how the world stays on the right side of the line without a reviewer.

> **Amended 2026-09-06 (grill decision 1).** The speech rule narrows: skill
> names, verbs and world requirements are now allowed on a display string,
> and only a training action — an exercise, a load, a rep count, a frequency,
> a session — is banned. W-COPY-01's list narrows to those training-action
> words; the per-skill id ban and the Hevy muscle-group-name ban above are
> withdrawn. This is a specification amendment only; the reference
> implementation's Python (`ironroad_world.copy.BANNED`) is out of scope for
> this pass and is not touched here.

### 9.5 The compendium reads the registry

Boss cards render §2.8 fields by reveal state. Two constants are the app's, not
generation parameters (a card spans regions): `reveal_lean_at_encounter`
(default true, **Decided**, §13.12) and `kill_count_full_table` (default 5).

| state | shows |
|---|---|
| undiscovered | the silhouette of `art` |
| encountered | `art`, `name`, `weakness`, and `lean` if `reveal_lean_at_encounter` |
| killed | plus `tier`, attempts, kills, drops seen |
| killed ≥ `kill_count_full_table` | plus the full `drops` table |

> **Amended 2026-09-23 (fights design, `fi-world-amendments`).** The four
> reveal states apply to every species, and a card renders the species
> registry's entry (§2.8), not this contract's table; what each state shows
> for a species, tells included, is the fights document's "The compendium".

---

## 10. Versioning

The same rules as the character contract §10: semantic version; registries
append-only, never renamed, reordered or removed; MINOR for an added entry
(biome, boss, weather, prop class, NPC role, music set, stage socket, verb
display), PATCH for clarifications and tolerances, MAJOR for anything else.

Two additions:

- **Generator version.** The generator carries its own version, recorded in the
  region file and in the spend-log input. A change to any step of §4, §6, §7 or
  §8 that changes any golden file is a generator MINOR bump; new golden files
  are added under `design/assets/world/regions/<generator_version>/` and earlier
  versions' files are never modified or deleted (W-DET-02 runs every version's
  files against that version's code path). A region in progress keeps the
  document it started with (§8.3). A generator version draws over the
  **registry prefixes** it shipped with (1.0.0: biomes #0–#7, weather #0–#5,
  bosses #0–#8, node_kinds #0–#5; 1.1.0: the same biomes, weather and bosses,
  node_kinds #0–#7 and the species registry's species #0–#17), recorded per version in `contract.py` and
  checked by W-REG-01; appending an entry any draw ranges over is therefore
  also a generator MINOR, and older code paths keep their prefix lengths. A
  generator places only the node kinds of its prefix (W-GEN-03).
- **Region files are forward-readable.** A reader ignores unknown fields.
  Unknown registry ids are an error, never a fallback.

**Decided:** regions archive; `region_index` is the count of archived regions,
and a killed boss's region is never regenerated (§13.13).

> **Amended 2026-12-28 (`wd-region-tiers`).** `den` and `gather` (§2.1) and
> their stage sockets (§5) are a MINOR change, and this contract is 1.1.0 from
> generator 1.1.0, the first code path to place either kind. A generator stamps
> the contract version it shipped with, so 1.0.0 still writes
> `contract: 1.0.0` and its golden files stand. New regions are made by 1.1.0.

---

## 11. Pipeline

### 11.1 Layout

```
docs/world/world-contract.md
tools/world/
    README.md, requirements.txt
    ironroad_world/       contract, rng, noise, graph, generate, road, layout, biomes,
                          bosses, copy, stages, composer, weather, document, validate,
                          manifest, preview, cli
    tests/                the conformance suite
design/assets/world/
    specs/regions/<name>.spec.json                     generation inputs
    regions/<generator_version>/<name>.region.json     golden outputs + manifests
    vistas/<generator_version>/<name>.vista.json       golden composer outputs + manifests
    previews/<name>.png                                chart and vista previews
    props/<id>/<id>.glb, <id>.spec.json                world props
    bosses/<id>/<id>.glb, <id>.spec.json               boss meshes
```

### 11.2 Region spec

```json
{"contract": "1.0.0", "kind": "region", "id": "moor_seed_42",
 "seed": "000000000000002a", "levels": [ …15 ints… ],
 "params": {"region_index": 0, "...": "Appendix A overrides"},
 "outputs": {"region": "design/assets/world/regions/1.0.0/moor_seed_42.region.json",
             "manifest": "…", "preview": "…"}}
```

`python -m ironroad_world build <spec>` generates, validates, previews and
writes the manifest; `validate <region.json>` runs the suite on any region
document, including hand-written ones; `verify` checks every manifest;
`compose <region.json> <leg id> <s_mm> <weather> <light> [node_state json]`
writes a vista document. A spec's `contract` chooses the generator: the one that
stamps it.

### 11.3 World props

A prop is a glTF per the character contract's encoding, authored with its
ground anchor at the origin, +Y up, its front toward +Z, in metres. Its spec
declares `class`, `role` (`trail_stone | fire | bedroll | anvil | stall | chest
| cairn | sign | gate | none`), `footprint_mm`, `height_mm`, `bands`, `biomes`
(empty = any), `silhouette` (`spire | mass | spread | low`) and a triangle
budget by class: tree 1 500, rock 800, ruin 4 000, structure 3 000, marker 200,
light 300, creature 1 200, boss 6 000 (W-PROP-01). Until a prop's spec exists
the composer uses the class defaults `footprint_mm` = the §2.6 minimum and
`height_mm`: tree 6 000, rock 1 500, ruin 5 000, structure 3 000, marker 800,
light 1 200, creature 1 200, boss 4 000. A biome's prop table gives densities
per class; a prop's `biomes` gives eligibility; both must agree for the prop to
be drawn. Props bake like garments, per bake profile, at the profile's yaws,
once, because they do not deform.

### 11.4 Manifests

As the character contract §11.5: spec, inputs (spec, every module of
`ironroad_world`, `requirements.txt`), outputs, toolchain with platform,
fingerprint by the same definition. A test recomputes them (W-MAN-01).

---

## 12. Conformance tests

| id | subject | checks |
|---|---|---|
| W-REG-01 | contract.py | registries, Appendix E records, BANNED and Appendix A defaults match this document |
| W-ROAD-01 | region | every consecutive road-sample pair has grade ≤ 0.15 |
| W-ROAD-02 | region | control points start and end on their nodes; `arc_mm` equals the recomputed arc; main-path road legs within 15 % of `length_m` |
| W-ROAD-03 | region | consecutive road samples ≥ 100 mm apart in XZ |
| W-ROAD-04 | region | samples of different legs ≥ 4 000 mm apart in XZ, except a pair both within the half of their own leg nearest a node the legs share |
| W-GRAPH-01 | region | one entrance, one boss sink, all nodes connected both ways, acyclic |
| W-GRAPH-02 | region | boss has the greatest depth; depths consistent |
| W-GRAPH-03 | region | ≤ 2 forks, 2 branches each, both interiors contain a non-waypoint, no nesting |
| W-GRAPH-04 | region | campfire within `camp_first_max` on every path; never more than `camp_gap_max` legs without one; kind counts; longest path in range; from generator 1.1.0 the §4.10 rules: no campfire within `boss_camp_gap_min` legs of the boss, at most `den_max` dens and `gather_max` gathers, each holding something its own band has |
| W-GRAPH-05 | region | every shortcut's interior is plain waypoints; never ends at the boss; no shared nodes; costs less than the bypassed path |
| W-GRAPH-06 | region | the reveal guard of §4.5 step 20 |
| W-GEN-01 | generator | seeds 0–199 with default params generate and pass every W-*, for every generator version |
| W-GEN-02 | generator | a refused attempt reseeds per §4.8 step 25: a seed the first attempt refuses yields a region whose own seed regenerates it identically; an input every attempt refuses is refused; a first-attempt region is unchanged |
| W-BIO-01 | contract | every biome's floor > 0; from any skill vector every weight > 0; a full affinity adds `affinity_gain` |
| W-BIO-02 | region | bands partition 0..max_depth, ≥ 2 legs each, no adjacent repeats; leg and node band lookup well-defined |
| W-BOSS-01 | contract | leans and weaknesses from the closed vocabularies |
| W-BOSS-02 | generator | any three consecutive `region_index` values yield three distinct leans |
| W-BOSS-03 | contract | every tier has all three leans |
| W-BOSS-04 | contract, species registry | every §2.8 row is a boss species of the registry with the same id, name, tier, lean, weakness and art, in the same order, and the registry holds no other boss; `contract.py`'s mirror of every species' id, tier, biomes and boss flag is the registry's (Swift: `SpeciesRegistryTests`, against the generator's emitted copies, which the Python side checks are current) |
| W-GEN-03 | generator, contract | a generator places only the node kinds of its §10 prefix (1.0.0: no `den`, no `gather`); Appendix A's 1.1.0 values satisfy §4.10's constraints, every biome has an encounter rate in 0 to 1 000 and at least one gather table, and every gather table id is one the app's gather registry holds (that last part in Swift: `GatherTablesTests`, against the emitted per-biome rates) |
| W-STAGE-01 | contract | `fire`, `bedroll`, `pet_mark` coincide with the character contract's sockets within ±2 mm |
| W-NPC-01 | contract | every registered reaction's inputs and valence are in the closed sets |
| W-COMP-01 | vista | framing never occludes the road within 15 000 mm ahead of the character |
| W-COMP-02 | vista | no non-stage footprint on the carriageway |
| W-COMP-03 | vista | no composer prop (marker, slot, row or station) inside a stage radius or an apron |
| W-COMP-04 | vista | exactly one focal; stations are world-fixed across adjacent `s` |
| W-COMP-05 | vista | table-row props per band within the window stay within budget |
| W-MAP-01 | chart | reveal ahead is `min(reveal_legs, remaining)`; monotone except for foreclosure; foreclosed branches hidden past the fork; respawn cannot reopen a branch |
| W-MAP-02 | chart | generated: rows by depth, lanes, inside `content_size`; hand-authored: `y` decreasing with depth, inside `content_size` |
| W-APP-01 | region | the linear golden region satisfies the current app validator's rules; a forked golden region satisfies the revised ones |
| W-COPY-01 | outputs | no banned word in any display string of any golden file |
| W-COPY-02 | contract | every §2.9 display form is clear of the banned list |
| W-DET-01 | region | every number an integer; committed form re-serialises byte-identically |
| W-DET-02 | generator, composer | golden files reproduce byte for byte per generator version |
| W-DET-03 | composer | same inputs → same vista; adjacent `s` share every world-fixed prop both windows contain; inputs outside the signature change nothing |
| W-DET-04 | replay | the position fold reproduces recorded positions; regenerating a recorded input with its recorded generator version reproduces the recorded canonical hash, and a different version or hash is rejected |
| W-NOISE-01 | noise | golden lattice and interpolated values match exactly |
| W-PROP-01 | prop | budget, anchor, spec fields |
| W-MAN-01 | manifests | hashes recompute; toolchain pinned |

---

## 13. Decisions and reasons

**13.1 Road coordinates.** Everything placed relative to the road is placed
relative to the character, because the character stands on the road facing along
it. That single identity — the character's frame is the road frame at its `s` —
is what makes the campfire's fire the same fire the camp animation lights, with
no transform to get wrong. The frame is a rotation about +Y so it stays
orthonormal on a grade.

**13.2 A graph, not a list; the app model changes.** Branches and shortcuts are
the design's, and a list cannot hold them. Depth reproduces the app's `legIndex`
on linear regions, but a forked region has two nodes at one depth, which the
app's validator rejects; the app's model must gain legs. Saying so here, with a
linear profile that the current app accepts, is better than pretending
compatibility.

**13.3 Generation specified as steps with stateful named streams.** The app will
run the generator in Swift. Without an exact PRNG, exact draw order and exact
candidate ordering, "the same seed" means nothing across languages, and a region
would change when the app updated. SplitMix64 and FNV-1a are thirty lines and
have no floating point; stateful streams with explicit ordinals make redraws and
per-entity draws unambiguous.

**13.4 Weights over a floor, normalised.** The living-world design says variety
is not a hierarchy. A floor makes every biome reachable from every skill vector;
affinity only tilts, and the tilt is normalised so a biome with five affinity
skills is not favoured over one with two.

**13.5 Banned vocabulary as a test, over display strings.** Invariant 18 is a
rule about copy. A word list is crude and it is enforceable; it scans what the
player reads and not the ids that make the file work.

**13.6 Boss rotation by region index.** The design's "roster covers the spread"
cannot be met inside a region that has one boss; a pure rotation by
`region_index mod 3` over a registry where every tier holds all three leans
covers the spread in every three consecutive regions, needs no history in the
generator's input, and is testable.

**13.7 Weather and light off the ledger.** The design wants the aura at its most
striking at night and in weather; that needs the clock. Quantising weather to a
day and keying it to the seed keeps it deterministic within a day and out of
everything that costs Move Points; light needs no seed at all.

**13.8 World-fixed composition.** A focal landmark placed relative to the camera
recedes at walking speed and is never reached. Stations and stretches are fixed
in the world, so the camera choice — continuous or vista by vista — stops being
an architecture choice.

**13.9 A perspective world camera.** The character sprite is baked
orthographically; the world it stands in is drawn in perspective from a fixed
offset behind the character, at the same elevation, so the two agree at the
character's depth and the road still recedes to a horizon.

**13.10 The pile and the respawn.** The pile lies at the boss stage; the respawn
is the last campfire stood on, or the entrance. Both were open in the design and
both are the simplest rule that satisfies every invariant.

**13.11 The encounter is the journey camera.** The boss faces the character
along the road; only the journey yaw shows it front-facing, which is what the
design asks for. A third surface would need a second stage and is not needed.

**13.12 The lean is revealed on first encounter.** The design's compendium table
lists "its weakness" at `encountered`; the lean is the prospective half of the
weakness and revealing it is what gives the rematch something to plan. A
parameter keeps it reversible.

**13.13 Regions archive.** Every rule that reads `region_index` presupposes a
linear history; persisting and revisiting regions is a different product and
would need a different document.

**13.14 Separation by construction, not by a window.** The first revision kept
branches and shortcuts 4 m from the main road except within a fixed 30 m of a
shared node; on 180 m legs a branch ramping from 0 to its offset is still under
4 m at 30 m, so the rule was unsatisfiable, and the implementer's proposed fix
— exempting connected legs over their whole length — would have removed the
guarantee altogether. The rule now exempts only the half of each leg nearest the
shared node, and the geometry is sized so the other half is always clear: a
20 m branch offset, a 36 m shortcut offset, no wiggle on either, and ±3 m of
wiggle on the main path. Nothing needs retrying to satisfy it.

**13.15 Rejected.** Storing node states in the region file (they are the app's,
derived from spends). A per-branch training requirement (invariant 2). Weather
from the skill vector alone (it would never change). Float coordinates in region
files (two implementations would drift). Nested forks (three lanes are the most
a phone-width chart reads). Gate levels relative to the player's level (every
gate would be locked and no unlock could ever carry). Markers on the
carriageway. Pretty-printed goldens compared as bytes (canonical form is what is
compared; committed form is derived from it).

---

## Appendix A. Generation parameters

| name | default | constraint |
|---|---|---|
| region_index | 0 | the region's ordinal in the player's history |
| legs_min, legs_max | 9, 15 | 9 ≤ min ≤ max ≤ 15 |
| forks_max | 2 | ≤ 2 |
| shortcuts_max | 2 | |
| leg_cost_min, leg_cost_max | 8, 15 | min ≥ 1 |
| metres_per_mp | 12 | |
| largest_single_spend | 18 | the design's four-hour hike |
| reveal_legs | 4 | must satisfy §4.5 step 20 with road legs alone |
| gate_ladder | [30, 40, 50, 60, 70, 80, 90] | levels in [1, 99], ascending |
| gate_weights | [1,1,1,1,1,1,1,1,1,1,3,1,3,3,3] | one per skill in §2.1 order; the design's tilt toward the independent skills |
| affinity_gain | 1000 | per mille |
| camp_gap_max | 5 | legs |
| camp_first_max | 3 | legs |

> **Amended 2026-09-23 (fights design, `fi-world-amendments`).** The two
> tables below are **generator 1.1.0's** (§4.10). Generator 1.0.0
> neither reads nor records them, which is what keeps its documents
> byte-identical; from 1.1.0 the first table is part of the region document's
> `params` (Appendix B) and the second is recorded per generator version in
> `contract.py`, as the registry prefixes are (§10). Every value is a
> placeholder: the fights document lists each as an open calibration decision.

Further parameters (generator 1.1.0):

| name | default | constraint |
|---|---|---|
| boss_camp_gap_min | 3 | road legs; ≥ 1; < `camp_gap_max`; `camp_first_max + boss_camp_gap_min` ≤ `legs_min` |
| den_min, den_max | 1, 2 | dens per region; 0 ≤ min ≤ max |
| gather_min, gather_max | 1, 2 | gather nodes per region; 0 ≤ min ≤ max |

Per-biome rates (generator 1.1.0), in §2.3 order:

| biome | encounter ‰ | gather tables |
|---|---|---|
| lowland_moor | 100 | warren, herb_patch |
| basalt_quarry | 100 | spring |
| pine_scarp | 150 | herb_patch, warren |
| flooded_causeway | 150 | spring |
| shingle_coast | 100 | spring, warren |
| still_grove | 150 | orchard, herb_patch, spring |
| forge_road | 100 | orchard, spring |
| high_fell | 150 | warren, spring |

`encounter ‰` is the chance, in a thousand, that one wild-encounter roll on a
leg of that biome lands (§4.10). `gather tables` are ids in the app's gather
registry (`game/sources/IronroadCore/GatherTables.swift`), in the order a gather
node's draw indexes them.

## Appendix B. Region document schema and serialisation

Fields, all required unless marked:

- `contract`, `generator`: version strings (`"hand"` for hand-authored).
- `id`, `name`, `seed` (16 lowercase hex), `levels` (15 ints; absent when
  hand-authored), `params` (absent when hand-authored).
- `biome_bands`: list of `{from_depth, to_depth, biome}` with `to_depth`
  exclusive, partitioning `0 … max_depth − 1` (the boss, at `max_depth`,
  belongs to the last band).
- `nodes`: in creation order; `{id, kind, depth, lane, position{x, y}, name,
  road{x_mm, y_mm, z_mm}, species?, gather_table?}`; `species` only on a den and
  `gather_table` only on a gather node.
- `legs`: in creation order; `{id, from, to, kind, cost_mp, length_m, arc_mm,
  control_mm, gate?{skill, level}}`; `gate` only on shortcuts.
- `boss`: `{id, node}`.
- `content_size`: `{width, height}`.
- `music`: `{weight, drone, tempo, air}` per-mille integers.

**Canonical form** (what every hash, the spend-log record and W-DET-02 use):
UTF-8, object keys sorted by Unicode code point, separators `,` and `:` with no
whitespace, integers in decimal, non-ASCII characters escaped as `\uXXXX`
lower-case, no trailing newline. **Committed form** (golden files): exactly
Python `json.dumps(doc, sort_keys=True, indent=2, ensure_ascii=True) + "\n"`.
W-DET-01 parses the committed file and re-emits it in committed form
byte-identically; W-DET-02 compares a port's canonical form to the golden file's
canonical form, so a port needs only a canonical serialiser.

## Appendix C. Vista document schema

```json
{"contract": "1.0.0", "generator": "1.0.0", "region": "…", "leg": "…", "s_mm": 240000,
 "weather": "mist", "light": "dawn", "camera": "journey",
 "node_state": {"node": "…", "state": "revealed", "respawn": false, "pile": false, "upgrade_offered": false} | null,
 "gates": {"<shortcut leg id>": "locked", …},
 "road": [{"leg": "…", "s_mm": 228000, "x_mm": …, "y_mm": …, "z_mm": …, "tx_e6": …, "tz_e6": …}, … every 2 000 mm to s + 60 000],
 "focal": {"station": 5, "class": "ruin", "asset": "…", "leg": "…", "s_mm": …, "u_mm": …, "footprint_mm": …, "height_mm": …, "x_mm": …, "y_mm": …, "z_mm": …, "yaw_mdeg": …} | {"stage": "<node id>"},
 "framing": {"left": <prop index> | null, "right": <prop index> | null},
 "props": [{"kind": "row", "band": "near", "class": "tree", "asset": "…", "leg": "…", "stretch": 12, "s_mm": …, "u_mm": …, "footprint_mm": …, "height_mm": …, "x_mm": …, "y_mm": …, "z_mm": …, "yaw_mdeg": …}, …],
 "stage": {"node": "…", "kind": "campfire", "frame": {"x_mm": …, "y_mm": …, "z_mm": …, "tx_e6": …, "tz_e6": …},
           "sockets": {"fire": {"x_mm": …, "y_mm": …, "z_mm": …, "yaw_mdeg": …}, …}} | null,
 "shortcut_stages": [{"leg": "…", "state": "locked", "frame": {…}, "sockets": {"gate": {…}}}],
 "terrain": [{"from_s_mm": …, "leg": "…", "biome": "…", "amplitude_mm": …, "base_mm": …, "water_mm": … | null, "water_side": "…"}, …],
 "sky": {"light": "dawn", "weather": "mist", "visibility_mm": 60000}}
```

Determinism of the arrays: `props` is ordered by `(leg_ordinal, placement
order)` — a leg's stations by `k`, then per stretch markers `k`, framing slots
`(side, i)`, table rows `(r, i)` — and each entry's `kind` is `station | marker
| slot | row`; `framing` holds indices into `props`; `road` is in ascending
distance along the continuation path, a fork's lower-`leg_ordinal` branch first;
`terrain` has one entry per stretch whose midpoint lies in `[s − 12 000, s +
60 000]`, in `road` order, `from_s_mm` the stretch start on its leg, carrying the
§6.4-blended `amplitude_mm` and `base_mm` at the stretch midpoint and the raw
`water_mm` and `water_side`. `tx_e6`, `tz_e6` are the horizontal unit tangent ×
10⁶ (`mm()`-style rounding); a prop's `yaw_mdeg` is `1 000 × draw`, a world yaw
about +Y (right-hand rule, zero = world +Z); a socket's `yaw_mdeg` and the
stage's `frame` are relative to the stage frame, which the renderer composes
with `tx_e6, tz_e6`; `camera` is the bake profile id of the character contract
§11.4. Serialisation as Appendix B.

## Appendix D. Hevy muscle-group names (banned in display strings)

`abdominals`, `abductors`, `adductors`, `biceps`, `calves`, `cardio`, `chest`,
`forearms`, `full body`, `glutes`, `hamstrings`, `lats`, `lower back`, `neck`,
`quadriceps`, `shoulders`, `traps`, `triceps`, `upper back`. (`other`, which Hevy
also lists, is an ordinary word and is not banned.)

## Appendix E. Biome records

Each biome's full record; `props` gives `per_100m` density per class per band
and the asset lists drawn from; `framing` the near-band framing list; `focal`
the focal classes. Asset ids are placeholders until props exist; the composer
needs only their footprint (`footprint_mm`, from the prop spec, or the class
minimum until the spec exists).

| biome | palette (sky, far, mid, ground, road) | props near | props mid | props far | framing | focal | sound | heads | tails |
|---|---|---|---|---|---|---|---|---|---|
| lowland_moor | #9aa7b8 #6b7a8c #6f7f5a #7c8a55 #8a7a5a | tree 20, rock 8 | tree 10, rock 6, ruin 1 | tree 5, rock 3 | tree_moor_01, rock_moor_01 | ruin, tree | moor | Moor, Grey, Low, Sedge, Peat, Long | Gate, Cairn, Ford, Hollow, Rise, Ditch |
| basalt_quarry | #8b8f96 #4a4d55 #55575e #5a5d63 #45474d | rock 24, structure 2 | rock 12, ruin 2, structure 1 | rock 6, ruin 1 | rock_basalt_01, rock_basalt_02 | ruin, structure | quarry | Basalt, Black, Split, Cold, Hewn, Slag | Face, Cut, Tip, Step, Shelf, Pit |
| pine_scarp | #b7c4d1 #4f6a5f #3e5a4a #4a5b3a #6e5f48 | tree 28, rock 6 | tree 14, rock 5, ruin 1 | tree 8, rock 2 | tree_pine_01, tree_pine_02 | tree, ruin | scarp | Pine, High, Scarp, Needle, Ridge, Far | Path, Ledge, Turn, Stair, Crag, Watch |
| flooded_causeway | #a9b7c6 #6a7f8c #5f7a7a #566a66 #7a7468 | rock 6, structure 3 | rock 4, ruin 2 | ruin 1, rock 2 | rock_wet_01, rock_wet_02 | ruin, structure | causeway | Drowned, Reed, Still, Salt, Grey, Low | Causeway, Ford, Shallows, Stake, Weir, Mere |
| shingle_coast | #b9c9d6 #7c8b96 #8a8b7c #9a9484 #8f8a7a | rock 12, tree 4 | rock 8, ruin 1 | rock 4, ruin 1 | rock_shingle_01, tree_wind_01 | ruin, rock | coast | Shingle, Salt, Wind, Gull, Wrack, Cold | Strand, Head, Point, Stair, Reach, Skerry |
| still_grove | #c5cfc0 #5f7a5a #4e6a48 #55703f #6d6a4a | tree 26, light 2 | tree 12, ruin 1, structure 1 | tree 6 | tree_grove_01, tree_grove_02 | structure, tree | grove | Still, Green, Quiet, Moss, Deep, Old | Grove, Shrine, Well, Bower, Stone, Yew |
| forge_road | #8d8378 #5a4e46 #5f5148 #5a5048 #3f3a36 | structure 4, light 3, rock 6 | structure 2, ruin 2, rock 4 | ruin 2, rock 2 | rock_cinder_01, rock_cinder_02 | structure, ruin | forge | Iron, Ember, Cinder, Black, Hammer, Bell | Road, Yard, Gate, Chimney, Trough, Mile |
| high_fell | #c0cbd8 #7d8896 #6d7a6e #6f7d5e #7a7462 | rock 10, tree 4 | rock 8, ruin 1 | rock 5, ruin 1 | rock_fell_01, tree_thorn_01 | ruin, rock | fell | High, Fell, Wind, Bare, Thin, Wide | Top, Saddle, Tarn, Edge, Track, Cairn |

Water is never a prop-table row: it is the §6.3 plane. Asset lists per class per
biome are `<class>_<biome-word>_01..03` in `contract.py`, and every biome's
`marker` assets are `marker_<biome-word>_01..03`; the record there is the
registry W-REG-01 mirrors, together with the `SIN_E9`/`COS_E9` tables of §4.4.

## Appendix F. Glossary

| term | meaning |
|---|---|
| region | a DAG of nodes and legs with one entrance and one boss |
| leg | a road or shortcut between two nodes, priced in Move Points |
| depth | longest road path from the entrance, in legs; the app's `legIndex` on linear regions |
| road samples | the integer polyline of §1.3 that is the road |
| arc table | cumulative chord lengths of the road samples; `arc_mm` its last entry |
| road coordinates | `(s, u, h)` in millimetres: along, across (left positive), up |
| stage | a node's set of sockets in the character's frame at its mark |
| vista | the composed view ahead from a road position |
| stretch | a 20 000 mm unit of road that owns its props |
| station | a world-fixed focal landmark slot on a leg |
| band | near / mid / far / sky, by `|u|` of a prop's centre |
| window | the `s` range of a band a vista at `s` contains |
| stream | a named, seeded, memoised SplitMix64 sequence used for one purpose |
| golden file | a committed generator or composer output any port must reproduce |
