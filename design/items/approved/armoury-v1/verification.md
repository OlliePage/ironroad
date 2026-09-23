# Approved asset library verification

Verified on 23 September 2026 against source art revision `c95ebfff7368d39b4a1ff1ccfc331c7e0cf33d63`.
Artwork approval is recorded as AD-032 in the art decision log and this package's manifest.

| Check | Result |
|---|---|
| Coverage | 48 unique PNGs and 48 original prompt sidecars; no duplicate image hashes |
| Copy integrity | Every image and prompt is byte-identical to its recorded repository source |
| Image metadata | All masters are 1254 × 1254, 8-bit RGBA PNGs; 40,115,027 image bytes in total |
| Families | Ironbound, Blackiron, Abbey, Still-Hour, Fellrunner and Tidewalker each have head, body, legs, hands and feet |
| Categories | 31 armour images, 6 weapons, 3 capes, 7 provisions and 1 book, including the earlier batch |
| Design provenance | 31 existing Armoury concepts and 17 new item concepts; all 48 images now have artwork approval |
| Portable paths | Store and object paths are relative, contained and independent of this machine's directory layout |
| Catalogue | CSV headers and all 48 rows exactly match the corresponding manifest fields |
| SQLite staging check | All 48 CSV rows imported into an in-memory staging table with unique asset IDs and typed numbers; all six families retained five distinct slots |
| Future mappings | All 48 `game_item_id` values are null and `runtime_ready` values are false; no registered item IDs were assigned |
| Repository art check | `python3 tools/art/validate_art.py` passed |
| Package integrity check | `python3 tools/art/approved_item_assets.py` passed |

The SQLite check exercised the portable metadata only. It created no database file and does not establish the future game's item or asset schema.
Image alpha, shading and occupied area are unchanged from the approved source masters. Runtime export sizes, pixel-grid treatment, native catalogue integration and device review still require their own qualification.

The read-only package checker also rejects invalid relative paths, altered hashes and false runtime-readiness claims. It can be run against a relocated directory using its `--package` option.

All new package files reside on the external SSD, volume UUID `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`.
After the copy, that volume had about 578 GiB free and the internal data volume about 21 GiB free. No build, dependency installation, database file or generated media was created internally for this packaging task.
