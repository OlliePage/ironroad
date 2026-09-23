# Armoury: image-generated item candidates

Six raster candidates continue the item designs published in [PR #134](https://github.com/OlliePage/ironroad/pull/134).
Open [the review gallery](index.html) for large previews and 48/56-pixel bag-size comparisons. Each PNG has its exact prompt beside it.

These are proposed art assets. They do not add items, change the loot economy, approve a new visual anchor or prove native integration.

## What was found on 23 September

The repository was fast-forwarded from `7fe02584` to `f0b20861`, preserving the primary checkout's untracked files.
The Armoury design commit is `9dcdb513`; PR #134 was verified merged at 13:46 UTC.

- 99 new item concepts: 29 armour, 21 weapons, 11 trinkets, 9 junk, 7 foods, 7 potions, 6 ingredients, 3 awards, 2 cosmetics, 2 consumables and 2 ledger items.
- 100 individual SVG icons: the 99 new concepts and the existing Ironbound Barbell. `kit.svg` supplies shared materials.
- 42 existing drop-table rows represent 44 non-coin items because one row groups three cosmetic fragments. That is 43 items besides the Barbell.
- 38 new concepts declare no new mechanics: 21 equipment, 2 cosmetics, 5 foods, 1 potion and 9 junk. All still need catalogue/drop integration and art.
- The ordinary catalogue uses `Item_<id>` image names, with a fallback when an image is absent. No `Item_*.imageset` assets were present. The Barbell has its own equipment asset; Roadwarden boots and lamps also have dedicated images.

Sources: [the written design](../../../../docs/product/2026-09-23-item-concepts-and-drop-table.md), [catalogue data](../2026-09-23-armoury/items.json), [art brief](../2026-09-23-armoury/ART-BRIEF.md), `Apps/iOS/PhoneBagItemDetail.swift`, `Sources/IronroadCore/Equipment.swift`.

## This batch

| Candidate | Material / silhouette explored | Gameplay prerequisites remain |
|---|---|---|
| Red Mist Draught | Squat oxblood flask with root tied at the neck | Mixing, accuracy penalty, free opening use |
| Creatine Shake | Broad pewter and leather vessel with pale froth | Mixing, multi-skill decay pause, next-award boost |
| Blued-Steel Barbell | Existing one-ended mace, blue steel and bronze rims | Quads barbell tag and item integration |
| Rope Sandals | Paired braided soles and plain leather thongs | Prayer requirement and derived-award boost |
| Book of the Dead | Indigo cloth, gold wheel and three faded ribbons | Prayer, Chi, undead bonus and aura sight |
| Night-Diver's Goggles | Brass rims, green glass, moss-coloured strap | Swim tag, derived-award boost, targeted hit bonus, poison |

The revised matte direction takes precedence over older per-item art briefs mentioning glows or glitter.
The existing equipment glyph sheet was supplied as the first style reference for every generation.
The Barbell also received the existing Barbell source as a silhouette reference.
These are interpretations of already designed items, not replacement SVG sources or approved anchors.

## Files and provenance

Tool: built-in `image_gen.imagegen`; one call per item. No API fallback.
Each `<id>.prompt.txt` records the exact prompt and repository reference paths.
`manifest.json` records output dimensions, SHA-256 hashes, alpha checks and review observations.
Generated PNGs retain their original bytes; gallery resizing is display-only. A requested 64-pixel logical style is an art direction, not proof of a strict pixel grid or a runtime export size.
The gallery uses the unchanged PNGs at several display sizes. Runtime exports and catalogue entries belong to a later integration change.

## Verification and storage

See [the verification receipt](verification.md) for actual checks, visual limitations and storage measurements.
Roadmap node: `it-armoury-raster-pass`.

