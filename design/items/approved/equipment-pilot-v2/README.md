# Approved equipment pilot

Ollie approved these six simplified illustrations on 24 September 2026:
“thats better. lets go with that.” AD-033 records the choice. They retain the
selected iron-and-leather designs with less granular texture for small screens.

`images/` preserves the six original 1254 × 1254 RGBA masters and their exact
image-generation prompts. `approval.json` preserves the user's selection;
`manifest.json` pins the source hashes, reference provenance and native asset
names. The separate Armoury collection remains unchanged.

`tools/design/export_equipment_pilot.swift` produces universal 1x, 2x and 3x
renditions at 256, 512 and 768 pixels in the shared `SkillAssets.xcassets/Items`
catalogue. It fits each item's visible bounds within 76% of its square canvas,
giving a consistent 12% safe area on the limiting axis. Bounds ignore alpha
below 8 for measurement only; the original artwork and all source alpha are
drawn unchanged. Exports use sRGB and high-quality resampling. This is packaging,
not a new creative interpretation of the approved images.

Run the exporter from the repository root with an explicit external Swift
module cache and temporary directory. `--check` verifies source hashes and
byte-for-byte regenerated exports without modifying files. The generated
`runtime-exports.json` records dimensions, sizes, visible bounds and hashes.

The axe, hood and cuirass map to existing `ItemCatalog` identifiers. The boots,
shield and amulet have artwork identifiers only; this change does not define
their gameplay effects, register them in the loot table or award them.

The shared renderer is used by the phone bag and by isolated DEBUG native
previews on both platforms. Launch with `--ironroad-equipment-art-proof` and
optionally `--ironroad-equipment-art-item <asset_id>`. The phone renders 240,
32, 48 and 64 pt examples; Watch renders 76, 25 and 31 pt examples. These
previews do not create items or use the live account. Native qualification and
remaining limits are recorded in the [review report](../../../reviews/2026-09-24-equipment-pilot/README.md).
