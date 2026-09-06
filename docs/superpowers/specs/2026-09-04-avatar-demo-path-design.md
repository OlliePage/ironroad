# The avatar demo path: bake, production renderer, app integration

**Date:** 2026-09-04 (night) · **Branch:** `avatar-p1-texcoords` → `worktree-character-contract` ·
**Parent:** `docs/superpowers/plans/2026-09-04-production-avatar-punch-card.md` ·
**Contract:** `docs/character/character-contract.md` v1.0.0 (§13.21)

## Why this document exists

Ollie set the goal: work the punch card down in an order of least regret, with a
demo in mind, so that after about ten hours of work there is something genuinely
impressive to show. He also said not to pause for decisions. The punch card's
Phase 0 decisions (D1–D4) are therefore taken here provisionally, each marked
with what would reverse it, and the work is ordered so that everything built
survives every plausible reversal.

The honest frame: the body is a mannequin and stays one until an artist's body
goes through the pipeline (D3 below). What this path delivers is the **system**
around it, end to end: a bake that turns the contract's 3D assets into sprite
atlases, a renderer that lights and textures them, and the app showing the baked
character on the world map and the equipment screen, growing with the levels,
walking the road, sitting at camp on rest days, with its aura. When a real body
arrives, it drops into this without a line of app code changing.

## Decisions taken in Ollie's absence

**D1 Render path: the Python rasteriser, kept deterministic.** Blender is not
installed on this machine, the production server is a Swift binary with no
Python or Blender, and no artist output exists to justify Eevee yet. The contract
fixes the bake's inputs and leaves the renderer free (§9.5: "bakes from different
renderers are interchangeable"), so the atlas format, the bake id, the app loader
and every app screen built here are renderer-neutral. *Reversal:* adopting
Blender later means one new writer of the same atlas format; nothing downstream
moves. What this costs: a stylised ceiling on the look, which the mannequin
imposes anyway.

**D2 Fidelity target.** Journey view at 64 px/m (a standing character is about
115 px tall). The equipment screen is the largest view, at 160 px/m (about
290 px tall). Fingers, faces and pose-space correctives stay out; the seated
creases (§8.9 rule 5) are reviewed at the equipment scale once a sculpted body
exists (N2). *Reversal:* a close-up view would raise the equipment profile's
pixels per metre; the bake is re-run, nothing else changes.

**D3 Art source: none in this run.** The procedural body stands in. Nothing
built here depends on its shape: the bake composes whatever `base_body.glb`
holds. Textures and materials are procedural (skin tone with weathering, the
linen weave, iron, leather). *Reversal:* P2's loader accepts a sculpted body;
A1–A4 replace the assets; the bake and the app are untouched.

**D4 Palette frozen.** Linen #BFB88C, gambeson #9E9475, iron #8C8F94, strap
#593823, leather #664229 (already in `demo_garments.py`); skin at weathering 0
is (0.82, 0.65, 0.55) and at weathering 1 is (0.62, 0.45, 0.35), darker and
speckled, so the endpoints differ in luminance and texture (§3.7, §13.15). The
contract gives the aura no colour; the app already draws the map glow in
`IronroadStyle.levelUp` #F2C94C, and the aura uses it: pool and cast in that
gold, motes in #FFE9A3, halo gold to white at the centre. *Reversal:* colours are
constants in one module.

Two smaller calls the contract leaves open:

- **`frames.stride` alignment.** A stride of `s` samples frames `0, s, 2s, …`
  and always adds every marker frame and, for a `once` clip, its last frame
  (the clip holds it). Camp props change socket at markers (§8.6), so a marker
  frame must exist in the atlas.
- **Camp props are a separate atlas layer.** The world contract's campfire node
  supplies its own fire and bedroll and suppresses the character's (world §5),
  which a flattened sprite could not honour. Each frame therefore has a
  `character` sprite (aura pool, cast, contact shadow, body, worn items, worn
  pack, halo) and, on camp clips, a `props` sprite (pack on the ground, fire,
  bedroll). The app draws props under the character. §6's order (pool after
  props, before the body) is preserved because the pool lives in the character
  layer.

## What is out of scope here

A server-side bake (S2 as written). The server image has no Python; adding it
is a deployment change that deserves its own decision. For the demo the bake
runs on the Mac and a demo set of atlases is bundled with the app, keyed by bake
id, with an `index.json`. The app's loader is written against a `BakeStore`
protocol so a fetching store can replace the bundled one without touching the
views. Also out: the equipment catalogue growing beyond its one item, the Move
Points mechanic, the proposed 3D journey view, DCC clips (N1), pose-space
correctives (N2), and the sculpted-body loader (P2), which comes after the demo.

## Architecture

```
tools/character/ironroad_bake/        new package, imports ironroad_character, not hashed by asset manifests
    raster.py     vectorised z-buffer rasteriser (byte-identical to render.rasterize when unlit), shading, textures
    png.py        PNG decode (8-bit RGB/RGBA, filters 0–4) for embedded textures
    compose.py    one frame: pose + morph the body and worn items, occlusion, depth bias, camp props by marker, sockets
    aura.py       pool, rim, motes, cast, halo as image operations and one billboard disc
    profile.py    Appendix E profile loading and validation, canvas derivation, frame sampling
    atlas.py      crop, pack (shelf), atlas JSON, sheet PNG
    bake.py       appearance.json + profile.json → bake_id → assets/character/bakes/<bake_id>/{atlas.json, sheet.png}
    __main__.py   python -m ironroad_bake bake <appearance.json> <profile.json> [--out DIR] [--force]
tools/character/tests_bake/            its own tests package (a third `tests` package would collide; see the handover)
assets/character/profiles/journey.json, equipment.json
assets/character/appearances/*.json    the demo appearances
assets/character/bakes/                gitignored; derived
Apps/iOS/Resources/Bakes/<bake_id>/    the bundled demo set, plus index.json
Sources/IronroadCore/Avatar/           channels, appearance key, bake id, camp state (shared with the server, pure Swift)
Apps/Shared/Avatar/                    BakeAtlas, BakeStore, AvatarSpriteView, journey and camp drivers
```

**Why a separate package.** Every asset manifest hashes every module of
`ironroad_character`, so an edit to a bake or renderer module inside it would
stale forty manifests and cost a 25-minute rebuild and a 55-minute conformance
run per iteration. The bake is a consumer of built assets, not a producer of
them; §9.5 says no manifest hashes sprite bytes. The proof renderer in
`ironroad_character.render` is left exactly as it is. The punch card's wording
`python -m ironroad_character bake` becomes `python -m ironroad_bake bake`.

## Inputs

**Appearance file** (`kind: "appearance"`):

```json
{"contract": "1.0.0", "kind": "appearance", "id": "preview",
 "levels": {"chest": 62, "back": 64, "...": 0, "prayer": 45},
 "worn": {"body": "tunic_linen", "weapon": "spear_ash"}}
```

`levels` names all fifteen skills. `worn` maps §2.8 slot ids to asset ids
under `assets/character/garments/<id>/<id>.glb` or `props/<id>/<id>.glb`;
absent slots are empty. Channels, aura tier and the appearance key are derived
by `ironroad_character.appearance` exactly as the contract says; `idle_days`
is not an input because the bake renders every camp clip and the app chooses.

**Profile file** (Appendix E, plus one optional extension):

```json
{"contract": "1.0.0", "kind": "bake_profile", "id": "journey",
 "yaws_deg": [180, 225, 270, 315, 0, 45, 90, 135], "elevation_deg": 20,
 "pixels_per_metre": 64, "frames": {"stride": 2}, "reduce_motion": false,
 "canvas": "derived"}
```

`equipment.json`: yaws every 45°, elevation 10, 160 px/m, stride 2, and the
extension `"clips": ["idle_stand"]`, which restricts the bake to named clips.
Appendix E does not have this field; §11.4 makes the profile a product
decision, so the extension is allowed, documented in
`assets/character/profiles/README.md`, and ignored by nothing that reads the
contract's fields. `reduce_motion: true` renders §8.6's reduced set: frame 0 of
every idle, no locomotion or transition clips, motes static.

**Bake id** is `appearance.bake_id(key, sha256(profile bytes), body_fp,
clips_fp, worn_fps in slot order, camp_fps in CAMP_PROPS order)` with
fingerprints read from the committed manifests. A real golden vector for this
(T-DET-05) is added against the committed assets and `journey.json`.

## The bake, frame by frame

For each clip in registry order (or the profile's `clips`), each sampled frame,
each yaw:

1. Pose: `animation.compose_pose(clips, name, frame, mu, ml, le, b)` with the
   channels' `mu, ml, le` in [0, 1] and bearing `b`; `hips_translation` applied
   through `forward_kinematics(joint_offsets=...)` as `preview_dressed.py` does.
   Root motion is zero in the bake (§1.6); the atlas records the clip's
   per-cycle distance so the app applies it as placement.
2. Body: `morph.evaluate` then `linear_blend`; drop every triangle whose three
   vertices are in the union of the worn items' `hidden_vertices` (P5, from each
   built garment's `extras.ironroad`). Worn items: the same, each with its
   slot's `depth_mm` bias toward the camera. `occlusion.resolve` decides the
   halo, the worn pack under a cape, and weapon and shield from `seated` on.
3. Camp props (P6): from the state table and the marker rule (§8.6): before a
   marker the leaving state's props, from it the entering state's. `pack_worn`
   is drawn in the character layer at `socket_pack`; ground props in the props
   layer at their root-child sockets.
4. Render both layers on the §1.6-derived canvas
   (`render.canvas_for_render_volume`) with the same camera and origin, 3×
   supersampled, premultiplied downsample. Character layer order: contact
   shadow, pool, cast, then the z-buffered geometry (halo disc first with depth
   test, then body and worn items), then rim outline and motes on top.
5. Crop each layer to its alpha bounding box with a 1 px margin, record the
   crop's origin in canvas pixels, the ground point (root's projection, per yaw)
   and `socket_halo` per frame in canvas pixels.

## Atlas format, schema 1

```json
{"schema": 1, "contract": "1.0.0", "bake_id": "…", "appearance_key": "…",
 "appearance": {…input…}, "profile": {…input…},
 "canvas": {"width": 218, "height": 210, "pixels_per_metre": 64, "elevation_deg": 20},
 "yaws_deg": [180, …],
 "ground_by_yaw": {"180": [gx, gy], …},
 "sockets_by_yaw": {"180": {"pet": [x, y], "fire": [x, y], "bedroll": [x, y], "pack_ground": [x, y]}},
 "layers": ["character", "props"],
 "sheet": {"file": "sheet.png", "width": 2048, "height": 1436},
 "clips": [
   {"name": "idle_stand", "kind": "loop", "frames": 120, "fps": 30,
    "sampled_frames": [0, 2, …], "markers": {}, "root_motion_z_m_per_cycle": 0.0,
    "frames_by_yaw": {"180": [
       {"frame": 0, "halo": [x, y],
        "character": {"x": 0, "y": 0, "w": 61, "h": 118, "origin": [78, 44]},
        "props": null}]}}]}
```

Sprite rectangles are in sheet pixels; `origin` is the crop's top-left in canvas
pixels. The app places a sprite so that canvas point `ground_by_yaw[yaw]` lands
on the character's map position: `draw_at = map_pos + (origin − ground) × scale`.
Sprites are packed by shelf in deterministic order (clip, yaw, frame, layer),
sheet width at most 2048, each crop padded by one transparent pixel. The sheet
is written with `render.encode_png`; two bakes of one id are byte-identical.

## Renderer (P4a)

- **Rasteriser**: triangles bucketed by bounding-box size class (4, 8, 16, 32 px;
  larger ones through a loop), barycentrics for a whole class in one numpy pass,
  z-resolution by a stable sort on (pixel, depth); the winner's interpolated
  normal, UV and material shade the pixel. Same inside rule and pixel centres as
  `render.rasterize`, proven by a byte-identity test against it on the unit cube
  and on the body at three yaws, unlit.
- **Shading**: ambient 0.30 + Lambert 0.70 under `render.key_light_world`, plus
  a rim term `0.35 × (1 − max(0, n·v))³` in a cool tint (0.80, 0.90, 1.00), plus
  Blinn-Phong specular scaled by `(1 − roughness)` and lifted by `metallic`.
  Base colour = `baseColorFactor × sampled baseColorTexture` (nearest, REPEAT,
  glTF's top-left UV origin, no flip). Weathering (§3.7) applies to the body
  material only: skin tone lerp plus a deterministic per-vertex speckle, both
  scaled by the weathering channel; definition scales specular strength.
- **Aura** (§6, §2.12): sizes exactly as the contract, colours per D4, tiers by
  `appearance.aura_tier`. Motes are seeded from the appearance key (FNV-1a of
  the key hex into a SplitMix64 stream, as the world tools do), drift by frame
  index, and are static under `reduce_motion`. The halo is a camera-facing disc
  of radius 0.26 m at `socket_halo`, drawn before the body with depth test
  (§13.6).
- **Determinism**: no randomness, no timestamps, no unordered iteration; a
  bake twice test on a small profile.

## The app

**Determinism port (S3)**, in `Sources/IronroadCore/Avatar/`, shared with the
server and pure Swift (a small SHA-256 lives there; CryptoKit is not on Linux):
`channels(from levels)`, `display`, `auraTier`, `appearanceKey` (canonical JSON
identical to Python's `sort_keys` + compact separators), `bakeID`, `campState`,
`campTransitions`. Both languages test against one golden file,
`Tests/Fixtures/avatar/golden-vectors.json`, exported by
`tools/character/scripts/export_golden_vectors.py` from the Python
implementation and the committed assets.

**Atlas loader and views (S1)**, in `Apps/Shared/Avatar/`: `BakeAtlas`
(Codable schema 1), `BakeStore` protocol with `BundledBakeStore` reading
`Bakes/index.json`, `AvatarSpriteView` drawing a crop of the sheet at
`.interpolation(.none)` anchored on the ground point and stepping frames on a
`TimelineView` at the clip's fps divided by the stride (frame 0 held under
Reduce Motion). `WorldMapAvatarMarker` takes an `AvatarPresentation` (atlas,
clip, yaw, frame offset) instead of the static image; the glow ellipse goes,
the pool is in the sprite. `PhoneAdventurerAvatar` draws the equipment-profile
sprite at yaw 0, with a drag to rotate through the eight yaws.

**Journey and camp (S4)**: when `avatarLegIndex` changes, the marker walks the
chord between the nodes at the clip's root motion (1.28 m per 32 frames at the
atlas's pixels per metre, so about 77 px/s at 64 px/m), facing the nearest of
the eight yaws to the chord's direction, then returns to the camp state. Camp
state comes from idle days = whole days since the newest workout's end (the app
already fetches `/workouts`), through `campState`; entering a state plays its
chain of enter clips then the idle, leaving plays the rise. Demo overrides:
`IRONROAD_DEMO_IDLE_DAYS`, `IRONROAD_DEMO_LEG` (exists), `IRONROAD_DEMO_BAKE`
(force a bundled bake id). Reduce Motion: destination and idle frame 0, no walk.

**Presentation default (added after seeing the app).** The map today draws a
painted pixel-art adventurer that looks better than the mannequin ever will,
and the turnaround reference is a photoreal render; the bake of the procedural
body is neither. So the baked avatar is a switchable presentation, **off by
default**: the painted figure and the pixel-art equipment avatar stay unless
the DEBUG launch argument `--ironroad-baked-avatar` (or `IRONROAD_BAKED_AVATAR=1`)
is set, which the demo uses. When a sculpted body lands the default flips in
one place. This keeps the shipped look from regressing while the whole system
underneath is exercised.

**Bake selection**: the app computes its appearance key from the live levels
(or `PreviewSkillState` offline) and worn items, then the bake id from the
bundled `index.json`'s recorded fingerprints and profile shas; a miss falls
back to the bundle's default bake and the marker shows a small "approx" glyph
in DEBUG builds only, so a stale bundle is never mistaken for the real thing.

## Demo set

`tools/character/scripts/bake_demo_set.py` bakes, for both profiles, the
appearances `preview` (the `PreviewSkillState` levels, nothing worn),
`preview_tunic` (the same, tunic worn), `appendix_a` (Appendix A's levels),
`novice` (every level 1) and `veteran` (mass and lean skills 90, prayer 99, halo
on), and copies them into `Apps/iOS/Resources/Bakes/` with the index. Journey
bakes are the expensive ones; the target is under two minutes per key on this
machine, which the vectorised rasteriser is there to meet.

## Order of work and what is demo-able after each step

1. Python bake track (plan A): rasteriser and shading → compose with
   occlusion and props → aura → atlas and CLI → demo set. Demo-able after: a
   journey sheet and an equipment turntable rendered from a real appearance,
   sent as images.
2. Swift determinism port (plan B, in parallel): golden vectors green in both
   languages.
3. Swift atlas and views (plan B continued): the character on the map and the
   equipment screen in the simulator, walking on a leg change, sitting at camp
   for a high idle-days override. Demo-able as simulator screenshots and a GIF.
4. Then the remaining punch-card items that need no decision: N3 walk
   variants, A5 weathering variants, P2 the sculpted-body loader.

## Gates carried over

Gate 1 (bake under 60 s per key, deterministic twice, shaded previews) is
measured, not assumed; the time is reported per profile. Gate 4 (device shows
the baked character for a real ledger; a changed manifest invalidates bakes)
is met for the bundled set with the demo overrides, and the invalidation is the
bake id itself.
