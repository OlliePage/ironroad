# Approved visual standard

Version 1.1.1 · 2026-09-09 · USER decisions AD-016, AD-018, AD-019, AD-023 and AD-025.

This is the appearance and live-presentation amendment to the character,
world and art-pipeline contracts. Read it before changing a character, map,
fight scene, camera or animation. It supersedes earlier *presentation* rules
where they conflict; it does not silently migrate the mesh schema, generator
or economy. AD-023 adds an independent-muscle requirement whose versioned
asset/runtime implementation is tracked separately below.
Combat information follows [intent-only combat](../product/2026-09-08-intent-only-combat.md).

## What is approved

| Reference | Authority |
|---|---|
| [Character](../../design/style/character.png) | One recognisably human, realistically proportioned 3D traveller, with the same body and equipment in world and fight. World lighting gives volume; the fight treatment adds painterly bands and warm outlines. |
| [Fight](../../design/style/fight.png) | Large, unobscured near-left traveller, far-right enemy, full-body silhouettes with grounded feet; illustrated arena; clear cards and app chrome. Intent icon and learned name, without predicted damage. |
| [Closer map](../../design/style/map-framing.png) | Framing only: a larger readable traveller **and** enough surrounding route to navigate. Not the tighter Avatar-first candidate, and not approval of every proposed biome or prop. |

The V Rising reference concerns dimensional human meshes, material separation
and natural motion at map distance, **not** vampires, gothic architecture or
darkness. The avatar is the reward: kit changes and training-driven changes
must be evident on the map, without opening equipment. Flesh, linen, leather
and iron need distinct response to light; avoid a smooth plastic mannequin.

AD-025 strengthens the progression-readability requirement: compare quads,
hamstrings and glutes with roughly 1.5–2 times the distinct v2 study's added
growth, at a fixed camera and at map distance. That range is an authoring
comparison, not a signed-off production maximum or permission to double the
whole limb. Bare-body close-ups cannot prove visibility through clothing:
final acceptance needs the fitted outfit at both actual gameplay cameras.

These are concept targets, not screenshots of a working renderer. The shown
athletic body and iron kit are an example progression state, not a new base
body or free starter loadout. Approximate visual targets at the 402 × 874 pt
portrait reference canvas are a 96–100 pt map human and a roughly 200 pt fight
human. Calibrate the camera against actual captures; do not hard-code these
numbers as a replacement for device safe areas, accessibility or encounter
composition. Keep the head, feet and held weapon readable with the hand open.

Keep Ironroad's stone/bronze shell, current font and icon assets. Generated
lettering, example HP/costs, item icons and prayer examples do not override
registries or rules. The fight has four visible gear-derived core cards,
additional cards reachable without covering either actor, resource bars below
the stage, END TURN/FLEE and BAG navigation. Prayer mechanics follow decision
31; the remaining prayer-control integration belongs to `fi-prayer-effects`.

## One asset, two live treatments

The authoritative scripted glTF source, appearance key, body shape, worn slots
and attachment sockets are shared. Runtime conversion (including USDZ) is a
derived artifact with source hashes, not a separately sculpted character.

- World: live perspective camera, believable contact shadows, soft directional
  daylight/hour/weather response, readable material depth and restrained motion.
- Fight: live orthographic three-quarter-rear protagonist, flat key, three or
  four shade bands, restrained enemy-coloured rim, heavy warm-brown outline,
  reduced specular, subtle grain and a grounded shadow. Same shape and kit.
- Creatures retain decision 36's registered idle/wind-up drawings over a
  blockout. This does not commission a full skeletal animation set per species.
- The bake remains for widgets, complications, notifications and share stills;
  a sprite atlas is not completion of the live journey or fight renderer.

The current schema-1 implementation has 26 joints, 17 regions, three independent
geometry inputs and five required morph targets. Its aggregate lower-body input
is **not sufficient for production acceptance**: AD-023 requires calves, quads,
hamstrings and glutes to grow independently. Follow the
[independent-muscle requirement](../character/2026-09-08-independent-muscle-growth.md)
and character §13.25 before freezing the body or fitting production garments.
Migrate channels/keys, appearance identity, garment fields and runtime/still
consumers together under a versioned contract; do not silently drop controls.
Keep fixed 1.8 m rest stature, the rest rig, at most four skin weights,
canonical metre/+Y-up/+Z-forward space, and 30 fps authored clips. Growth changes
width, depth and definition, **not height**. Existing geometry, transmission
and conformance gates still apply; add the independent-muscle coverage.
The old world §1.4 camera remains the deterministic reference/bake profile;
the approved live camera is a separate presentation profile. Do not rewrite
generator goldens or registry hashes merely to move the live camera closer.

## Movement and scenes: implementation acceptance

These are required deliverables, not a claim that motion is implemented.

| ID / roadmap node | Evidence required before completion |
|---|---|
| VS-01 / `ch-runtime-proof` | On-device imported body simultaneously skins and takes all growth keys; compare untrained, asymmetric, trained and armoured states. Switch world/fight with identical appearance key and sockets, no re-sculpt or silhouette drift. |
| VS-02 / `ch-animation` | Registered idle breathing/weight shift, restless fidget, walk/heavy/light and camp clips on the real body. Preserve rest-relative transforms, authored root distances, 0.2 s blends and existing layering. No foot skating, popping shoulders or clothing penetration at growth extremes. |
| VS-03 / `wd-movement-markers` | Discrete faint grounded landing cues on actual route legs. Distinguish travelled, affordable, unaffordable and pending steps without colour alone. Each cue represents a leg whose **actual** MP price is shown; higher-tier terrain need not cost 1 MP. No pickup/reward implication. |
| VS-04 / `wd-movement-markers` | A confirmed server spend moves the traveller once along the accepted path. Repeated taps, rejection, zero/negative balance, interrupted response and encounter interruption neither double-charge nor invent distance. Root displacement is applied once; render frames never drive the spend ledger. |
| VS-05 / `fi-stage-motion` | Model → presentation events: wind-up/intent, player action, strike contact, resolved HP/Block/MISS/CRIT, return, next turn or ending. Preserve log order; damage splats only after resolution. Registered creature frames share feet/pivot/scale. Shunt, hit jolt and death fade do not change RNG or outcome. Resume reconstructs the board without replaying rewards. |
| VS-06 / `wd-scene-motion` | Stream/unload scene chunks and assets; wind, water, embers and light are restrained and do not hide the hero or route. Test occlusion/fade around trees, tall kit and landmarks. Presentation time/randomness never mutates generation, combat or economy streams. |
| VS-07 / `sh-accessibility` | Reduce Motion: static idle/cape/motes, no walk/camp transitions, immediate destination placement. Fight pose/icon and resolved text remain readable with no shunt/jolt; a scale pulse is optional, never required. VoiceOver conveys intent without predicted damage; navigation and controls remain usable at larger text. |
| VS-08 / `qa-live-render-budget` | Signed phone captures plus sustained session profiling: frame pacing, peak memory, loading, battery/thermal behaviour, background/resume and Low Power Mode. Record hardware/OS, scene/kit/growth and measured limits before content expansion. A proposed budget is not a measured pass. |
| VS-09 / `ch-muscle-growth` | Isolated calves/quads/hamstrings/glutes and deliberately uneven training produce distinct local shapes and versioned appearance keys, without growing the other muscle controls. Demonstrate the same growing/shrinking body under both treatments and equipment, with unchanged stature; pass local-support, mixed-growth, pose and fit checks. AD-025 requires visibly stronger thigh/glute maxima, evaluated at actual gameplay size under clothing, not only close-up. A single lower-body slider does not pass. |

Cape motion starts with the contract's bounded three-joint procedural driver
(swing −3…45°, sway ±20°); clips must not key those joints. Do not silently
promise unimplemented general cloth simulation or add a second rig. Pause
presentation clocks offscreen/in background; rebuild from authoritative state
on resume. No runtime image generation, per-frame AI or network asset synthesis.

## Keeping the standard current

`design/style/approved-visuals.json` pins provenance, prompts and image hashes.
`python3 tools/art/validate_art.py` checks those files and the required contract
entry points. A new anchor requires a new USER decision, preserved old source,
updated manifest and review; an AI proposal cannot silently replace it.

Render from the real app at the actual map/fight/equipment cameras into
`design/reviews/<date>-<subject>/`, adding short motion captures and device
measurements. Apply the existing blind rubric (mean ≥8, none <6). Generated
concepts are the target, not integration, motion or performance evidence.
The graph moves from design to branch to merged to live only as that evidence
exists; approving this document does not close its implementation nodes.
