# Watch connection ownership

**State:** implemented under `sh-watch-connection-ownership`; focused Shared
tests pass. Watch UI/adapter integration and root branch release remain pending.
Root owns registration, integration, roadmap publication and release. This work
owns only `Apps/Shared/ConnectionSettings.swift`, focused Shared tests and this
note. Watch forms, reads, HealthKit and navigation belong to the Watch lane.

## Contract

- `WatchConnectionSource` has `.local` and `.iPhone`; legacy profiles follow
  iPhone. `ConnectionSettings.watchConnectionSource` and `canUsePhoneConnection`
  are published, read-only state. Errors use `persistenceErrorMessage`.
- `saveWatchConnection(serverURLString:readKey:notificationWriteKey:) -> Bool`
  validates an HTTPS endpoint, nonempty read key and optional notification key.
  The source and all active credentials cross one Keychain write, then publish.
  Saving identical credentials still selects local ownership. No app-write,
  Hevy/provider credential, token or setup-code payload belongs to this API.
- `usePhoneConnection() -> Bool` explicitly selects the latest usable companion
  configuration, then follows future contexts. An unavailable, invalid or latest
  clearing context cannot replace the active connection through this action.
  Failed secure writes preserve active state and scoped cache.
- Schema 3 stores active ownership/generation separately from the latest
  companion configuration/generation. A newer context while local may advance
  that alternate metadata, including a clear, but cannot alter active fields,
  configuration version or scoped cache. This preserves clear/replay precedence
  across relaunch. Same-generation contradictory credentials and older contexts
  lose. Local saves cannot inflate the companion generation counter.
- Only the companion URL/read/notification credentials and generation are
  remembered as alternate configuration. Companion Energy snapshots stay in
  memory while local; adopting a configuration without its current snapshot uses
  neutral data. An unreadable active profile blocks automatic replacement until
  an explicit successful action repairs it.
- Actual Watch save/receive paths use the same ownership model exercised by the
  Shared tests. Profile persistence is injected for tests; no test writes to the
  host's real Keychain. Existing phone save/transfer behavior remains intact.

## Mini tasks

- [x] Inspect profile, atomic save, context validation and generation behavior;
  agree the exact API with the Watch lane before editing.
- [x] Demonstrate the absent persisted ownership boundary RED.
- [x] Implement schema migration, separate generations, latest clear precedence,
  atomic model commits and real Watch save/receive wiring.
- [x] Prove local/follow switching, stale/contradictory contexts, relaunch,
  storage failures, unknown profile protection and least-privilege serialization.
- [x] Prepare the coherent Shared checkpoint for Watch UI compilation and controls.
- [ ] Root: integrated signed Apple qualification and branch release.

## Acceptance matrix

| Boundary | Required proof |
| --- | --- |
| Native save | `nativeSaveSelectsLocalAndRelaunches`, `invalidNativeDraftsPreserveState`: source and credentials commit together; identical save selects local |
| Automatic context while local | `localIgnoresActiveReplacementAndPersistsLatestClear`: new, old, same-generation conflicting and clear contexts preserve active scope/version/cache |
| Companion freshness | `explicitFollowUsesIndependentCompanionCounter`, `followerRejectsReplaysButAcceptsNewerSnapshot`, `generationZeroAndOverflow`: independent active counter and companion replay barrier |
| Explicit follow | `explicitFollowUsesIndependentCompanionCounter`, `followAfterRelaunchUsesNeutralSnapshot`, `followerClearSurvivesRelaunch`: latest usable context wins, latest clear prevents stale fallback, future contexts follow |
| Storage failure | `nativeSaveFailureIsAtomic`, `failedClearRetainsActiveAndRetriesExactContext`, `explicitFollowFailureIsAtomic`, `failedFollowerWriteRetriesWithoutPublication`: no partial active publication; same context can retry |
| Legacy/unreadable profile | `legacyProfileMigrationAndCurrentValidation`, `unknownStoredOwnershipRequiresExplicitRepair`: schema-2 follows iPhone; unreadable authoritative storage does not auto-overwrite |
| Credentials | `transferParserAndLeastPrivilege`, `testWatchNotificationProfileExcludesAppWriteKeyAndTokens`: no app-write, provider credential or token in active/alternate profile or context |
| Production wiring | Source-reviewed Watch APIs call the tested model; signed Watch adapter/form integration is owned by the Watch lane/root |

## HANDOFF NOTES

- Claim checkpoint `715caea`; root coordinates its publication.
- Meaningful RED: `/tmp/ironroad-watch-connection-profile-red.log`, signed iOS
  `NotificationInstallationTests`, 10 tests / 1 suite with exactly three expected
  failures in `watchProfilePersistsConnectionOwnership`: old schema 2, missing
  ownership and missing companion freshness. Bundle:
  `/tmp/ironroad-w3-derived-data/Logs/Test/Test-Ironroad-2026.09.09_15-54-54-+0100.xcresult`.
- GREEN: `/tmp/ironroad-watch-connection-ownership-green.log`, signed iOS,
  **25 tests / 2 suites passed**, exit 0: all 15 ownership tests named in the
  matrix and all 10 notification-installation tests. The tests use in-memory
  secure-storage bytes; no personal/test-host Keychain profile was written.
  Bundle: `/tmp/ironroad-w3-derived-data/Logs/Test/Test-Ironroad-2026.09.09_16-13-01-+0100.xcresult`.
  Root registered the new test file using `scripts/regenerate-project.sh`;
  its generated project diff is included with this checkpoint. Gate command:

  ```sh
  xcodebuild -project Ironroad.xcodeproj -scheme Ironroad -configuration Debug \
    -destination 'platform=iOS Simulator,id=9C448242-A4D0-4C57-BF38-EC74FB857CB0' \
    -derivedDataPath /tmp/ironroad-w3-derived-data -jobs 1 \
    -parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1 \
    -only-testing:IronroadTests/NotificationInstallationTests \
    -only-testing:IronroadTests/WatchConnectionOwnershipTests test
  ```
- Independent production review by Noether found no blocker in the model,
  migration, least-privilege fields, transaction ordering or real WC adapter.
  The initial review was pinned to `ConnectionSettings.swift` SHA-256
  `99d38214c743ddb67871fb8322266c540d49c14702f1794b835aa0345c0a347d`.
- Schema 3 intentionally uses the existing atomic Watch Keychain account. A
  schema-2 profile decodes into the current shape; the next changed profile write
  persists ownership and separate companion freshness without a second account
  or a partially applied migration. Local alternate metadata contains no Energy
  snapshot; a local relaunch followed by explicit iPhone adoption starts neutral
  unless a current companion context supplies its validated snapshot.
- No Apple build may overlap another lane's compiler interval. Phone test device
  `9C448242-A4D0-4C57-BF38-EC74FB857CB0`, derived data
  `/tmp/ironroad-w3-derived-data`; Watch lane owns its separate device/cache.
- No deployment, Apple portal, personal profile or production credential changes.
