# Approved pilot-style armour masters · v1

27 September 2026 · AD-035 · Approved artwork, native qualification pending

Ollie reviewed the [live gallery](https://ironroad-equipment-concepts.olliepage.chatgpt.site/armoury/)
of thirty pilot-style armour revisions and said **"Use all 30 new versions"**
(Ironroad Crossroads decisions page, 27 September 2026, 17:06 UTC). This
approves the appearance of all thirty pieces across the six five-piece
Armoury sets — Ironbound, Blackiron, Abbey, Still-Hour, Fellrunner and
Tidewalker (head, body, legs, hands, feet each).

This is the canonical approved copy of that artwork: byte-identical copies of
the reviewed candidate masters, their exact prompts and hashes, all unchanged
from `design/items/candidates/armoury-pilot-style-v1/`. The underlying
`armoury-v1` originals remain byte-for-byte unchanged and are not superseded.

## What is here

| File or directory | Purpose |
|---|---|
| [images/](images/) | 30 approved transparent PNGs, each beside its original exact prompt |
| [approval.json](approval.json) | The exact owner decision, per-asset hashes and scope |
| [manifest.json](manifest.json) | Promoted candidate manifest: same 30 asset records with `user_approved: true`, `status: approved_artwork` and the AD-035 approval id |

## What this does not do

Approval covers the appearance of the images only. It does not:

- register any of these thirty pieces as playable game items or assign them stable catalogue IDs,
- set item statistics, requirements, rarity or drop-table entries,
- produce or qualify native padded exports for phone or Watch, or
- build wearable models that dress the character on the map or in the fight screen.

Those are separate, later deliverables (see `docs/art/2026-09-24-armoury-pilot-style-handover.md`,
"Next steps" 3–5). `runtime_ready` stays `false` on every asset until that work happens.

## Provenance

The manifest and approval record preserve each asset's candidate source path,
original `armoury-v1` reference path, and every hash (image, prompt and
candidate-original) exactly as recorded in the review pack. Copying this
folder carries the approved images, their exact prompts and all approval
metadata.

The package can be checked with `tools/art/validate_art.py`, which the
approved-visuals contract requires to pass for any change touching approved
art. Do not rewrite an approved master in place: a changed image needs an
explicit new approval and a new pack version.
