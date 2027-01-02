# Skill artwork assets

`SkillIcons.xcassets` contains transparent, label-free versions of the fifteen
skill illustrations supplied in `design/SKILL LOGOS` on 1 September 2026.
They are the user's artwork, not generated or redrawn replacements, with one
exception: Flexibility (see below).

Two other screenshots sat in that folder until 2 January 2027: captures of another
game, kept as a reference for the look. They were never inputs to the extractor and
are no longer in the repository.

Run the deterministic extractor from the repository root whenever a source
screenshot or crop changes:

```sh
tools/scripts/extract-skill-logos.swift
```

The extractor:

1. applies the explicit top-left crop recorded beside each source filename;
2. flood-fills the neutral screenshot background from the crop perimeter;
3. removes tiny disconnected screenshot artefacts while retaining detached
   illustration details;
4. centres the surviving pixels, without smoothing, in a 224-pixel content box
   on a transparent 256 x 256 sRGB canvas; and
5. writes `SkillAssets.manifest.json`, including source/output SHA-256 hashes,
   crop rectangles, and observed foreground bounds.

A contact sheet for visual review is written only when you pass an output path
(`tools/scripts/extract-skill-logos.swift <path>`) or set
`IRONROAD_SKILL_LOGOS_CONTACT_SHEET`; point it at the task's scratch folder.
Source screenshots are never modified.

The Calves illustration deliberately continues through a flat top edge in its
source, so the extractor accepts top-edge contact while rejecting side and
bottom contact from card trim or labels. The screenshots may also contain a
subtle baked one-pixel matte at antialiased outer edges; it is retained rather
than guessing at or redrawing the artist's pixels.

| Skill | Source screenshot | Asset name |
| --- | --- | --- |
| Chest | `22.40.13` | `SkillChest` |
| Back | `22.41.12` | `SkillBack` |
| Shoulders | `22.42.02` | `SkillShoulders` |
| Biceps | `22.41.18` | `SkillBiceps` |
| Triceps | `22.41.22` | `SkillTriceps` |
| Forearms | `22.42.12` | `SkillForearms` |
| Quads | `22.41.27` | `SkillQuads` |
| Hamstrings | `22.42.06` | `SkillHamstrings` |
| Glutes | `22.41.31` | `SkillGlutes` |
| Calves | `22.41.35` | `SkillCalves` |
| Core | `22.41.42` | `SkillCore` |
| Endurance | `22.40.25` | `SkillEndurance` |
| Conditioning | `22.41.05` | `SkillConditioning` |
| Flexibility | not a screenshot crop; see below | `SkillFlexibility` |
| Prayer | `22.41.54` | `SkillPrayer` |

## Flexibility icon (generated, 4 October 2026)

`SkillFlexibility` is the exception to the screenshot set. Ollie selected option B
(the stronger outline and red version) of a generated replacement on 4 October
2026. It is a finished 256 x 256 RGBA PNG on a 64 x 64 art grid, SHA-256
`ec69678696d1ed161dd2853fa76fb0f3831aeca1900a3dc6f3405333b5823123`.

The selected PNG, its generated master, the exact prompt and the owner's
`selection.json` live in `design/concepts/skill-flexibility/`. The extractor
copies that PNG into the catalogue byte for byte, never re-crops
`Screenshot 2026-09-01 at 22.41.50.png` for this skill, and records the preserved
file as the manifest source with no crop rectangle and a `provenance` note. Its
`extractedBounds` are measured on the 256-pixel canvas rather than on a crop.
The old screenshot crop (hash `ab2cdeac...fec8ac`) remains in Git history only.

## Navigation artwork

`SkillAssets.xcassets/Navigation` contains transparent, label-free icon crops
prepared from the navigation concept in `design/research/navigation_bar.png`.
They retain the concept's full-colour pixel art; selection colour, chamfered
button surface, text, and connection-status light remain native SwiftUI so the
same artwork can be used at both top- and bottom-bar sizes. Each navigation
asset includes 2x and 3x renditions so watchOS and Retina iPhone targets both
resolve the artwork from the shared catalogue.

| Destination | Asset name |
| --- | --- |
| Map | `NavMap` |
| Skills | `NavSkills` |
| Quests | `NavQuests` |
| Inventory | `NavInventory` |
| Worn Equipment | `NavEquipment` |
| Home | `NavHome` |
| Adventure Log | `NavLog` |
| Settings | `NavSettings` |
| Train | `NavTrain`, in `TrainIcon.xcassets` so that the Lock Screen's extension can carry it alone |

## World map artwork

`SkillAssets.xcassets/WorldMap` holds the region plate and the avatar sprite for
the map shell. Sources are in `design/world/`; see that folder's README for what
each plate establishes and its known problems.

| Asset | Source | Notes |
| --- | --- | --- |
| `WorldMapRegion01` | `design/world/act-map-tall-source.png` | A 1024 × 1536 production edit of the Lowlands plate with the concept's baked-in player removed. Node positions in `WorldMapRegion.lowlands` are measured against this image and must be re-measured if it is replaced. |
| `WorldMapAvatar` | `design/world/avatar-gear-tiers-source.png`, starter direction | A separate, unequipped starter sprite in basic linen underwear with genuine alpha and no acquired clothing, footwear, weapon or pack. Later equipment work can replace it without editing the map plate. |

Both are drawn with `.interpolation(.none)` and `.antialiased(false)`. Any
smoothing destroys the pixel grid.

## Recovery artwork

`SkillAssets.xcassets/Energy` contains the two complementary recovery marks
from the supplied 2 September 2026 concept sheets. They are extracted artwork,
not Swift-drawn approximations:

| Meaning | Asset name | Preserved source |
| --- | --- | --- |
| Energy balance and workout cost | `RecoveryEnergyBoot` | `design/recovery-energy-boot-source.png` |
| Sleep-sourced restoration | `RecoverySleepMoon` | `design/recovery-sleep-moon-source.png` |

Both image sets provide transparent 1x, 2x and 3x PNG renditions. SwiftUI
renders them with nearest-neighbour interpolation on iPhone and watchOS so the
same source pixels survive at card, history-row and compact HUD sizes.

## App icon

`AppIcon.appiconset` and `WatchAppIcon.appiconset` contain opaque 1024 x 1024
masters for the iPhone and Apple Watch targets. Xcode derives each platform's
installed renditions from those masters. The preserved high-resolution source
is `design/app-icon-source.png`.

Ollie approved the rich **Iron Road** revision 05 on 8 September 2026 and asked
for it to become the app icon everywhere. It has the straight barbell maul,
leather grip and wrist strap, diagonal cobbled road, silver frame and gold
`IRON ROAD` lettering. `design/app-icon-source.png` is the exact approved
1254 × 1254 source; both catalogues receive the same 1024 × 1024 export.
The masters are opaque squares; iOS and watchOS apply their own icon masks.

[The brand kit](../../../design/branding/index.html) contains size/crop previews,
the painted maul, the gold companion emblem and downloadable PNGs. The two
companion mauls are for other brand placements; both app targets use the rich
icon. Notification mockups already reference the iPhone catalogue image.
Run `bash tools/scripts/export-brand-assets.sh` from any directory to reproduce the
exports from the saved sources. The retired icon source was removed from the
current tree on 2026-09-13; its original artwork remains in Git history.

## Equipment artwork

`EquipmentIronboundBarbell.imageset` is the transparent 1x/2x/3x gameplay
sprite for the first weapon drop. Its preserved high-resolution source is
`design/items/ironbound-barbell-source.png`.

The source was prepared from the supplied 2 September 2026 icon with the
built-in image editing workflow in precise-object-edit mode. The requested
weapon geometry, plates, blue-steel bar, leather grip and loop were preserved;
only the old gold monogram, metal app frame and stone background were removed. Because
the edit result encoded a checkerboard rather than real alpha,
`tools/scripts/extract-checkerboard-alpha.swift` performs the final deterministic
edge-connected background extraction. The checked-in source and renditions are
RGBA PNGs with genuine transparent pixels.

> `WorldMapAvatar` is cropped to its alpha bounding box and supplied in the
> 3x slot at 67x156, matching the 44x52pt marker frame at retina scale.

## Headline artwork in the same catalogue

`HeadlineFitness` is a copy of `EquipmentWeapon` (the art the Fitness guide and
Watch complication already use for the derived Fitness level). It lives in
`SkillIcons.xcassets` rather than `SkillAssets.xcassets` because both
notification extensions bundle only this catalogue, and a Fitness level-up
notification needs the art available offline in the extension (2026-09-14).
The extractor does not manage it; it is not one of the fifteen skill logos.

## Complication copies

The Watch complication extension bundles `SkillIcons.xcassets` for the Skills
complication's skill art, and `ComplicationAssets.xcassets` holds a copy of
`NavSkills` for its Total level choice (2026-09-23), the same art as the Watch
STATS card. The extension does not bundle `SkillAssets.xcassets`, so keep the
copy in step if the navigation art changes.

## Workout badge

`SkillAssets.xcassets/IronroadMark.imageset` is the app icon above, scaled to
56 and 84 pixels for the 28-point badge on a workout that was logged or
recorded in Ironroad. When the icon changes, make these again from
`design/branding/exports/iron-road-icon-1024.png` with `sips -Z`. Hevy's and
Apple Health's badges are drawn in code (`LogBadgeMark`).
