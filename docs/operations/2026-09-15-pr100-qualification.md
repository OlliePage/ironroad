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

## Remaining qualification gates

Pinned Linux Swift 6.2.4 suite, production Dockerfile build and current-source Release server build remain pending. Complete actual iPhone source module emission against the iOS SDK passed, including Core and all Shared/NotificationSupport/iOS sources; this verifies source compilation, not an app build or test execution. Native iPhone execution and Release iPhone/Watch build qualification remain blocked: Xcode 26.6 lists SDKs but reports that its iOS 26.5 platform component is not installed; no iOS simulator runtime is present. No native pass is implied by portable tests.

An attempted Xcode download used an SSD export path but its staging destination could not be verified external. It was cancelled after 1.65 GB of the advertised 8.52 GB; no import/install was performed. Do not bypass the SSD policy or infer usable native destinations from SDK discovery alone.

## Linux attempts and simulation evidence

Both resource-limited Linux attempts used source checkpoint ade50cdf8f6763bcc4ca556812e1f0435d1fa872 and the pinned Swift 6.2.4 image. The first stopped during dependency fetching when the internal-disk watchdog triggered. A lower-memory retry used a 2 GiB VM and one compiler job after free-space recovery.

Swift Foundation could not copy the tracked fixture directory from the read-only shared mount. A small probe reproduced this environment issue; copying identical bytes on the VM filesystem succeeded. Only the committed fixture (1,241 bytes; 10 KiB archive) was overlaid read-only from an external VM volume, with its SHA256 verified and receipt retained. Full repository/Git coverage was preserved.

That workaround let compilation reach 1,545 of 1,615 build steps, but the storage watchdog triggered again. The container exited 137 before tests ran, source unchanged; no source-code error was reported. Our backend was stopped and no further retry was attempted. Linux is unqualified, not passing. Release server and production Dockerfile builds were not started. Resume only after at least 24 GiB internal free and sufficient memory headroom; retain the 20.5 GiB watchdog and external build/cache paths. Native qualification additionally needs a usable platform installed through a storage-compliant workflow.

The existing calibration executable explicitly rejects v4: E0 is pinned to v2. It cannot qualify decision 39's progression estimates. A bounded arithmetic audit, not a Core simulation, reproduces roughly one year at five hours/week and three points/minute under continuous multiplier progression without decay. But a steady v4 three-point band credits Conditioning, not Endurance. The Endurance estimate needs an explicit qualifying heart-rate profile. The 1.2-set comparison needs approximately 3.18 points/minute; interval duration, work/recovery profile, cadence, decay and starting totals also need to be specified. Preserve the approved scoring constants while qualifying these claims.

Receipts: pr-integration-20260915/linux/receipt.json, linux/fixture-copy-receipt.json, and calibration-v4-preflight/result.json plus arithmetic-result.json. Source evidence remains pinned to ade50cd; later documentation/roadmap commits do not extend that tested source scope.

## Storage and deployment

All worktrees/builds/caches and retained logs use the verified 2 TB SSD. Owner: Review open Ironroad PRs task. Shared receipt and logs are under MacOffload/Development/Scratch/ironroad/pr-integration-20260915; focused median receipt is under pr100-median-compatibility. The isolated Linux test backend uses its existing external disk paths and no production service. Preserve failed qualification evidence until resolved, review by 2026-09-29, and retain this result report at least 90 days.

No server deployment, rescore, device installation or production operation occurred. Server support for v4 must precede any future phone installation submitting v4 awards.

## Concurrent follow-up preserved

Before final publication, the original branch advanced to 0f1cb46, incorporating 7ee9269 from another session. Those changes replace GRDB Row values crossing asynchronous reads in ten persistence test files with immutable snapshots and add a nullable snapshot accessor. A normal merge preserves that work; no force push was used. Runtime Sources/Apps and package/Docker inputs remain byte-identical to the tested ade50cd checkpoint, but the test sources have changed. The earlier 2,276-test pass does not qualify this newer test head. Rerun the affected persistence suite and remaining platform gates with sufficient host headroom.

Independent source review of that concurrent update found one remaining test-strength issue: SQLiteTestRowSnapshot.optional() returns nil when a non-NULL value cannot convert to the requested type. That can make the unfinished-scroll completed_at-is-nil assertion accept invalid non-NULL text. Return nil only for SQL NULL; preserve the strict accessor's failure for invalid non-NULL conversion. The remaining snapshot changes retain SQL, ordering and assertion values. This new finding has not been changed or executed under the storage constraint; reproduce and fix it with the affected persistence tests before qualification.
