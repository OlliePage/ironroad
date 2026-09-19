# Power and workout rewards — native review

19 September 2026 · `codex/power-forge-feedback` · roadmap `sh-power-forge-feedback`.

Ollie approved the recap, Power and final three-strike forge on 19 September
and requested implementation. The shipping SwiftUI flow visibly turns workout XP
into a realistic molten mass and strikes it three times into coins. This is
branch implementation, not a deployment or physical-device performance qualification.
Ollie subsequently requested a primary/ancillary split and weighted Power proposal.
The screenshots and current code still show the earlier equal mean; the proposed
70/30 group weighting, with Core ancillary and both cardio skills primary,
would change the sample to Power 19 → 21. Publication is
held while that proposal is discussed; forge and recap approval stand.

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
- Full `IronroadTests`: **86 XCTest tests and 340 Swift Testing tests passed** on the final integration run.
  Native captures, correction/legacy cases, receipt races, notifications and
  accessibility checks are included.
- After tightening the hammer arc, the affected feedback tests, native forge
  capture and player-paced XCUITest passed. A final three-strike run passed the native capture, five feedback tests and
  the player-paced XCUITest after installing the realistic molten atlas. The DEBUG motion-proof build passed separately; the final offscreen/background
  clock guard rebuild and all five feedback tests also passed.
- Release builds for both generic iOS Simulator and watchOS Simulator passed.
- Linux Swift 6.2.4: **2,347 tests / 278 suites passed**. The disposable QA
  container needed the repository's `qa` and notification fixtures plus real
  shallow Git metadata for the calibration CLI; setup failures are retained in
  `linux-fixture-setup.log`, `linux-provenance-setup.log` and
  `linux-ownership-setup.log`. No application assertion was weakened.
  Server Release compilation is running in task-owned container `ironroad-power-qa`
  (log `logs/linux-release.log`, scratch root above); inspect its exit and remove
  that disposable container after completion. This is a local build, not deploy.
- `python3 tools/art/validate_art.py` and `git diff --check` passed.
- Full Watch integration rerun: **96 tests / 10 suites passed**. The initial run
  exposed two existing inventory synchronization failures: a new bag was ignored
  when its accompanying energy snapshot was unchanged. Inventory can now advance
  its own revision within an exactly matching committed phone context. Unknown
  storage, old/foreign contexts and a pending newer connection remain blocked.
  Duplicate delivery is idempotent and offline moves survive restart.

Results/logs: `native-final.xcresult`, `forge-revision.xcresult`,
`forge-final.xcresult`, `forge-three-strikes.xcresult`, `phone-integration.xcresult`, `watch-integration.xcresult`, and `logs/` in the explicit scratch root.
Shipping deployment, sustained frame pacing, thermals and physical-device
haptic verification are separate from these simulator and test results.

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

The roadmap node remains active pending the primary/ancillary Power decision.
No PR publication or production rollout was performed.
