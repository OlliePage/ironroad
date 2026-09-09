# Phone level-up parchment work order

**State:** focused implementation GREEN on `codex/workout-mini-app`, under the active
`sh-workout-mini-app` claim. User reference: the OSRS Construction level dialog
shared on 2026-09-09. This is a native SwiftUI refinement, with the existing skill
icons and bundled RuneScape typeface; no generated image or new bitmap asset.

## Contract and ownership

The first screen for an actual workout level increase is a compact parchment
panel: raised border, skill icon on the left, centred pixel text, blue
congratulations and a simple Continue prompt. One actual raised skill appears per
page. Detailed stored XP and Stats remain available immediately after the final
Continue or Skip. Corrections and workouts without a level increase keep their
existing neutral presentation.

The phone owns this presentation grammar, derived only from validated canonical
facts. Schema 2 uses `progression.skills` with `levelAfter > levelBefore`; schema
1 uses its stored award before/after levels. It never derives a level from XP,
celebrates a decrease, or replaces the server's persisted receipt copy.

- A one-level increase says “Congratulations, you just advanced a Chest level.”
  and “Your Chest level is now 2.”
- The fixed skill names select the article correctly: “an Endurance level”.
- A jump says “Congratulations, you just advanced 3 Chest levels.” and “Your
  Chest level is now 4.”
- The unobtrusive caption “Stats at recorded update” and recorded date distinguish
  these immutable receipt facts from the latest Stats fetch.
- The visible prompt is “Tap here to continue”, with accessibility label
  “Continue”. Multiple pages say “Level-up 1 of N”.

Owned files: `Apps/iOS/PhoneWorkoutOutcomeScreen.swift`, a small phone-only page
state/component, corresponding `AppsTests/iOS` tests, generated Xcode project and
this work order. Root retains Core/wire/server and the configured end-to-end
`IronroadWorkoutOutcomeAcceptanceTests.swift`, roadmap, integration and release.

## Interaction and safety boundary

Intro pages render statically and immediately, including Reduce Motion. Continue
advances one actual skill; the final page opens all existing receipt details with
no extra timer. Toolbar Skip opens those details immediately and works under
Reduce Motion. Non-level-up workout details retain their existing 650 ms staged
reveal (or immediate facts with Reduce Motion); corrections remain immediate.

The real canonical view task continues to acknowledge the captured canonical
item with its captured presentation generation. Constructing pages or advancing
them never acknowledges a receipt. A held/failed acknowledgement cannot block
Continue, Skip or details. A new event or connection resets page progress; a
same-ID canonical upgrade updates facts without replaying an already completed
intro. A captured obsolete page action cannot advance a replacement page.

Stable UI identifiers:

| Control | Identifier |
| --- | --- |
| Visible parchment dialog | `phone.outcome.level-up.dialog` |
| Continue | `phone.outcome.level-up.continue` |
| Multi-page count | `phone.outcome.level-up.page` |
| Toolbar Skip | `phone.outcome.skip` |
| Existing stored action | `phone.outcome.action` |

## TDD and acceptance matrix

- [x] Prove the old mounted single-skill view lacks the requested congratulations
  and Continue prompt (meaningful UI RED, not a compile failure).
- [x] Implement canonical page selection and guarded Continue/Skip. Cover single
  increment, multi-level jump, multi-skill order, signed schema-2 collateral,
  neutral no-level/correction, event/scope reset, stale action rejection and
  same-ID upgrade after completion.
- [x] Render the native parchment component in the real outcome screen. Keep
  immutable stored details, action routing and receipt guards.
- [x] Adapt existing facts tests to explicitly finish the new intro; retain
  assertions about raw XP, signed current Stats, fallback upgrade, held receipts
  and constructed stale view identities.
- [x] Run focused signed model/hosted tests; export and inspect actual current-v2
  single and multi-skill phone captures, including a later page and details.
- [ ] Root: configured real-workout UI continues through every visible page and
  invokes the existing stored View levels action; final integrated gates.
- [ ] Root: claim release/PR integration.

| Boundary | Focused test evidence |
| --- | --- |
| Single increment/jump/multiple gains | `singleIncrement`, `skillArticles`, `multipleSkillsAndJump`; hosted `testSingleSkillStartsWithParchmentCongratulations`, `testMultipleSkillsContinueToRecordedFactsWithReceiptHeld` |
| Raw award differs from signed current Stats | `signedCollateralUsesCanonicalProgression`; hosted `testSignedCurrentStatsCelebrateOnlyTheIncreasingSkill`, retained `testRawAwardAndSignedCollateralStatsRenderSeparately` |
| No-level and correction | `neutralItems` covers both positive and negative corrections; hosted `testNonLevelWorkoutKeepsItsTimedFactsWithoutParchment`, retained four `PhoneCorrectionPresentationTests` |
| Next event or changed connection | `replacementPresentationRejectsOldActions`, `stalePageCannotSkipTheNextSkill`; retained hosted `testNextDetailResetsRevealBeforeItsReceiptCompletes` |
| Same-ID canonical upgrade | `sameIDUpgradeAndCompletion`, `skipKeepsDetailsVisible`; retained hosted `testMountedSameIDUpgradeKeepsCompletedRevealAndUpdatesStats` |
| Same-ID no-level → gain while the old reveal is running | `testNoLevelUpgradeOpensCompleteFactsImmediatelyAfterContinueOrSkip` mounts the no-level receipt, upgrades before its first timer beat, then separately completes Continue and Skip and captures all facts immediately |
| Constructed/stale/fallback content | `unmountedPageHasNoProgress`; retained hosted `testConstructedSchemaTwoDetailCannotAcknowledgeReplacementScope`, `testConstructedDetailCannotAcknowledgeAnotherScope`, `testMountedFallbackAcknowledgesOnlyAfterCanonicalUpgrade` and banner counterparts |
| Held receipt | `testMultipleSkillsContinueToRecordedFactsWithReceiptHeld`, retained `testReceiptNetworkWaitDoesNotBlockReveal` |
| Reduce Motion | `testReduceMotionSkipOpensAllFactsImmediately`; retained `testReducedMotionRendersCanonicalFacts` after explicit Continue transitions |
| Stored details/level cap | Retained `testCanonicalPresentationVariantsRenderStoredFacts` covers no-level, single level, arrival at 99 and staying at 99 |
| Actual button reachability | Root configured UI will tap first Continue, Skip remaining pages and invoke stored View levels; pending integration |

## Gate and capture commands

Use the session-owned phone `9C448242-A4D0-4C57-BF38-EC74FB857CB0` only, with
`-derivedDataPath /tmp/ironroad-w3-derived-data -jobs 2
-parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1`.
The scheme is `Ironroad`, target `IronroadTests`; include the focused level-up,
existing outcome/progression presentation and correction suites. Signed simulator
tests are required. Regenerate the project after new files, check the generated
project and `git diff --check` before the checkpoint. No backend or formula
change needs a fresh Linux run for this visual-only checkpoint.

## HANDOFF NOTES

- Parent approved the canonical fact-derived copy boundary without Core/wire
  changes. Root source `9ad9049` was normally merged at `849dfc2` before edits.
- `PhoneLevelUpSequence` owns only presentation progress. The optional injected
  instance in `PhoneWorkoutOutcomeScreen` is a hosted-test seam; production
  creates a `StateObject`. Hosted facts tests mount first and drive the exact
  guarded transition used by the real Continue/Skip controls. Root's configured
  XCUI test remains the real button-press proof.
- Meaningful UI RED: `/tmp/ironroad-osrs-level-up-red.log`, signed bundle
  `/tmp/ironroad-w3-derived-data/Logs/Test/Test-Ironroad-2026.09.09_13-12-36-+0100.xcresult`.
  `testSingleSkillStartsWithParchmentCongratulations` executed against the old
  view and failed four expected visible-content assertions: no congratulations,
  no recorded new-level sentence, no Continue, and premature XP breakdown.
- Intermediate runs exposed one incorrectly categorised no-level test fixture
  and Vision's pixel-font confusables (`adyanced`, `leyel`, Cyrillic `р`). The
  fixture now carries the correct stored View workout action. The hosted OCR
  helper normalises only those three glyph readings; model tests assert exact
  production copy. These harness fixes are not counted as behaviour RED evidence.
- Fixture screenshots are controlled model receipts rendered by the real phone
  view; they are distinct from root's configured workout-through-HTTPS proof.
- Physical VoiceOver traversal remains operator evidence. Stable labels and
  reachable simulator actions do not claim physical VoiceOver proof.
- Focused signed GREEN: `/tmp/ironroad-osrs-level-up-final-green.log`, exit 0;
  **23 hosted XCTest tests across four classes plus 11 Swift tests in one suite**.
  Bundle:
  `/tmp/ironroad-w3-derived-data/Logs/Test/Test-Ironroad-2026.09.09_13-25-16-+0100.xcresult`.
  This includes all five new rendered controls and the existing outcome,
  progression and correction presentation gates, without a skipped test.
- Final exported attachments under `/tmp/ironroad-osrs-final-attachments/` were
  visually inspected. Single and multi pages preserve the recorded skill,
  plural count, target level and Continue; the completed details retain raw XP,
  canonical current before/after Stats and View levels:

  | Capture | File in that directory |
  | --- | --- |
  | Single Chest 1 → 2 | `900081C3-A12F-49B7-BCC8-3FAC1F8D69E9.png` |
  | Multi, Chest 1 → 4, page 1 of 2 | `069CCFB1-5D19-4014-8E48-E30CDF227328.png` |
  | Multi, Triceps 1 → 2, page 2 of 2 | `5729C278-B570-4957-B269-E331BC5DA302.png` |
  | Completed multi receipt facts | `91D2473C-4142-4514-BA7B-C325EC383AE4.png` |
  | Positive current Triceps change with Chest declining | `712B1C41-AD77-417B-9972-9FF4F2A4B308.png` |
  | Reduce Motion, after Skip | `441F76C7-8431-48E6-8BBE-C13E43743448.png` |

- The generated project includes all four new source/test files. After source
  checkpoint `0e75a7e`, `scripts/regenerate-project.sh --check` passes (including
  five generator tests), log `/tmp/ironroad-osrs-project-check.log`.
  `git diff --check` passes. Root retains integrated build, configured-button
  and branch-release evidence.
- Independent review identified a no-level → gained-level same-ID timing edge:
  the new parchment could finish while its earlier details timer was still at
  phase 0. The hosted regression above reproduced missing raw XP, current Stats
  and View levels after both Continue and Skip (eight expected assertions), log
  `/tmp/ironroad-osrs-upgrade-red.log`. The canonical-content render task now
  primes the complete facts phase when it activates actual gains. The existing
  captured-identity/yield/seen boundary is unchanged, and the old timer cannot
  lower that final phase.
- Final timing-repair GREEN supersedes the prior test count:
  `/tmp/ironroad-osrs-upgrade-green.log`, exit 0; **24 hosted XCTest tests across
  four classes plus 11 Swift tests in one suite**, no skips. Bundle
  `/tmp/ironroad-w3-derived-data/Logs/Test/Test-Ironroad-2026.09.09_13-32-07-+0100.xcresult`.
  Final project check (including five generator tests),
  `/tmp/ironroad-osrs-upgrade-project-check.log`, and `git diff --check` pass.
  The seven-line production correction changes no visual layout; the inspected
  single/multi captures above remain representative of the final design.
