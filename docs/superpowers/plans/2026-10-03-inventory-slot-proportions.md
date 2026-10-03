# Items fill their inventory slots evenly

Status: proposed; no implementation or device verification claimed yet.
App: Iron Road, App Store Connect app 6817876444, bundle `uk.co.ollie.ironroad`; inspected source: `master` at `1aca6919` (2 October 2026).
Roadmap node: `it-slot-art-proportions`.
Related PRs: none fix this. #233 drew phone bag stacks on the Watch, and the four lamp grades got their deliberately different sizes in commit `5d5fce4c` (27 September); this plan keeps that reveal art unchanged.

## Evidence

Submission marker: `testflight:local-apple:6817876444:AKCHW1SdAL6IHl9Ve5JJA_0`.
Evidence content hash: `7ce0b57f97a6ec5958877706b4e3890b40d1367ea22a0088a67ae678d8fc8f40` (SHA-256 of the canonical JSON of the submission's attributes, build identity and attachment hashes, as computed by the testflight-feedback collector).
Build 3554 (uploaded 30 September), iPhone on iOS 27.0.1, reported 1 October 2026, iPhone inventory grid.
Observed: the tester says the item renders too small within the space the inventory slot allows. The screenshot shows a Lesser Lamp occupying roughly the middle third of a slot's width and less of its height.
Owner decision (3 October 2026): every item, not only the lamp, should be properly proportioned in its inventory slot.
Reproduction: not yet reproduced in the simulator; the cause below is established from the source and the asset files.
Private evidence: the raw report and screenshot stay in the owner's private TestFlight evidence folder (testflight-feedback run of 3 October 2026) and are not committed here.

## Investigation

Slots draw the whole source picture, transparent margins included, scaled to fit with a fixed 7-point inset:

- `Apps/iOS/PhoneInventoryScreen.swift:278` bag stacks through `PhoneBagItemArt`, which wraps `ItemArtwork` (`Apps/Shared/ItemArtwork.swift:61`).
- `Apps/iOS/PhoneInventoryScreen.swift:280` clue scrolls through `PhoneClueScrollArt`.
- `Apps/iOS/PhoneInventoryScreen.swift:283` equipment through `Image(item.item.assetName)`.
- `Apps/iOS/PhoneInventoryScreen.swift:187-205` the overflow list, at 48 points.
- `Apps/watchOS/WatchEquipmentScreens.swift:331` `WatchInventoryCell`, through `WatchMasterIcon` with the cropped `…Icon` sets.

For lamps, `ItemArtworkAsset` maps `lamp_*` to the full Roadwarden reveal pictures. Those pictures share a 1254-pixel canvas and use different amounts of empty space on purpose, so the grades look different in size during the reveal. Measured with an alpha threshold of 16/255, here is how much of its own canvas each slot picture's longest side fills:

| Picture | Longest side fills |
|---|---|
| RoadwardenLampLesser | 59% (59% × 35%) |
| RoadwardenLampStandard | 75% |
| Armoury `Item_*` (seven pictures) | 76% |
| Watch lamp and boots icons | 76–83% |
| NavQuests (clue scroll) | 87% |
| RoadwardenLampRadiant | 88% |
| RoadwardenLampGreater | 92% |
| RoadwardenBoots | 93% |
| EquipmentIronboundBarbell | 93% |

The same slot therefore shows items at anything from about 59% to 94% of its usable space. Padding cannot fix this, because the uneven part is inside the pictures.

## Proposed change

1. Add `Apps/Shared/ItemSlotArtwork.swift`, built into both apps. It should hold:
   - A pure function that returns the visible-content rectangle of a `CGImage` (the bounding box of pixels whose alpha is above 16/255), returning the full rectangle for an image with no visible pixels.
   - A small per-asset-name cache, so each picture is measured once per launch.
   - A SwiftUI view, `ItemSlotArtwork(assetName:)`, that crops the picture to that rectangle and draws it scaled to fit, centred, with one uniform inset. Every item's longer visible side then meets the same inner edge of the slot. The view keeps the caller's interpolation choice (equipment uses `.none`) and stays hidden from accessibility, as `ItemArtwork` is today; the slot already carries the label.
2. Give `ItemArtwork` a slot presentation (for example `ItemArtwork(itemID:, fit: .slot)`) that uses `ItemSlotArtwork` when a picture exists. Missing pictures keep the current bronze box fallback, which a separate artwork issue covers.
3. Use the slot presentation for every inventory surface listed above: phone bag stacks, clue scrolls, equipment, the overflow list, and the Watch inventory cell. Leave the reward reveal, diary chest, equipment discovery and item detail screens unchanged, so the lamp grades keep their reveal sizes there.
4. Set one inset for the phone grid and one for the Watch cell so that the visible item spans about 80% of the slot's shorter side. The Kinetics pouch keeps its own `artScale`.
5. Add one line to `Apps/Shared/releases.json` for 3 October 2026: "Items now fill their inventory slots evenly instead of some looking tiny."

## Acceptance

- Unit tests in `AppsTests/Shared` for the content-rectangle function, using synthetic images: an off-centre opaque block, a fully transparent image and a fully opaque image. Each test must be able to fail if the bounds are wrong.
- `./scripts/test.sh` passes, as do the iPhone and Watch builds and their existing UI tests.
- Simulator screenshot of the iPhone inventory holding a Lesser Lamp, a Greater Lamp, an Armoury item, the Ironbound Barbell and a clue scroll. In every slot, each item's longer visible side measures within ±5% of the others. The screenshot is attached to the pull request.
- The equivalent check on the Watch simulator inventory grid.
- The reward reveal still shows the four lamp grades at their distinct sizes.
- Pending, and not claimable from the simulator: the owner confirms on the iPhone in a TestFlight build after 3554 that the lamp no longer looks too small.

## Open questions

- The lamp grades will no longer differ in size inside slots, only in colour and shape. This follows the owner's instruction that every item be properly proportioned. If grade size should still show in the inventory, it can be added back later as a deliberate scale per grade.
