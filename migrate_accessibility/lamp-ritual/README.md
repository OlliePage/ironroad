# Lamp ritual: accessibility work removed from Iron Road

Ironroad's rule of 4 October 2026 (top of `CLAUDE.md`) says the game carries no accessibility work, because players who need it get a separate app built around VoiceOver. This folder keeps everything the lamp ritual branch (`claude/lamp-ritual-design`) had added, so that app's team can pick it up. Swift is kept as `.swift.txt` so no build tool compiles it. Line numbers are those of the files at commit `b065b44f` (the merge of master, just before removal). "Removed in" is commit `37ea6866`.

Everything here is for the iPhone screen `Apps/iOS/LampRitual/` unless stated. The Watch lamp ritual was never built on this branch, so only its plan text carried accessibility ideas.

| Piece | What it did for the player | Where it lived | Screen | Kept in |
| --- | --- | --- | --- | --- |
| Accessible Rub alternative | Let a VoiceOver user spend a lamp without a one-second hold: the default activate action and a named "Rub" action opened a confirmation dialog whose Rub button called the hold gate's `confirm()`. | `PhoneLampRitualDrawer.swift` lines 14, 69-79 | Hold button in the drawer | `PhoneLampRitualDrawer.swift.txt` |
| Hold button element, label, hint, button trait | Read the hold control as one button, "Hold to rub", with a hint saying how many lamps on which skill. | `PhoneLampRitualDrawer.swift` 69-72 | Hold button | `PhoneLampRitualDrawer.swift.txt` |
| Hidden duplicate label | Stopped VoiceOver reading the two-colour label twice. | `PhoneLampRitualDrawer.swift` 17-22 | Hold button | `PhoneLampRitualDrawer.swift.txt` |
| Tile label, value, selected trait | Read each skill tile as "Quads, level 61", with the XP gain and level-up as its value, and announced selection. | `PhoneLampRitualTile.swift` 52-54 | Skill grid | `PhoneLampRitualTile.swift.txt` |
| Quantity chip selected trait | Announced which of x1/x2/x3 was chosen. | `PhoneLampRitualScreen.swift` 193 | Chooser | `PhoneLampRitualScreen.swift.txt` |
| Reveal element, label, button trait | Read the reveal as one tappable button ("Quads +412 XP") instead of its parts. | `PhoneLampRitualReveal.swift` 78-80 | Light reveal | `PhoneLampRitualReveal.swift.txt` |
| Reduce Motion path | For users with Reduce Motion: a static radial glow instead of rays and motes, the full XP shown at once instead of counting up, and a one-second reveal instead of two. | `PhoneLampRitualReveal.swift` 4-16, 44-45, 52, 65, 68, 85-86 | Light reveal | `PhoneLampRitualReveal.swift.txt` |
| Reduce Motion in the screen | No tilt of the lamp while holding, and a fade instead of a slide for the drawer. | `PhoneLampRitualScreen.swift` 13, 133, 150 | Chooser | `PhoneLampRitualScreen.swift.txt` |
| Container grouping | `.accessibilityElement(children: .contain)` on the screen, drawer, result and failure views so their children were reachable inside a named group. | `PhoneLampRitualScreen.swift` 53, `PhoneLampRitualDrawer.swift` 123, `PhoneLampRitualResult.swift` 42, `PhoneLampRitualFailure.swift` 33 | All four | Screen and Drawer files above; Result and Failure were the single line `.accessibilityElement(children: .contain)` before the identifier |
| Copy | The spoken strings: `accessibleRub`, `holdHint(quantity:skillName:)`, `accessibleConfirmTitle(quantity:skillName:)`, their `staticCopy` entries and their tests. | `Apps/Shared/Orchestration/LampRitualCopy.swift` 21, 26-28, 30-36; `Tests/IronroadAppOrchestrationTests/LampRitualCopyTests.swift` 67-72 | Hold button | `LampRitualCopy.swift.txt`, `LampRitualCopyTests.swift.txt` |
| Hold gate comment | Wording that named the accessible Rub as a user of `confirm()`. The function stays: the long-press gesture uses it. | `Apps/Shared/Orchestration/LampHoldGate.swift` 36-38 | Hold button | `LampHoldGate.swift.txt` |
| VoiceOver UI test | Checked the tile's label and value, selection, the hold button's label and size, and ran `performAccessibilityAudit`. | `Tests/iOSUITests/IronroadLampRitualTests.swift` 84-101 | Chooser, drawer | `IronroadLampRitualTests.swift.txt` |
| Reduce Motion capture test | Captured the reveal with the simulator's Reduce Motion on. | `Tests/iOSUITests/IronroadLampRitualCaptureTests.swift` 80-92 | Reveal | `IronroadLampRitualCaptureTests.swift.txt` |
| Spec, plans | Decision 7 (accessible alternative to holding; marked withdrawn, text kept in the spec), Reduce Motion and Accessibility acceptance bullet, Watch accessible previous/next, the plans' accessible-Rub, Reduce Motion, VoiceOver and larger-text steps. | `docs/superpowers/specs/2026-10-03-lamp-ritual-design.md`, `docs/superpowers/plans/2026-10-03-lamp-ritual-{phone,watch}.md`, `2026-10-04-lamp-ritual-visual-fidelity.md` | All | `spec-and-plan-excerpts.md` |
| Developer handoff section 6 | The design team's accessibility and motion requirements, plus four other lines in that file. | `design/concepts/items/2026-10-03-lamp-ritual/DEVELOPER-HANDOFF.md` section 6 | All | `DEVELOPER-HANDOFF-section-6.md` |
| Reduce Motion concept frame | The designed static reveal for Reduce Motion users. | `design/concepts/items/2026-10-03-lamp-ritual/lamp-ritual-iphone-4-reduce-motion.png` and `.prompt.txt` | Reveal | moved here as is |
| Reduce Motion native capture | The simulator capture of that reveal. | `design/reviews/2026-10-03-lamp-ritual-native/phone-reveal-reduce-motion.png` | Reveal | moved here as is |

Notes for the VoiceOver team:

- The hold gate, `LampHoldGate.confirm()`, still exists and latches like the timed hold, so a confirmation path that calls it spends exactly once.
- The audit excluded the element-detection category: it reported two "potentially inaccessible text" issues with no element attached, likely the pixel-font text inside tiles.
- No manual VoiceOver pass was ever done on this branch; the spoken output was never heard, and the custom Rub action's dialog was untested end to end.
- The concept board `lamp-ritual-board.png` and its `PROVENANCE.md` and `asset-manifest.json` entries still mention the Reduce Motion frame; the board image still contains its panel.
- Without the `.contain` grouping, an identifier on a plain container is pushed onto every child and replaces theirs, which broke the UI tests' lookups. The screen, drawer, reveal, result and failure identifiers now sit on an empty backdrop (`identifiedBackdrop` in `PhoneLampRitualStyle.swift`), and the hold button's identifier sits on its label. If the VoiceOver app restores grouping, it can return the identifiers to the containers.


## Concept render source still describing the Reduce Motion frame

`design/concepts/items/2026-10-03-lamp-ritual/source/render.cjs` (lines 37 and 47) and `source/asset-manifest.json` (entry `lamp-ritual-iphone-4-reduce-motion.png`) are the image agent's historical generation record and are left unchanged as provenance. The frame they describe now lives in this folder.
