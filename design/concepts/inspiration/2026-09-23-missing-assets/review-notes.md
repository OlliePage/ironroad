# Concept review — missing-asset inspiration

23 September 2026 · Separate visual reviewer · **No approval or production acceptance**

The reviewer originally inspected three full-resolution boards against the item, map and fight references. On 24 September Ollie rejected the fight composition and requested its removal. Only the reward and Lowlands boards remain below. This is concept-level feedback; native-camera rubric scores would be inappropriate for generated illustrations.

| Board | What works | What needs the next pass |
|---|---|---|
| Reward relics | All fifteen objects and labels are visible; bottle silhouettes are distinct. Worn leather, rope, muted glass and pixel texture fit the existing draught. Preservation B is closest to that exact material treatment. | Small cracks/pigments may merge at icon size. Ash Icon B/C sacrifice emblem clarity; compare those against A before selection. Preservation C's dark red conflicts with the intended green family. |
| Lowlands | Three distinct destinations; B has the clearest focal route. A/C share a warm, winding-path composition. | Distant horizons and lower camera angles drift from the approved elevated framing. Rebuild a B camera pilot with a closer crossing and larger landmark shapes before treating this as a runtime target. |

The author's preferences in the gallery are intentionally labelled as proposals. The critic's different preference for Preservation B and clearer Ash Icon A are useful selection tradeoffs, not grounds to silently choose for Ollie.

## Rejected fight composition

The retired Moor Bandit board had tight framing: the player's boot touched the edge in one panel, and the others cropped parts of the left silhouette. Ollie's rejection supersedes its earlier candidate discussion and recommendations. The PNG, prompt and verified matching compatibility symlink were removed; use [the approved fight scene](../../../style/fight.png) for all future fight work. [The retirement receipt](retirement-receipt.json) records exact removal evidence.

## Verification and boundaries

- Two retained boards, each 1536 × 1024, plus the two app-context PNGs below; decoded PNG headers, file hashes and prompt hashes match the manifest.
- Fifteen reward candidates and three Lowlands layouts remain proposed. No extra creature registrations or item mechanics.
- All referenced local gallery files are present; gallery has responsive layouts, text alternatives and no external script/font dependency.
- `python3 tools/art/validate_art.py` and roadmap page validation pass. No app code, asset catalogue or existing approved anchor changed.
- No human selection, isolated alpha exports, native camera proof, device profiling or production art acceptance has occurred for these boards.

The four retained images were generated with the built-in tool and remain on the SSD with exact prompt sidecars and compatibility symlinks. Their bytes and proposed status are unchanged. Retain those unique concepts until a separate explicit selection/retention decision; the fight-board removal does not authorize deleting other scenes.

## Objects-only app-context follow-up

A separate reviewer checked the two new mockups against the current inventory screenshot and `PhoneBagItemDetail.swift`. The inventory has exactly four columns by seven rows and seven occupied slots; the summary matches. Chrome remains close to the actual app, and all five object silhouettes are uncropped and distinguishable. The stone emblem is the weakest at small scale because the engraving loses contrast.

The detail information and quantity overlay match the source structure. Generated serif styling for body/count differs from native system headline/body and monospaced-caption styles; spacing, navigation rendering and example quantities remain illustrative. These two images are 851 × 1849 and 851 × 1848, not full-resolution source screenshots or a native qualification run.
