# Lamp ritual on iPhone: native simulator captures

Captured 2026-10-03 on the iPhone Air simulator (iOS 26.5) from the Debug build in lamp-ritual review mode
(`--ironroad-ui-smoke --ironroad-inventory-review --ironroad-lamp-ritual-review --ironroad-demo-inventory`),
driven by `Tests/iOSUITests/IronroadLampRitualCaptureTests.swift` and exported from the result bundle.
These are review evidence, not device acceptance. The review book is fake: Quads is level 61 in the
chooser preview (+631 XP) but the stubbed server reply says 412 XP and level 27 to 28.

| File | State |
| --- | --- |
| `phone-chooser.png` | Lesser Lamp, quantity x1, 18-skill grid, gold slice and level on every tile |
| `phone-drawer-selected.png` | Quads selected, drawer shows exact gain and Hold to rub; other tiles dimmed |
| `phone-hold-in-progress.png` | About 0.6 s into the hold: fill is half across the button, lamp glowing; the label reads cream over the dark track and dark over the gold fill |
| `phone-pending.png` | Hold completed, request in flight, "Waiting for the road to answer..." |
| `phone-reveal.png` | Light reveal with the XP counting up (captured mid-count, so it reads +41..) |
| `phone-result.png` | Quads level 28! with +412 XP, fresh bar, Rub another and Back to inventory |
| `phone-failure-check-result.png` | Reply lost: unconfirmed message and Check result |
| `phone-result-duplicate.png` | After Check result: "Your earlier rub had landed.", "Quads, now level 28", no celebration |

## Comparison with the board

The board is a concept render with illustrative numbers and was compared by eye. Differences that are intended: the
board lists skills in a mixed order (Chest, Back, Quads, Shoulders, Core, Flexibility ...), while the app keeps the
fixed spec grid order (Chest, Back, Shoulders, Biceps, Triceps, Forearms, Quads, Hamstrings, Glutes, Calves, Core,
Endurance, Conditioning, Flexibility, Prayer ...). The board's stone-wall texture is not implemented; the app uses its
plain ritual background. Every tile shows its gold slice marker on its level bar. The LEVEL UP badge on a tile is not
in these captures: in this demo data no skill's preview crosses a level (the board's Quads +412 XP does), and the
level-crossing result card is captured only through the stubbed reply. The result card also carries a congratulations
line the board omits.

## Method notes

- Regenerate with `TEST_RUNNER_IRONROAD_LAMP_CAPTURES=1 xcodebuild test ... -only-testing:IronroadUITests/IronroadLampRitualCaptureTests`
  (the class skips without it).
- The hold label is drawn twice (cream over the whole button, dark clipped to the filled width), so it reads in two
  colours during a hold.
- Hold in progress and pending were captured from a background thread while `press(forDuration:)` held the button.
- Before the pending capture was retaken, the "Waiting for the road to answer..." text printed straight over the
  prompt text. The pending overlay now sits on a dark rounded panel (the capture shows the fixed version).

The Reduce Motion reveal capture, its method notes and the VoiceOver verification notes were removed under the
4 October 2026 no-accessibility rule. They are kept in `migrate_accessibility/lamp-ritual/`.
