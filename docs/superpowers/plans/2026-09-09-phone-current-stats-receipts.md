# [Size M] Current Stats workout receipts — phone work order

**State:** implementation starting on `codex/workout-mini-app`, active node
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
  not advance the revision. Existing scoped/cancelled operation guards still apply.
- Render task identity includes the canonical content being rendered, allowing
  a same-ID upgrade to replace obsolete rows and pass the existing captured
  identity/equality guard. It does not change the durable receipt's event ID.
  Existing reduced-motion, Skip, stored action and source-scope behavior remain.
- Correction events are a separate additive union contract owned by the backend
  agent. Do not invent its DTO or merge uncommitted files. Reuse this strict
  workout decoder inside the union when its stable handoff arrives.

## State/write matrix

| Done | Input | Required result | Proof |
|---|---|---|---|
| [ ] | Valid schema 1 and schema 2 on GET detail, list and POST seen | Decode correct facts with existing read/notification credentials | Shared transport tests |
| [ ] | Raw Chest award 25, effective Chest XP 174→83 and collateral Triceps 0→174 | Raw 25 remains separate; show Chest level 3→2 and Triceps 1→3 | Actual rendered canonical receipt |
| [ ] | Missing/future/unknown fields, duplicate/misordered skills, inconsistent totals/levels/asOf | Reject on every response path; no canonical publication or seen write | Invalid payload transport table |
| [ ] | Active/queued schema 1 ID upgrades to schema 2 | Replace stale canonical content, refresh Stats once, keep queue order | Inbox regression + mounted view |
| [ ] | Same ID upgraded only in markSeen response | Keep stable receipt ID; accept new Stats evidence after success; no duplicate celebration | Inbox receipt regression |
| [ ] | Duplicate identical data or only seen timestamp changes | No extra revision/read/reveal | Inbox regression |
| [ ] | Dismissed ID later upgrades | Refresh Stats without replaying dismissed banner | Inbox regression |
| [ ] | Connection changes while old schema 2 fetch/render completes | Existing scope/generation guard rejects old evidence | W2 suites and upgraded render fixture |

No new remote write is introduced: `POST /outcomes/:id/seen` keeps the same
stable event ID and W2's scoped durable retry document. Raw XP and current Stats
are display-only authoritative payload facts, never recalculated on the phone.

## Mini tasks

### 1. Strict receipt decoding

- [ ] Add a meaningful RED for valid schema 2 detail/seen currently rejected by
  the old exact-key set; include a mixed schema 1/2 list.
- [ ] Add malformed progression variants for all three paths, including nested
  unknown keys currently ignored by Core Codable.
- [ ] Wire one strict wrapper into production detail/list/seen decoding and run
  the existing shared outcome transport suite alongside the new tests.

### 2. Current Stats presentation and same-ID acceptance

- [ ] Add a rendered RED using the actual receipt screen with raw award 25 and
  signed/collateral effective Stats changes; retain legacy rendered controls.
- [ ] Add inbox tests for active, queued, dismissed and seen-response upgrades;
  prove unchanged data does not trigger duplicate revisions or celebrations.
- [ ] Implement the separate Stats panel and canonical replacement path, keeping
  raw awards, frozen presentation and durable receipt identity unchanged.
- [ ] Prove the mounted same-ID view updates and existing cancellation/reveal/
  reduced-motion contracts remain green.

### 3. Evidence and handoff

- [ ] Regenerate the project, run signed focused suites, inspect/export the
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
  -only-testing:IronroadTests/PhoneOutcomePresentationTests \
  -only-testing:IronroadTests/PhoneOutcomeProgressionPresentationTests
scripts/regenerate-project.sh --check
```

## HANDOFF NOTES

- Pending implementation and runtime evidence. Root owns release and the W7
  integrated work order. Manual W5 entry follows the stable body-mass DTO handoff;
  physical VoiceOver/live-loop W8 and physical APNs W9 remain separate proof.
