# One Ironroad app: complete the workout loop in its existing shell

**Node:** `sh-unified-phone-app`. **Branch:** `codex/workout-slice-integration`.
**Delivery:** existing draft PR #60, branch-qualified implementation. This is not a
second builder-plan PR. The original plan was saved on master through PR #54.

Ollie's correction is binding: build useful increments of the same app. The
workout-to-level loop must complement the finished game. The three-tab alternate
root and Workouts/Journey mode switch are withdrawn. Preserve the accepted
top/bottom stone navigation, panels, state retention and actual game access.

## Latest presentation review — September 9

Ollie's three follow-up changes keep this same app and its shared services:

- The staggered current/base skill numbers need a clearly visible forward slash.
  Use a warm cream stroke with a dark backing in points; preserve the number
  columns, boost/drain colors, accessibility and grid dimensions.
- Foreground congratulations belong at the app's top safe area, floating over
  navigation. The previous 82 pt inset made the notice look embedded in Skills.
  Keep the root-owned queue and receipt behavior, use an 8 pt inset, and honor
  Reduce Motion. The banner must survive a switch to Home without moving the
  underlying rail. Existing native background push and modal deferral remain.
- Replace the old two-rectangle book glyph in Log, workout rows/detail and the
  empty state with the accepted `NavLog` leather journal asset. Reuse its shared
  nearest-neighbor artwork at existing sizes; no duplicate icon set is needed.

The new native top-position assertion first failed with
`bannerWasNotAtAppTop` against the old 82 pt placement:
`/tmp/ironroad-phone-review-top-red.xcresult` (one intended case failed, 38.571 s).
The failure is behavioral evidence, not a compile or setup failure.

Production follow-up `58fc9ef` passes **34 focused tests**, zero failures/skips,
including the unchanged native Skills density/reachability check. The actual
21:20 capture shows a clear slash on every cell without moving the grid. Evidence:
`/tmp/ironroad-phone-review-focused-summary.json` and `.xcresult`.

The first configured attempt after the position fix exposed an incorrect extra
test comparison: the connected shell's AX bounds include the source tab. The
inspected banner is at y=70, alongside the top rail at y=68; it is visibly above
the Skills content. Test-only `6d49078` compares the real destination content,
while retaining the top-rail bound, app-frame containment and unchanged bottom
rail assertions. That attempted bundle is not a pass. The final configured
run at `9fd66fa` **passes its one exact case**, zero failures/skips/expected
failures. It also scopes the workout-row query to Log: after the added Home
traversal, a global title query selected Home's retained card behind the panel.
The two intermediate history attempts are not passes; the final test retains
the real visible/hittable row tap and complete stored-detail/result assertions.

`/tmp/ironroad-phone-review-top-final.json` and `.xcresult` prove top placement
over Skills and Home, separate final-level messages, unchanged navigation,
canonical Continue/Skip/View levels/seen, saved workout reopening, **15 → 151 → 15**,
manual **82.4 kg** and final unseen **0**. The inspected native captures at
21:44–21:45 show the new slash and finished journal art. The gallery copies the
actual attachments byte-for-byte.

The current signed combined Simulator Release also passes at `9fd66fa`:
phone/embedded Watch signatures, matching versions, independent Watch flag,
both notification extensions' signature/resource/entitlement audit, absence
of bundled connection credentials and reproducible project generation.
Evidence: `/tmp/ironroad-phone-review-release.json`, `.log`,
`/tmp/ironroad-phone-review-extension-audit.log` and
`/tmp/ironroad-phone-review-project-check.log`. The shared slash is included in
the rebuilt Watch binary; this is not a physical install or APNs transport claim.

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
- [x] Home and Adventure Log use the same real workout detail; a known canonical
  result opens through the scoped inbox, never an invented event ID.
- [x] All eight existing rail destinations remain: Skills, Quests, Inventory,
  Worn Equipment, Map, Home, Adventure Log and Settings. Retained Skills detail,
  Settings draft, panel close/reverse animation and normal game access pass the
  existing UI smoke suite. No second frame or navigation design is introduced.
- [x] Current hosted and configured Simulator acceptance pass. Record actual
  counts/captures below; a build alone is not rendered or real-server proof.
- [x] RUNBOOK DELTA: amend the product contract, handover, release record and PR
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

## Initial single-app qualification — September 9

- Production source `11f2fa757a12902d25763a6cbb40d0b0ccec0a08` passes
  **115 affected phone tests**, zero failures, skips or expected failures:
  **94 model/hosted cases** and **21 native navigation cases**. The structured
  summary is `/tmp/ironroad-unified-phone-final-summary.json`; the corresponding
  `.xcresult` and `.log` use prefix `/tmp/ironroad-unified-phone-final`.
  This includes all seventeen existing smoke cases and four single-app cases.
- The existing 65%-of-panel Skills density assertion first caught a real
  regression. Retaining the full eight-tab frame required an 84 pt minimum row
  and 132 pt read-status reserve. The unchanged assertion now passes, and the
  inspected 20:13 capture shows all fifteen skills in the first viewport.
- The QA runner's **12 negative controls pass**. It refuses non-QA devices,
  bundled credentials, wrong/empty/skipped test results and incomplete final
  server state. No production endpoint, pre-ingested app fixture or push
  permission is needed by the configured acceptance.
- Test-only follow-up `cbe85bd` preserves the production source above. Actual
  coordinate input opens the visible, enabled Body weight row even though the
  retained AX snapshot reports its Close button across the entire panel and
  `isHittable=false` on that row. Ordinary Save confirmed 82.4 kg on the server.
  The acceptance now scrolls back to the confirmation inserted above the Form's
  retained position. It still requires the actual destination, exact confirmation,
  real manual reading, correction and seen state. No production hit-testing
  behavior was changed to satisfy a snapshot. This does not prove VoiceOver.
- Earlier failed bundles remain under prefixes
  `/tmp/ironroad-unified-phone-final-20260909` and
  `/tmp/ironroad-unified-phone-touch-20260909`. They are not passing configured
  acceptance evidence; the latter also exposed a secondary test-teardown crash,
  fixed by guarding the capture's optional test state.
- The final configured case on `cbe85bd` **passes once, with zero failures,
  skips or expected failures**. Evidence prefix:
  `/tmp/ironroad-unified-phone-retained-form-20260909` (`.json`, `.xcresult`, private
  `.log`). Normal Settings setup precedes the actual webhook of the captured
  six-exercise/twenty-one-set workout. Separate skill banners, canonical
  Continue/Skip, stored View levels, Stats **15 → 151**, seen acknowledgement,
  saved-workout receipt reopening and retained Back navigation all pass. The
  manual **82.4 kg** save and exact visible “Weight recorded.” capture match the
  server. Deletion then produces a neutral correction, total **15** and unseen
  **0**. No application fixture mode, live Hevy/Fly or APNs transport is claimed.
  The disposable server/database are cleaned up by the runner.

- The combined **signed iOS Simulator Release passes** on `cbe85bd`, including
  the independent Watch and both notification extensions. Strict signatures,
  matching versions, independent-Watch flag, exactly fifteen skill assets in each
  extension, the content font, bounded source/resource entitlements and absence
  of bundled world credentials pass inspection. Evidence:
  `/tmp/ironroad-unified-phone-release.json`, `.log` and
  `/tmp/ironroad-unified-phone-extension-audit.log`. The embedded Watch executable
  hash is unchanged from the qualified `56ddab9` Watch Release.
- Project generation **passes** after the generated project was committed:
  `/tmp/ironroad-unified-phone-project-check.log`. Independent source review
  approves shared ownership, scoped canonical navigation and the bounded native
  touch acceptance; no production review blocker remains for this correction.

The
[phone gallery](../../../design/demos/unified-phone-workout-loop/index.html)
contains only actual native captures, with source and attachment provenance.

## HANDOFF NOTES

Root integrates the retained shell/coordinator and owns the compiler. Noether
owns app bootstrap/Settings and hosted regressions; Tesla integrates shared
Home/history and independently reviews root ownership; Lovelace migrates native
UI tests and maintains current Watch capture evidence. All edits are in the
same worktree, with disjoint file ownership while agents run.

Local qualification for this single-app correction is complete. The node may
move to `branch`, with this file as its evidence; it is not merged or live.
Ollie has authorised the production/device rollout and retained the current XP
formula with pacing calibration deferred. The old estimate is no longer a
release target; the [decision record](../../operations/2026-09-09-xp-calibration-deferred.md)
preserves the discrepancy and the active regression checks. APNs setup and
actual deployment/device proof remain in the release record.
The plan and punch cards retain one app and shared progression for future game work.
