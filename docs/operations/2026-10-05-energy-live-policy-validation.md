# Energy live policy — slice 1 validation

5 October 2026. Scope: Tasks 2–3 of the cached Energy plan on PR #336.
This change reports the configured server policy on `/sync` and uses it for
Home's Energy card and detail. It does not enable bonuses, deploy, or merge.

## Result

- Core: **1,291 tests**, 153 suites, passed.
- Server: **556 tests**, 65 suites, passed.
- Activity ingest baseline: **9 tests**, 1 suite, passed.
- Focused pass: **40 tests** (15 workout import/route, 22 QA configuration,
  3 sync payload); parameterised cases include both policies and both importer
  configurations, plus QA configuration propagation.
- iOS: `IronroadTests` and app **build-for-testing passed**, arm64.
  **11 EnergyForecastTests passed** on the isolated simulator; zero failures,
  `test-without-building` exited 0 and reported `TEST EXECUTE SUCCEEDED`.
- Art validator and `git diff --check`: passed.
- Independent parent review found no actionable source findings.

## Behaviour and limits

The optional wire field is a raw string; missing and future values decode.
A parsed known live policy wins over the newest saved workout policy.
Home directly observes the sync view model, including its cached snapshot,
and observes connection settings. Card and detail receive the resulting policy.
With Energy enabled but no app-write connection, both explain full XP for now.
The production and QA composition paths forward the configured policy.

Production remains `immediateNeutral`; no `fly.toml` or scoring change.
No What's new entry, following the slice plan's explicit release-log decision.
Actual navigation refresh while Energy detail is open is not runtime-qualified.

## Reproduction commands

All commands ran from the slice worktree. `S` below is the exact scratch root:

```sh
S=/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/en-multiplier-on/codex-live-policy
TMPDIR=$S/tmp CLANG_MODULE_CACHE_PATH=$S/modules SWIFTPM_MODULECACHE_OVERRIDE=$S/modules XDG_CACHE_HOME=$S/cache COMPILATION_CACHE_ENABLE_CACHING=NO ./scripts/test.sh --scratch-path "$S/spm" --cache-path "$S/cache" --config-path "$S/config" --security-path "$S/security" -Xswiftc -module-cache-path -Xswiftc "$S/modules" -Xcc "-fmodules-cache-path=$S/modules" --filter 'WorkoutSyncPayloadTests|WorkoutImportServiceTests|QAServerConfigurationTests'
TMPDIR=$S/tmp CLANG_MODULE_CACHE_PATH=$S/modules SWIFTPM_MODULECACHE_OVERRIDE=$S/modules XDG_CACHE_HOME=$S/cache COMPILATION_CACHE_ENABLE_CACHING=NO ./scripts/test.sh --scratch-path "$S/spm" --cache-path "$S/cache" --config-path "$S/config" --security-path "$S/security" -Xswiftc -module-cache-path -Xswiftc "$S/modules" -Xcc "-fmodules-cache-path=$S/modules" --filter 'IronroadCoreTests|IronroadServerTests|ActivityIngestIntegrationTests'
TMPDIR=$S/tmp CLANG_MODULE_CACHE_PATH=$S/modules-xcode SWIFTPM_MODULECACHE_OVERRIDE=$S/modules-xcode XDG_CACHE_HOME=$S/cache xcodebuild build-for-testing -scheme Ironroad -destination 'generic/platform=iOS Simulator' -derivedDataPath "$S/dd" -clonedSourcePackagesDirPath "$S/xcode-packages" -packageCachePath "$S/xcode-cache" -only-testing:IronroadTests/EnergyForecastTests COMPILATION_CACHE_ENABLE_CACHING=NO CLANG_MODULE_CACHE_PATH="$S/modules-xcode" CODE_SIGNING_ALLOWED=NO ARCHS=arm64 ONLY_ACTIVE_ARCH=YES
python3 tools/art/validate_art.py
git diff --check
```

These are an execution record, not commands the operator needs to paste.

## Red/green evidence

Tests were written first. `core-interface-red.log` confirms missing
`liveWorkoutXPFinalizationPolicy` and `withLivePolicy`; `ios-red.log` confirms
missing `effectivePolicy` and `canWrite`. The first package compile then found
an ambiguous Swift Testing macro expansion involving the server's policy
typealias; fully qualifying the new test parameters fixed it. `green.log`,
`core-server.log`, and `ios-green.log` record the verified passes above.

## Simulator qualification

The shared QA simulator was never used or modified. Supported `simctl clone`
was attempted from the shutdown baseline `43CCA6F7-FA30-4D67-A397-11FF5A2E190B`
into `$S/simulators`. CoreSimulator failed with NSCocoaError 513 / POSIX EPERM
saving the device to the external volume, then automatically deleted the
allocated `FD16319B-EA7B-40E5-8D16-9F5ED01078A0` device. Exact diagnostics are
in `simulator-external-error.log`. `destinations.log` confirms macOS is an
incompatible destination for this app; no project changes were made to force it.

After that external failure, Ollie authorised temporary internal storage and
updated the standing storage rule. An isolated internal clone was created:
`442BAF36-1367-4D41-94B5-29F9AA40EED3`, under
`/Users/olliepage/Library/Developer/CoreSimulator/Devices/`.
It measured 3.6 GiB. The focused run used the existing arm64 test products:

```sh
TMPDIR=$S/tmp CLANG_MODULE_CACHE_PATH=$S/modules-xcode SWIFTPM_MODULECACHE_OVERRIDE=$S/modules-xcode XDG_CACHE_HOME=$S/cache xcodebuild test-without-building -scheme Ironroad -destination 'platform=iOS Simulator,id=442BAF36-1367-4D41-94B5-29F9AA40EED3' -derivedDataPath "$S/dd" -clonedSourcePackagesDirPath "$S/xcode-packages" -packageCachePath "$S/xcode-cache" -resultBundlePath "$S/EnergyForecastTests.xcresult" -only-testing:IronroadTests/EnergyForecastTests -parallel-testing-enabled NO COMPILATION_CACHE_ENABLE_CACHING=NO CLANG_MODULE_CACHE_PATH="$S/modules-xcode" CODE_SIGNING_ALLOWED=NO ARCHS=arm64 ONLY_ACTIVE_ARCH=YES
```

The 11 tests cover live-on over saved-neutral, live-off over saved-evidence,
absent/unknown policy fallback, missing write key, registered copy and the
existing tier/explainer cases. `ios-runtime.log` and the external
`EnergyForecastTests.xcresult` preserve the run; `ios-runtime-summary.json`
confirms 11 passed, zero failed. Result-bundle files were hashed and re-read
against `ios-runtime-artifact-manifest.json` before cleanup.

Xcode had already shut down the task clone at completion. `simctl delete`
removed only that clone; its exact directory is verified absent and its UUID
is absent from the simulator list. The source baseline remains shutdown and
the shared QA device remains booted. No task simulator remains. The existing
UI suites have no Energy-detail navigation scenario: automatic repaint while
detail is open remains visually unqualified, separately from the now-passed
plan-required presentation tests.

## Storage and retention

SSD UUID verified: `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`, writable.
Initial estimate was at most 20 GiB. Actual transient peak reached 79 GiB:
the new swiftbuild and Xcode processes each preallocated about 37 GiB under
`CompilationCache.noindex`, despite `COMPILATION_CACHE_ENABLE_CACHING=NO`.
Both automatically shrank to 28 KiB at process exit; no manual deletion was
needed. Completed scratch measured 6.1 GiB, SSD free 400 GiB, internal free
32 GiB (33 GiB initially). The first Xcode dependency-resolution attempt was
interrupted to add the explicit `-packageCachePath` setting; subsequent build
paths are external. Concurrent machine activity prevents attributing all
internal free-space change to this task.

Disposable package/build/module-cache directories have supported Time Machine
exclusions; the worktree and evidence logs are not excluded. `receipt.json`
records ownership, paths, measurements and the failed simulator allocation.
No whole-source diagnostic copy was created. After runtime qualification,
internal free space measured 31 GiB and SSD free space 398 GiB; no shared
simulator was modified. Hold this run for parent review, review by 19 October;
retain small evidence at least 90 days. Rebuildable outputs may be cleaned after active-user and preservation
checks, with any removal recorded in the receipt.
