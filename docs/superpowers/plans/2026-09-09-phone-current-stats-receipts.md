# [Size M] Current Stats workout receipts — phone work order

**State:** implementation complete on `codex/workout-mini-app`, active node
`sh-workout-mini-app`. S1 through `89196d1` is integrated at `df8ff34`.
**Owner:** phone agent owns Shared/iOS consumer files and matching app tests;
root owns Watch rendering, backend/correction contracts, roadmap and final gates.

## Contract

The workout's `totalXP` and `skillAwards[].xpAwarded` describe its raw award.
Schema 2's required `progression` describes effective Stats at `finalizedAt`,
including collateral skills, decreases and changes that differ from raw awards.
Never derive one from the other or from the current selected experience.

- Add one version-aware strict decoding wrapper in the shared outcome client.
  Detail, seen responses and every nested list row use it. Schema 1 requires
  the existing exact key set. Schema 2 adds required `progression`; snapshot
  keys are exactly `asOf,skills`, and each row has exactly
  `skill,totalXPBefore,totalXPAfter,levelBefore,levelAfter`. Core's authoritative
  validation requires ordered all-skill coverage, finite nonnegative XP,
  matching levels/totals and `asOf == finalizedAt`. Unknown versions/fields,
  missing/duplicate rows and invalid values become the existing sanitized
  malformed-response error. Keep existing HTTPS/auth/status/body-size guards.
- `PhoneWorkoutOutcomeScreen` keeps raw workout XP and raw per-skill awards.
  For schema 2, show a separate **Stats at this update** panel: each changed or
  awarded skill's stored before/after total XP and level, with signed XP change.
  Include affected skills outside the award. Unchanged/unawarded skills may be
  omitted from this compact panel; the full validated snapshot remains available.
  Use its timestamp so this historical result does not claim to be the latest
  live grid. Schema 1 retains its existing stored level transitions.
- A same-ID schema/progression upgrade is new Stats evidence. The inbox refresh
  revision must advance once; update active/queued canonical content without
  enqueueing a second celebration or reopening a dismissed one. Handle upgraded
  seen responses too, because a pending receipt retry can be the first phone
  read after migration. Unchanged repeat delivery or a seen timestamp alone does
  not advance the revision. A held schema 1 list or seen response cannot replace
  an already accepted schema 2 value; page rows use that accepted canonical value.
  The old successful seen response can still retire the same stable receipt ID.
  Existing scoped/cancelled operation guards still apply.
- Render task identity includes the canonical content being rendered, allowing
  a same-ID upgrade to replace obsolete rows and pass the existing captured
  identity/equality guard. It does not change the durable receipt's event ID.
  Reveal identity remains event/scope based, so replacing a same-ID value updates
  its facts without hiding them behind another animation. Existing reduced-motion,
  Skip, stored action and source-scope behavior remain.
- Correction events are a separate additive union contract owned by the backend
  agent. Do not invent its DTO or merge uncommitted files. Reuse this strict
  workout decoder inside the union when its stable handoff arrives.

## State/write matrix

| Done | Input | Required result | Proof |
|---|---|---|---|
| [x] | Valid schema 1 and schema 2 on GET detail, list and POST seen | Decode correct facts with existing read/notification credentials | `readsBothSchemasAndSeenWithScopedCredentials`, existing `readsFrozenOutcomesWithReadKey` / `notificationMutationsUseNotificationWriteKey` |
| [x] | Synthetic raw Chest award 25, effective Chest XP 174→83 and collateral Triceps 0→174 | Raw 25 remains separate; show Chest level 3→2 and Triceps 1→3 | `testRawAwardAndSignedCollateralStatsRenderSeparately` mounts the actual canonical receipt |
| [x] | Missing/future/unknown fields, missing/duplicate skills, inconsistent totals/levels/asOf | Every response path rejects before canonical publication; invalid seen replies cannot confirm local retirement | `invalidProgressionIsRejectedOnEveryPath`: 12 mutations × 3 response paths |
| [x] | Active/queued schema 1 ID upgrades to schema 2 | Replace stale canonical content, refresh Stats once, keep queue order | `visibleCanonicalUpgradeRefreshesOnce`, `queuedCanonicalUpgradeKeepsOrderAndDoesNotDuplicate`, `testMountedSameIDUpgradeKeepsCompletedRevealAndUpdatesStats` |
| [x] | Same ID upgraded only in markSeen response | Keep stable receipt ID; accept new Stats evidence after success; no duplicate celebration | `seenResponseUpgradeUpdatesVisibleFacts` |
| [x] | Duplicate identical data or only seen timestamp changes | No extra revision/read/reveal; banner still opens its canonical detail | `visibleCanonicalUpgradeRefreshesOnce`, `unchangedSeenResponseDoesNotRefreshStats` |
| [x] | Dismissed ID later upgrades | Refresh Stats without replaying dismissed banner | `dismissedUpgradeDoesNotReopen` |
| [x] | Older held schema 1 list or seen reply completes after schema 2 acceptance | Keep newer visible/page facts and revision; successful old receipt still retires its stable ID | `heldLegacyListCannotReplaceCurrentSchema`, `heldLegacyReceiptCannotReplaceCurrentSchema` |
| [x] | Connection changes while an old fetch or schema 2 render completes | Existing scope/generation guard rejects old evidence | `scopeChangeRejectsLateExactCompletion`, `scopeChangeRejectsLateListCompletion`, `testConstructedSchemaTwoDetailCannotAcknowledgeReplacementScope` |

No new remote write is introduced: `POST /outcomes/:id/seen` keeps the same
stable event ID and W2's scoped durable retry document. Raw XP and current Stats
are display-only authoritative payload facts, never recalculated on the phone.

## Mini tasks

### 1. Strict receipt decoding

- [x] Add a meaningful RED for valid schema 2 detail/seen currently rejected by
  the old exact-key set; include a mixed schema 1/2 list.
- [x] Add malformed progression variants for all three paths, including nested
  unknown keys currently ignored by Core Codable.
- [x] Wire one strict wrapper into production detail/list/seen decoding and run
  the existing shared outcome transport suite alongside the new tests.

### 2. Current Stats presentation and same-ID acceptance

- [x] Add a rendered RED using the actual receipt screen with raw award 25 and
  signed/collateral effective Stats changes; retain legacy rendered controls.
- [x] Add inbox tests for active, queued, dismissed and seen-response upgrades;
  prove unchanged data does not trigger duplicate revisions or celebrations.
- [x] Implement the separate Stats panel and canonical replacement path, keeping
  raw awards, frozen presentation and durable receipt identity unchanged.
- [x] Prove the mounted same-ID view updates and existing cancellation/reveal/
  reduced-motion contracts remain green.

### 3. Evidence and handoff

- [x] Regenerate the project, run signed focused suites, inspect/export the
  canonical receipt screenshot and record exact red/green evidence below.
- [ ] Root integrates correction union and W5, then runs the full signed phone,
  Watch/package and configured QA gates before release. No live proof is claimed.

## Gate

Use only phone `9C448242-A4D0-4C57-BF38-EC74FB857CB0`, DD
`/tmp/ironroad-w3-derived-data`, jobs 2, parallel testing NO and one destination.
Never overlap another simulator build or merge source while a build is active.

```sh
xcodebuild test -project Ironroad.xcodeproj -scheme Ironroad \
  -destination 'platform=iOS Simulator,id=9C448242-A4D0-4C57-BF38-EC74FB857CB0' \
  -derivedDataPath /tmp/ironroad-w3-derived-data -jobs 2 \
  -parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1 \
  -only-testing:IronroadTests/WorkoutOutcomeClientTests \
  -only-testing:IronroadTests/WorkoutOutcomeProgressionClientTests \
  -only-testing:IronroadTests/PhoneOutcomeInboxTests \
  -only-testing:IronroadTests/PhoneOutcomeProgressionInboxTests \
  -only-testing:IronroadTests/PhoneOutcomePresentationTests \
  -only-testing:IronroadTests/PhoneOutcomeProgressionPresentationTests
scripts/regenerate-project.sh --check
```

## HANDOFF NOTES

- Meaningful RED: `/tmp/ironroad-v2-client-red.log` rejected valid schema 2
  detail and accepted nested unknown list fields (4 issues). Corrected rendered
  RED `/tmp/ironroad-v2-inbox-render-red.log` showed missing signed/collateral
  Stats and failed 4 of 5 inbox cases (14 issues). The pure seen-timestamp
  control remained green at that point.
- An implementation regression was caught independently in
  `/tmp/ironroad-v2-seen-banner-red.log`: accepting an unchanged seen response
  broke the banner's canonical equality check. Production now accepts a seen
  response as new evidence only when its schema/progression changes. The added
  banner-to-detail assertion passes. OCR mistook the rendered initial “V” for
  “y” in one earlier test run; that test matcher was corrected, and this is not
  claimed as a production failure.
- `/tmp/ironroad-v2-old-schema-red.log` reproduced both real request orderings:
  a held legacy list and a held legacy seen response each downgraded a newer
  receipt (2 failed tests, 5 issues). The three hosted progression/scope tests
  passed in the same run. The fix rejects an older schema before canonical
  mutation and projects page rows through accepted canonical values.
- Final signed GREEN: `/tmp/ironroad-v2-receipt-verified-green.log`, **62 Swift
  tests / 4 suites and 14 hosted XCTest cases**, all passing. Result bundle:
  `/tmp/ironroad-w3-derived-data/Logs/Test/Test-Ironroad-2026.09.09_09-51-25-+0100.xcresult`.
  Project registration ran successfully before the gate; no unsigned test gate
  or additional fixture route was used.
- Exported and visually inspected the actual canonical screen:
  `/tmp/ironroad-v2-receipt-attachments/9A2646D1-B793-4019-9E8A-DECB056D2E67.png`.
  Raw +25 XP, Chest 3→2 / −91 total XP, collateral Triceps 1→3 / +174 total XP,
  total level 17→18, dated snapshot and stored View levels action are readable.
  `/tmp/ironroad-v2-receipt-attachments/7FC7EBDB-FFC5-46BC-8DA9-895112513335.png`
  shows the same-ID mounted upgrade with the completed reveal retained.
- Root owns release and the W7 integrated work order. Manual W5 entry follows
  the stable body-mass DTO handoff; physical VoiceOver/live-loop W8 and physical
  APNs W9 remain separate proof. This synthetic receipt is separate from
  W2/W3's older configured QA fixture, whose expected levels are always derived
  from its canonical receipt.
