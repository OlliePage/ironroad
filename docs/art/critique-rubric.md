# Ironroad art critique rubric

> **Current visual authority (2026-09-08):** `docs/art/visual-standard.md`
> and `design/style/approved-visuals.json` record the approved character/fight
> look and Closer map framing. `docs/product/2026-09-08-intent-only-combat.md`
> makes intent-only binding. These supersede conflicting presentation guidance
> below, not mesh/generator schemas or combat balance. Read them before visual
> work; run `python3 tools/art/validate_art.py` before handing it off.

For current live art, score at the map/fight/equipment presentation profiles
in the visual standard, not only the old sprite profiles below. Fight shade
bands/flat key are intentional; world material depth is intentional. Judge
each against its own anchor. A character must read as the same body and kit
across views. Review motion separately against VS-01–08 with captured video;
a still-image score does not pass motion, spending or performance acceptance.

Art pipeline contract §2.5. The rubric for an asset's class is fixed before
the change is made. A critic session is given this file and the in-game
renders only, is not told which render is newer, and scores every attribute
0–10 with one sentence of evidence per score. Ship at a mean of 8.0 or higher
with no attribute below 6.

## Scores mean

| Score | Meaning |
|---|---|
| 10 | Could not be improved for this game at this size. |
| 8 | Ships. A player would not notice what is wrong. |
| 6 | A player would notice but not mind. |
| 4 | A player would mind. |
| 2 | Wrong in a way that undermines the asset's purpose. |
| 0 | Absent or broken. |

## Character (body, garments, props on the body)

Scored on the journey render at 64 px/m and the equipment render at 160 px/m
together unless an attribute names one view.

| # | Attribute | 10 looks like | 4 looks like |
|---|---|---|---|
| 1 | Silhouette at journey scale | Readable as a person walking away up the road at 64 px/m; head, shoulders, hips, stride distinct. | A blob or a stick; shoulders and hips the same width. |
| 2 | Style fit with the world anchor | Sits in the map plate as if painted there: same edge treatment, same value range, same level of detail. | Looks pasted from a different game. |
| 3 | Anatomy | Proportions of a real athletic adult: head about 1/7.5 of height, joints where they bend, no needle limbs, hands and feet the right size. | Mannequin proportions, tube limbs, mitten hands the wrong size. |
| 4 | Growth reads | The mass keys at their band maxima are visibly a stronger person: chest, shoulders, arms and thighs grow where muscle grows, not everywhere. | Inflated uniformly, or growth invisible at journey scale. |
| 5 | Face at equipment scale | Eyes, brow, mouth present and placed; expression neutral and alive; scalp reads as shaved. | Featureless egg, or features misplaced. |
| 6 | Skin and surface | Skin has warmth and variation; nothing is a flat fill. | One flat colour. |
| 7 | Garment fit | Cloth sits on the body with thickness and hem; armour follows the chest and shoulders; nothing intersects the body. | Painted-on clothes, or plates floating off the torso. |
| 8 | Material read | Linen, leather, iron and quilting are told apart at 160 px/m by texture and specular; at 64 px/m by value and colour. | Every material the same matte fill. |
| 9 | Palette and value | Matches the anchor's palette; values separate the character from the terrain and the garments from the skin. | Colours from nowhere, or the character disappears into the ground. |
| 10 | Lighting | Consistent with the plate's light rig; a rim or cast shadow grounds the figure on the road. | Lit from a different direction than the world, or floating. |
| 11 | Animation readability | Walk, sit, unpack and fire clips read as those actions at 64 px/m; the figure stays the same figure across frames. | Frames pop, limbs snap, the character changes size. |
| 12 | Integration | Right scale on the map and on the equipment stage, anchored to the road, nothing clipped by the frame, aura and halo where the contract puts them. | Wrong scale, wrong anchor, clipped. |

## World plate, vista, prop

| # | Attribute |
|---|---|
| 1 | Readable as terrain and route at device scale |
| 2 | Style fit with `design/world/act-map-tall-source.png` |
| 3 | Camera consistent with the world contract §1.4 |
| 4 | Palette and value within the anchor's range |
| 5 | Landmark legibility (each node kind told apart at a glance) |
| 6 | Detail density right for the size (not noisy, not empty) |
| 7 | Lighting consistent with the light rig |
| 8 | Edges and tiling (no visible seams or repeats) |
| 9 | Props sit on the ground with shadow |
| 10 | Nothing reads as a different game |

## Icon or glyph

| # | Attribute |
|---|---|
| 1 | Recognisable at the smallest size the app shows it |
| 2 | Consistent stroke, corner and fill with its family |
| 3 | Palette from the app's tokens |
| 4 | Silhouette unique within its family |
| 5 | Centred and optically balanced in its frame |
| 6 | No text or detail below the size floor |

## Score sheet format

`design/reviews/<date>-<subject>/critique.md`:

```
# Critique: <subject>, <date>
Class: character | world | icon
Renders: journey-l4.png, equipment.png, ...   (A-*/B-* for an A/B)

| # | Attribute | A | B | Prefer | Evidence |
|---|---|---|---|---|---|
| 1 | Silhouette at journey scale | 6 | 8 | B | B's shoulders read wider than the hips at 64 px/m; A's do not. |
...

Mean: A 6.1, B 7.9
Lowest: A #5 (3), B #5 (5)
Verdict: B not ready (#5 below 6). Brief: ...
```

For a single render, the `A` column only. `Brief` names, per failing
attribute, what would raise the score, in terms the geometry or concept stage
can act on.

## Critic prompt

Give the critic session exactly this, and nothing about the history:

> You are reviewing art for a mobile game. Read
> `docs/art/critique-rubric.md`. The renders in
> `design/reviews/<dir>/` are the game's own camera output. Score every
> attribute of the `<class>` rubric for each render set from 0 to 10, with one
> sentence of evidence per score that names what in the image earned it.
> Write the sheet to `critique.md` in the format the rubric gives. Do not
> guess which set is newer and do not favour either.

## UI shell

For native frames and backgrounds only. Inspect captured device-scale output;
this does not assess terrain, character anatomy or icon acceptance. Score
0–10 using the same anchors as the existing review; preserve scoped omissions.

| # | Attribute | Inspect |
|---|---|---|
| 1 | Style consistency | Matches the selected shell direction |
| 2 | Palette and value | Readable, coherent palette and values |
| 3 | Device-scale detail | Detail survives the device viewport |
| 4 | Lighting consistency | Consistent shading across the frame |
| 5 | Edges/seams/integration | Rails align without gaps or protrusions |
| 6 | Consistent game identity | Frame and app artwork belong together |
| 7 | UI legibility | Labels and controls remain readable |
