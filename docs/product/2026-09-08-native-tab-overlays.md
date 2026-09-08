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

Validation and simulator captures are recorded with the release after the
native checks complete. The reveal completion uses SwiftUI's
[animation completion API](https://developer.apple.com/documentation/swiftui/animationcompletioncriteria);
retained navigation uses the iOS 18+
[navigation container background](https://developer.apple.com/documentation/swiftui/view/containerbackground(_:for:)).
