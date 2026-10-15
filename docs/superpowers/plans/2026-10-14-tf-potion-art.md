# Potions get their approved pictures, not a cardboard box

Status: implemented on this branch (14 October 2026); test results are recorded in the pull request.
Decision: on 24 September 2026 Ollie chose Bonus XP Potion C (octagonal amber bottle) and Preservation Potion A (round green flask). It was recorded as AD-037 on draft PR #153, a number master later reused for another decision, so master records it as AD-041 in `docs/art/decision-log.md`.
App: Iron Road, App Store Connect app 6817876444; inspected source: `master` at `9e458b32` (14 October 2026).
Roadmap node: `tf-potion-art`. Pattern: PR #308 (`it-fragment-art`). Wider gap: backlog draft PR #322 (every item shows its picture), not absorbed here.

## Symptom and intended behaviour

Report "Artwork needed for potion", build 3596, iOS 27.0.1, sent 14 October 2026. The screenshot is the workout loot box after opening: Bonus XP Potion x1 (marked NEW) is drawn as the bronze cardboard box while the Iron Frame Fragment and Lesser Lamp beside it have pictures. Both session-drop potions should show their approved bottle in the loot box, bag, item detail, Adventure Log collection and Watch inventory.

Submission marker: `testflight:local-apple:6817876444:AL4CslpvWTlvAHDqWTnKhn4`; evidence hash `d5b390995dce00ca8cf63b54caa9d2f7a4c3f5a77e31fc642f13188388b9c697`. The raw report and screenshot stay in the owner's private evidence folder.

## Investigation

- `Apps/Shared/ItemArtwork.swift`: every phone surface draws items through `ItemArtwork`, which falls back to `shippingbox.fill` when `ItemArtworkAsset.name(for:imageExists:)` finds no image.
- `Sources/IronroadCore/ItemCatalog.swift:57-60`: `ledgerSidePotion` names the asset `Item_<id>`; no such image set existed.
- `Apps/watchOS/WatchEquipmentScreens.swift` (`WatchBagArt`) drew the same SF Symbol for the two potions on purpose, until art existed.
- `AppsTests/iOS/ItemLogArtTests.swift` listed both potions in `noArtYet`.
- The approved masters sit in `design/items/approved/reward-potions-v1/` on `codex/asset-inspiration` (commit `e32669fe3`); their SHA-256 values match that branch's approval record and the `bonus-xp-c` / `preservation-a` candidates.

## Change

1. Copy the two masters and prompts byte-identical into `design/items/approved/reward-potions-v1/`, with a manifest in the fragment format and an approval record (AD-041).
2. Generalise the fragment exporter to `tools/design/export_reward_art.swift <store> [--check]` (fragment exports unchanged, proven by `--check`) and export `Item_bonus_xp_potion` and `Item_preservation_potion` at 256/512/768 px into the shared catalogue, so phone and Watch both see them.
3. Watch: draw `.potion` stacks from the catalogue asset like fragments.
4. Tests: phone (`FragmentArtTests`) and Watch (`WatchBagArtTests`) assert both potions resolve to `Item_<id>`; remove them from `noArtYet`.
5. Record AD-041 in the decision log and `design/style/approved-visuals.json`; add the What's new line.

## Acceptance

- `swift tools/design/export_reward_art.swift reward-potions-v1 --check` and `reward-fragments-v1 --check` pass; `python3 tools/art/validate_art.py` passes.
- `IronroadTests/FragmentArtTests`, `IronroadTests/ItemLogArtTests` and `IronroadWatchTests/WatchBagArtTests` pass on simulators.
- The TestFlight release's own test run passes on the shipped commit.
