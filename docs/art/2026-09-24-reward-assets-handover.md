# Reward assets: checkpoint and continuation

24 September 2026. Ollie requested a wrap-up to reduce token use, a durable
handover and a push to the remote. Stop at this checkpoint; do not launch more
generation or integration automatically. PR #153 stays draft and unmerged.

## Current decisions

- **Approved style:** the simplified equipment pack merged in PR #171,
  `design/items/approved/equipment-pilot-v2/` (AD-033). Use broad shading,
  calm material surfaces and strong silhouettes. Earlier granular reward and
  app-placement renders were rejected; their media/prompts are retired with
  recovery hashes in `design/concepts/inspiration/2026-09-23-missing-assets/`.
- **Chosen potions:** Ollie's exact reply was "Preservation Potion: A)" and
  "Bonus XP: C)". AD-037 records this user selection. The round green flask and
  octagonal amber bottle are approved artwork; other potion candidates are not
  selected. Do not regenerate or reinterpret the chosen masters.
- **Fragments:** nine new concepts exist under AD-038, all proposed. None is
  selected. No new stats, rarity, level requirements, drop rates, cosmetic
  effects, SQLite integration or runtime code were introduced by this pass.
- **Fight authority:** retain `design/style/fight.png` and the approved visual
  manifest: traveller bottom-left, opponent farther away towards upper-right.
  Rejected fight compositions are not alternative style references.

## Files to start with

| Purpose | Repository path |
|---|---|
| Selected potion masters, original prompts, exact approval and hashes | `design/items/approved/reward-potions-v1/README.md`, `approval.json`, `manifest.json`, `images/` |
| Six original potion candidates and historical comparison PDF | `design/concepts/items/2026-09-24-reward-potions-v2/` |
| Nine fragment PNGs, prompts, gallery and manifest | `design/concepts/items/2026-09-24-reward-fragments-v1/` |
| Known fragment observations and deferred checks | `design/concepts/items/2026-09-24-reward-fragments-v1/review-notes.md` |
| Approval/proposal history | `docs/art/decision-log.md`, AD-035 through AD-038 |

Every new source PNG is 1254 x 1254 RGBA with genuine transparency. Prompts are
beside each image. All source pixels are unedited and manifests record actual
dimensions and SHA-256 hashes. The potion PDF is deliberately the original
pre-selection comparison; the approval record and current gallery supersede
its unselected wording. No fragment PDF was created at this checkpoint.

The HTML galleries use relative file links. They are comparison pages, not
native captures. The generated images were displayed inline in this task.
Browser/device acceptance is not claimed. Do not substitute a localhost bypass
if a browser tool refuses a file URL; use the file panel or image viewer.

## Next steps, in order

1. Review the saved fragment gallery, then get one selection or a precise
   revision request per family. Iron Frame has A broken corner, B curved arch,
   C stepped corner; Ash Icon has A square tablet, B split oval, C triangular
   shard; Moor Palette has A pigment tile, B layered cake, C palette crescent.
   Obtain independent visual critique before claiming the fragment review gate.
2. Record the exact selected fragment hashes and owner decision; copy selected
   masters/prompts into an approved pack. Keep all existing IDs:
   `preservation_potion`, `bonus_xp_potion`, `fragment_iron_frame`,
   `fragment_ash_icons`, `fragment_moor_palette`. Verify them against
   `Sources/IronroadCore/ItemCatalog.swift` and `FragmentSets.swift`.
3. Prepare deterministic padded sRGB derivatives of the five chosen masters.
   Inspect the existing `tools/design/export_equipment_pilot.swift` pipeline
   before adding tooling. Measure actual Bag/reward/Watch consumer sizes;
   48/96/144 px are only an initial trial grid. Check optical scale, edge alpha,
   contrast on charcoal/parchment and distinction in grayscale. Preserve masters.
4. Make a separate bounded integration change for native asset mappings and
   consumer fallback behavior. Qualify actual phone/Watch views and relevant
   notifications before claiming production readiness. Do not treat artwork
   approval as approval of gameplay or a database migration.

The wider inventory/production brief lives on the remote
`codex/asset-inventory-plan` branch at
`docs/art/2026-09-23-asset-inventory/README.md` and
`docs/superpowers/plans/2026-09-23-game-asset-production.md`. Those documents
are not present in this worktree; read via Git or their owning branch. B1 is
the five reward identities above. Its old pixel-finish suggestions are
superseded by AD-033 and the explicit potion choice. Do not restart the census
or regenerate the 48-item Armoury as part of this continuation.

## Verification, storage and remote work

The checkpoint verifies source/prompt hashes, byte-identical approved potion
copies, real alpha, local gallery/document links, the art validator, current
roadmap pages and whitespace. Independent review of potion selection records
identified two stale status phrases, both corrected. Fragment independent
critique, native export/profile/edge qualification and integration remain open.
No Swift tests or native builds were needed for this source-art/document change.

Worktree: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/asset-inspiration`.
Branch: `codex/asset-inspiration`. Existing PR:
[draft #153](https://github.com/OlliePage/ironroad/pull/153). Push normally; this
case-insensitive filesystem can require the explicit remote ref
`HEAD:refs/heads/codex/asset-inspiration`. Do not force-push. Refresh remote
state and preserve other roadmap nodes before resuming.

SSD UUID `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851` was checked mounted and writable;
pre-generation free space was 403 GiB external and 24 GiB internal. New fragment
PNGs total 10,447,749 bytes; approved potion copies total 2,404,819 bytes.
The raw imagegen originals remain externally under
`MacOffload/Libraries/Ironroad/imagegen/01a0cef9-f571-7510-a01d-dcf679efc417`.
The task's default generated-images directory is a symlink to that location.
No new image media was written internally. Do not remove originals or selected
masters while selection/qualification is unresolved.

Earlier PDF proof scratch remains at
`MacOffload/Development/Scratch/ironroad/reward-potions-v2-20260924/pdf`;
its manifest/retention receipt is in the potion concept directory. No new PDF
scratch was made for fragments. The owning continuation may reconcile verified
duplicates and rebuildable proof pages after checking active users and retaining
unique artwork, prompts and approval records. Roadmap-only publication follows
the repository contract; the Claude Artifact publisher is unavailable, so only
master and the Pages mirror can be reported as published.
