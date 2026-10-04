# Lamp ritual on iPhone: native simulator captures

Recaptured 2026-10-04 after the visual fidelity rework (tasks R1 to R4), on the iPhone Air simulator (iOS 26.5),
from the Debug build in lamp-ritual review mode
(`--ironroad-ui-smoke --ironroad-inventory-review --ironroad-lamp-ritual-review --ironroad-demo-inventory`),
driven by `Tests/iOSUITests/IronroadLampRitualCaptureTests.swift`. These are review evidence, not device acceptance.

`comparison.png` places each approved iPhone frame (`design/concepts/items/2026-10-03-lamp-ritual/lamp-ritual-iphone-{2..6}-*.png`)
beside its native capture, labelled Approved and Built.

## Review data

The review mode is a fake server. Its skill levels follow the render's illustrative numbers (Chest 23, Back 31, Quads 27
at 98.5% and so on; `PreviewSkillState.lampRitualReviewSkills`). Its spend reply is priced by the real lamp rule
(`LampSpend.spend`) from those same levels, so the drawer's preview, the reveal, the result and the refreshed bar all
agree. Its rubs are taken off the review bag and added to the review levels, so the result says "2 left" and shows the
new level's bar. With `IRONROAD_LAMP_REVIEW_LOSE_FIRST_REPLY=1` the first spend lands but its reply is lost; Check result
then gets the stored reply back flagged duplicate.

| File | State |
| --- | --- |
| `phone-chooser.png` | Lesser Lamp, x1, skill grid on the stone plate, LEVEL UP on Quads |
| `phone-drawer-selected.png` | Quads chosen, other tiles in its row dimmed, drawer with the exact gain and Hold to rub |
| `phone-hold-in-progress.png` | About 0.6 s into the hold: gold fill part way across, lamp tipped and brighter |
| `phone-pending.png` | Hold completed, request in flight: framed panel with "Waiting for the road to answer..." over the dimmed grid, drawer closed (recaptured 2026-10-04, the 1.5 s shot) |
| `phone-reveal.png` | The light reveal after the count-up: +22 XP, Quads card with the drawer's bar |
| `phone-result.png` | Quads level 28!, +22 XP, level 28 bar in its panel, Rub another (2 left), Back to inventory |
| `phone-failure-check-result.png` | Reply lost: the message in frame 6's bordered box and Check result as the primary button |
| `phone-result-duplicate.png` | After Check result: "Your earlier rub had landed.", "Quads, now level 28", no celebration |

A checked rub that comes back as a duplicate skips the reveal (`LampRitualFlow`), so there is no duplicate reveal
capture. A checked rub that does reveal shows its card without a bar, because no preview exists for it.

## Remaining differences from the approved frames

| Frame | Difference | Reason |
| --- | --- | --- |
| All | Status bar shows the simulator's clock and signal, not 9:41 | Device |
| All | Native capture is 1260 x 2736 (iPhone Air, 420 x 912 pt); the render is 402 x 874 pt | Device size; layout is scaled, not pixel-identical |
| 2 Choose | Tiles run Chest, Back, Shoulders, Biceps ... rather than the render's Chest, Back, Quads, Shoulders ... | Spec override: the grid keeps `Skill.allCases` order |
| 2, 3, 4, 5 | +22 XP where the render shows +412 XP | Demo data: the render's numbers are illustrative; one Lesser Lamp pays 2% of level 27's cost under the real rule |
| 3 Hold | The chosen row is Quads, Hamstrings, Glutes, not Chest, Back, Quads | Same spec grid order |
| 4 Light | Dark XP ink with a white-gold halo instead of cream | Accepted legibility change from the first build |
| 4 Light | No Done button during the reveal | Accepted legibility change: Done is hidden while the light plays |
| 5 Result | Congratulations line under the level panel | Kept from the iPhone spec; the render omits it |
| 6 Edge | The lamp stands where the render shows a small-gain result (Flexibility +2 XP) | The failure screen has no outcome to show; the render combines a small gain with an error to show both styles |
| 6 Edge | Message reads "The earlier rub is not confirmed..." and the button is Check result | Spec copy for a lost reply; the render shows the "not sent" message with Rub another |

## Regenerating

```sh
S=<scratch dir>
TEST_RUNNER_IRONROAD_LAMP_CAPTURES=1 xcodebuild test -project Ironroad.xcodeproj -scheme Ironroad \
  -destination "id=<iPhone Air simulator>" -derivedDataPath $S/DerivedData CODE_SIGNING_ALLOWED=NO \
  -only-testing:IronroadUITests/IronroadLampRitualCaptureTests -resultBundlePath $S/cap.xcresult
xcrun xcresulttool export attachments --path $S/cap.xcresult --output-path $S/attachments
```

The class skips unless `TEST_RUNNER_IRONROAD_LAMP_CAPTURES=1` is set. Each attachment's `suggestedHumanReadableName` in
`$S/attachments/manifest.json` starts with the file name above. Hold in progress, pending and the reveal are taken
from a background thread at fixed times after the press starts (0.6 s; 1.2 and 1.5 s for pending; 3.5, 3.65 and 3.8 s
for the reveal), so a slow simulator can shift them. The review reply waits 900 ms so the pending panel stays up from
about 1.0 s to 1.9 s; the first run with a 400 ms reply missed it. `phone-pending.png` is the 1.5 s shot
(`phone-pending-at-1500ms`); at 1.2 s the panel is up but the drawer is still closing. The reveal is taken three times
because one run caught the last digit mid-roll. `phone-reveal.png` was kept from the earlier run with the 400 ms reply
(its 3.15 s shot); with the 900 ms reply the same settled frame is the 3.65 s shot. Run the captures on a simulator no other
session is driving: a shared simulator made the inventory menu miss its tap. `comparison.png` is built with Python and Pillow: each approved frame and capture scaled to 1000 px high,
side by side, five pairs on one sheet.

The Reduce Motion reveal capture, its method notes and the VoiceOver verification notes were removed under the
4 October 2026 no-accessibility rule. They are kept in `migrate_accessibility/lamp-ritual/`.
