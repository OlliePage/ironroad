# Inventory art review

31 December 2026 · [Open the comparison gallery](item-gallery.html) · [Read the field guide](field-guide.md) · [Notes by item family](item-notes.csv)

## Current coverage

Every one of the 142 active items in the [register](item-audit.csv) resolves on phone, iPad and Watch. The 47 new pictures replace the earlier missing art. Retired Coins has a gallery drawing only. The bag still uses the Kinetics pouch. See AD-075 in the [decision log](decision-log.md).

Rook’s three keepsakes appear in Collections under Visitors once earned. The [approved sheet and exports](2026-12-31-rook-keepsakes.md) supply the illustrations at 160, 320 and 480 px without enlargement. Their benefits are permanent. They have no equipment slot, price or pose layer. The ribbon and cloak still need fitted artwork before they can be worn.

[Catalogue](item-gallery.html#catalogue) shows the latest illustrations for all 143 rows, including 13 labelled revisions. [In app](item-gallery.html#app) shows exactly the sources used by the two bag renderers. Two thick shakes still share the original pictures of their ordinary counterparts, so the 142 rows refer to 140 distinct primary pictures. The [38 outside designs](item-gallery.html#archive) are new paintings. The historical sketches and the two earlier reserve masters are retained behind source links. The smith brings two new items. Silver Stag and Golden Stag have distinct inventory pictures from the approved wager study. In all eleven training and rest poses they share the fitted Plate and Blackiron cuts respectively. The [book](../../design/assets/own-body/book.json) records both matches.

## Before this change

The baseline was [version 68.1, build 3670](../operations/2026-12-30-version-68-1-release.md) at `9d0073d02` and master at `9ae68f804`. These counts describe the item lookups at that point. The last column shows the pictures added on this branch.

| Kind | Already pictured | Newly pictured |
| --- | ---: | ---: |
| Armour | 47 | 10 |
| Weapons | 8 | 19 |
| Cosmetics | 14 | 2 |
| Food | 3 | 5 |
| Potions | 9 | 1 |
| Ingredients | 2 | 0 |
| Lamps | 4 | 0 |
| Fragments | 3 | 0 |
| Junk | 0 | 9 |
| Whetstone | 0 | 1 |
| **Total** | **90** | **47** |

The remaining row is retired coins. The bag uses the Kinetics pouch. Currency, clue states, the casket, exercises, skills, scenery and navigation symbols are outside the item count. Some items are hidden until found. A box means a fallback when the item is shown.

- The original 90 rows use **88 distinct primary pictures**. Thick Whey and Thick Creatine reuse their ordinary counterparts. Give each its own asset mapping before replacing anything. Overwriting either common file would change both strengths.
- Ironbound Barbell, Roadwarden’s Boots and the four lamps have dedicated lookups. The Watch uses five compact Roadwarden images. The compact Road Amulet is intentional. Its longer predecessor remains in the catalogue of files.
- The [fitting room](wardrobe-gallery.html) covers 68 wearable items across seven slots and 11 poses, including the four [rest poses](rest-valley.html). The [coverage report](wardrobe-coverage.csv) checks the fitted layers for each pose. Rings, food and held weapons sit outside the training wardrobe.

## Work that was already on the shelf

| Evidence | Result | Disposition |
| --- | --- | --- |
| [48 approved Armoury exports](item-exports.csv) | 46 match the app byte for byte. Chalk Block and Red Mist Draught have masters and exports but no item rows. | Keep those two in reserve. No new stats or drops. |
| [30 simplified outfit pieces](../../design/items/approved/armoury-pilot-style-v1/README.md) | Six five-piece outfits. The candidate and accepted copies represent the same designs under AD-035. | Use the approved version. Earlier gallery status predates the decision. |
| [September Armoury](../../design/concepts/items/2026-09-23-armoury/README.md) | 100 SVG sketches. 62 IDs are in the catalogue, including all 32 ladder gaps. Of the other 38, two have approved reserves and 36 were sketches only. | Review all 38 repainted subjects in Outside catalogue. Matching is by exact ID. A rename needs manual confirmation. |
| [Earlier ladder branch](https://github.com/OlliePage/ironroad/pull/702) | At `715ff23b9` the gallery notes describe 39 drawings. The saved gallery originals are absent from that Git tree. | Keep that work independent. No external gallery access or reuse. Compare originals if they arrive. |
| [Assembled inventory pictures](../../design/items/composed-v1/README.md) | 15 already in the app under AD-058, including four drawn from scratch. | Treat as current art. Retain the generators for reproducibility. |
| [Lifting outfits](../../design/items/approved/lifting-outfits-v1/README.md) | Six recolours are intentional under AD-048. | Preserve their family colours. Never replace them with a similarly named source. |

## The proposed polish

The 47 additions to [the app](item-gallery.html#new) comprise 14 earlier combat drops, 32 ladder items and the Whetstone. The new art uses existing catalogue descriptions. No item was granted, registered or changed. These **13 revisions** remain studies against the current drawings.

| Item | What reads differently beside the avatar | Proposed treatment |
| --- | --- | --- |
| Lotus Ring | The flower reads like a flat badge on top of the band. | Seat pink enamel petals in curved gold shoulders. Compare the five-petal alternative at Watch size. |
| Bread | The cloth looks rougher than the sharply cut leather trim on gear. | Carry light round a domed crust and let the loaf compress the folded blue-striped cloth. |
| Stew | Ingredients sit on a flat ellipse. | Sink angular chunks into glossy broth. Give the turned wooden lip real thickness. |
| Pie | Perfect repeated cuts and a flat tin weaken the sense of weight. | Keep five vents, show fruit below them and carry a highlight around the fluted tin. |
| Sea Glass Necklace | A fine long loop dominates the small stone. | Shorten the loop and bind a larger irregular turquoise pebble into it. Check the loop at 26 pt. |
| Llama Wool Scarf | The large step pattern on the edge fights the finer folds of a hood. | Round the knot and hold the orange identity with woven light ends. |
| Stoneskin Draught | The older bottle has a rougher edge and a tangle at the neck. | Tie the stopper simply. Use slate veining to distinguish stone from a grey drink. |
| Lump of Whey and Creatine Salts | Blocky edges and similar pale contents. | Keep soft curd on open parchment and crystals in an upright pouch with a scoop. |
| Whey and Creatine shakes | The earlier pixel grid stands out against smooth equipment edges. | Keep their two leather straps. Give whey a stopper and cloth, creatine an open mouth. |
| Both thick shakes | The app repeats the base artwork exactly. | Add a shared double clasp, a spoon for thick whey and a wide rim with visible crystals for thick creatine. |

**Keep the other 77 pictures.** The armour families already separate by cut, trim and material. The lamps have a legible value progression. The three fragments differ by shape. The four bright potion variants use two vessel shapes and distinct liquids. The older weapons, goggles, book and capes remain recognisable at bag size. Prioritise a wrist check for thin spear shafts, the dark barbell strap and the fine marks on diary gloves before investing in replacements. A deliberate pixel treatment in another part of the app does not mandate a repaint.

## Review limits and next decisions

The [source pack](../../design/items/candidates/field-guide-v1/) covers 99 IDs across 17 sheets and four individual drawings. Five subjects have a second version. The 47 new entries use original 512 px cells and 160, 320 and 480 px renditions. Their exporter rejects enlargement. New individual commissions follow the full-size brief.

The coif needs a wrist check for shimmering rings. Compare the Star-Iron and Lodestone barbell ends in silhouette, the Hart and Ash spear tips, the slate Whetstone against the Quarry Blade, and the gold clasp on both thick shakes. A dark silhouette can lose distinctions carried by colour. Check these at true device scale. The stone gallery ground is a preview. Check native colour, fit and frame rate on hardware. The alternative designs still need review and selection.

## Repeat the audit

Run from a worktree with Python and Pillow. These checks do not write to an app catalogue.

```sh
python3 tools/art/item_audit.py --check
python3 tools/art/item_gallery.py --check
python3 -m unittest discover -s tools/art/tests -p 'test_item*.py'
swift tools/design/export_equipment_pilot.swift --field-guide --check
python3 tools/art/approved_item_assets.py
python3 tools/art/validate_art.py
python3 tools/scripts/check_brand.py
```

After a deliberate registry change, run each of the first two commands with `--write` in that order and review the differences. The first regenerates both inventory registers. Review the affected art and update `item-notes.csv` by hand. The second checks that every ID has exactly one observation and binds the images, prompt hashes, sketches and visible rectangles to the gallery. The report must fail when an approved Armoury source drifts, a native rendition goes missing, the gap list disagrees or a candidate uses a nonexistent ID. If a new image family has a different naming rule, record its lookup and add a test. Keep the gallery, source tree and data script together.

The [art workflow](art-pipeline-contract.md) governs any promotion. A marked proposal has no approval implied by the audit. Use the [wardrobe workflow](wardrobe.md) separately for wearable art.
