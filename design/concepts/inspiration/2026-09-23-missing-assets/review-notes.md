# Concept review — missing-asset inspiration

23 September 2026 · Separate visual reviewer · **No approval or production acceptance**

The reviewer inspected all three full-resolution boards against the item, map and fight references. This is concept-level feedback; native-camera rubric scores would be inappropriate for generated illustrations.

| Board | What works | What needs the next pass |
|---|---|---|
| Reward relics | All fifteen objects and labels are visible; bottle silhouettes are distinct. Worn leather, rope, muted glass and pixel texture fit the existing draught. Preservation B is closest to that exact material treatment. | Small cracks/pigments may merge at icon size. Ash Icon B/C sacrifice emblem clarity; compare those against A before selection. Preservation C's dark red conflicts with the intended green family. |
| Lowlands | Three distinct destinations; B has the clearest focal route. A/C share a warm, winding-path composition. | Distant horizons and lower camera angles drift from the approved elevated framing. Rebuild a B camera pilot with a closer crossing and larger landmark shapes before treating this as a runtime target. |
| Moor Bandit | Sword/cloak, cleaver/armour and knife/hood clearly distinguish three alternatives. Painterly outlines are close to the fight anchor. | A's player boot meets the edge; B/C crop parts of the player's left silhouette. Production stage framing needs more lateral room with both actors fully visible. |

The author's preferences in the gallery are intentionally labelled as proposals. The critic's different preference for Preservation B and clearer Ash Icon A are useful selection tradeoffs, not grounds to silently choose for Ollie.

## Verification and boundaries

- Three PNGs, each 1536 × 1024; decoded PNG headers, file hashes and prompt hashes match the manifest.
- Fifteen reward candidates, three Lowlands layouts, three alternate looks for the same Moor Bandit. No extra creature registrations or item mechanics.
- All referenced local gallery files are present; gallery has responsive layouts, text alternatives and no external script/font dependency.
- `python3 tools/art/validate_art.py` and roadmap page validation pass. No app code, asset catalogue or existing approved anchor changed.
- No human selection, isolated alpha exports, native camera proof, device profiling or production art acceptance has occurred for these boards.

All images were generated with the built-in tool and preserved on the SSD with exact prompt sidecars. The tool's original paths remain compatible through symlinks to the preserved source files. Retain these unique concepts until an explicit selection/retention decision; they are not disposable build output.

## Objects-only app-context follow-up

A separate reviewer checked the two new mockups against the current inventory screenshot and `PhoneBagItemDetail.swift`. The inventory has exactly four columns by seven rows and seven occupied slots; the summary matches. Chrome remains close to the actual app, and all five object silhouettes are uncropped and distinguishable. The stone emblem is the weakest at small scale because the engraving loses contrast.

The detail information and quantity overlay match the source structure. Generated serif styling for body/count differs from native system headline/body and monospaced-caption styles; spacing, navigation rendering and example quantities remain illustrative. These two images are 851 × 1849 and 851 × 1848, not full-resolution source screenshots or a native qualification run.
