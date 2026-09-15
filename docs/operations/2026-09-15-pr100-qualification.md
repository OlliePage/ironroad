# Cardio v4 integration qualification — 15 September 2026

PR100 changes cardio scoring to heart-rate reserve and applies the approved level multiplier at 35 XP per point. This record separates integration fixes from qualification and deployment.

## Integration fixes

- Preserve the shipped medianPercentOfMaximum JSON key for workout records and last-award summaries. The renamed Swift property no longer drops historical explanations on load/save; intensityBasis identifies v4 reserve values. Historical nil basis continues to display the maximum scale.
- Adapt the offline calibration runner to HeartRateReference and the table-based band API. Its registered-v2 rules and existing resolved-report field remain unchanged; tests pin the historical basis, edges and point table.
- Update the Roadwarden native test helper for the new resting-rate read method.
- Correct four stale flat-XP assertions in two persistence tests. Both account isolation and history/ledger read paths still assert credited XP; v4 legitimately applies P(1) to Endurance.

## Verified before source checkpoint

- Full portable Swift suite: 2,276 tests in 271 suites passed on the Mac Command Line Tools toolchain.
- Historical persistence regression: four failing assertions reproduced before the fix; all three tests pass afterward. Focused executable harness compiles the actual production declarations and test suite, with a labelled minimal Skill stand-in; it is not a native app test.
- Generated project check and five generator regression tests pass.
- Independent source review found the native helper/calibration compile issues; these were corrected. No unresolved issue was found in the persisted-key fix.
- Diff whitespace check passes.

## Gates still in progress or blocked

Pinned Linux Swift 6.2.4 suite, production Dockerfile build and current-source Release server build are pending at this checkpoint. Full-source native SDK checks are in progress and will be recorded separately. Native iPhone execution and Release iPhone/Watch build qualification remain blocked: Xcode 26.6 lists SDKs but reports that its iOS 26.5 platform component is not installed; no iOS simulator runtime is present. No native pass is implied by portable tests.

An attempted Xcode download used an SSD export path but its staging destination could not be verified external. It was cancelled after 1.65 GB of the advertised 8.52 GB; no import/install was performed. Do not bypass the SSD policy or infer usable native destinations from SDK discovery alone.

## Storage and deployment

All worktrees/builds/caches and retained logs use the verified 2 TB SSD. Owner: Review open Ironroad PRs task. Shared receipt and logs are under MacOffload/Development/Scratch/ironroad/pr-integration-20260915; focused median receipt is under pr100-median-compatibility. The isolated Linux test backend uses its existing external disk paths and no production service. Preserve failed qualification evidence until resolved, review by 2026-09-29, and retain this result report at least 90 days.

No server deployment, rescore, device installation or production operation occurred. Server support for v4 must precede any future phone installation submitting v4 awards.
