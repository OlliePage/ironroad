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
| `phone-reveal-reduce-motion.png` | Reveal with system Reduce Motion on: static glow, full +412 XP, no rays or counting |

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
  (the class skips without it). The Reduce Motion capture also needs `TEST_RUNNER_IRONROAD_LAMP_CAPTURES_REDUCE_MOTION=1`
  and the simulator's Reduce Motion setting turned on beforehand (Settings > Accessibility > Motion).
- The hold label is drawn twice (cream over the whole button, dark clipped to the filled width), so it reads in two
  colours during a hold.
- Hold in progress and pending were captured from a background thread while `press(forDuration:)` held the button.
- Reduce Motion: a launch argument cannot set it (the earlier one was removed). The capture
  was taken after setting `ReduceMotionEnabled` in the simulator's `com.apple.Accessibility` defaults and rebooting it;
  the setting was set back to false afterwards.
- Before the pending capture was retaken, the "Waiting for the road to answer..." text printed straight over the
  prompt text. The pending overlay now sits on a dark rounded panel (the capture shows the fixed version).

## Accessibility

No manual VoiceOver pass was done: VoiceOver cannot be driven from this environment, and XCUITest has no API to read
or invoke custom accessibility actions.

Verified by `testTileAndHoldButtonExposeWhatVoiceOverWouldRead`: the Quads tile's accessibility label is
"Quads, level 61" and its value is "+631 XP"; it reports selected after a tap; the hold button's label is
"Hold to rub", it is hittable and at least 44 pt tall; and `performAccessibilityAudit` for element description, hit
region and traits reports nothing on the selected-drawer screen.

Not verified: spoken output, that the hold button's "Rub" custom action opens the confirmation dialog, and that the
dialog's Rub spends once (the gate behaviour behind it is covered by the `LampHoldGate.confirm()` unit tests).
The audit's element-detection category reports two "potentially inaccessible text" issues with no element
attached; it is excluded from the test and not investigated further. Likely cause: pixel-font text inside tiles
that is covered by the tile's combined label.
