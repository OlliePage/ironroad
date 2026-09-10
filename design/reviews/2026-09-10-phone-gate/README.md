# Closed gate and connected phone frame — release candidate

Implements the [approved concept](../../concepts/closed-gate/README.md).
Roadmap: `sh-phone-gate-release`. The iPhone workout release shows a text-free
closed gate instead of a playable-looking world. Map returns to the gate;
Skills, Quests, Inventory, Equipment, Home, Log and Settings keep existing
panels. No workout, XP, Kinetics or server data is changed.

The single bounded shell joins four-cell navigation slabs to the central well
with 4-point bronze side rails. Safe areas remain plain. The artwork dims behind
open panels; clipping contains the retained panel selection outline inside the
frame. VoiceOver identifies the closed world without a repeated visual plaque.
Old map/fight demos require explicit DEBUG-only world-preview arguments and
remain absent from the Release root regardless of launch arguments.

## Verification

- Signed Debug Simulator build passed.
- Initial focused UI run: 8 tests passed, zero failures (new closed-gate tests,
  primary/retained navigation and existing workout-loop tests).
- Two closed-gate tests passed again after correcting safe-area background bleed.
- Visual review identified a protruding Skills outline and excessive gate detail
  behind panels; clipping and background dimming address those findings.
- Signed Release Simulator build passed again after the final visual fixes.
- Main screenshots are native iPhone 17 Pro captures from UI-test attachments.
  `gate-small.png` records the native iPhone 17e fit check. These are app renders,
  not generated mockups. Empty progress/offline state belongs to isolated smoke
  fixtures, not the player's data.
- The unchanged whole-repository art validator still reports 16 pre-existing
  navigation/Watch provenance and AD-010–012 status-format issues; see
  `art-validator.txt`. New concept sidecars and decision rows were checked.
- No physical device update, server deployment or merge is claimed.

## Captures

![Gate](closed-gate.png)
![Skills](skills-over-gate.png)
![Smaller phone](gate-small.png)

Other retained-panel captures: `home.png`, `inventory.png`,
`worn-equipment.png`, `adventure-log.png`, `settings.png`.

## Final review checkpoint

The post-review closed-gate tests passed: **2 tests, zero failures**. The
independent [visual review](critique.md) passed on both phone sizes and the
Skills overlay after the two fixes. The gate remains unchanged when uncovered.
