# Drawing the player's own body

## Front view in Skills

![The traveller at lifting levels 1, 20, 40, 60, 80 and 99](../images/brochure/growth.jpg)

Open **Combat** in Skills on iPhone or iPad and hide the gear to inspect the build. The Watch and the
large Skills widget use the front paintings above. Watch retains the separate Ironbound Barbell badge.
The large widget fits the equipped items to the selected build. Keep the fingers over the handle,
the soles on the baseline and the shoulder cloth behind the body.
The [two uneven builds](../images/brochure/mixed.jpg) are complete drawings. Keep the waist, hands
and neck intact when drawing another build.

The [master sheet](../../design/concepts/character/2026-12-30-front/growth.png) reads across each row.
The last two figures have upper and lower levels of 80/20 and 20/80. `OwnBody.frontPortrait` picks
the painting nearest the median stage of the seven upper skills and the median of the four leg skills.
That gives a starting shape and the matching clothes. Each of the eleven muscles then follows its own
current level in twenty stages. A gain in one arm skill can change the sleeve while keeping the same
base drawing. A fading skill follows the same stages back down. Only lifting skills shape the body.

Friends and Skills use the plain front view when the player has nothing equipped. For equipped
players `EquippedPortrait` uses the standing or two-handed pose, softens the untrained chest
and waist, fits the clothes with the wearer and draws the weapon and fingers over them.
**Hide gear** removes the items while keeping the same pose, build, lighting and framing.
[Rook](2027-01-02-rook-parity.md) keeps his face and follows these same rules. For a visual check compare a new player and two with equal totals who
trained different muscles. Repeat with hidden gear, a one-handed weapon and the Ironbound Barbell.
The grip should stay on the handle, and the feet should stay put.
See [fitted armour](2027-01-01-armour-fittings.md) for the 94 outfits, both stances and the Abbey cowl.

With the [wardrobe dependencies](../../tools/art/wardrobe/package.json) installed, run
`node tools/art/wardrobe/front.cjs` from the root to update the shared WatchArt catalogue and both
README plates together. Append `--check` to compare the exports. The face is a working study.

For the large widget, run `node tools/art/wardrobe/widget.cjs` with the same dependencies.
It reads the catalogue paintings from the [item audit](item-audit.csv), draws the front fittings
for each build and packs matching frames together in `design/assets/WidgetGear`. Its `--check`
compares the shipped strips and checks weapon contact and clipping. Inspect at widget size as well.
The extension draws the occupied slots in the Equipment tab, including any weapon or shield
that supersedes an older Ironbound reading. A piece in inventory alone has no effect.

For new equipment, follow [Fitting a new item to the training animations](wardrobe.md).
It covers drawing guides, motion review, individual redraws and importing an approved item.

[Compare the rest clock on Watch, iPhone and iPad](rest-valley.html). Switch the next set, build and outfit as the light changes. The browser shows the source artwork and approximate clock positions. Check the on-device controls separately.

The two [valley paintings](../../design/concepts/train/rest-valley/) retain the landscape anchors. The Watch crops the phone painting. The app tints a single full-resolution picture continuously and blends the nine light levels on the traveller and weights. The seated pose owns the stone. Keep the foreground clear for the standing stretch. Verify equipment with `python3 tools/art/rest_bar.py --check` after installing the wardrobe dependencies.

## The painted workout traveller

Use the [painted rest scene](rest-valley.html) as the starting point for new workout drawings.
[RestSeated](../../app/sources/Shared/TrainRoad.xcassets/RestSeated.imageset/RestSeated.png),
[RestFitted](../../app/sources/Shared/TrainRoad.xcassets/RestFitted.imageset/RestFitted.png) and
[RestStretch](../../app/sources/iOS/TrainAssets.xcassets/RestStretch.imageset/RestStretch.png)
set the anatomy, light and fabric. The [painting notes](2026-12-30-rest-paintings.md) include
the source details. Keep the weight on the seat or soles, wrists resting against the linen and
the same warm light across skin, fabric, iron and road.

On phone and iPad, [the plain stretch](rest-valley.html?pose=stretch) uses a standing painting.
Watch stays seated. At the seat the cuirass, leather leggings and wooden-heeled boots can be worn
in any combination. `RestPortrait` assembles the outfit before shaping the figure, then lights it
as the clock runs. Other visible kit uses the fitted layers. Check the contact with the stone,
wrists, boots and the edge of the wrap when adding just one item.

A paused run in linen starts from six whole drawings selected by average lifting stage. The layered
book also holds six standing studies for each orientation. The app checks the painted rest
portraits first. The [earlier pause and stretch comparison](../images/brochure/profiles.jpg)
shows the book alone. Keep those studies and the early pixel rider as history. For new poses
compare against the painted traveller in the valley at the size players see.

## Detail in motion, 30 December 2026

Ollie wants the face, anatomy, cloth folds and metalwork of the detailed rider study to survive the animation.
For cycling, rowing, running, walking and resting, the study takes precedence over the old stand-in head and the
small pixel treatment below. Paint the head, neck, collar and torso together for each chest piece. A hood
or helmet covers the hair. Check the uncovered neck with a jerkin and amulet through every pedal position.
The assembled motion still needs visual approval.

The app uses the same mountain panorama, road, river and milestone on Watch, iPhone and iPad.
The panorama is drawn at 4× and the three foreground assets at 6×. Preserve the logical scene rectangles
and the different scrolling speeds. Check the join over a whole repeat. Regenerate the catalogue with
`python3 tools/art/train_run_assets.py --scenery-only` and run `python3 tools/art/tests/test_train_run_assets.py`.

The ride uses six source drawings per group. Walking, running and rowing use two.
`MotionFit` in `OwnBodyArt.swift` applies the difference between the drawn stage and the
wearer's own stage for each muscle along the bones of every frame. It runs on both bundled
and downloaded layers. Keep the joint coordinates in step with the wardrobe rig when changing
the stride, stroke or pedal positions. The browser fitting room shows the source layers.
Inspect the final shapes in the apps, including the wrist-sized frames.
Try the 66 wearable items in the [fitting room](wardrobe-gallery.html). All eleven poses take kit
for head, neck, cape, body, legs, hands and feet. The cheer and defeat drawings follow the
on-foot model. The landscape, bodies, kit, bicycle and skiff use OpenAI ImageGen illustrations made from
Ironroad references. Jointed limbs and separate equipment layers form the frame strips in the book.

The table gives the **logical** dimensions used to position a figure on the road. A picture can declare an
integer scale from 1 to 6 in the book's top-level `scales` map. The default is 1. The rider uses
`"scales": {"TrainRideTurn": 6}`. Every cycling layer is 4800 × 432 pixels, eight 600 × 432 frames. Each frame still
occupies 100 × 72 logical units with the original margins. Draw the detail at the larger resolution.
The checker measures ground contact in logical units and the preview keeps the full resolution.

For whoever draws it, a person or a model. The app and the checker are ready. When the pictures are in
`design/assets/own-body/` and the book there names them, they are in the app, with no code to change.

Ollie, 29 December 2026: "I'd love for the actual avatar you see on the running screen, the cardio screens, and lifting
screens, etc., to be the real avatar that is equipped with the equipment that you give it and is proportionally as big as
its skills are."

## What it has to look like

- **Growth (AD-083)** starts with an ordinary untrained adult. Keep the first two waists almost
  flat with a little softness below the navel. Leave the ribs and abs undefined. Gradually widen
  the shoulders, fill out the arms and thighs and bring out the muscle planes. Keep the head,
  skeleton and height stable through level 99. The drawings represent game progress only.
- **The drawing** keeps a dark brown contour, directional light and clear folds in the linen.
  Check the face, neck and shoulders as one form at Watch size and at full resolution.
- With nothing on, it wears a loincloth and is barefoot. Gear matches its own picture in
  `app/sources/Shared/SkillAssets.xcassets/Items/`.
- Nothing is in its hands. They are on handlebars and oars.

Two earlier attempts were rejected on 29 December: "their legs look like dragon heads when they're supposed to be muscly.
Their hands look like darts." Both were drawn by code. Knees, calves, hands and feet have to be right at the size they are
shown, so look at them at that size and at four times it.

## Start from the templates

```bash
python3 tools/art/own_body.py templates ~/Desktop/own-body
```

This puts today's figure in frames of exactly the right size. Keep its pose, its size and the place of its feet in every
drawing, because the road, the boat's river and the stones are drawn to them. There are 12 empty pixels at the left, at the
right and at the top of each drawing, for shoulders at 99, a cape or a helmet. Save as PNG with a clear background.

| Picture | Sheet | Drawings, side by side | What it is |
|---|---|---|---|
| `TrainRunStride` | 1152 × 68 | 12 | One stride of a run |
| `TrainWalkStride` | 1152 × 68 | 12 | One stride of a walk |
| `TrainRunPaused` | 96 × 68 | 1 | Standing with hands together in linen. Fitted arms hang at the sides. The app moves the upper body down a pixel to breathe. |
| `TrainGhostCheer` | 192 × 80 | 2 | Arms in the air |
| `TrainGhostBeaten` | 192 × 68 | 2 | Standing, then hanging its head |
| `TrainRideTurn` | 800 × 72 | 8 | One turn of the pedals, with the bicycle |
| `TrainRowStroke` | 1728 × 76 | 12 | Three drawings per phase of the stroke. The last is the boat at rest |
| `RestRoadTallSitting` | 73 × 77 | 1 | Resting on the boulder, on iPhone and Watch |
| `RestRoadTallStanding` | 70 × 96 | 1 | Stretching, on iPhone |
| `RestRoadWideSitting` | 74 × 98 | 1 | Resting on the boulder, on iPad |
| `RestRoadWideStanding` | 86 × 125 | 1 | Stretching, on iPad |

The four at rest are drawn by daylight at 6×. The app makes the other eight lights, from night to day.
The seated traveller leans forward over the thighs. The seat and contact shadows are the first layer
of that pose. Keep the boulder out of the background so the stretching traveller can stand on clear
ground. Fit kit against both tall and wide postures. Before the first skills read, rest uses the
starting drawing with no equipment. The original nine-light strip sets the logical size and serves as
a fallback if the detailed layers are unavailable.

These go in together, or a figure would change into today's half way through a screen: the first five; the two tall ones;
the two wide ones. The ride and the row can each go in alone. **The ride is the best one to start with**: it is one picture,
and the bicycle holds the pose still.

## Layers

Each picture is a pile of sheets, all of the size in the table, that the app lays one over another. The furthest back is
first. Eleven muscles in twenty stages each cannot be drawn as whole bodies, so each muscle, or group of them, is a layer.

```json
{
  "pictures": {
    "TrainRideTurn": [
      { "name": "far-arm", "skills": ["shoulders", "biceps", "triceps", "forearms"], "stages": [1, 5, 10, 15, 20] },
      { "name": "bicycle" },
      { "name": "legs", "skills": ["quads", "hamstrings", "calves"], "stages": [1, 5, 10, 15, 20] },
      { "name": "loincloth", "skills": ["glutes"], "stages": [1, 10, 20], "hiddenBy": ["legs"] },
      { "name": "leggings", "slot": "legs", "items": ["leather_leggings"], "skills": ["quads", "calves"], "stages": [1, 10, 20] },
      { "name": "torso", "skills": ["chest", "core", "back"], "stages": [1, 20] }
    ]
  }
}
```

- `skills`: what the layer grows with. Several are averaged. Leave it out for a head or a bicycle.
- `stages`: those that are drawn, out of 20. Level 1 is stage 1, level 50 is 10 and level 96 is 20. Draw 1 and 20 and as many
  between as you like: the app takes the nearest, so more can be added later.
- `slot` and `items`: gear, seen only while it is worn.
- `hiddenBy`: left out while something drawn is worn there, as a loincloth is under leggings.

The files are `TrainRideTurn/bicycle.png`, `TrainRideTurn/legs-05.png` and
`TrainRideTurn/leggings-leather_leggings-10.png`: the layer, the item if it is gear, and the stage if it grows.

**Each skill needs a layer of its own in the end.** A first delivery may group them as above. The skills are chest, back,
shoulders, biceps, triceps, forearms, core, quads, hamstrings, glutes and calves.

## Gear

A piece that has not been drawn is not seen, and `check` lists it. Start with the leather set and the plate set. The slots
are `head`, `cape`, `neck`, `body`, `legs`, `hands` and `feet`. Weapons, shields, rings and arrows are not drawn.

## Before handing it over

```bash
python3 tools/art/own_body.py check
```

It says what is missing, of the wrong size, off the ground or cut off at the edge of its frame. Then look at the whole thing,
at six levels and in the last gear in each slot:

```bash
python3 tools/art/own_body.py preview ~/Desktop/own-body.png
```

Ollie sees that picture and says yes before anything is merged.
