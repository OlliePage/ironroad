# Inventory verification receipt

23 September 2026 · Planning evidence only

- Baseline: `b43ab578f834b75e69c03f1bdabaef19b256dd81`; isolated branch `codex/asset-inventory-plan`.
- Enumerated tracked media and native catalogue entries. Each referenced catalogue image exists. Results: 714 media files, 658 byte-distinct hashes, 67 catalogue entries, 63 distinct asset names.
- Reconciled 45 ItemCatalog IDs: 39 without dedicated artwork across current flows; 40 use the ordinary Bag fallback because Barbell art is resolved only in the separate equipment flow.
- Reconciled 18 SpeciesRegistry identities, nine bosses and nine lesser enemies; no matching native creature illustrations.
- Verified all 48 approved Armoury image SHA-256 values against its manifest in place, with no media copies. Source head: `5e25f7f6ec96876792bb27a6b99c850819936aca`.
- Verified 48 unique Armoury IDs, zero overlap with baseline item IDs and 31 original-concept matches. Full pack: 30 set pieces, six weapons, three capes, nine other objects.
- Checked relative Markdown links in the inventory and production plan: all resolve locally.
- `python3 tools/art/validate_art.py`: all rows pass.
- `python3 tools/roadmap/build_tech_tree.py --check`: built pages current after branch release.
- `git diff --check`: passed.

Two independent scoped reviewers checked the item/Armoury/exercise/reward claims and the character/world/encounter claims. Corrections incorporated: sixth weapon from the earlier batch; pet collection is a proposed mockup, not existing UI; clues share a presentation; full registered clip/corner conformance and body hashes precede production fitting; live world/fight acceptance depends on separate renderer/composer deliveries.

No images were generated. No gameplay, runtime resolver, asset store or database was changed. No native builds, simulator runs, device checks or art critique of new images were performed. These are future production gates, not results of this documentation task.

Storage: external worktree under `MacOffload/Development/Worktrees/ironroad/asset-inventory-plan`; mounted volume UUID `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851` verified before creation. No environment or generated-media scratch was created. A small owning receipt with final byte measurements is retained at `MacOffload/Development/Scratch/ironroad/asset-inventory-20260923/receipt.json`. Keep unique reports and plan in Git; retain the small receipt at least 90 days.

Roadmap claim/release is published through the repository's supported Pages mirror. The Claude artifact publisher is unavailable in this tool environment; no claim is made that its separate preview was refreshed.
