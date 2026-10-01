# Mindful XP native qualification — 1 October 2026

## Toolchain and builds

Xcode 27.0 (27A266a) now passes its first-launch check. CoreSimulator is
1171.7, and CoreDevice recognises the paired iPhone 17 Pro on iOS 27.0.1.
Those core components were already repaired when this continuation began.
Metal was still uninstalled; this run installed Metal Toolchain 27A266a,
verified by `xcodebuild -showComponent MetalToolchain -json` and the working
Metal compiler (32023.921). No simulator runtime was downloaded.

The complete normal Ironroad native build, including embedded targets and
Metal compilation, passed with signing disabled. The separate qualification
app and native test bundles passed a signed build-for-testing. Both use the
same task source; this is stronger than the prior SDK-only evidence.

## Physical-device test scope

The qualification app uses bundle ID `uk.co.ollie.ironroad.mindfulqa`, separate
from the user's installed `uk.co.ollie.ironroad` (build 3554 at inspection).
It has no bundled server-key script, embedded extensions or shared app-group
entitlement. Its signed entitlements contain HealthKit, developer identity and
get-task-allow only. Unit-test host launches use `--ironroad-ui-smoke`;
the UI proof uses its own private profile and disabled Health preferences.
The existing app and its saved profile are preserved.

Selected device suites: PrayerAwardStoreTests, AvatarProofTests and
IronroadMindfulAwardDetailTests. The UI regression exercises the actual shared
mindfulness row, the real receipt screen, XP and award identity, the unavailable
Health explanation, and a single Back to the row. It retains a screenshot.
Independent source review found no blocking isolation or behaviour issue.

**Passed on the physical iPhone:** 22 unit tests in two suites, zero failures
and zero skipped, plus one UI test, zero failures and zero skipped. Both clean
standalone invocations exited 0 with TEST EXECUTE SUCCEEDED. The unit suite
includes all 15 PrayerAwardStore tests and seven AvatarProof/isolation tests.
The final UI screenshot was exported and visually inspected: the receipt,
amount, exact award ID, disabled-Health explanation and Back control are readable.

The initial combined invocation waited for unlock, then lost its unit-host
connection to testmanagerd during bootstrap. Its UI test passed, but the overall
invocation failed. A separate unit retry and separate UI retry both passed;
these clean results, not the initial aggregate, are the final execution evidence.
The initial automatic device diagnostic collector also reported a partial
bundle; that private diagnostic remains local and was not added to Git.

Live Health provenance, permission prompts and VoiceOver remain outside this
disabled-Health fixture. No historical XP correction or live server mutation
was performed. The source tested is commit 77c6cfd2; subsequent changes only
record results and move the roadmap status. The task-created QA app and its
XCTest runner were removed after tests. The user's original app is still
uk.co.ollie.ironroad, version 0.1.0, build 3554.

## Storage and artifacts

Owner: Codex mindfulness-award-inspection task, PR #260. Source starts at
8c1b7b7e with the reviewed native proof/test changes in this worktree.
All paths below are on the verified 1 TB SSD, UUID
F4A058E2-EB97-4268-A3B0-E4D8147C3AD2, unless explicitly marked OS-managed.

- Export: MacOffload/Downloads/Xcode-27-Metal, 865 MiB. Xcode's supported
  exporter also stages/installs under the OS-managed internal
  /System/Library/AssetsV2/com_apple_MobileAsset_MetalToolchain, 1.5 GiB total.
  Its active toolchain is mounted through Apple's cryptex mechanism. No
  protected directory was moved or symlinked.
- Scratch: MacOffload/Development/Scratch/ironroad/pr-mindful-dedup/
  native-2026-10-01, 693 MiB after device verification. Includes generated QA project,
  spec, native.py, signed test app, logs and device result bundles.
- Existing task DerivedData is 1.8 GiB. Process temp, package cache, module
  cache and build locations remain explicitly external. QA DerivedData is
  excluded using Time Machine's supported control, not the source worktree.
- The generated QA project references source files in place; no repository,
  live state or user Health data was cloned. Diagnostic configuration budget
  below 1 MiB; no credentials copied into the QA app.
- Native logs: production.log, qa.log, test.log (initial failed bootstrap),
  unit.log and ui.log (clean passes). Result bundles: unit-results.xcresult
  and ui-results.xcresult; structured summaries unit-summary.json and
  ui-summary.json. Final screenshot: final-screenshots/
  82F0EBAC-4196-472D-802F-BCEFF67900B5.png. Component log:
  metal-download.log. native.py reproduces the build/test invocations.
- Test-without-building initially consulted Xcode's stale default DerivedData
  path on the retired 2 TB volume and logged unwritable log-directory warnings;
  the explicit result bundle remained external. The clean unit/UI retries explicitly used the QA DerivedData path and
  reported no stale-path log errors.
- Internal available storage declined from approximately 20 to 16 GiB.
  No large recently written files were found in the inspected user caches,
  user temporary directory or /Library/Developer. Xcode's user caches were
  under 3 MiB; OS swap was approximately 10 GiB in use. No further component
  downloads were started and no unrelated cleanup was attempted.
- Qualification completed for these test gates. The two task-created phone apps
  were removed after all test processes exited; the worktree/PR remain unmerged.
  Proposed cleanup: release QA DerivedData and disposable test build outputs
  after 48 hours with an active-user check; retain initial failure evidence,
  Metal export and reproducibility helpers until 15 October 2026 for review.
  Keep passing result summaries/screenshots and this receipt at least 90 days.
  Root task owns the review; no other session's data or protected OS assets
  were removed.
