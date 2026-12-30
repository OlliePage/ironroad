# Fitting a new item to the training animations

Start with the [field guide](field-guide.md) and compare the visible identity of the
item in the [catalogue and wardrobe](item-gallery.html) before painting.

Use the catalogue item ID to make one set of drawings per fit. A vest needs a forward lean and an upright torso. The artist paints the head, neck, collar and body together on each. The moving arms supply the shoulders. The renderer positions the drawings on the existing skeleton, orders the layers and makes the size variants. It cannot invent the back of a coat or decide whether a collar looks natural.

The [fitting room](wardrobe-gallery.html) reads the app's layer order, animation counts and artwork locally. Pick an outfit, switch individual pieces, step through a stride and follow the link to check it between sets. The build slider changes all muscle groups together. The app reads each skill separately.

The [Fellrunner's Vest](../../design/concepts/train/wardrobe/examples/fellrunners_vest) remains a worked example. Its two paintings produce 26 strips covering 138 layer frames across cycling, running, walking, rowing, standing, two finish reactions and the four rest poses. It is now in the book. For a new import substitute an unused wearable ID throughout.

## Choose the fit

Run from the root of a claimed worktree with Python 3 and Pillow. Planning reads the local game catalogue and the same book the app uses. It needs no renderer.

```sh
python3 tools/art/wardrobe.py coverage
python3 tools/art/wardrobe.py plan fellrunners_vest leather_jerkin
```

The [CSV](wardrobe-coverage.csv) checks 66 items across eleven poses. “Drawn” requires the relevant layers and their files, including paired limbs and the sizes in the book. “Needs art” flags missing pieces. “Needs pose support” means that animation has no layer for that slot. A piece may be hidden by the pose, such as boots below the gunwale. Reviewers still check the fit visually.

| Fit to copy | Draw these parts | Coverage today |
| --- | --- | --- |
| leather_jerkin or plate_cuirass | ride and upright | All eleven |
| leather_hood or plate_helm | head covering | All eleven |
| leather_leggings or plate_greaves | belt, thigh and shin | All eleven |
| wooden_heeled_boots or plate_sabatons | shoe | All eleven |
| leather_palm_guards or plate_gauntlets | grip | All eleven |
| tattered_cape | cape | All eleven |
| road_amulet | amulet | All eleven |

Choose by construction. A closed greave covers the calf on the bike, leather leggings leave it exposed. A long robe that has to cross both thighs needs new layer ordering and joint placement. Add those to the book and rig before fitting that silhouette. A single flat inventory icon can guide fabric and colour but cannot supply the missing views.

## Prepare and draw

Use Node.js 22 or later and npm. Set `WORK` to a new, owned, empty scratch directory on the verified workspace volume, and `ARTIST` to a new drawing folder in durable storage. Use the project's normal storage and cleanup process. Only the dependencies and rebuilds are disposable. Keep unique paintings and their credits.

```sh
export TMPDIR="$WORK" NODE_PATH="$WORK/node_modules" PYTHONDONTWRITEBYTECODE=1
cp tools/art/wardrobe/package*.json "$WORK/"
npm ci --prefix "$WORK" --cache "$WORK/npm" --ignore-scripts --no-fund --no-audit
python3 tools/art/wardrobe.py start fellrunners_vest leather_jerkin "$ARTIST"
```

1. Keep the exact guide canvas, transparent margins, scale, joint positions and facing direction. Paint a transparent PNG for each guide in `paint/`, with the same name. Keep moving limbs out of the torso. Check the collar against the beard, then the sleeve against both shoulder sizes.
2. Fill in `credit` in `fit.json`. Record the artist or tool, references and prompt or drawing notes alongside each painting in a matching file such as `paint/ride.prompt.txt`. Follow the [art contract](art-pipeline-contract.md) for these files. Generated art needs a `prompt:` line and references must be repository paths. Keep the original masters. The rig reads the fitted PNGs at their guide dimensions.
3. Build into a fresh directory. To try the supplied example directly, point `ARTIST` at its folder instead of running `start`.

```sh
python3 tools/art/wardrobe.py build "$ARTIST" "$WORK/first"
```

Open `first/review.html` locally. It is self-contained. Compare the two builds in motion and step through the extremes of the stride, pedal turn and stroke. Inspect the neck, waist and feet close up. Drag to pan. Check the four intermediate cycling sizes too. This review uses a fixed companion outfit and a neutral background. Before release, review mixed gear and uneven skill levels against the course in the app. The automated bounds checks can catch a blank, clipped or grossly misplaced layer. They cannot judge anatomy.

## Redraw a frame

Fix a recurring seam in the master. For one bad pose, extract the relevant strip's frame, using the one-based number in the viewer. The example picks the lean cycling chest at frame 2.

```sh
python3 tools/art/wardrobe.py extract "$ARTIST" "$WORK/first/TrainRideTurn/chestpiece-fellrunners_vest-01.png" 2
```

Redraw the exported transparent **layer only** inside `corrections/TrainRideTurn/chestpiece-fellrunners_vest-01/02.png`. Add `02.prompt.txt`. The suffix on the strip is the painted body stage. The filename inside the folder is the frame. Build a fresh review after each change. Corrections replace the selected layer frame completely and persist on rebuild. Recheck them whenever the master changes.

## Import after visual approval

Share the review and its printed review ID together. Record the reviewer's decision separately. The ID checks that the reviewed files match a fresh build. It cannot grant approval. Only after approval, set `REVIEW_ID` to that exact value and run the import in the worktree.

```sh
python3 tools/art/wardrobe.py install "$ARTIST" --approved "$REVIEW_ID" --scratch "$WORK"
python3 tools/art/wardrobe.py verify --scratch "$WORK"
python3 tools/art/own_body.py check
python3 tools/art/wardrobe.py coverage > docs/art/wardrobe-coverage.csv
python3 tools/art/item_audit.py --write
python3 tools/art/item_gallery.py --write
python3 tools/art/validate_art.py
```

The import only adds new items. It saves fitted sources and corrections under `design/concepts/train/wardrobe/items/`, adds the compiled strips to `design/assets/own-body/`, checks the delivery and replaces the book last. Inspect the Git diff and include the player release note when the art becomes visible. The authoring inputs and review page stay out of the app. There is no upload, deployment or change to equipment storage.

## Maintaining the renderer

Check [the painted rest scene](rest-valley.html) first. The app and both review pages use
the [rest paintings](2026-12-30-rest-paintings.md) for the plain stretch and for eight seated
outfits. The Watch stays seated. The fitting room disables its build control when a painting
has one fixed build. For the eight outfits try any combination of plate cuirass, leather leggings
and wooden-heeled boots. Add a hood to inspect the fallback. Keep the painted figure as the
reference when redrawing that fallback.

The two [profile sheets](../../design/concepts/train/wardrobe/) are `pause.png` and `stretch.png`.
Read across each row, from a relaxed, untrained build to a strong one. Follow AD-083 in the
[field guide](field-guide.md) for the first two stages. The renderer registers each full figure at the waist
and sole using a uniform scale. A book entry named `whole` replaces the separate body layers
when no visible item is selected. Keep `ground` under it. A worn item without a drawing in the
pose cannot select the fitted layers. The game, gallery and checker all follow this rule.

Check both [the plain stretch](rest-valley.html?stage=20&pose=stretch) and an outfit with a single
item. Inspect the join under the heel, hem over the near thigh, overlap at the shoulder and the
far elbow. A cape must stay behind the arm. The modular figure still uses two sizes per muscle
group on foot. The underlying book has six whole drawings per pose. These do not establish independent muscle growth or override the rest paintings.

Use [Cape & wrap](wardrobe-gallery.html#cloth) and step through a turn, then a run. Keep the band against the waist and lift the front fold with the near knee. The short end should trail the stride and clear the saddle. The torso ends inside the binding so a second hem cannot peek through. The wrap is drawn in `linen.cjs` and yields to equipped legwear.

On each moving cape, watch a single fold travel from the shoulder to the loose edge. The brooch follows the shoulder. Wool has more drag than light chalk linen. `mantle.cjs` maps the painted folds, trim and crest together onto the moving cloth. Choose a weight for each new cape and check the end of the loop against its beginning. Keep the seated and standing rest poses still. Render these changes into the app strips before review.

Check the full cape on both the leanest and strongest runner in [Cape & wrap](wardrobe-gallery.html?outfit=cloth&motion=TrainRunStride). Aim for knee height. Even as the hem rises, it should trail below the linen through every running and walking stride. The cloth hangs closer when standing, gathers at the seat or gunwale and streams above the bicycle wheel. Keep the light on the crest moving with its fold.

Check the exposed joints with the arms and legs moving in opposite directions. The light comes from high on the left. The far limbs should retain warm reflected light and the outside contour should stay darker than an elbow crease. `skin-light.cjs` lights each bare layer after posing, before any hand-painted correction. Check the knee and ankle with different thigh and calf sizes.

The 54 additional fits reuse painted anatomy and joint anchors. The upper, lower and accessory scripts preserve the tailoring, materials and markings. Each writes to its own fresh directory. Compare the results against `design/concepts/train/wardrobe/items/` before reviewing any revisions. Skirts and the kilt split into moving panels around the knee. The Ironbelly Sash takes the cape slot but draws just over the belt. Check its position through the rowing stroke.

```sh
node tools/art/wardrobe/upper-fits.cjs "$WORK/upper"
node tools/art/wardrobe/lower-fits.cjs "$WORK/lower"
node tools/art/wardrobe/accessory-fits.cjs "$WORK/accessories"
```

The eight source atlases and the painted seat live in `design/concepts/train/wardrobe/`. The fit rectangles in `tools/art/wardrobe.py` select the part to replace. The cycling pivots live in `tools/art/wardrobe/rig.cjs`. The stride, seated stroke, rest poses and reactions live in `poses.cjs`. The existing Swift drawing counts and the book define strip dimensions, stage selection, layer order and visibility. Keep the renderer and these definitions together when introducing poses.

Run `verify` to rebuild all strips and compare decoded pixels with the checked-in files. Run the optional end-to-end test with the locked dependencies above. It uses a temporary copy to exercise rejection, rollback, retry and a full rebuild.

```sh
IRONROAD_TEST_WARDROBE=1 python3 -m unittest discover -s tools/art/tests -p 'test_wardrobe*.py'
```

## Rowing with Rook

The [rowing atlas](../../design/concepts/train/wardrobe/rowers.png) pairs the traveller with Rook. Each head, neck and shoulder belongs to one painting. The traveller keeps that head in all eleven tops. A chest piece replaces the torso slot, so it must draw the whole head and neck before the garment. Keep the neckline below the jaw. The arm passes in front of the chest on the near side and behind it on the far side.

The [stroke](../../tools/art/wardrobe/stroke.cjs) uses the same twelve phases for both boats. The feet stay on the stretcher as the seat slides. The shoulders swing after the legs drive, the elbows come back beside the ribs and the hands move away before the knees come up. The shaft runs through a fixed oarlock. Check the recovery as well as the drive.

For rowing, register the centre of the sleeve opening in the upright crop at (125, 308). The body and every top use the same shoulder position relative to the hip. Fit the arm to that opening before adding a glove, hood or cape. The [rowing arm renderer](../../tools/art/wardrobe/rowing-arm.cjs) shades one continuous surface over both bones. The atlas supplies the texture inside the arm. Its painted outlines would draw a second edge through the elbow. Check the unbroken outline and the wrist on the grip at the catch, drive, finish and recovery. Compare the lightest and strongest builds in leather, plate and cloth at full size before looking at the Watch.

With the wardrobe dependencies installed, run these from the repository root.

- `node tools/art/wardrobe/rowers.cjs` rebuilds the black boat, the fallback traveller and Rook's portrait in the shared catalogue. Supply a PNG path in external scratch for a contact sheet.
- `python3 -m unittest tools.art.tests.test_rowers` checks head fit across tops, shoulder coverage, the path to the grip and the packaged drawings.
- `python3 tools/art/own_body.py check` checks the entire book. Use the existing wardrobe verification process for fitted clothing. A release needs the matching wardrobe published with the app.

On a debug build use `--ironroad-train-state Row --ironroad-rival` or `PadRow` on the tablet. Without the rival argument the usual row stays quiet. On Watch use `--ironroad-train-state` with `WatchRiverRivalJoined`, `WatchRiverRival`, `WatchRiverRivalPassed` or `WatchRiverRivalFinish` for the companion's four moments.

A quarter of measured machine rows of 500 m or more with a comparable recorded ghost can bring Rook alongside at halfway. A real past row must be within 10% of the target distance. Rook is 5% quicker than the slower of that row and today's active first half. Switching ghosts after he arrives leaves his finish fixed. The ghost score, medals, XP and inventory stay independent.

A completed win gives one draw in eight for the plum pennant on a confirmed award for that row. It flies on the winner's boat on that recording device for the same account. The linked Watch follows the host. This is a local cosmetic and does not transfer inventory or synchronise ownership across independent recording devices.
