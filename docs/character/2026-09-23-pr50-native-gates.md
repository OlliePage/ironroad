# PR #50 native gates — 23 September 2026

These are the three native gates that
`docs/character/2026-09-15-pr50-reconciliation.md` listed as still owed before
PR #50 could merge. All three pass on the branch. Five iPhone UI tests fail, but
they fail the same way on master, so they are not caused by this branch (see
"Failures that are not this branch's").

## What was tested

- Branch `codex/avatar-runtime-proof` at `16ab5418`. That commit merges master
  `44d917a5` into `0a93ccaa`, so the tested tree matches current master's app
  code. After that, master moved to `c288c82f`, but only with roadmap commits.
- Machine: Ollie's laptop, a MacBook Air (M2, Mac14,2) on macOS 26.6.2. Xcode
  27.0 (27A266a). Local disk only (the laptop exception in the storage policy).
- Simulator: iPhone 17 Pro (`ED4C14D8…`), iOS 26.5 (23F77). The scheme builds
  the embedded watch app too, and the Apple Watch Series 11 (46mm) watchOS 26.5
  simulator is installed. No watch tests were in scope.
- Every xcodebuild command used the shared, explicit
  `-derivedDataPath <session scratchpad>/xcode-dd`. The logs are in the
  session scratchpad and are not committed.
- `tools/scripts/regenerate-project.sh --check` passed on the merged tree ("committed
  project is current").

## Gate A: Debug build, unit tests and UI tests — pass

```
xcodebuild build-for-testing -project Ironroad.xcodeproj -scheme Ironroad \
  -configuration Debug -destination 'platform=iOS Simulator,id=<iPhone 17 Pro>' \
  -derivedDataPath <dd>
xcodebuild test-without-building … -only-testing:IronroadTests
xcodebuild test-without-building … -only-testing:IronroadUITests
```

- **Build:** `** TEST BUILD SUCCEEDED **`. The files this branch adds or changes
  (the `AvatarProof*` files, `IronroadApp.swift`, `IronroadAppDelegate.swift`
  and `SettingsScreen.swift`) produced no warnings.
- **Unit tests (`IronroadTests`, whole target):** all 488 passed, 0 failed
  (397 Swift Testing tests in 57 suites, plus 91 XCTest tests). The count
  includes all 7 tests in the "Isolated live-avatar proof" suite:
  - `cameraAndMotionCannotChangeAppearance`
  - `correctiveWeightsUseDisplayedChannels`
  - `nonFiniteAndOutOfRangeInputCannotEscapeBounds`
  - `presetsPreserveEquipmentAndPresentation`
  - `lifecycleAndAccessibilityOverridePlayback`
  - `proofAndSmokeLaunchAreIsolatedEvenWithConflictingFlags`
  - `importedAssetsKeepRigMorphsAndAnimation` (loads all three USDZ files in
    RealityKit and checks 26 joints, material slots and growth-shape weights)
- **UI tests (`IronroadUITests`, whole target, 8 minutes):** 40 tests. 29
  passed, 6 were skipped and 5 failed.
  - **Avatar proof:** both tests passed.
    - `testLiveAvatarControlsAndCameraIdentity` (25 s) covers presets, walk,
      armour, the Map/Fight treatments, a check that reports PASS, an
      appearance key that stays the same across treatments, pause, and
      backgrounding then returning.
    - `testReduceMotionKeepsGrowthInteractiveWithoutMovement` (9 s) ends with
      "PASS · still".
    - The five captures (01 untrained map to 05 reduce motion) show the mesh
      rendering, with the armoured, asymmetric fight treatment reading
      "PASS · moving rig + growth + kit".
  - **Settings and shell:** these all passed.
    - `testPrimaryShellNavigation`
    - `testSettingsPicksAServerByNameInsteadOfTyping`
    - `testSettingsNeverPassesItsPlaceholderOffAsAValue`
    - `testOneSetupCodeFillsInEverything`
    - `testABadSetupCodeSaysWhatIsWrong`
    - `testDiagnosticsBelongInSettingsAndSkillsStayImmersive`
    - `testEmptyWorkoutLoopUsesTheSameNineTabShell`
    - `testNotificationTrayIsReachableFromHomeAndLogAtZero`
    - The rest of `IronroadUISmokeTests` passed too, except the overlay test
      listed below.
  - **Skipped (6):** these acceptance tests need an environment set up and skip
    themselves without one: decay warning, the two fight tests, notification
    surfaces and the two workout-outcome tests.
  - **Failed (5):** all five fail the same way on master. See below.

## Gate B: isolated-launch notification checks — pass

The reconciliation doc gives no scripted procedure, so the check was done by
hand on the iPhone 17 Pro simulator, using the Debug app from Gate A. For each
launch, a script:

1. recorded the app's data container (the file list plus every preference plist,
   with credential-like values redacted);
2. streamed the logs from Ironroad, SpringBoard, usernotificationsd and apsd;
3. launched the app;
4. after 20 seconds, while the app was in the foreground, sent an
   app-update push with `xcrun simctl push`. The payload used category
   `IRONROAD_APP_UPDATE_V1`, the same category `tools/scripts/SendUpdatePush.swift`
   sends;
5. took screenshots, terminated the app and recorded the container again.

| Observation | `--ironroad-avatar-proof` | Normal launch (no arguments) |
|---|---|---|
| Screen | Avatar lab | Closed gate (the phone has no server configured) |
| App registers notification categories | none logged | `Setting 5 notification categories` |
| Remote-notification registration (SpringBoard) | "Ignore becoming background for application without push registration" | Same: this install has never been given notification permission, so the normal path does not register |
| The app's answer to the update push (`willPresent`) | `Received response 0` | `Received response 24` (banner + list) |
| SpringBoard's decision to show it | `Saving notification …: NO [… shouldPresentAlert: NO …]` | `Saving notification …: YES [… shouldPresentAlert: YES …]` |
| Preferences after the launch | Identical to before (398 lines) | Changed: the app wrote its unconfigured defaults (cardio and prayer awards off, a new recovery-energy snapshot) |
| Other container changes | Only OS-managed files: the Metal shader cache lists and UIKit's saved scene state | (not compared) |

What the table shows:

- **No registration.** The isolated launch registered no notification categories
  and did not register for remote notifications.
- **No state changes.** Its preferences were byte-identical before and after.
- **Update banners still work on a normal launch.** The normal launch answered
  the same update push with banner + list, and SpringBoard marked it to be
  shown.
- **Isolated launches suppress it.** The isolated launch answered with no
  options, and SpringBoard did not show it.

Two limits:

- No banner appeared on screen in either run. SpringBoard reports no
  notification settings for this install ("Got effective section info
  [ hasResult: 0 ]"). Granting permission needs a tap on the system Allow
  alert, and simctl cannot do that. The result therefore rests on the app's
  answer and SpringBoard's decision, not on a screenshot of a banner.
- The `didReceive` (tap) path and the device-token callbacks did not run in
  either launch. Isolation covers them through code: in isolated mode,
  `didFinishLaunching` returns before it sets `UNUserNotificationCenter`'s
  delegate or calls `prepareForLaunch`/`refreshAuthorizationAndRegistration`,
  and each callback has its own `DeveloperLaunchMode.isIsolated` guard. The
  unit test `proofAndSmokeLaunchAreIsolatedEvenWithConflictingFlags` checks
  which launch arguments count as isolated.

The normal launch did the same as the unit-test host does every time the unit
tests run. It is the same Debug app, the phone has no server configured, and
this checkout has no `Secrets/worlds.json`, so no stored server keys were
embedded. It contacted no server.

## Gate C: Release build and proof exclusion — pass

```
xcodebuild build -project Ironroad.xcodeproj -scheme Ironroad -configuration Release \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath <dd> CODE_SIGNING_ALLOWED=NO
```

- The build ended with `** BUILD SUCCEEDED **`. The branch's files produced no
  warnings.
- The Release build log contains no `CompileMetalFile` or `MetalLink` step, and
  no `AvatarProof` resource copy. The Debug build compiled
  `AvatarProofShaders.metal` once and copied four `AvatarProof*` resources.
- `Release-iphonesimulator/Ironroad.app` holds 46 files, counting the
  notification extensions and the embedded watch app. None is a `.usdz`, a
  `.metallib` or anything named `AvatarProof*`.
  - `AvatarProofShaders.metal` is the repository's only Metal source, so a
    Release app has no `default.metallib` at all.
  - The Debug app has the three USDZ files, `AvatarProofManifest.json` and a
    `default.metallib` that contains `avatar_proof_bands`.
- A byte search of every file in the Release bundle found none of these
  strings, 0 matches each:
  - `AvatarRuntimeProofScreen`, `AvatarProofRenderer`,
    `AvatarProofConfiguration`, `AvatarProofAssets`, `DeveloperLaunchMode`
  - `ironroad-avatar-proof`, `Avatar lab`, `avatar.proof`,
    `avatar_proof_bands`, `AvatarProof`

  `nm` on the arm64 slice found no `AvatarProof` symbols. As a control, the same
  search on the Debug binary finds `AvatarRuntimeProofScreen`,
  `AvatarProofRenderer`, `DeveloperLaunchMode`, `ironroad-avatar-proof`,
  `Avatar lab` and `avatar_proof_bands`.

## Failures that are not this branch's

These five UI tests failed on the branch. A clean detached checkout of master
`c288c82f` was built with the same derived data and these five were rerun. Each
failed at the same file and line with the same message, so they are master's
failures. They match the five iPhone UI failures recorded on master on 22
September. The branch changes no test file except by adding
`AvatarRuntimeProofUITests.swift` and `AvatarProofTests.swift`.

| Test | Failure (branch and master) |
|---|---|
| `IronroadInventoryNotificationTests.testImmediateFingerDragMovesVerticallySwapsAndCancelsOutsideGrid` | `:60` XCTAssertTrue; `:61` no element matches `label BEGINSWITH "Slot " AND label CONTAINS "Barbell"` |
| `IronroadInventoryNotificationTests.testZeroBalanceLeavesNoFakeCurrencySlots` | `:79` XCTAssertFalse; `:82` XCTAssertTrue |
| `IronroadNativeReviewTests.testCompactPhoneLayout` | `:144` `phone.settings.workout-diagnostics` is not hittable |
| `IronroadNativeReviewTests.testFullAppScreenTour` | `:21` `phone.quests.screen` never appears after tapping Quests |
| `IronroadUISmokeTests.testSwitchingBetweenOverlaysKeepsOneOpen` | `:164` "Expected visible surface phone.quests.screen" |

The branch's DEBUG "Avatar lab" row was moved below Connection & Support on 23
September. It does not cause `testCompactPhoneLayout`: master, which has no such
row, fails the same assertion.
