# Production avatar punch card

**Date:** 2026-09-04 · **Branch:** `worktree-character-contract` (pushed) ·
**Contract:** `docs/character/character-contract.md` v1.0.0

## Where we are

The character contract, its reference pipeline and the world tools are built,
verified and pushed. Everything the pipeline shows today is a *placeholder*:
a procedural level-set body with no face, hands or surface, three garments
that are offsets of that body in flat colour, and a proof renderer that is a
flat z-buffer with no lighting, textures or anti-aliasing. That was the brief
("a procedural reference implementation") and it proves the contract, but it
is not the game's look, and this document exists because that distinction was
not made clearly enough at the start.

The target is the turnaround reference in `design/character/turnaround-reference.png`:
one character, lean to heavy to defined, in a linen tunic, an iron cuirass
over a gambeson, and a riveted leather brigandine, standing and seated.

The app today (`Apps/iOS/WorldMap/WorldMapAvatarMarker.swift`,
`Apps/iOS/PhoneEquipmentScreen.swift`) draws a static 2D sprite on the map
(64 × 96 pt) and a layered 2D avatar on the equipment screen. The contract's
per-appearance-key sprite bake (§9.5) is the right thing to feed both.

## What the pipeline can and cannot do today

| Capability | State |
|---|---|
| Skeleton, sockets, regions, five keys, derived correctives | built, verified |
| Garments and props from Blender glTF, three deformation modes | ingested and validated today |
| Clips from a DCC tool (rest-relative import) | supported (`animation.import_clip`) |
| Appearance key, bake id, camp state, replay | golden vectors pass |
| Texture coordinates | carried through the codec and the builds since 2026-09-04 (P1); T-GAR-14 ties a textured material to pieces with UVs |
| **Sculpted body source** (`generator: "sculpted"`) | described in §11.3, **not implemented** in `body.py` |
| **`bake` command and shipped bake profile** | **missing**; only `build/validate/verify/preview` |
| **Renderer** | proof renderer Lambert-shaded and 3× supersampled since 2026-09-04; still no textures, aura or shadow; **no production renderer** |
| Finger joints, facial rig, pose-space correctives | outside the contract by decision |

Every item below is a box to tick, with the file it lands in, the test that
proves it, an owner and a rough size. Sizes are working days for one person.

---

## Phase 0 — Decisions (product, one session)

- [ ] **D1 Render path.** Choose one of:
  - (a) extend the Python rasteriser into the production bake renderer
    (fully deterministic, no new dependency, stylised ceiling);
  - (b) headless Blender (Eevee) as the bake renderer, driven by the same
    glTF files and profile, with the Python rasteriser kept as the proof/QA
    renderer (best quality, adds Blender to the server toolchain, §9.5
    already allows renderers to differ);
  - (c) render the glTF live on device (RealityKit/SceneKit; drops the bake
    and its caching; largest app change).
  **Recommendation: (b).** The contract was written so that the renderer is
  not specified and its inputs are; Blender gets us to the reference look in
  days rather than weeks and the app stays sprite-based.
- [ ] **D2 Fidelity target.** Confirm the journey view stays at 64 px/m
  (a standing character is about 115 px tall) and name the largest view the
  avatar appears in (equipment screen). This decides that fingers and faces
  are sculpt-and-texture detail with no rig, and that the seated linear-blend
  creases (§8.9 rule 5) do not need pose-space correctives. Revisit only if
  close-ups enter the design.
- [ ] **D3 Art source.** Commission, purchase or generate the base body and
  garments. Any source is acceptable if it passes the build; a generated mesh
  still needs the keys and weights of A1–A2.
- [ ] **D4 Style reference frozen.** Commit the turnaround reference and the
  material names/colours in `demo_garments.py` as the palette the artist works
  to (linen #BFB88C, gambeson #9E9475, iron #8C8F94, strap #593823,
  leather #664229).

**Gate 0:** D1–D4 written into this document; P-items re-sized if D1 ≠ (b).

*2026-09-04, night. Ollie asked for the card worked down in least-regret order
with a demo in mind and without pausing for decisions, so D1, D2 and D4 are
taken provisionally by Fable in
`docs/superpowers/specs/2026-09-04-avatar-demo-path-design.md`: D1 = (a), the
Python rasteriser, vectorised and deterministic, in a separate `ironroad_bake`
package (Blender is not installed; the server is a Swift binary; the atlas and
app are renderer-neutral, so (b) later is one new writer). D2 = journey 64 px/m,
equipment 160 px/m, no finger or face rig. D4 = the palette above plus skin
endpoints and the aura in the app's gold #F2C94C. D3 stays open: no art source
exists in this run, the mannequin stands in, and everything built is
body-agnostic. Ollie can override any of these; each names its reversal.*

---

## Phase 1 — Pipeline gaps (code)

- [x] **P1 Texture coordinates through the format.** `gltf.Primitive` gains
  `texcoords (N,2)`; `read_glb`/`write_glb` carry `TEXCOORD_0`;
  `garment._build_piece` and `build_prop` preserve them; `validate`
  T-GAR-14 ties texture slots to UV presence. *Tests:* round trip in
  `test_gltf.py`; the linen tunic source carries planar UVs and a 64 × 64
  weave texture, builds, and its UVs survive (`test_demo_garments.py`); a
  textured piece without UVs fails T-GAR-14 (`test_validate_gar14.py`).
  **1 day.** Blocks P4, A1, A3. *Shipped 2026-09-04, plan
  `2026-09-04-p1-texcoords-and-proof-renderer.md`, contract §1.5/§4.2/§13.21.*
- [ ] **P2 Sculpted body loader.** `body.build_body` honours
  `generator: "sculpted"` and `source`: read the source glb; skin weights and
  regions from the artist's weights (§2.7 dominant-joint rule); keys
  `ir_mass_upper/lower/lean` from morph targets; corners
  `src_corner_upper_lean/lower_lean` → correctives by the existing derivation
  with the 5 mm gate enforced as the sculpted rule (§3.4.6); sockets from the
  registry; UVs and textures carried (P1). *Tests:* a synthetic sculpted
  source (the procedural body re-exported with `src_` corners) builds
  byte-identically to the procedural build; conformance suite green.
  **1–2 days.** Blocks A1.
- [ ] **P3 Bake command and profile.** `python -m ironroad_character bake
  <appearance.json> <profile.json>`: compose body + worn items (§4, §5) +
  aura (§6) + camp props (§2.14) for the profile's yaws/frames; write a
  sprite sheet + atlas JSON under `assets/character/bakes/<bake_id>/`;
  cache by `bake_id` (§9.5). Ship `assets/character/profiles/journey.json`
  (yaw 180, elevation 20, 64 px/m, every frame) and `equipment.json` (closer).
  *Tests:* T-DET-05 golden bake ids; bake twice → identical bytes (T-DET-03
  extended); canvas derived from §1.6 so nothing crops. **1–2 days.**
- [ ] **P4 Production renderer** (per D1):
  - (b) Blender: `tools/character/bake_blender.py` imports the built glTF,
    applies morph weights and clip frame, lights from a fixed rig, renders
    the profile's yaws with alpha, composites aura and shadow, writes the
    same atlas as P3. *Tests:* one golden frame per garment compared by
    perceptual tolerance, never by hash. **2–3 days.**
  - (a) Python: per-pixel Lambert + rim from vertex normals, texture
    sampling (P1), 3× supersampling, contact shadow, aura layers, weathering
    tint. **3–5 days.**
  Either way the proof renderer in `render.py` gets normals and 3×
  supersampling so `preview` stops misrepresenting the geometry. **0.5 day.**
  *That half shipped 2026-09-04: previews are Lambert-shaded from derived
  normals under a camera-relative key light, 3× supersampled, composited over
  the sheet's grey. The production renderer remains, pending D1.*
- [ ] **P5 Worn set in the bake.** `occlusion.resolve` output applied to the
  composed mesh; hidden body vertices dropped; halo visibility; pack/weapon
  visibility by camp state. *Tests:* T-OCC rows on the baked composition.
  **0.5 day.**
- [ ] **P6 Props and pet in the bake.** Camp props at their sockets per state;
  pet anchor lag (§8.8) as a placement, not pixels. **0.5 day.**

**Gate 1:** `bake` produces a journey sheet for the procedural body + demo
garments in under 60 s per key, deterministic twice over, with the proof
renderer showing shaded geometry.

---

## Phase 2 — Art (artist, in parallel from P2's spec sheet)

Each item's acceptance is the contract's own build: it passes on the first
attempt or the guide is wrong.

- [ ] **A1 Base body.** Sculpt to §3: 1.80 m crown, A-pose, feet on y = 0,
  ≤ 30 000 triangles, closed manifold, 26-joint skeleton at the registry's
  rest positions with identity orientations, ≤ 4 influences per vertex,
  17 regions painted as skin weights, UVs, albedo/normal/roughness textures.
  Face and hands as sculpt and texture, no extra joints. *Accept:* `build`
  passes T-BDY, T-SKL, T-SKN, T-REG-02/03. **5–8 days.**
- [ ] **A2 Keys and corners.** Sculpt `ir_mass_upper`, `ir_mass_lower`,
  `ir_lean` and the two whole-body corners `src_corner_upper_lean`,
  `src_corner_lower_lean` to the §3.4.5 bands (chest +20–45 %, shoulders
  +8–30 %, upper arm +30–70 %, forearm +20–60 %, thigh +20–45 %, calf +20–50 %,
  hips ≤ 15 %, lean ±4 % volume, ±5 % width). *Accept:* T-KEY-02..06 and the
  5 mm corner gate. **3–5 days.**
- [ ] **A3 Garments.** Tunic (soft), cuirass (soft gambeson, rigid breastplate
  from `spine_02` ending below the collarbone, rigid backplate, straps),
  brigandine (soft body with rigid plates riveted inside), authored to
  `docs/character/garment-authoring-guide.md` with textures. *Accept:*
  each `build` passes first attempt; T-ANM-07 0 violations. **2–3 days each.**
- [ ] **A4 Props.** Pack worn/ground, fire, bedroll, spear, upright in socket
  frame. *Accept:* T-PRP-01. **2 days.**
- [ ] **A5 Weathering.** Material variants for the weathering channel
  (§ material), blended in the renderer. **1–2 days** (after P4).
- [ ] **A6 Aura.** Pool, rim, motes and halo as the renderer's own layers
  (shader in Blender or sprites in Python), sized to §2.12. **1 day.**

**Gate 2:** conformance suite green on the sculpted body and artist garments;
the journey bake of the dressed character is reviewed against the reference
image at sprite scale.

---

## Phase 3 — Animation

- [ ] **N1 DCC clips.** Author the 17 registry clips in Blender and import via
  `animation.import_clip`; keep the procedural set as the fallback. *Accept:*
  T-ANM-01..12; rule-5 crease counts reported per clip and reviewed, not
  gated. **3–5 days** (animator).
- [ ] **N2 Seated creases.** If the D2 review finds them visible at the
  equipment-screen scale, add pose-space correctives as a contract amendment
  (§3.4.6 today keys correctives to mass only). **Contract change; decide
  after Gate 2.**
- [ ] **N3 Walk variants.** Tune heavy/light against the root-motion distances
  (1.18 / 1.28 / 1.36 m per cycle). **1 day.**

---

## Phase 4 — App integration (Swift)

- [ ] **S1 Bake artefact loader.** Read the P3 atlas (sheet + JSON) and drive
  `WorldMapAvatarMarker` and `PhoneAdventurerAvatar` from it, replacing the
  static `WorldMapAvatar` imageset and the hand-layered equipment avatar.
  **2 days.**
- [ ] **S2 Where the bake runs.** Server endpoint (the Fly deployment exists)
  returning a sheet by `bake_id`, cached; or on device if D1 = (a). **1–2 days.**
- [ ] **S3 Determinism port.** Levels → channels → appearance key → bake id
  and idle-days → camp state in Swift, tested against the Python golden
  vectors (T-DET-01/02/04/05) so both sides agree byte for byte. **1 day.**
- [ ] **S4 Journey placement.** Root motion applied to sprite placement, never
  pixels (§1.6); camp state from the ledger (§9.6); rise clip before the next
  walk (§2.11). **1–2 days.**

**Gate 4:** on device, the map and equipment screens show the baked character
for a real ledger, and a changed garment manifest invalidates its bakes.

---

## Phase 5 — Release gates

- [ ] **G1** Conformance suite green (59 pass, T-ANM-11 skipped until a cape
  exists) on the production assets.
- [ ] **G2** Bake twice, identical bytes; Swift and Python keys equal on the
  golden vectors.
- [ ] **G3** Visual QA of every garment at both profiles against the reference
  image, signed off by design.
- [ ] **G4** Bake time per key under 60 s on the server; sprite memory per key
  within the app's budget (to be set at D2).

## Critical path and sizes

`D1 → P1 → (P2 ∥ P3) → P4 → Gate 1 → A1 → A2 → A3/A4 → Gate 2 → N1 → S1–S4 → Gate 4 → G1–G4`

| Track | Working days |
|---|---|
| Pipeline (P1–P6) | 6–10 |
| Art (A1–A6) | 20–30, in parallel after P2 |
| Animation (N1, N3) | 4–6 |
| App (S1–S4) | 5–7 |

## Not in this plan, by decision

No finger rig, no facial rig, no cloth simulation, no pose-space correctives
(pending N2). Each would be a contract amendment with its own §13 entry.
