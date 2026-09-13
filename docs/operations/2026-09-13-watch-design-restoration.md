# Watch honeycomb restoration and design audit

Ollie reported that the Watch showed a list instead of the accepted hexagon home
screen, then asked to reduce text size and implement the work preserved across
the Watch worktrees. The larger-text list was selected by app code, not required
by watchOS. The implementation was already present on master.

## Delivered behavior

The root `WatchWorkoutsRootScreen` is capped at Dynamic Type `.xLarge` in
`IronroadWatchApp`, before `.navigationDestination`. This retains the pannable
honeycomb and compact resource island when the inherited text size is larger.
Smaller settings remain smaller. The destinations, notification sheets and
system-wide Watch text setting retain their existing sizing behavior.

Home remains the central total-level hexagon. Inventory, Quests, Skills,
Adventure Log, Worn Equipment and Settings surround it; Results and Energy
extend the grid above and below. Native panning, recentring, exact hexagonal
hit regions and the existing routes remain intact.

## Worktree reconciliation

Inspected from fetched master `c2fdd8c` in the isolated worktree
`.claude/worktrees/watch-design-restoration`, branch `codex/watch-design-restoration`.
The original root checkout and its uncommitted files were not edited.

| Worktree/branch | Preserved contribution | Integration evidence |
|---|---|---|
| `codex/watch-visual-contract` | Revision 02 HTML master, art contracts and delivery plan | No design/work commits remain outside master. The master reproduces and all 20 reference hashes validate. |
| `codex/watch-progression-receipts` | Restored honeycomb, centring, materials and canonical receipt recovery | The restoration through `cb088b6` has patch-equivalent commits on master (`a1bbd36` for the honeycomb). Shared destination parity supersedes its older local setup and Journey routes. |
| `codex/watch-native-master` | Illustrated Home, equipment, inventory, resources, skills, history, quests, recovery, celebrations and Settings | Work commits merged through PR #62. No source/design commits remain outside master; later branch-only commits concern the roadmap. |
| `codex/watch-device-acceptance` | Physical test-host repair, installation evidence and permanent design index | Work commits merged through PR #64. No source/design commits remain outside master; later branch-only commits concern the roadmap. |

All three original illustration sources and all nine native exports retain their
recorded hashes. The heart exports moved from Watch-local assets into shared
assets with identical bytes. The honeycomb canvas and dashboard match the accepted
native branch. Later merged changes add Kinetics, the current inventory layout,
version identity and updater behavior; they are retained.

The authoritative design remains [the Watch master](../../design/concepts/watch/watch-master.html).
The [completion tracker](../product/2026-09-09-watch-native-implementation.md) keeps
its separately planned Today/week totals, progression-driven portraits and
next-unlock work visible. Those features were not completed code lost in a worktree.

## Verification

Verification and device-release evidence will be recorded here after the gates finish.
