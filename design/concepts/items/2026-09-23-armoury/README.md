# The Ironroad Armoury: item concepts, 23 September 2026

A design session's output: concept art, stats, rarity, level requirements and drop odds for 99
proposed items, plus the 42 items and draws the game already defines, in one drop table. Nothing
here is in the game. The written design, with the reasoning and the decisions waiting on Ollie, is
[`docs/product/2026-09-23-item-concepts-and-drop-table.md`](../../../../docs/product/2026-09-23-item-concepts-and-drop-table.md).
Roadmap node: `it-item-concepts`.

Open `armoury.html` in a browser for the catalogue, the rarity-against-level grid, the recipes
and the sortable drop table. It is self-contained.

| File | What it is |
|---|---|
| `catalogue.py` | The single source: every item's stats, requirement, sources, flavour and art brief. Writes `items.json`. |
| `odds.py` | Proposed odds per rarity band and source, and the pacing they imply. Reads `items.json`, writes `odds.json`. |
| `vocab_check.py` | Judges every name, attack name and text line with the game's own banned-word lists, read from the Swift source. `python3 vocab_check.py <repo root>` |
| `kit.svg`, `icons/` | The shared material kit and one hand-authored SVG concept icon per item, on a 128-unit square. |
| `ART-BRIEF.md` | The rules every icon was drawn to. |
| `template.html`, `build.py` | The page, and the script that inlines the kit, icons and data into `armoury.html`. |
| `sheet.py` | Renders icons as a contact sheet on stone bag tiles with headless Chrome, for review. |
| `gen_table.py` | Prints the markdown drop table in the design document. |

Rebuild after any change: `python3 catalogue.py && python3 odds.py && python3 build.py`, then run
`vocab_check.py`. The icons are concept targets for the painted production art that the approved
visual standard asks for, not production assets.
