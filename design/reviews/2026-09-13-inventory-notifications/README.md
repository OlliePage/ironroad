# Native inventory and notifications qualification

Source branch: `codex/inventory-notifications-release`.

Implements the [approved amendment](../../../docs/product/2026-09-13-inventory-notifications.md)
and [reviewed visual prototype](../../concepts/inventory-notifications/review.html).
All five new coin/pouch assets are exact copies of the approved RGBA artwork.

## Verification

- Complete portable suite: 2,099 tests in 241 suites; inventory-specific tests
  cover moves, swaps, reconstruction, equipment removal/return, zero balance,
  the six artwork boundaries, and Int64 maximum formatting.
- Both iPhone and embedded Watch compile successfully through the iOS scheme.
- Signed native focused qualification: 25 presentation tests, 18 archive,
  connection and refresh tests, and two UI tests pass in
  `/tmp/ironroad-inventory-refined.xcresult`.
- Final visual/touch adjustments pass the notification presentation test and
  both UI tests in `/tmp/ironroad-inventory-final-ui.xcresult`.
- All four archive durability tests pass in
  `/tmp/ironroad-inventory-durability.xcresult`, including a blocked history
  directory: the receipt is not acknowledged until history can be saved.
- The initial full native run caught old presentation expectations, an
  accessibility identifier propagation bug, and a transient fixture scheduler
  timeout. Updated presentation checks, explicit accessibility containers, and
  the unchanged scheduler test all pass on the focused rerun.

The UI test performs a native hold/drag, terminates and relaunches the app,
changes the balance from 8 to 60, and verifies that the currency remains in
its chosen slot. It also verifies equipped gear is absent, the bell opens and
closes, the bell exists on Home and Log only, and Map remains left of Home.
All screenshots and tests use isolated sample data.

![Inventory](inventory.png)
![Empty notification tray](notifications-empty.png)
![Received notification](notifications-received.png)

The live roadmap artifact tool is unavailable in this session. Roadmap writes
are published through the standard master/page-mirror script; the separate
Claude artifact cannot be refreshed here.

The full native regression suite also passes after merging current master:
75 XCTest cases and 297 Swift Testing cases in 40 suites, recorded in `/tmp/ironroad-inventory-all-native.xcresult`. The [physical release record](../../../docs/operations/2026-09-13-inventory-notifications-release.md)
confirms iPhone 0.1.0 (1261); Watch installation remains pending.
