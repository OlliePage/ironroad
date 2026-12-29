# Selected reward potion masters

24 September 2026 · AD-041 (recorded as AD-037 on draft PR #153) · In build from 14 October 2026

Ollie selected **Preservation A** and **Bonus XP C**. These are byte-identical
copies of the reviewed sources on `codex/asset-inspiration`, with their original
prompts and hashes.

| Item ID | Master | Choice |
|---|---|---|
| `bonus_xp_potion` | [Bonus XP Potion](images/bonus_xp_potion.png) | C, octagonal amber bottle |
| `preservation_potion` | [Preservation Potion](images/preservation_potion.png) | A, round green flask |

[Approval](approval.json) records the choice; [manifest](manifest.json) pins the
masters, prompts, export settings and origin. `swift tools/design/export_reward_art.swift
reward-potions-v1` writes the padded sRGB `Item_<id>` exports into
`app/sources/Shared/SkillAssets.xcassets/Items` and [runtime-exports.json](runtime-exports.json);
`--check` proves they are current. Preserve these masters unchanged.
