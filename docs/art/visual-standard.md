# Approved visual standard

Follow the [field guide](field-guide.md) for inventory, icon, brand and
traveller artwork (AD-075). Use the [illustrated comparisons](illustrated-guide.html).
Proposed drawings there have no approval of their own.

Version 1.0.0 · 2026-09-08 · USER decisions AD-025, AD-027 and AD-028.

This is the appearance and live-presentation amendment to the character,
world and art-pipeline contracts. Read it before changing a character, map,
fight scene, camera or animation. It supersedes earlier *presentation* rules
where they conflict; it does not change the mesh schema, generator or economy.
Combat information follows [intent-only combat](../product/2026-09-08-intent-only-combat.md).

## Fight reference retirement — 2026-09-24

Ollie reaffirmed the Pokémon-style staging: traveller bottom-left, viewed from
behind; opponent further away towards the upper-right. Preserve clear diagonal
separation, full bodies and grounded feet. The September 4 frame, the earlier
Anvil encounter plate, pre–intent-only fight iterations and rejected September
23 Moor Bandit scene are not current references. They must not be restored or
used as generation inputs. Use `design/style/fight.png` and the sources pinned
in `design/style/approved-visuals.json`.

Historical runtime captures remain technical evidence, not alternative design
approval. Exact prompt sidecars retain historical input names for provenance.
See [the retirement record](2026-09-24-fight-reference-cleanup.md).

## Canonical loot casket — 2026-09-28

Ollie approved the matching lit open and lidless casket as the canonical way
loot reaches the player (AD-038). The 1254 px masters, exact prompts and
provenance are in `design/items/approved/loot-casket-v1/`, pinned under
`approvedAssets` in `design/style/approved-visuals.json`. The two states share
one body registration; derive every size and every future state (closed, lid)
from these masters, never from a smaller export. Keep the opening full of
white-gold light with amber falloff, a soft alpha glow and bounce light on the
lid's inner face, with the darker lower exterior preserved; no coins, objects,
dark rectangles or empty interior. The earlier lidless base with a central
rivet is superseded. Closed-state and separate-lid art is still to come; see
[the follow-up brief](2026-09-28-loot-casket-closed-and-lid-brief.md).

## What is approved

| Reference | Authority |
|---|---|
| [Character](../../design/style/character.png) | One recognisably human, realistically proportioned 3D traveller, with the same body and equipment in world and fight. World lighting gives volume; the fight treatment adds painterly bands and warm outlines. |
| [Fight](../../design/style/fight.png) | Large, unobscured near-left traveller, far-right enemy, full-body silhouettes with grounded feet; illustrated arena; clear cards and app chrome. Intent icon and learned name, without predicted damage. |
| [Closer map](../../design/style/map-framing.png) | Framing only: a larger readable traveller **and** enough surrounding route to navigate. Not the tighter Avatar-first candidate, and not approval of every proposed biome or prop. |

**Which traveller goes where (AD-042, AD-046, AD-081).** Use the [illustrated front portraits](own-body-brief.md#front-view-in-skills)
for Skills, Watch portraits, the large widget and the README. The workout poses have separate fitted
art. Celebrations and welcomes retain their camp treatment. The dimensional traveller belongs to the
3D world and fights. The `pixel-traveller-growth` entry in `design/style/approved-visuals.json` preserves
the October decision. For portraits and workouts, AD-083 supersedes the thin starting build.
Follow the [field guide](field-guide.md) for the relaxed waist and gradual definition.
Take workout anatomy, garment contact and lighting from the [painted rest traveller](own-body-brief.md#the-painted-workout-traveller).
The October face was rejected. The illustrated face is a study pending
Ollie’s likeness references. Do not ask for them again.

The V Rising reference concerns dimensional human meshes, material separation
and natural motion at map distance, **not** vampires, gothic architecture or
darkness. The avatar is the reward: kit changes and training-driven changes
must be evident on the map, without opening equipment. Flesh, linen, leather
and iron need distinct response to light; avoid a smooth plastic mannequin.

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
31: five cards after Catch Breath, paid for in Chi, and a row of seals headed
CHI (`fi-prayer-effects`). All of them, and a card's Chi cost, share the halo
drawing for now.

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

Character schema 1.0.0 remains unchanged: 26 joints, 17 regions, five growth
keys/channels, fixed 1.8 m reference stature/rest rig, at most four skin weights,
canonical metre/+Y-up/+Z-forward space, 30 fps authored clips and the existing
growth/transmission/conformance gates. Growth changes width, depth and definition,
**not height**. Freeze the production body/hash before production garments.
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
