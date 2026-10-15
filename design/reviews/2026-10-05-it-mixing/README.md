# Inventory mixing runtime proof, 15 October 2026

Four unedited captures from `IronroadMixingCaptureTests` on the real Inventory and Wiki surfaces, using the explicitly requested, isolated DEBUG review fixture. Compare the menu, selection and result with the written concept in `docs/superpowers/specs/2026-10-05-it-mixing.md` and the existing inventory captures in `design/reviews/2026-10-03-app-audit/before/`. The approved runtime item exports, current typography, chrome and existing bag are preserved.

- `01-mixing-use-menu.png`: Use, Examine and Cancel on Creatine Salts.
- `02-mixing-selection.png`: highlighted source, selection footer and Cancel, all 28 slots visible.
- `03-mixing-result.png`: one Creatine Shake in the consumed shake's slot, salts consumed, result sentence.
- `04-mixing-wiki.png`: all four data-backed recipes and the no-XP/no-decay wording.

The UI test also verifies Cancel and an unmatched pair without a bag change. The final post-capture Examine handler correction has compiled; its added detail-sheet UI assertion awaits the next runtime slot. The ingredient workout-drop gate remains closed; these images prove the mechanics with QA fixtures, not production availability. See `docs/qa/2026-10-15-it-mixing.md` and `capture-manifest.json`.
