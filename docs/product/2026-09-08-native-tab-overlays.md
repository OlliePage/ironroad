# Accepted tab overlays and parchment Map

Ollie accepted the navigation concept on 2026-09-08 and requested integration
into master and Xcode. This supersedes the old partial bottom tray and Map's
use as a dismissal button. The accepted visual and interactive references are
in `design/concepts/navigation/2026-09-08-tab-panels.md`.

## Native behaviour

Every tab opens a full-height, translucent panel between the two navigation
rails. A continuous rounded outline connects the panel to the actual button
bounds. Upper tabs reveal downward; lower tabs reveal upward. Opening and
closing take 450 ms. Text and artwork stay at their readable size; a reveal
mask supplies the motion. Switching destinations keeps the panel expanded.
An interrupted close can reverse, and an older completion cannot close the
new destination. Reduce Motion uses a 200 ms fade instead.

The selected tab, the 44-point close button or accessibility escape retracts
the panel. Closing restores accessibility focus to its source tab. The bare
journey has no selected tab. Its camera keeps the same framing underneath an
overlay, while covered world and fight controls cannot receive touches.
Destination trees remain mounted with independent navigation state. Settings
joins this host, retains its save/cancel controls and refreshes live data when
leaving; its explicit Cancel/Done closes and resets the form instance.
System permission requests and notification detail presentations retain their
existing platform presentation.

Skills fills its space with fifteen cells, in three columns and five rows.
The total-level footer retains a link to worn equipment. Accessibility text
uses two columns and taller rows, with scrolling. Inventory fills its space
with four columns and seven rows. Item art fits proportionally inside each
slot; tapping the existing server-backed weapon opens its live equip detail.
Smaller viewports scroll rather than flattening cells. Empty slots remain
empty; this change adds no inventory state or reward.

> **Since 29 December 2026 (`wd-route-map`)** the Map tab goes to the world itself, and the chart is
> opened from the 3D road alone. The painting, zoom, pan, Fit and You below are as they were.

Map opens the approved tea-stained Lowlands chart. The whole terrain fits on
first opening; zoom, pan, pinch, Fit, You and landmark inspection are native
controls. Its position and reveal radius come from the same region and
`avatarLegIndex` that the current journey uses. Only revealed route markers
are exposed; the initial chart shows the Gate, Banner, Hearth and Pedlar, not
a distant boss or treasure. The chart remembers its zoom, pan and inspected
landmark across tab switches. The terrain artwork is decorative cartography;
its node coordinates were measured against that artwork. Route and player
state stay in the existing model.

During fights, the upper rail still folds away, Map becomes Bag, and the
remaining lower controls stay reachable. A hidden source tab cannot leave its
panel hanging over a newly entered fight.

## Assets and scope

`Apps/iOS/WorldMapAssets.xcassets/WorldMapParchment.imageset` contains the
approved map as an iPhone-only asset. The original image and exact built-in
imagegen prompt remain under `design/concepts/navigation/`. No new generation
or changed artwork was required for native adoption. `project.yml` remains the
Xcode project source; `scripts/regenerate-project.sh` propagates new source,
asset and test membership.

Xcode regeneration also incorporates the existing Watch scheme normalization
from `codex/device-refresh-2026-09-08` (PR #49), with its five regression checks.
XcodeGen's target name and the actual Watch product name must agree, including
after Xcode opens the project. The separate device-refresh work remains in its
own PR.

The shell work is `sh-tab-overlays`; the concept is `sh-tab-panel-concept`.
The broader `wd-route-map` node still covers a chart generated from the future
region graph and its route-choice integration. The existing phone journey
currently displays the authored Lowlands and keeps its position in the shell;
this change does not implement the pending Move Point travel client, generate
regions, spend points or grant encounters. Map inspection never moves the
player. Scoring, server data and the Watch interface are unchanged.

## Verification

Validated on 2026-09-08 with Xcode 26.6, using a separate iPhone 17 Pro simulator
on iOS 26.5. The UI profile is isolated and shows an empty inventory and initial
levels; these captures do not claim to show the owner's live account.

- `./scripts/test.sh`: 1,816 tests in 205 suites passed after reconciling master.
- iPhone target: 119 unit tests and all 17 UI smoke tests passed. Two existing
  server-backed fight acceptance tests skipped because their fixture keys were
  not supplied. Navigation tests cover both rails, close/reopen, rapid reversal,
  retained skill detail, Map inspection and zoom retention, Settings save/cancel,
  covered world controls and the full Skills/Inventory grids.
- iPhone and Watch simulator builds pass; project regeneration is current after
  opening Xcode, including all five Watch scheme normalization tests.
- Native renders were inspected against the accepted concept:
  [Skills](../../design/concepts/navigation/2026-09-08-native-skills.png),
  [Inventory](../../design/concepts/navigation/2026-09-08-native-inventory.png),
  [Map](../../design/concepts/navigation/2026-09-08-native-map.png).

The reveal completion uses SwiftUI's
[animation completion API](https://developer.apple.com/documentation/swiftui/animationcompletioncriteria);
retained navigation uses the iOS 18+
[navigation container background](https://developer.apple.com/documentation/swiftui/view/containerbackground(_:for:)).
