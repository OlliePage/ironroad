# Flee continuation review, 28 September 2026

Flee unlocks at Endurance 50 and costs 5 Stamina per attempt, following the owner's decision in this continuation. A character at Endurance 50 and Conditioning 1 has a seven-point pool and can now afford an attempt. Failure still grants the opponent a free turn; the cost is paid on each attempt.

Rules v4 carry this balance. Frozen v2/v3 tickets retain their previous replay semantics. Preview payloads without a rules version decode as v3, whose preview arithmetic matches v2; submitted fights continue to use their ticket's explicit version. The phone button shows the cost and disables unaffordable attempts.

## Evidence

The dependency-free source probe ran the exact Core and orchestration source through symlinks, without copying implementation. The old implementation failed four expected regressions: the five/seven-point attempts and missing-version preview decoding. After the fixes, 66 tests in five suites passed, including frozen replay fixtures, affordability boundaries and explicit v2/v3/v4 preview round trips. Independent final review found no remaining blocker.

Art validation and the five project-generator tests passed; the committed native project is current. The full repository Swift gate passed 3,285 tests in 375 suites (exit 0, `swift-flee.log`). The native build and all three FightEncounterClientTests passed on the existing iPhone 17 a11y simulator, iOS 26.5, with zero skips. The test host used isolated preview arguments. This native run included the merged collection log and current master; the full Swift result above records the independently verified Flee changes before that integration. No physical-device or deployment acceptance is claimed.

## Storage receipt

Owner: Codex tech-tree continuation. The existing fi-flee worktree is on the approved SSD. Shared serial qualification output is under `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/tech-tree-continuation-20260928`, with a 40 GiB peak budget and a detailed receipt. Swift package caches are explicitly external. Probe logs are `flee-core-probe/red.log` and `flee-core-probe/green.log`. Failed-test evidence remains held until acceptance; review is due 30 September. Keep this small committed report for at least 90 days.

Native evidence in the shared external scratch: `native-flee.log`, `native-flee-result.json` and `native-flee.xcresult`. Final source review found no blocker; the exact five/seven-point behavior and legacy preview cases remain covered by the focused and full Swift gates.
