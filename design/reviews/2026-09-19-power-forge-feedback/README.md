# Power and workout rewards — native review

19 September 2026 · `codex/power-forge-feedback` · roadmap `sh-power-forge-feedback`.

Ollie approved the recap and three-strike forge, then approved the corrected
primary/ancillary split and 70/30 Power formula. The shipping SwiftUI flow turns
workout XP into molten metal, progressively forges coins, and celebrates individual
skill gains. This record qualifies the implementation, not a deployment or physical-device
performance qualification.

Open `index.html` through a local server. The gallery includes native captures
for Ready, XP gathering, hammer wind-up/contact, minted coins, skill reward cards,
whole-number XP and the original Skills grid with Power 21. Skills captures use
the shipping component in an isolated native review host; the other screens use
the shipping receipt flow. `forge-three-strikes.mp4` records the real SwiftUI
forge using its isolated DEBUG motion proof. The close-up video crops that same
recording. The proof advances its review clock; the shipping flow holds each
stage for the player's Forge / Collect / View rewards action. XCUITest verifies
those held stages and navigation.

## Behaviour and design

- Power is `round(0.70 × primary mean + 0.30 × ancillary mean)`. Primary: Chest,
  Back, Quads, Hamstrings, Glutes, Endurance, Conditioning. Ancillary: Shoulders,
  Biceps, Triceps, Forearms, Calves, Core, Flexibility, Prayer. Missing skills
  count as one; inputs clamp to 1–99; round once. The supplied total-280 profile
  becomes Power 21. The workout's recorded levels produce Power 19 → 21.
- The Skills tabs keep their original layout, tile sizes, fixed order and scroll
  behaviour on phone and Watch. Ollie explicitly rejected the visible regrouping
  before merge: no Primary/Ancillary headings or contribution percentages appear
  there. The phone headline and its accessibility hint say Power. Weighting remains
  in the shared calculation and its Wiki explanation.
- Combat HP keeps its previous weighted input. There is no combat rebalance,
  rescoring, XP rounding in storage, wallet or decay change. The group roles for
  future combat are recorded in the product amendment.
- Stored receipt snapshots remain authoritative. XP rounds only for display.
  Skill gains have icon cards; the detailed signed ledger is expandable.
- Finite XP streams build a textured mass on the anvil. Three anticipatory hammer
  lifts, accelerating strikes, local sparks and recoil progressively produce a
  flattened puck, round blank and stamped coins. Each shape holds between hits.
  The generated transparent atlas has its prompt and provenance in
  `design/concepts/kinetics/runtime/README.md`. Hammer, shadow and metal share
  coordinates. A light haptic marks contact. Rendering never mutates the wallet.
- Effects stay inside the stage, stop after settling, and pause offscreen or in
  the background. Reduce Motion and accessibility text get static scrollable
  rewards. No endless strike loop, screen shake, full-screen flash or flying coins.
- Existing `fitness` identifiers remain compatible; UI and new notification copy
  say Power. Old stored notification bodies remain unchanged. Formula version 2
  rejects old headline-only complication caches instead of mislabelling them;
  full skill caches can recompute weighted Power while offline.

## Evidence

Toolchain: Xcode 27.0 (27A266a), Apple Swift 6.4. iPhone 17 Pro simulator / iOS
26.5. Watch Series 11 46 mm simulator / watchOS 26.5. Explicit build/cache paths
are under `/Users/ollie/Developer/ironroad/.git/power-forge-feedback`; the portable
Swift scratch directory is this worktree's `.build` (laptop exception).

- macOS: **2,348 tests / 278 suites passed** with `scripts/test.sh` and explicit
  scratch/cache paths (`logs/weighted-core-final.log`).
- Linux Swift 6.2.4: **2,348 tests / 278 suites passed**, and the server Release
  build passed (`logs/linux-tests.log`, `logs/linux-release.log`). The task-owned
  `ironroad-power-qa` container exited 0 and was removed. Its initial fixture/Git
  metadata setup failures remain in the scratch logs; no application assertion
  was weakened to resolve them.
- The full weighted iOS run exercised **87 XCTest and 340 Swift Testing tests**.
  It caught the new scroll/navigation geometry issues and stale old-formula
  expectations. After correcting these, **14 affected XCTest, 14 sequence tests
  and 2 UI navigation tests passed** in `weighted-phone-corrections.xcresult`.
  The full run's three-strike player-paced forge UI test also passed. The final
  accessibility layout, refresh geometry and navigation checks also passed
  (2 XCTest plus 1 UI test in `weighted-layout.xcresult`).
- Weighted Watch integration: **96 tests / 10 suites passed**
  (`weighted-watch.xcresult` and `weighted-watch-layout.xcresult`).
  Both simulator Release builds passed before the requested Skills presentation
  revert. Final restored-layout results are recorded below.
- `python3 tools/art/validate_art.py` and `git diff --check` pass.
- The initial full Watch run exposed two existing inventory sync failures: a new
  bag was ignored when its energy snapshot was unchanged. Inventory can now
  advance independently within an exactly matching committed phone context.
  Unknown storage, old/foreign contexts and pending newer connections remain
  blocked. Ownership/replay and duplicate-delivery tests cover the correction.

Other retained results include `weighted-phone-final.xcresult`,
`forge-three-strikes.xcresult`, `phone-integration.xcresult` and
`watch-integration.xcresult`. Sustained frame pacing, thermals and physical-device
haptics are separate from these simulator and automated results.

The review fixture uses the supplied before/after skill levels (252 → 280) and
workout XP, producing Power 19 → 21, 12 forged coins and balance 31. It is isolated
from live server data. Original screenshots remain untouched.

## Reproduce the motion proof

Build the Debug simulator app, then launch its isolated proof with:

```
--ironroad-ui-smoke --ironroad-demo-forge --ironroad-forge-motion-proof
```

Omit the last flag to exercise the real player-paced controls. For native fixed
frames use `--ironroad-forge-time` at 0, 4.4, 5.75, 6.18, 6.8, 8.0, 8.54, 9.8 and
10.55 seconds. All proof routing is DEBUG-only.

Server deployment is needed for future weighted Power notifications. Updated
clients derive Power from existing skill snapshots. No production rollout or
physical-device installation is included in this review.

## Original Skills restoration before merge

Ollie clarified that the visible Skills redesign was not approved. Both grid
implementations were restored from master; their only remaining differences are
the existing Fitness → Power copy changes. The compact guide's category-share
caption was removed too. The weighted formula, forge and workout recap remain.
The gallery's grouped captures were removed and replaced with the original grid.

The conflict with master was restricted to generated roadmap pages. The merged
graph preserves the independent `qa-pr105-qualification` claim, and both pages
were regenerated. All 29 roadmap tests pass with the required local scratch path;
the portable Swift suite also passes after the merge (2,335 tests across the
separate test executables in this invocation; `logs/pr110-merge-core.log`). The final restored-layout iOS checks pass: 14 XCTest tests and 3 UI navigation
tests (`restored-skills-phone.xcresult`), plus all 96 Watch tests in 10 suites
(`restored-skills-watch.xcresult`). Both restored-layout simulator Release builds pass; logs use
`restored-skills-*-release` in the same scratch root.
