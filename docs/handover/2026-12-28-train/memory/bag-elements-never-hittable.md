---
name: bag-elements-never-hittable
description: "Since the 4 Oct accessibility removal, isHittable is always false for bag slots, artwork and the grid; assert by tapping and checking the result instead"
metadata:
  node_type: memory
  type: project
  originSessionId: 7d78942f-b6ab-4b25-b8f1-da52ef906674
  modified: 2026-10-14T16:52:11.599Z
---

Since the accessibility removal (`dbeb4424`, 4 Oct 2026) the system hit test returns no element inside the iPhone bag grid, so `isHittable` is false for every slot, slot artwork (`phone.inventory.slot.N.content.*`), the coin pile and `phone.inventory.grid`, at launch and always. Taps still work (XCUITest taps by coordinate). Buttons such as `phone.inventory.menu.*` are unaffected.

**Why:** found 14 Oct 2026 (PR #394) when `testItemMenuRemainsAvailableInInventoryOnlyGrid` failed on master; the bisect showed it passing on `dbeb4424^`. Hours can go on chasing dismissal races or host load ([[uitest-shared-mac-load]]) when the check simply cannot pass.

**How to apply:** for non-button views in the bag (and likely other screens whose containers lost their combined accessibility element), assert behaviour (tap, then wait for the expected result) rather than `isHittable`. Never restore accessibility elements to make the check pass.
