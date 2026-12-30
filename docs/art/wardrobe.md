# Fitting a new item to the training animations

Start with the [field guide](field-guide.md) and compare the visible identity of the
item in the [catalogue and wardrobe](item-gallery.html) before painting.

Use the catalogue item ID to make one set of drawings per fit. A vest needs a forward lean and an upright torso. The artist paints the head, neck, collar and body together on each. The moving arms supply the shoulders. The renderer positions the drawings on the existing skeleton, orders the layers and makes the size variants. It cannot invent the back of a coat or decide whether a collar looks natural.

The [Fellrunner's Vest](../../design/concepts/train/wardrobe/examples/fellrunners_vest) is a review example. Its two paintings produce 26 strips covering 138 layer frames across cycling, running, walking, rowing, standing, two finish reactions and the four rest poses. The app continues to use the existing outfit book until a separately approved import.

## Choose the fit

Run from the root of a claimed worktree with Python 3 and Pillow. Planning reads the local game catalogue and the same book the app uses. It needs no renderer.

```sh
python3 tools/art/wardrobe.py coverage
python3 tools/art/wardrobe.py plan fellrunners_vest leather_jerkin
```

The CSV reports each wearable in the seven drawing slots. “Drawn” means the book lists the item. “Needs art” means the slot exists. “Needs pose support” means that animation has no layer for that slot. Run the checks below to confirm the listed files exist.

| Fit to copy | Draw these parts | Coverage today |
| --- | --- | --- |
| leather_jerkin or plate_cuirass | ride and upright | All eleven |
| leather_hood or plate_helm | head covering | All eleven |
| leather_leggings or plate_greaves | belt, thigh and shin | All eleven |
| wooden_heeled_boots or plate_sabatons | shoe | All eleven |
| leather_palm_guards or plate_gauntlets | grip | Cycling |
| tattered_cape | cape | Cycling |
| road_amulet | amulet | Cycling |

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
python3 tools/art/validate_art.py
```

The import only adds new items. It saves fitted sources and corrections under `design/concepts/train/wardrobe/items/`, adds the compiled strips to `design/assets/own-body/`, checks the delivery and replaces the book last. Inspect the Git diff and include the player release note when the art becomes visible. The authoring inputs and review page stay out of the app. There is no upload, deployment or change to equipment storage.

## Maintaining the renderer

The eight source atlases and the painted seat live in `design/concepts/train/wardrobe/`. The fit rectangles in `tools/art/wardrobe.py` select the part to replace. The cycling pivots live in `tools/art/wardrobe/rig.cjs`. The stride, seated stroke, rest poses and reactions live in `poses.cjs`. The existing Swift drawing counts and the book define strip dimensions, stage selection, layer order and visibility. Keep the renderer and these definitions together when introducing poses.

Run `verify` to rebuild all strips and compare decoded pixels with the checked-in files. Run the optional end-to-end test with the locked dependencies above. It uses a temporary copy to exercise rejection, rollback, retry and a full rebuild.

```sh
IRONROAD_TEST_WARDROBE=1 python3 -m unittest discover -s tools/art/tests -p 'test_wardrobe*.py'
```
