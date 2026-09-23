# Draft balance verification

Verified on 23 September 2026. Runtime reference: `origin/master` at `1c72017d`, merged before this design pass.
This verifies the proposal's completeness and arithmetic; it does not approve its balance or qualify an implementation.

| Check | Result |
|---|---|
| Coverage | Exactly 48 base proposals, each joined to one of the 48 approved assets; all original slots retained |
| Names | 48 item names, 12 attack names and 2 variant names pass the existing Swift-derived fight and app copy-policy lists |
| Requirements | All worn items name one real skill at level 1–99, explicitly using peak level; six supplies have no requirement |
| Physical outfits | All four physical outfits name both Endurance and Flexibility across their five pieces |
| Prayer outfits | Both explicitly declare the required Prayer-armour exception; zero-defence Rope Sandals are intentional |
| Set arithmetic | Six complete five-slot families; defence, additional combat statistics and exact rational XP products independently recomputed |
| CSV parity | All 48 rows match the JSON fields exactly, including nested effects, weapon tags and requirements |
| Recipes | Four valid two-input recipes; two distinct thick-shake variants reuse existing art; no variant/asset ambiguity or repeat-fortification recipe |
| SQLite join | An in-memory staging check joined all 48 proposal IDs to art IDs and retained six null requirements; no database file created |
| Runtime separation | Every proposal is draft, every registered game-item mapping is null, every runtime-ready flag is false, and runtime import is disabled |
| Image integrity | Existing approved-package verifier passed: all 48 PNGs/prompts still match their original hashes and metadata |
| Art contract | Repository art validator passed |
| Independent review | Coverage, totals, effect semantics, recipes and the distinction between proposed and existing rules passed review |

The worked Blackiron defence comparison and Barbell power example follow the current damage formulas, with rounding limitations stated. Chalk duration boundaries at levels 24/25, 49/50 and 74/75 were checked explicitly.
The outfit totals exclude other equipment; the separate Blackiron/Barbell/Creatine example includes each factor exactly once.

No Swift code, live database, scoring constant, drop table or image bytes changed. No native build or gameplay acceptance is claimed. Progression calibration and combat playtesting remain necessary before selecting released values.

All draft documents and the small authoring/check receipts live on the verified external SSD, UUID `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`. The working receipt is in `MacOffload/Development/Scratch/ironroad/armoury-balance-20260923`; no media copies, dependencies or build environments were created.
