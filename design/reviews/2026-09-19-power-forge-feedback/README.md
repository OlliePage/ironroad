# Power and workout rewards — native review

19 September 2026 · `codex/power-forge-feedback` · roadmap `sh-power-forge-feedback`.

Ollie approved the new recap and Power design. The first restrained ember/coin
forge was underwhelming; the current revision visibly turns workout XP into a
realistic molten mass and strikes it three times into coins. The forge revision is a review candidate,
not a deployment or a claim of physical-device performance qualification.

Open `index.html` through a local server. The gallery includes native captures
for Ready, XP gathering, hammer wind-up/contact, minted coins, skill reward cards,
whole-number XP and accessibility text. `forge-three-strikes.mp4` records the real SwiftUI
forge using the isolated DEBUG motion proof. `forge-three-strikes-closeup.mp4` crops
the same recording around the XP, anvil and forge caption for the gallery. The proof advances its review clock;
the shipping flow holds each stage for the player's Forge / Collect / View rewards
action. An XCUITest separately verifies those held stages and navigation.

## Behaviour and design

- Power is the rounded average of all 15 skills: total 280 becomes Power 19.
  Missing skills count as one; inputs clamp to 1–99. Combat HP keeps its previous
  weighted input. No rescoring, XP rounding in storage, wallet or decay changes.
- Stored receipt snapshots remain authoritative. XP rounds only for display.
  Skill gains have icon cards; the detailed signed ledger is expandable.
- Finite XP streams build a textured mass on the anvil. Three anticipatory hammer
  lifts, accelerating strikes, local sparks and recoil progressively produce a
  flattened puck, round blank and stamped coins. Each shape holds between hits.
  The molten artwork is a generated transparent atlas, with its exact prompt
  and provenance in `design/concepts/kinetics/runtime/README.md`. The hammer, shadow and molten mass share coordinates.
  A light haptic marks contact. Rendering never mutates the wallet.
- Effects stay inside the stage, stop after settling, and pause offscreen or in
  the background. Reduce Motion and accessibility text get static scrollable
  rewards. No endless strike loop, screen shake, full-screen flash or flying coins.
- Existing `fitness` identifiers remain compatible; current UI/new notification
  copy says Power. Old stored notification bodies remain unchanged. Old cached
  Fitness complication numbers are not relabelled as Power while offline.

## Evidence

Toolchain: Xcode 27.0 (27A266a), Apple Swift 6.4. iPhone 17 Pro simulator / iOS
26.5. Watch Series 11 46 mm simulator / watchOS 26.5. Explicit build/cache paths
are under the repository's `.git/power-forge-feedback` scratch directory; the
Swift package scratch directory is this worktree's `.build` (laptop exception).

- `./scripts/test.sh --scratch-path <worktree>/.build --cache-path <scratch>/swift-cache`:
  **2,347 tests / 278 suites passed**. Final focused Power/guide/immutable notice
  verification: **24 tests / 3 suites passed**.
- Full `IronroadTests`: **86 XCTest tests and 337 Swift Testing tests passed**.
  Native captures, correction/legacy cases, receipt races, notifications and
  accessibility checks are included.
- After tightening the hammer arc, the affected feedback tests, native forge
  capture and player-paced XCUITest passed. A final three-strike run passed the native capture, five feedback tests and
  the player-paced XCUITest after installing the realistic molten atlas. The DEBUG motion-proof build passed separately; the final offscreen/background
  clock guard rebuild and all five feedback tests also passed.
- `python3 tools/art/validate_art.py` and `git diff --check` passed.
- Full Watch run: **94 of 96 tests passed**. Two existing inventory synchronization
  tests fail (five assertions):
  `WatchInventorySyncTests.offlineMovesSurviveReplayAndRestartButNeverCrossConnectionEpochs`
  and `phoneWinsConcurrentRevisionAndDuplicateDeliveryDoesNotPublishAgain`.
  The unchanged connection adapter gates inventory on a recovery snapshot update,
  so duplicate snapshots do not reach inventory handling. Those source/test files
  match the branch base. This is outside the Power/forge change; no replay or
  connection-security behaviour was changed to hide the failures. The affected
  complication and outcome suites passed; a final complication rerun including
  legacy JSON decoding passed all 15 tests. Full Watch qualification remains open.

Results/logs: `native-final.xcresult`, `forge-revision.xcresult`,
`forge-final.xcresult`, `forge-three-strikes.xcresult`, `watch.xcresult`, and `logs/` in the explicit scratch root.
No claim of a completely green Watch suite, shipping deployment, sustained frame
pacing, thermals or physical-device haptic verification is made.

The review fixture uses the supplied before/after skill levels (252 → 280) and
workout XP, producing Power 17 → 19, 12 forged coins and balance 31. It is isolated
from live server data. Original screenshots remain untouched.

## Reproduce the motion proof

Build the Debug simulator app, then launch its isolated proof with:

```
--ironroad-ui-smoke --ironroad-demo-forge --ironroad-forge-motion-proof
```

Omit the last flag to exercise the real player-paced controls. For native fixed
frames use `--ironroad-forge-time` at 0, 4.4, 5.75, 6.18, 6.8, 8.0, 8.54, 9.8 and 10.55 seconds.
All proof routing is DEBUG-only.

The roadmap node remains active for forge review and the open full-Watch
qualification noted above. No production rollout was performed.
