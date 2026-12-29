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
| | `wd-lowlands-light` late sun, worn road, full verges | code; then a picture from the app, and one more round ("The Lowlands' next round", below) | the first round |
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

## The Lowlands' next round (`wd-lowlands-light`)

Nothing here is to be drawn before there is one real picture from the app on the M5 and the `VISTA-LIGHT` lines that
`VistaSkyTests` prints. With those, first set `LUX` and `PROBE` in `tools/world/ironroad_props/light.py`: `LUX` is the red
of "level sun" less "level shade", over 0.92 (the sine of the sun's height, 0.62, times 1.5 for `keyPerMille`), and
`PROBE` is the green of "level shade" over the tool's own, times today's. If the tool's picture then differs from
the app's, mend the tool before any figure below.

Every "next" was chosen by eye from the sheet of 29 December and none has been tried. A figure of `vista_land` or
`vista_stones` changes in `VistaShaders.metal` and in `land.py` together. The stretch stands at 141,678 triangles of
160,000; the last column is worked out by hand, not counted.

| | Figure | Where | Now | Next | Triangles |
|---|---|---|---|---|---|
| 1. Stones | painted, how often, large and small | `vista_land` | 0.26, 0.42 | 0.40, 0.55 | 0 |
| | on the verge and in the road | `vista_land`, `often` | 1.25, 0.55 | 1.60, 0.80 | 0 |
| | darkest and lightest | `vista_stones` | 0.46, 1.22 | 0.32, 0.84 | 0 |
| | outline, three sides and five | `vista_stones` | 0.10, 0.06 | 0.17, 0.10 | 0 |
| | edge | `vista_stones` | 0.66 to 1.0 | 0.82 to 0.96 | 0 |
| | light on it | `vista_stones` | one round fall-off | five flat sides, each lit whole by how it faces the sun, 0.70 to 1.30 | 0 |
| | modelled, for each tile | `WorldGrowth.perTile` | 210 | 340 | +7,000 |
| | modelled, height | `WorldGrowth.heights` | 15 to 65 mm | 30 to 110 mm | 0 |
| | modelled, shape | `props.pebble` | cuts 1, square 0.30, lumps 0.8, calm 0.9 | cuts 4, square 0.42, lumps 0.3, calm 0.35 | 0 |
| | modelled, colour and moss | `props.pebble` | pale -0.16, -0.04, -0.28; moss 0 | pale -0.34, -0.24, -0.42; moss 0.45 | 0 |
| 2. Near ground | grass, flowers, shrubs for each tile | `WorldGrowth.perTile` | 1,000, 300, 130 | 2,100, 450, 150 | +5,000 in all, |
| | left between the clumps | `thickness`, `between` | 0.80 | 0.30 | with the four |
| | where a clump begins and is full | `thickness`, grass | 0.25, 0.60 | 0.42, 0.60 | rows below |
| | a clump's size | `WorldSurface.scatter` | 1,700 mm | 1,100 mm | paying for |
| | thins from the road's middle | `thickness`, `far` | 2,800 to 6,500 mm | 2,400 to 4,500 mm | the first |
| | left far off | `thickness`, `beyond` | 0.15 | 0.10 | |
| 3. Road | its earth | `vista_land`, not the region's colour, which the generator's contract holds | as it is | 0.30 of the way to its own grey | 0 |
| | track, how wide and how dark | `vista_land`, `fromEach.x`, `rut` | 0.08 m, 0.34 | 0.10 m, 0.46 | 0 |
| | track, where it breaks | `vista_land`, `worn` | 0.08 to 0.42 | 0.02 to 0.28 | 0 |
| | grit | `vista_land` | none | a third `vista_stones`, at 31 to the metre, how often 0.30 | 0 |
| | light and dark in the soil | `vista_land` | 0.66 to 1.28 | 0.56 to 1.32 | 0 |
| 4. Spruces | boughs on the shaded side | `cards.spruce` | 0.68 | 0.90 | 0 |
| | darkest needles, and the next | `cards.bough_card` | `0B0F09`, `232B18` | `182013`, `303A22` | 0 |
| | the dark inside | `cards.spruce` | `10170F` | `1A2318` | 0 |
| | yellow tips, how often and what | `cards.bough_card` | 0.22, `CB9C48` | 0.07, `A08C4C` | 0 |
| 5. Layers | rows of boughs, and boughs in the lowest | `cards.SPRUCES` | 11, 13 (wind: 11, 11) | 9, 11 (wind: 9, 9) | -200 a tree |
| | a bough's card at its foot, middle and tip | `cards.spruce`, `edge` | 0.70, 1.0, 0.55 | 0.48, 0.94, 0.36 | 0 |
| | the dark inside, how wide | `cards.spruce`, second `tube` | 0.42, 0.21 | 0.52, 0.28 | 0 |

The campfire keeps the flame it has. Two others failed on 29 December: painted cards, whose white heart the logs cut
into a hole, and three closed shells, which looked like an app's icon. A next one needs what the approved picture has:
five or more thin tongues that part at their tips, bright inside with no hard bands, lit logs, a warm glow on the stones
round it, and no shadow of its own.

Should the count pass 160,000, grass for each tile comes down first. Should the spruces look thin with nine rows, the
boughs' `BOUGH` goes from 0.86 to 0.94 before a row comes back.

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
