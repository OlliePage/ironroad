# Approved Armoury asset library · v1

**48 approved inventory-art masters**, collected from the two 23 September image-generation batches.
Owner approval: Ollie, 23 September 2026, **AD-032**. The user requested a directory of “all these approved assets” for eventual SQLite and asset-store integration.

This is the canonical approved copy of that artwork. Earlier concept folders and review galleries remain historical records.
Approval covers the appearance of the images. Game-item registration, statistics, drop rates, mixing behaviour, native exports and wearable models remain separate.

## What is here

| File or directory | Purpose |
|---|---|
| [images/](images/) | 48 unique PNGs, each beside its original exact prompt |
| [manifest.json](manifest.json) | Authoritative asset IDs, approval, store paths, hashes, dimensions, six art families and source provenance |
| [catalogue.csv](catalogue.csv) | The same 48 assets as flat rows for a future SQLite staging import |
| [verification.md](verification.md) | Copy, catalogue and import checks |
| [balance-draft/](balance-draft/README.md) | First-pass names, requirements, statistics and boosts for all 48 assets, with separate JSON and CSV proposal data |

There is one canonical copy each of Rope Sandals and Creatine Shake, although both appeared in two reviews.
All masters are 1254 × 1254 transparent RGBA PNGs. Their original bytes total **40,115,027 bytes** (38.26 MiB).

The balance draft is awaiting review. AD-032 approves the artwork; it does not approve those numerical proposals or register their items in the game.

The library includes six complete five-piece armour families—Ironbound, Blackiron, Abbey, Still-Hour, Fellrunner and Tidewalker—plus the five requested weapons, three capes and six provisions.
It also retains the first batch's Blued-Steel Barbell, Book of the Dead, Night-Diver's Goggles and Red Mist Draught.
Thirty-one images depict existing Armoury design concepts; seventeen depict newly proposed item concepts whose artwork is now approved.

## Asset-store contract

The directory itself is the `armoury-v1` asset store. Its base path is `.`; every `object_key` is relative to this directory, such as `images/plate_flail.png`.
An asset can therefore be resolved from **store base + object key**, without a machine-specific path.

Keep the image bytes in an asset directory or object store and the searchable metadata in SQLite.
The stable snake_case `asset_id` identifies the artwork; it does not assert that a same-named game item already exists.
`game_item_id` is empty in the CSV and null in JSON for all 48 rows. None currently matches a registered `ItemCatalog` ID.
In particular, `blued_steel_barbell` must not be silently mapped to the existing `ironbound_barbell`.

| Field | Future importer meaning |
|---|---|
| `asset_id` | Stable artwork primary key, preserved across storage moves |
| `store_id`, `object_key` | Store lookup and portable relative file key |
| `sha256`, `byte_length`, `mime_type`, `width`, `height` | Verify the retrieved file before using it |
| `approval_id`, `approval_status` | This batch's recorded artwork approval |
| `game_item_id` | Nullable future mapping to a real game-content record |
| `art_category`, `art_set_id`, `theme` | Editorial organisation; not gameplay kinds, bonuses or skills |
| `equipment_slot` | Proposed worn-slot metadata where applicable; null for ordinary supplies |
| `runtime_ready` | False / 0 until export and integration qualification |

The existing content-pipeline work currently defines diary and movement tables. It has no item/asset schema yet.
This pack neither creates nor modifies `game/content/ironroad-content.sqlite`, the production save database or native asset catalogues.

When the item pipeline is ready:

1. Register this directory or its uploaded copy as an asset store.
2. Import the CSV or manifest into the pipeline's agreed asset metadata tables. Parse empty optional CSV cells as SQL NULL and numeric columns as numbers.
3. Explicitly map approved game-item records to artwork IDs, retaining the current catalogue's independent rules.
4. Produce and qualify runtime-size exports as additional asset variants, recording their own paths and hashes.

## Provenance and maintenance

The manifest records each original repository path, the source image hash and the copied prompt hash.
Prompts are preserved byte-for-byte, including historical “proposed” labels written before approval; **AD-032 and this manifest record the later approval**.
Prompt reference paths point back into the repository's design history; they are not runtime dependencies.
Copying this whole folder is sufficient to carry the approved images, their exact prompts and all import metadata.

The package can be checked using [approved_item_assets.py](../../../../tools/art/approved_item_assets.py).
The checker is read-only and also accepts a relocated package directory. It needs only Python's standard library.
Do not rewrite an approved master in place: a changed image needs an explicit approval and a new pack version or versioned variant.

The originals retain soft alpha edges and fine shading. Strict pixel-grid cleanup, consistent occupied area, platform resolutions and actual-device review remain part of the future export pass.
