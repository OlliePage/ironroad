# Armoury pictures at phone sizes · v1

14 October 2026 · exports of AD-032 and AD-035 · Not in the app yet

Ollie asked for the 48 approved Armoury pictures to be resized for the phone
ahead of his balance ruling, so they are ready the moment each item is added
to the game. No new artwork was made and no master was changed.

For each item this store picks one approved master:

| Pieces | Master | Approval |
|---|---|---|
| The 30 armour pieces of the six five-piece sets | [`armoury-pilot-style-v1`](../armoury-pilot-style-v1/README.md) restyled version | AD-035, 27 Sep 2026: "Use all 30 new versions" |
| Night-Diver's Goggles, the six weapons, three capes, seven provisions and the Book of the Dead (18) | [`armoury-v1`](../armoury-v1/README.md) original | AD-032, 23 Sep 2026 |

`imagesets/Item_<id>.imageset/` holds 256, 512 and 768 px transparent sRGB
PNGs with the same 12% margin as the shipped equipment, fragments and potions,
plus the `Contents.json` Xcode needs. [runtime-exports.json](runtime-exports.json)
records every file's size, hash and visible bounds.

They live here, not in `app/sources/Shared/SkillAssets.xcassets/Items`, because that
catalogue ships in both the iPhone and Watch apps: all 48 would add about
30 MB of pictures no player could see. When an item is registered
(`it-catalogue-drops-and-art`), copy its image set into the catalogue and set
`game_item_id` in [manifest.json](manifest.json). Registered sets are copied
into the shipped catalogue, not moved, so `--check` below keeps passing;
`ApprovedArmouryRegisterTests` proves the two copies stay byte-identical.

Regenerate with `swift tools/design/export_reward_art.swift armoury-runtime-v1`;
add `--check` to prove the committed files match the masters.
