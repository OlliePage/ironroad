# Phone level-up notification work order

**State:** notification surfaces/extensions, strict fallback skill art, native
Simulator presentation and the final integrated signed Release are qualified.
Node `nt-phone-level-up-surfaces` was claimed on `codex/workout-mini-app`; root
owns integration, roadmap publication and release. Physical APNs remains pending.
The parent contract is `2026-09-09-level-up-notification-channels.md`.

## Final build contract

1. Each actually raised skill gets one message naming its final recorded level.
   Chest 1 → 30 produces one Chest 30 congratulations, and another raised skill
   gets its own message. Canonical schema-2 progression is authoritative;
   schema-1 awards remain compatible. Compact cards contain no XP, count of
   crossed levels, combined skill summary, page footer or action text. Full
   recorded facts remain in the original workout detail.
2. A foreground banner shows one skill at a time. Its standard dismiss affordance
   consumes the current skill, and the final dismissal closes that workout's
   banner. Tapping the card opens the canonical workout detail. Captured
   event/scope/generation/content guard each local page action. One real canonical
   render retains the existing single workout receipt acknowledgement; advancing
   cards creates no additional seen write, and receipt success cannot skip the
   remaining cards. Inbox rows are keyed by receipt ID plus skill and do not
   acknowledge merely by appearing. No-level workouts and corrections remain
   neutral. Envelope-only fallbacks remain ordinary text.
3. `LevelUpNotificationContent.notices(for:)` and
   `make(eventID:skill:finalLevel:)` provide per-skill copy:
   “Congratulations!” / “Your Chest level is now 30.” The strict preview parser
   requires the known schema/route/category/skill token plus `level_up_version: 1`,
   `final_level: 1...99` and `notification_id = eventID + ".level." + skill.rawValue`.
   The parent event ID remains the canonical fetch and seen identity. Delivery
   identity is separate. Legacy combined metadata falls back to ordinary text.
4. The offline service extension prepares a bounded 256 × 256 PNG, at most
   256 KiB, from the known bundled skill image. It preserves alert text and
   metadata. Invalid metadata, missing art, renderer/file failures or expiration
   return the original content. A lock detaches completion before calling the
   handler, exactly once, including reentrancy, replacement and late image work.
   No network, Keychain, credentials, App Group or receipt state is involved.
5. The content extension renders the validated frozen preview with native paper,
   blue title and appropriately sized existing art. It creates no levels or seen
   intent. It is message-only, with no custom action. Phone level-up categories
   have no extra Open action; default system taps still use the existing app
   delegate's canonical route. Other categories retain their existing actions.
   Normal text uses the horizontal card; accessibility sizes place art above
   full-width text, fit the headline and preserve the body's selected size.
   The controller remeasures after width, typography or hosted content changes.
   Plain-text fallback follows the actual light/dark interface for contrast.
6. The 15 unchanged skill image sets live in `Apps/Shared/SkillIcons.xcassets`.
   Both extensions explicitly list only their required notification sources,
   Core model, skill catalog and (content only) paper/style/font. Neither target
   includes the shared-folder wildcard, game/connection code, credential build
   phase or shared entitlements. Both `.appex` bundles are embedded and signed.
7. After a native tap or foreground delivery, connection/offline/not-found
   fallbacks keep the validated skill's icon. The full strict preview remains
   only in the existing bounded process-memory envelope; art uses only its skill.
   Invalid or legacy metadata keeps the generic book. Parsing uses the original
   alert before text bounding, so truncation cannot turn invalid metadata valid.
   It adds no canonical facts, current levels, receipt writes or durable state.
   Decorative identifiers are `phone.outcome.fallback.icon.<skill>` and
   `phone.outcome.fallback.icon.generic`; icons remain hidden for spoken traversal.

The full **phone workout detail** retains its reference-style Continue/Skip
navigation; those controls are separate from notification cards. Its per-skill
intro names the final level and no longer counts intermediate level jumps.

The same service/content implementation files are compiled into the phone app
for hosted controls. Tests instantiate those implementations; there is no
alternate app route, fixture command or persisted notification state.

## Platform boundary

Apple owns the abbreviated system banner. The service supplies a local artwork
attachment, and the content extension supplies the expanded interface using
immediately available data and bundled files.
[Apple's notification interface documentation](https://developer.apple.com/documentation/usernotificationsui/customizing-the-appearance-of-notifications).

The service receives opted-in alerts (`mutable-content: 1`), has limited
processing time, and must finish both normally and on expiration.
[Apple's notification service documentation](https://developer.apple.com/documentation/usernotifications/modifying-content-in-newly-delivered-notifications).

## Mini tasks

- [x] Claim before implementation; extract unchanged shared parchment early.
- [x] Integrate strict preview and final per-skill content helper.
- [x] Prove original light-paper requirement RED in mounted banner/inbox views.
- [x] Prove per-skill and message-only amendments RED, then render separate final
  levels without action rows; preserve neutral/fallback cards and receipt guards.
- [x] Prove local attachment, failure/expiration/replacement behavior RED/GREEN.
- [x] Prove real expanded rendering, replacement and larger-text sizing; repair
  the observed split headline and light-interface fallback contrast.
- [x] Register explicit extension targets, move unchanged skill assets and update
  manifest/extractor/reference paths; audit signed Debug resources/entitlements.
- [x] Finish the targeted legacy OCR retry; all 112 distinct focused controls pass
  across the production-source run and its corrected 11-test OCR retry.
- [x] Complete signed Release/bundle qualification at `9e2ec96`.
- [x] Verify the committed generated project is current.
- [x] Reproduce the user-reported fallback icon loss in real banner/detail renders.
- [x] Prove the strict memory-preview and fallback icon amendment GREEN.
- [x] Root: actual native notification injection/expansion/default-tap evidence,
  distinguishing simulator/hosted evidence from physical APNs delivery.
- [x] Root: independent review and configured workout integration; evidence ready
  for branch release.
- [ ] Operator: physical phone/Watch delivery under the push runbook.

## Acceptance matrix

| Boundary | Concrete evidence |
| --- | --- |
| First skill, one 1 → 30 message, separate inbox rows | `testCanonicalGainedLevelBannerShowsOnlyFirstSkillFinalLevel`, `testLargeJumpShowsOneChestThirtyMessage`, `testCanonicalGainedLevelInboxHasOneFinalLevelRowPerSkill` |
| Dismiss one skill; last dismissal advances workout; stale action rejected | `testDismissingEachSkillThenRevealsNextWorkoutAndRejectsOldActions`; root real dismiss/tap UI proof pending |
| Seen success retains local cards and uses one canonical receipt | `testSeenSuccessKeepsRemainingSkillAndOnlyOneCanonicalReceipt`; 44 existing `PhoneOutcomeInboxTests` |
| Unmounted/stale scope and upgraded canonical rendering | Existing `PhoneOutcomePresentationTests` and `PhoneOutcomeProgressionPresentationTests`; corrected legacy OCR retry passed all 11 controls |
| Neutral workout/correction/envelope stays ordinary | `testNoLevelAndCorrectionBannersKeepNeutralSurfaces`, `testNoLevelAndCorrectionInboxRowsKeepNeutralSurfaces`, `testEnvelopeWordsCannotOptIntoCanonicalParchmentOrSeen`; correction presentation suite |
| Final-level grammar, one page per skill, signed changes | 12 `PhoneLevelUpSequenceTests` and existing detail/progression hosted controls |
| Strict preview and immutable per-skill identity | Core `LevelUpNotificationPreviewTests` and `LevelUpNotificationContentTests`, dependency checkpoint `675836e` |
| Real bounded image and exact alert preservation | `testRealServiceAttachesBoundedBundledArtAndPreservesAlert`, `testEveryKnownSkillHasBundledThumbnailWithinBounds` |
| Invalid/legacy/missing art and write failure | `testInvalidMetadataKeepsOriginalAndDoesNoImageWork`, `testLegacyAggregateAlertRemainsOrdinaryTextWithoutImageWork`, `testMissingArtAndRenderFailureCompleteOriginalOnce`, `testMissingBundledImageAndUnwritableDirectoryFallBack` |
| Expiration, late result, replacement and reentrancy | `testExpirationDuringPreparationRejectsLateAttachment`, `testReplacementCompletesBothRequestsOnceAndRejectsOldResult`, `testCompletionCanReenterExpiryWithoutDeadlockingOrRepeating` |
| Expanded exact final-level preview and replacement | `testExpandedContentUsesPaperAndExactStoredText`, `testAnotherSkillFromSameWorkoutReplacesItsDistinctPreview`, `testInvalidReplacementClearsPriorSkillArtAndKeepsPlainText` |
| Larger text, whole headline and light/dark fallback | `testLargerTextReflowsOneFinalSkillLevelAndUpdatesPreferredHeight`, `testPlainFallbackRemainsReadableInALightInterface`; actual exported captures below |
| No custom native level-up action; compatible other routes | `levelUpCategoryHasNoCustomAction` checks the actual `UNNotificationCategory` builder; 10 coordinator tests |
| Strict fallback icon without canonical authority | `testConnectionFallbackBannerKeepsTheStrictPreviewSkillIcon`, `testOfflineAndUnavailableDetailsKeepTheStrictPreviewSkillIcon`, `fallbackArtRequiresStrictOriginalMetadata`, `sameWorkoutFallbackUsesTheLatestTappedSkillAndClearsWithScope`; actual Chest/Triceps icon-only differences, unchanged text/state and no receipt writes |
| Signed embedding and minimal resources | Debug and signed Release bundle audits passed at `9e2ec96`; fallback amendment does not change either extension |
| Actual system notification and native opening | Final exact two-skill native UI case passes with distinct current-body assertions; expanded artwork inspected. Native service-attachment/APNs delivery remains physical evidence |

## HANDOFF NOTES

- Phone source, generated project and unchanged asset moves are committed at
  `9e2ec96`. Independent review of that fixed checkpoint found no blocker in the
  extension, notice, banner, sequence, category and resource-target scope.
  `scripts/regenerate-project.sh --check` passed five project tests and confirmed
  the committed project is current; log:
  `/tmp/ironroad-phone-notification-project-final-check.log`. `git diff --check`
  also passed. Native system execution and physical delivery remain separate
  root/operator gates below.
- Root contract merged at `7dafa5d`; root published claim-only `e4279a5`.
  Shared paper checkpoint `5c56913` preserves its Canvas/texture/bevel/shadow;
  five signed hosted controls passed in `/tmp/ironroad-shared-parchment-green.log`.
  Core preview landed as `37ff099`; final per-skill helper/fixtures as `272b6ca`
  (upstream `675836e`). Root owns APNs payload/outbox integration.
- Meaningful RED logs: `/tmp/ironroad-phone-notification-banner-red.log`
  (two visible-paper failures); `/tmp/ironroad-phone-notification-extensions-red.log`
  (15 hosted controls, missing art/completion work/expanded paper);
  `/tmp/ironroad-phone-per-skill-banner-red.log` (old combined copy);
  `/tmp/ironroad-phone-final-level-copy-red.log` (12 sequence tests, two obsolete
  jump-count assertions); `/tmp/ironroad-phone-message-only-and-large-text-red.log`
  (13 hosted plus 10 coordinator controls, rejected buttons/dismiss-all behavior,
  split large headline, white-on-white fallback and native custom Open action).
- Latest production source ran in `/tmp/ironroad-phone-notification-final-green.log`:
  all **66 Swift tests / 3 suites** and **45 of 46 hosted XCTest controls / 7 classes**
  passed. The sole failure was an older banner-upgrade OCR assertion reading the
  pixel font's `level` as `leyel`. Only that narrow OCR expectation changed; exact
  canonical copy and receipt identity remain independently asserted. The targeted
  rerun `/tmp/ironroad-phone-notification-ocr-retry-green.log` passed all 11 tests,
  exit 0. Together these qualify all 112 distinct controls; the earlier process
  itself remains exit 65 and is not relabelled green.
  Result bundle:
  `/tmp/ironroad-w3-derived-data/Logs/Test/Test-Ironroad-2026.09.09_14-46-42-+0100.xcresult`.
  Targeted retry bundle:
  `/tmp/ironroad-w3-derived-data/Logs/Test/Test-Ironroad-2026.09.09_14-53-38-+0100.xcresult`.
- Final production captures are in `/tmp/ironroad-phone-message-only-attachments/`:
  Chest 30 banner `90FAE884-91C1-4651-8409-A313AE8B5861.png`;
  expanded Chest 30 `84A66F47-1652-4261-8610-C387DBE6F20F.png`;
  expanded Triceps 2 `32E1893F-FC9E-4BA6-A9A6-E59B557AF26D.png`;
  larger-text Flexibility 99 `2D8D8853-F712-4E82-BC24-D81A66CF1BEF.png`;
  light fallback `F1900F0A-DB8D-4E80-96FD-C1462084BEC6.png`;
  distinct inbox rows `3433C694-6740-43F6-A384-8B4F8FE3B191.png`;
  remaining Triceps after seen `D6A83048-C315-4EA3-BDF7-1A98145D7C4A.png`.
  These supersede captures with combined copy, action rows or a split headline.
- Skill PNG bytes/names remain unchanged. Source/output SHA256 and manifest paths
  passed `/tmp/ironroad-notification-skill-assets-check.log`. The extractor now
  targets the new catalog. No standalone manifest validator existed; direct hash
  verification was used. Root owns the HANDOVER path update.
- Debug bundle audit: `/tmp/ironroad-phone-notification-debug-bundle-audit.log`.
  It checks actual signatures, embedding/versions, 15 compiled skill assets,
  font presence, no forbidden resources/shared entitlements, and exact source
  whitelists in `project.yml`. The audit script is
  `/tmp/ironroad-phone-notification-bundle-audit.py`. Signed iOS Simulator Release
  passed at `9e2ec96`, exit 0:
  `/tmp/ironroad-phone-notification-release.log`. The same audit passed against
  the actual embedded Release bundles:
  `/tmp/ironroad-phone-notification-release-bundle-audit.log`.
- Later fallback icon amendment RED:
  `/tmp/ironroad-phone-fallback-icon-red.log`, exit 65, two hosted tests and six
  expected assertions. Chest/Triceps banners and offline/not-found details had
  identical icon pixels for valid and invalid metadata. Text, neutral fallback
  state and receipt checks passed. The repair adds strict in-memory art metadata
  and reuses one decorative skill/book component in both existing phone surfaces.
  Focused GREEN passed all **46 Swift tests / 1 suite + 21 hosted XCTest controls /
  2 classes**, exit 0, in `/tmp/ironroad-phone-fallback-icon-green.log`. This includes
  the two new metadata/scope controls and both actual icon renderer controls,
  plus the existing canonical upgrade, queue and seen-ownership regressions.
  Result bundle:
  `/tmp/ironroad-w3-derived-data/Logs/Test/Test-Ironroad-2026.09.09_15-32-31-+0100.xcresult`.
  The amendment changes only the phone envelope/two fallback surfaces and their
  tests; extension sources/resources/project remain identical to the signed
  Release qualification above. Root owns final integrated app/native UI gates.
- Fallback repair checkpoint `022ee98` has exported, visually inspected captures
  under `/tmp/ironroad-phone-fallback-icon-attachments/`: Chest banner
  `694FDB01-32A8-4A52-A37C-C65931FA1C7B.png`, Triceps banner
  `43FB4DAA-2D87-411C-B5E8-91C53FF69D81.png`, offline Chest detail
  `95384134-AF4E-4D47-9BEB-B90EB8047C92.png`, offline Triceps detail
  `02EC261D-58D1-4D76-9D18-5396953E2FC5.png`, and unavailable Triceps detail
  `7329310A-492C-4A01-9662-F4470A824EA5.png`. The decorative art now matches the
  preview skill; the existing neutral connection state remains. Hosted detail
  fixtures use the Journey history-label default; the actual mini-root continues
  supplying its existing Workouts label.
- Phone simulator `9C448242-A4D0-4C57-BF38-EC74FB857CB0`, derived data
  `/tmp/ironroad-w3-derived-data`, jobs 1, no parallel simulator tests. Watch uses
  its own worktree/devices/cache; compiler intervals are coordinated. Root owns
  configured/native UI tests, roadmap, runbooks, publication and final release.


### Final integrated native phone checks

Root's Debug test build after Shared connection ownership and independent Watch
integration passed (`/tmp/ironroad-native-watch-integrated-ios-build.log`). The
subsequent strict checks each passed exactly once with zero skips or failures:

- `/tmp/ironroad-native-notification-final-watch.json` and `.xcresult`: Chest 30
  then Triceps 2 system banners, real parchment content extension, actual default
  opening and distinct matching preview bodies/icons. The app is intentionally
  unconfigured in this test; it truthfully offers connection to the Ironroad
  server. Preview display is not a canonical receipt acknowledgement.
- `/tmp/ironroad-native-watch-integrated-phone-loop.json` and `.xcresult`: normal
  Workouts experience against real local HTTPS, captured workout import, separate
  skill banners, canonical navigation/seen/history, Stats 15 → 151 → 15, manual
  82.4 kg, and one deletion correction with final unseen count zero. No app
  fixture mode or real Hevy/Fly request.

The two-skill native capture was exported under
`/tmp/ironroad-native-notification-final-watch-attachments/`; root inspected
`1D654E92-D75E-4B17-B612-58C7E2D1D4DC.png` (expanded Triceps) and
`141F6EB7-EC6A-4270-82FB-3503CA4FE121.png` (matching app preview). This is local
Simulator delivery; hosted thumbnail generation and actual native APNs delivery
remain separate kinds of evidence. Later Watch-only styling does not change
these phone behavior inputs. Final combined Release/bundle audit follows below.


Final root signed iOS Simulator Release at `bc2e877` passes:
`/tmp/ironroad-native-watch-integrated-ios-release.log`. The bundle audit also
passes for both actual embedded notification extensions: correct category and
message-only interaction, signatures, matching versions, exactly 15 skill assets,
explicit source/resource lists and no shared sensitive entitlements. Root verified
the phone and embedded independent Watch signatures and version agreement.
Receipts: `/tmp/ironroad-native-watch-integrated-release-bundle-audit.log` and
`/tmp/ironroad-native-watch-integrated-release.json`. This completes affected
local Apple qualification; it does not install or provision a physical device.
