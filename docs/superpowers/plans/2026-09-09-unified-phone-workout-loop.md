# One Ironroad app: complete the workout loop in its existing shell

**Node:** `sh-unified-phone-app`. **Branch:** `codex/workout-slice-integration`.
**Delivery:** existing draft PR #60, built code undergoing QA. This is not a
second builder-plan PR. The original plan was saved on master through PR #54.

Ollie's correction is binding: build useful increments of the same app. The
workout-to-level loop must complement the finished game. The three-tab alternate
root and Workouts/Journey mode switch are withdrawn. Preserve the accepted
top/bottom stone navigation, panels, state retention and actual game access.

## Implementation and acceptance

- [x] `IronroadApp` constructs only `PhoneRootScreen`, with the same persistent
  Skills model and Energy service. Delete `PhoneExperience` and
  `PhoneWorkoutRootScreen`; remove the Settings mode picker and old launch flags.
  Old preference values become inert; no connection, progress or receipt reset.
- [x] The existing shell owns one `PhoneWorkoutRefreshCoordinator`. Skills,
  Home, Adventure Log and Settings consume its scoped models. Remove Home's
  separate URL-only history store and root-owned duplicate workout reads.
  Energy/equipment availability cannot delay workout progress.
- [x] Active foreground discovery continues without push permission, with the
  existing 15/30/60-second success/failure cadence. Canonical outcomes, Energy
  finalization and successful weigh-ins request one post-arrival follow-up.
- [x] Keep stored View levels/history actions idempotent while real tab taps
  keep their accepted toggle behavior. Keep the same refresh owner while a
  full-screen result is open. Home and Log expose Results even at zero unseen.
- [ ] Home and Adventure Log use the same real workout detail; a known canonical
  result opens through the scoped inbox, never an invented event ID.
- [ ] All eight existing rail destinations remain: Skills, Quests, Inventory,
  Worn Equipment, Map, Home, Adventure Log and Settings. Retained Skills detail,
  Settings draft, panel close/reverse animation and normal game access pass the
  existing UI smoke suite. No second frame or navigation design is introduced.
- [ ] Current hosted and configured Simulator acceptance pass. Record actual
  counts/captures below; a build alone is not rendered or real-server proof.
- [ ] RUNBOOK DELTA: amend the product contract, handover, release record and PR
  to one app; remove the mode-selection setup step. Existing deployment/APNs and
  physical-device gates remain in the production runbooks.

## State and ownership contract

| State or trigger | Required behavior | Proof |
|---|---|---|
| Parent redraw, same root identity | Retain the default coordinator and its exact history/body-mass objects; do not load a discarded candidate cache | `testParentReconstructionKeepsDefaultCoordinatorHistoryOwner` changes only a unique on-disk history snapshot and verifies the mounted Home still displays the original workout |
| Same mounted Skills, new server totals | The visible grid updates from the coordinator's actual shared model | `testRetainedRootRendersChangesFromItsSharedProgressModel`: 15 → 16 |
| Active, notifications denied | Periodic real model reads and canonical discovery continue | `testLiveRootUsesCoordinatorWithNotificationsDenied` |
| Full-screen receipt open | Active workout reads continue through the same owner | `testFullScreenOutcomeKeepsForegroundReadsActive` |
| Canonical arrival during held read / repeated receipt | One follow-up after arrival; repeated canonical facts do not add refreshes | `PhoneWorkoutRefreshCoordinatorTests`, `testCurrentRootRefreshesSkillsForNewCanonicalRevisionsOnly` |
| Energy finalization during held reads / repeated arrival | One follow-up reads the new levels/history through the same coordinator; no synthetic receipt or weight mutation | `energyFinalizationForcesFollowUp`: Skills 17, two reads per model, one scheduled wait |
| Known / absent / wrong-scope / ambiguous workout result | Only a unique actual canonical workout links to its receipt; seen results stay accessible; stale captured actions cannot open a replacement scope | Three `PhoneOutcomeInboxTests` lookup/action cases, two hosted detail cases and the configured native tap |
| Saved connection changes while old read is held | Retire old Skills/history/source/mass and navigation before the replacement returns; discard old replies | `testSavedReadIdentityClearsRenderedStatsBeforeReplacementReturns`, coordinator/cache regressions |
| Cached / empty / failing reads | Preserve saved totals and timestamps, distinguish phone reads from Hevy discovery, retain usable history and Results | `PhoneWorkoutPresentationTests`, `PhoneWorkoutSyncPresentationTests` |
| Energy disabled / previously enabled | No new HealthKit consent; resume only existing enabled background observation | `PhoneEnergyLifecycleTests`, app delegate's consent gate |

## Existing writes retained at their real call sites

No new endpoint, scoring policy, migration or XP writer is introduced here.
Skills and history remain read-only server projections. Existing write contracts
remain covered through their stores and the configured app acceptance:

| User action | Existing owner and identity | Stale/failure behavior | Proof |
|---|---|---|---|
| Save connection | `ConnectionSettings.save`, secure endpoint/read identity and configuration generation; automatic bounded Watch publication | A failed save does not publish; saved scope change cancels old work | Shared connection tests in the Watch parity work order |
| Save body weight | `PhoneBodyMassStore`, existing dated measurement/mutation request; `/body-mass` | Preserve pending identity for retry; no cross-scope reply; refresh progress only after accepted mutation | Body-mass tests and configured 82.4 kg acceptance |
| Render canonical result | `PhoneOutcomeInbox`, canonical event ID and scoped rendered/seen retry intent; existing seen route | Persist retry on failure; duplicate rendering reuses event identity; no fabricated acknowledgement | Outcome inbox/presentation tests and configured server seen state |

Values shown in multiple places derive from `SkillGridViewModel`,
`PhoneAdventureLogViewModel` and the validated canonical inbox. The server's
scoped, validated payloads remain authoritative; no UI recomputes XP.

## Verification commands

Run one Apple compiler at a time on this Mac. Regenerate after deleting the
alternate root and renaming tests. The focused gate must report nonzero counts
for the named suites, with zero unexpected failures or skips:

```sh
./scripts/regenerate-project.sh
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad -configuration Debug \
  -destination 'platform=iOS Simulator,id=08D98ABF-284B-48AC-9003-13EA19EC51F9' \
  -derivedDataPath /tmp/ironroad-w7-ios-derived-data -jobs 2 \
  -parallel-testing-enabled NO \
  -only-testing:IronroadTests/PhoneWorkoutRefreshCoordinatorTests \
  -only-testing:IronroadTests/PhoneWorkoutPresentationTests \
  -only-testing:IronroadTests/PhoneWorkoutHistoryPolicyTests \
  -only-testing:IronroadTests/PhoneWorkoutSyncPresentationTests \
  -only-testing:IronroadTests/PhoneEnergyLifecycleTests \
  -only-testing:IronroadTests/PhoneOutcomePresentationTests \
  -only-testing:IronroadTests/PhoneOutcomeInboxTests test
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad -configuration Debug \
  -destination 'platform=iOS Simulator,id=08D98ABF-284B-48AC-9003-13EA19EC51F9' \
  -derivedDataPath /tmp/ironroad-w7-ios-derived-data -jobs 2 \
  -parallel-testing-enabled NO \
  -only-testing:IronroadUITests/IronroadWorkoutLoopTests \
  -only-testing:IronroadUITests/IronroadUISmokeTests test
python3 -m unittest discover -s tools/qa -p test_check_workout_phone.py
```

The configured `IronroadWorkoutOutcomeAcceptanceTests` runs against a fresh
disposable HTTPS QA server with the captured `qa/fixtures/full-body-a.json`
(six exercises, twenty-one sets; fresh identity and shifted dates only). The
same server projection supplies the expected totals: baseline 15 → 151 after
ingest, then 15 after deletion/correction. The test also saves 82.4 kg and checks
the canonical receipt and seen state. Test configuration stays out of source,
screenshots and public logs. This does not prove Fly or physical APNs delivery.

Finish with the signed combined Release, extension/signature resource audit,
`./scripts/regenerate-project.sh --check` after the generated project is
committed, independent source review and the roadmap branch release. Existing
Watch evidence is recorded separately; do not represent it as physical proof.

## HANDOFF NOTES

Root integrates the retained shell/coordinator and owns the compiler. Noether
owns app bootstrap/Settings and hosted regressions; Tesla integrates shared
Home/history and independently reviews root ownership; Lovelace migrates native
UI tests and maintains current Watch capture evidence. All edits are in the
same worktree, with disjoint file ownership while agents run.

Verification is in progress. Do not mark the node built or the PR release-ready
until the commands and configured loop above have actual evidence. Production
maintenance, APNs setup/physical devices and the pre-existing calibration
decision are separate operator/release work, not reasons to retain an alternate
phone application.
