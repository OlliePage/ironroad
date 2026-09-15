# Inventory and notification release — September 13, 2026

Both physical devices are installed and independently verified at **0.1.0 (1268)**,
source **`4c8169ea4f437331ad24b603b52f86248ee14740`**. Ollie's own `make update`
completed for both devices and Apple accepted both update notices. The receipt is
`.git/ironroad-updates/runs/20260913T124436Z-0dc05545/receipt.json`.

The earlier iPhone-only installation was **0.1.0 (1261)**,
source **`bbef2cb5cef12de9cadb9655211666817e6437d8`**. PR
[#76](https://github.com/OlliePage/ironroad/pull/76) merged the native change at
`45e5d83`; subsequent roadmap-only commits form the installed source.

The signed build includes the approved six coin stages, draggable 28-slot
inventory, equipped items outside the bag, compact currency amounts, and the
persistent top-right notification panel on Home and Log. Full starts at 60 and
overflowing at 250. The [product amendment](../product/2026-09-13-inventory-notifications.md)
records the exact interaction and Watch compatibility contract.

## Qualification

- The complete portable suite passes **2,099 tests in 241 suites**, including a
  post-merge run (`/tmp/ironroad-inventory-postmerge-swift.log`).
- The complete signed iPhone regression passes **75 XCTest cases and 297 Swift
  Testing cases in 40 suites** (`/tmp/ironroad-inventory-all-native.xcresult`).
- Both native hold/drag and navigation/bell UI tests pass. The drag test verifies
  the chosen slot after terminating/relaunching and changing the balance from
  eight loose coins to a full pouch. The notification presentation and four
  archive persistence/failure-recovery tests also pass.
- Independent Watch Simulator compilation, final iPhone compilation, pinned
  project generation, physical bundle signatures, embedded Watch/extension
  versions, source stamps, and development APNs metadata checks pass.
- [Simulator captures and detailed evidence](../../design/reviews/2026-09-13-inventory-notifications/README.md)
  use isolated fixtures. No live workout/equipment/currency mutation was used
  for verification.

## Installation evidence

The ordinary pair preflight could not qualify the Watch: its actual device
properties reported `developerModeStatus: unknown` and `ddiServicesAvailable:
false`. This is not evidence that Ollie switched Developer Mode off.

The standard updater therefore built and audited merged master using
`python3 scripts/update_apps.py --background --build-only`. A local runner reused
its unchanged `Updater.install_pair`, installed-version query, signature audit,
lock and notification ledger for the verified available iPhone. It retained the
Watch as pending instead of bypassing its developer-connection guard.

The first iPhone pre-install version query hit Apple's CoreDevice streaming
error before any install. Retrying the same audited build succeeded:

- The iPhone's installed-app query reports bundle `uk.co.ollie.ironroad`, version
  `0.1.0`, build `1261`.
- Apple accepted the native version-update notice.
- No process launch, uninstall, app-data reset, credential replacement or server
  deployment was performed. Fly remains on the existing compatible release.

The complete build, install, after-query and notice receipt is retained at:

`.git/ironroad-updates/runs/20260913T122527Z-da626527/receipt.json`

The same directory contains `update.log`, `iOS-install.json`, `iOS-after.json`
and the narrowly scoped installation runner. That earlier run left the Watch pending;
the later ordinary pair update recorded above completed both devices.

## Watch status

The Watch's developer connection recovered. The latest ordinary updater run
installed and independently verified the Watch at **0.1.0 (1268)**, alongside
the iPhone, with an accepted native update notice for each. Physical drag/mirror
interaction remains separate from installed-version verification.

The new Watch code mirrors the phone's inventory arrangement without permitting
Watch rearrangement, uses the same currency stages and formatting, and removes
equipped gear from its inventory. Shared server balances and equipment rules are
unchanged. Explicit notification read/clear actions can update shared delivery
acknowledgements and therefore the Watch's unread result count; workout history
and rewards remain intact.
