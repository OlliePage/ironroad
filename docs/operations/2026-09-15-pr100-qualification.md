# Cardio v4 integration qualification — 15 September 2026

PR100 changes cardio scoring to heart-rate reserve and applies the approved level multiplier at 35 XP per point. This record separates integration fixes from qualification and deployment.

**Current status: all required branch qualification gates pass on the laptop.**
The [laptop continuation](#laptop-continuation--15-september-2026) below records
the final implementation, native captures, Mac/Linux suites and Release builds.
The preceding machine's attempts are retained as historical evidence; their
storage and platform blockers no longer apply to this qualification.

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

## Earlier machine: remaining qualification gates

Pinned Linux Swift 6.2.4 suite, production Dockerfile build and current-source Release server build remain pending. Complete actual iPhone source module emission against the iOS SDK passed, including Core and all Shared/NotificationSupport/iOS sources; this verifies source compilation, not an app build or test execution. Native iPhone execution and Release iPhone/Watch build qualification remain blocked: Xcode 26.6 lists SDKs but reports that its iOS 26.5 platform component is not installed; no iOS simulator runtime is present. No native pass is implied by portable tests.

An attempted Xcode download used an SSD export path but its staging destination could not be verified external. It was cancelled after 1.65 GB of the advertised 8.52 GB; no import/install was performed. Do not bypass the SSD policy or infer usable native destinations from SDK discovery alone.

## Linux attempts and simulation evidence

Both resource-limited Linux attempts used source checkpoint ade50cdf8f6763bcc4ca556812e1f0435d1fa872 and the pinned Swift 6.2.4 image. The first stopped during dependency fetching when the internal-disk watchdog triggered. A lower-memory retry used a 2 GiB VM and one compiler job after free-space recovery.

Swift Foundation could not copy the tracked fixture directory from the read-only shared mount. A small probe reproduced this environment issue; copying identical bytes on the VM filesystem succeeded. Only the committed fixture (1,241 bytes; 10 KiB archive) was overlaid read-only from an external VM volume, with its SHA256 verified and receipt retained. Full repository/Git coverage was preserved.

That workaround let compilation reach 1,545 of 1,615 build steps, but the storage watchdog triggered again. The container exited 137 before tests ran, source unchanged; no source-code error was reported. Our backend was stopped and no further retry was attempted. Linux is unqualified, not passing. Release server and production Dockerfile builds were not started. Resume only after at least 24 GiB internal free and sufficient memory headroom; retain the 20.5 GiB watchdog and external build/cache paths. Native qualification additionally needs a usable platform installed through a storage-compliant workflow.

The existing calibration executable explicitly rejects v4: E0 is pinned to v2. It cannot qualify decision 39's progression estimates. A bounded arithmetic audit, not a Core simulation, reproduces roughly one year at five hours/week and three points/minute under continuous multiplier progression without decay. But a steady v4 three-point band credits Conditioning, not Endurance. The Endurance estimate needs an explicit qualifying heart-rate profile. The 1.2-set comparison needs approximately 3.18 points/minute; interval duration, work/recovery profile, cadence, decay and starting totals also need to be specified. Preserve the approved scoring constants while qualifying these claims.

Receipts: pr-integration-20260915/linux/receipt.json, linux/fixture-copy-receipt.json, and calibration-v4-preflight/result.json plus arithmetic-result.json. Source evidence remains pinned to ade50cd; later documentation/roadmap commits do not extend that tested source scope.

## Earlier machine: storage and deployment

All worktrees/builds/caches and retained logs use the verified 2 TB SSD. Owner: Review open Ironroad PRs task. Shared receipt and logs are under MacOffload/Development/Scratch/ironroad/pr-integration-20260915; focused median receipt is under pr100-median-compatibility. The isolated Linux test backend uses its existing external disk paths and no production service. Preserve failed qualification evidence until resolved, review by 2026-09-29, and retain this result report at least 90 days.

No server deployment, rescore, device installation or production operation occurred. Server support for v4 must precede any future phone installation submitting v4 awards.

## Concurrent follow-up preserved

Before final publication, the original branch advanced to 0f1cb46, incorporating 7ee9269 from another session. Those changes replace GRDB Row values crossing asynchronous reads in ten persistence test files with immutable snapshots and add a nullable snapshot accessor. A normal merge preserves that work; no force push was used. Runtime Sources/Apps and package/Docker inputs remain byte-identical to the tested ade50cd checkpoint, but the test sources have changed. The earlier 2,276-test pass does not qualify this newer test head. Rerun the affected persistence suite and remaining platform gates with sufficient host headroom.

Independent source review of that concurrent update found one remaining test-strength issue: SQLiteTestRowSnapshot.optional() returns nil when a non-NULL value cannot convert to the requested type. That can make the unfinished-scroll completed_at-is-nil assertion accept invalid non-NULL text. Return nil only for SQL NULL; preserve the strict accessor's failure for invalid non-NULL conversion. The remaining snapshot changes retain SQL, ordering and assertion values. This new finding has not been changed or executed under the storage constraint; reproduce and fix it with the affected persistence tests before qualification.


## Laptop continuation — 15 September 2026

This continuation supersedes the earlier machine's platform/storage blockers.
Ollie explicitly authorised this laptop's local storage; both repository
instruction files now record that scope. No external SSD or new toolchain
installation was needed. Raw evidence is under the common Git directory's
`pr100-laptop/`; owner: PR100 implementation task. Retain until the release is
reviewed (review by 29 September), then remove disposable build products while
keeping this record and the committed screenshots/receipts.

### Fixes proved on the laptop

- Removing a manual resting rate during a Health read failure no longer reuses
  the removed value. The native regression failed five assertions before the
  fix: 140 bpm against max 190 was still scored at rest 70, band one, 2,100 XP
  to Endurance. It now uses the labelled assumed 60, band two, 3,150 base XP
  to Conditioning. A separate regression preserves genuine cached Health
  readings during temporary read failures.
- Settings identifies its diagnostic award amount as **base XP**, since the
  server applies the skill's level multiplier. Historical records and queued
  award bytes retain their existing compatibility contract.
- Six further asynchronous database reads in notification-outbox and Recovery
  Energy tests now return owned snapshots; nullable assertions use the strict
  `optional()` accessor. The earlier invalid-non-NULL finding was fixed by
  `fa5ba368` and the affected persistence suites now execute successfully.
- The Roadwarden presentation fixture uses the existing phone convention of
  an optional Reduce Motion override, propagated to its board/scene children.
  Production defaults still read the system setting. The old test attempted
  to write SwiftUI's read-only accessibility environment property.
- Roadmap scratch supports an explicit absolute path for this laptop, with
  writability/free-space checks. With no override, the SSD checks still apply.
  The existing global hook dispatcher was preserved; its dangling repository
  hook link was retained in `pr100-laptop/pre-push.retired-link` and repaired.

### Verification receipts

- `swift-verified.log`: full Mac Swift 6.4 suite, **2,279 tests / 272 suites
  pass**. Three new progression tests exercise five declared careers through
  `CardioWorkoutScoring` and `Projection.Accumulator`; decision 39 now records
  their actual schedules, skill attribution, workout counts and years. The
  E0 calibration executable remains v2-only.
- `native-verified.xcresult` / `.log`: **83 XCTest tests and 321 Swift tests
  pass** on iPhone 17 Pro / iOS 26.5, with no skipped tests. This is actual
  native execution, including HealthKit adapter guards, persistence decoding,
  store error paths and rendered Settings. The preceding unsigned run is
  diagnostic evidence, not a pass; Keychain tests require simulator signing.
- `docker-build.log`: the unmodified production Dockerfile builds the pinned
  Swift 6.2.4/Jammy Release server and final image `ironroad:pr100-laptop`.
  `linux-migrations.log` prints the 33-entry migration ledger through v39 from the final
  runtime image.
- `server-smoke.json` / `.log`: that final image boots with a fresh database
  on a disposable `/data` tmpfs, fake credentials, `--network none`, import,
  reconciliation and push disabled. `/health` returns 200. A v4 award of 1,050
  base XP credits **1,050.964187** at level one; an identical retry reports a
  duplicate and leaves the skill totals unchanged. The smoke container and
  its database were removed afterwards. No production service was contacted.
- `roadmap-tests.log`: **29 offline tooling tests pass**, including explicit
  laptop storage and unchanged SSD rejection. Pinned XcodeGen check plus its
  five regression tests pass; art validation and whitespace checks pass.

### Final platform gates

| Gate | Final result | Local receipt in `pr100-laptop/` |
|---|---|---|
| Mac Swift 6.4 full suite | 2,279 tests / 272 suites pass | `swift-verified.log` |
| Native iPhone full target | 83 XCTest + 321 Swift tests pass, zero skips | `native-verified.xcresult` / `.log` |
| Final focused native execution | 5 XCTest + 17 Swift tests pass | `native-final.xcresult` / `.log` |
| Generic iPhone Release | Build succeeds | `release-iphone-final.log` |
| Generic Watch Release | Build succeeds | `release-watch.log` |
| Pinned Linux Swift 6.2.4 full suite | 2,279 tests / 272 suites pass, zero issues | `linux-final.log` |
| Production Dockerfile / server Release | Build succeeds; migration ledger and v4 smoke pass | `docker-build.log`, `linux-migrations.log`, `server-smoke.json` |

The full native run precedes only the final “base XP” copy clarification.
The focused run includes the cardio store, median compatibility, HealthKit
guards, native Settings rendering and Roadwarden presentation tests, followed
by both fresh Release builds. Its [four native captures](../../design/reviews/2026-09-15-cardio-v4/README.md)
were inspected for source labels, saved reserve inputs and the base-XP amount.

Linux runs on the production build-stage image, Swift 6.2.4 for aarch64/Jammy
and SQLite **3.37.2-2ubuntu0.7**. Initial full-suite attempts exposed incomplete
test exports: missing `qa/calibration`, `Apps/Fixtures`, then the Git metadata
required by the actual calibration CLI. The final context includes those
fixtures, `qa/fixtures`, `scripts`, `.gitignore` and an isolated Git snapshot
of the tested inputs. A clean tracked-file diff verified its bytes against the
snapshot; no production Dockerfile change or test exclusion was used. The
snapshot is a qualification-export revision, not the PR commit. The final
container exited zero and was removed after evidence capture.

Reproduction commands (use storage approved for the current machine):

```sh
./scripts/test.sh -j 2
# In the production build stage with the complete test export above:
./scripts/test.sh -j 2

# Both native commands also set explicit -derivedDataPath and
# -clonedSourcePackagesDirPath, and TMPDIR under the approved scratch root.
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -only-testing:IronroadTests -jobs 2 \
  CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES test
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
  -configuration Release -destination 'generic/platform=iOS' \
  -jobs 2 CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
  -configuration Release -destination 'generic/platform=watchOS' \
  -jobs 2 CODE_SIGNING_ALLOWED=NO build
DOCKER_BUILDKIT=0 docker build -t ironroad:pr100-laptop .
docker run --rm --network none ironroad:pr100-laptop ./ironroad-server --print-migrations
```

The [committed qualification receipt](../../design/reviews/2026-09-15-cardio-v4/qualification.json)
records input and raw-log hashes. Generated project, art, roadmap tooling and
whitespace gates pass. The roadmap moves to `branch`; only roadmap status is
published directly to master. The Claude Artifact publisher is unavailable in
this session, so the public Pages mirror is the available publication path.

No server deployment, historical rescore, physical-device installation or
production data mutation is part of this qualification. Server v4 support must
be deployed before a phone begins submitting v4 awards.
