# The road to the 3D world

28 December 2026. Every card of the areas world, character and fights that is not finished: what it needs, in
what order, and what can be built with nobody watching. The world, its fights and its shop stay behind the iron
door until the 3D world looks as approved (Ollie, 3 and 19 October 2026). Nothing here opens it, and nothing here
is a flat map.

**In short.** The rules are nearly all written. What is missing is things to look at: a traveller Ollie accepts,
and models for the trees, rocks, stalls and gates. The traveller is the longest part. On 19 October Ollie turned
down every picture of the current 3D model ("needs serious work. skip"); only the body and growth of the pixel
traveller are approved.

## Built and hidden (27 cards)

They need only the door to open.

- **World:** `wd-shell`, `wd-move-points`, `wd-nodes`, `wd-generator-swift`, `wd-journey-phone`,
  `wd-move-points-projection`, `wd-generator-dry-pool`, `wd-composer-swift`.
- **Character:** `ch-swift-port`.
- **Fights:** `fi-core`, `fi-persistence`, `fi-routes`, `fi-client`, `fi-session-model`, `fi-den`, `fi-screens`,
  `fi-death`, `fi-gathering`, `fi-bosses`, `fi-open-encounter`, `fi-flee`, `fi-damage-skills`, `fi-hit-points`,
  `fi-prayer-effects`, `fi-telegraph`, `fi-bestiary-max-hit`, `fi-aura-sight`.

## Not built (44 cards), in order

"Tonight" means code that needs no drawing, no answer and no phone.

| Step | Card | Needs | Tonight? |
|---|---|---|---|
| 1. The place | `wd-composer` the scene as data | code | yes |
| | `wd-journey-view` the view that draws it | code, then a phone to settle the camera | yes, with plain shapes |
| | `wd-region-tiers` a beaten boss opens the next region | code; prices per leg are stand-ins | yes |
| | `wd-region-lifecycle` the road behind closes | code, after `wd-region-tiers` | yes |
| | `wd-generator-window` ninety days shape a region | code; question 37 (a stand-in will do) | yes |
| | `wd-shortcuts` a level opens a short cut | code, after `wd-region-tiers` | the rules |
| | `wd-movement-markers` steps you can afford | code, after `wd-journey-view` | the rules |
| 2. What happens there | `fi-wild-encounters` | code | yes |
| | `wd-move-point-economy` prices in Kinetics | code; questions 34 and 35 | yes, with stand-in prices |
| | `wd-coins-shop` trades work again | code, after the prices | with the prices |
| | `wd-shop-ui` the stall | code; pictures of 18 pieces; question 36 | the screen, hidden |
| | `fi-compendium` the bestiary | code (a screen); creature pictures later | the screen, hidden |
| | `fi-former-self` | code; question 32 | the rules |
| | `fi-progression-loot-sources` | approval: which gear, what odds (question 27) | no |
| | `wd-campfire-services` | approval: does gear wear out (question 28) | no |
| 3. The one look decision | `wd-props-2d` props drawn or modelled | settled 28 December: modelled, by script (question 42) | no |
| 4. Things by the road | `wd-stage-props` trees, rocks, fire, stall, gate | meshes, by script (`tools/world/ironroad_props`); approval of each picture | no |
| | `wd-hero-meshes` ruins, carts, bosses | meshes, generated (may cost money); approval | no |
| | `wd-scene-motion` wind, water, loading | code, after the props; a phone | no |
| 5. The traveller | `ch-body-uv-seams` | code and a contract decision | no |
| | `ch-muscle-growth` each muscle grows alone | code and mesh | no |
| | `ch-traveller-model-polish` the 3D model | mesh; turned down in October, and the face waits for Ollie's photos | no |
| | `ch-body-script` the final body | mesh; approval | no |
| | `ch-garments` | meshes, after the body; approval | no |
| | `ch-animation` seventeen movements | animation, after the body; approval | no |
| | `ch-gate2` checks on the real body | code run, after the three above | no |
| | `ch-realitykit` the live traveller | code, on today's stand-in body; then the real one and a phone | the code |
| | `ch-skillcapes` | meshes, after the garments | no |
| | `ch-pet-rig` the pet follows | meshes and animation | no |
| 6. The fight | `ch-fight-treatment` the drawn look | code (shaders); approval | a first version |
| | `fi-blockout-trial` one creature, start to end | mesh; approval; decides on a paid tool | no |
| | `fi-creature-art` 18 creatures, 36 drawings | drawings; approval | no |
| | `fi-stage-motion` blows in order | code for the order; then the drawings | the order |
| 7. Round it off | `wd-route-map` the parchment chart | code and a drawing; approval | no |
| | `wd-audio` music | recordings (question 41) | no |
| | `ch-signoff` | approval, on a phone | no |
| Not on this road | `ch-renderer`, `ch-app-loader`, `ch-bake-location`, `ch-watch-portrait`, `ch-pixel-traveller-proof` | stills for widgets and Watch; the pixel face waits for photos | no |
| | `ch-exercise-picture-coverage`, `ch-clean-front-rack-correction`, `ch-lift-mechanics-controlled` | lift pictures; approval | no |

One card outside these areas also stands in the way: `qa-live-render-budget`, which measures speed, heat and
battery on a real phone before the content grows.

## What only Ollie can give

1. **Question 42: are the props drawn or modelled?** *Settled on 28 December: modelled, by script.* The view is live 3D and the camera follows the road, so
   modelled is what this note would choose.
2. **A 3D traveller they like,** and the photos for the face, when they want to. They said later, so nobody asks.
3. Questions 27, 28, 32, 34, 35, 36, 37 and 41 in `2026-12-22-questions-for-ollie.md`.

## Tools

| Tool | State |
|---|---|
| Blender | Not in `/Applications`. A copy, 5.2.2 for Apple silicon, is on the 1 TB drive at `MacOffload/Libraries/Applications/Blender.app`. It has not been started, so whether it works is unknown. Our scripts look in `/Applications` or at `$IRONROAD_BLENDER`. |
| Xcode's `realitytool`, `usdcat`, `usdchecker` | Here. They pack and check a finished model; they do not make one. |
| Python with numpy | Not in the system Python. The test script makes its own copy and downloads what it lacks, so it was not run. |
| `tools/world` | The region and scene reference in Python. Needs numpy. |
| `tools/character` | Checks and bakes a body, garments and movement. Needs numpy. |
| `tools/character/runtime` | Turns our models into the format the app loads. Needs numpy and OpenUSD. |
| Branch `codex/avatar-body-source` | Blender scripts: `body.py`, `locomotion.py` and four leg-muscle studies, with their models and tests. Last changed 9 September. Not on master. |
| Branch `codex/ch-traveller-model-polish` | The model turned down in October. Keep the branch. |
| Models on master | One stand-in body with its clips, a tunic, a cuirass, a brigandine, a fire, a bedroll, two packs and a spear. No tree, rock, ruin, stall or gate. |
