# Bag item menu, tap-to-unequip, two-handed shield slot (2026-09-22)

`equipment-two-handed-shield-blocked.png`: iPhone 17 Pro simulator, iOS 26.5,
Xcode 26.6, launched with `--ironroad-ui-smoke --ironroad-inventory-review
--ironroad-review-equipped --ironroad-demo-equipment`. The Ironbound Barbell is
worn; the shield slot is darkened (sampled tile face 44/44/40 against 80/79/74
for the body slot) with a bar across it.

Not captured: the bag context menu, because the review launch mode leaves the
bag empty and the live simulator panel needs `xcode-select` pointed at Xcode.
Owed: one tap-through on the simulator or device.

Tests: shared Swift suite 2,364 passed. iPhone target: 345 swift-testing tests
passed, 87 XCTest cases with one pre-existing intermittent failure
(`PhoneWorkoutPresentationTests.testFullScreenOutcomeKeepsForegroundReadsActive`,
passes and fails alone without this change; filed separately). watchOS
build-for-testing succeeded.
