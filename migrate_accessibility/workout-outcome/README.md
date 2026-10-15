# workout-outcome

The workout outcome screen's spoken text, reveal speed-up and large-text layouts, and the receipt, banner and sync status grouping. Removed on 4 October 2026 (node `sh-remove-accessibility`); stored in `WorkoutOutcomeSpokenText.swift.txt`. Line numbers are those before the removal, at commit `dfe677d4`. The screens are unchanged for a player with the settings off.

| Piece | What it did for the player | Original | Removed in | Screen |
|---|---|---|---|---|
| Skill-award label, row labels, grouping, Dynamic Type layouts and Reduce Motion reveal | `skillAwardAccessibilityLabel` spoke each award ("Chest, plus 374 XP, boosted by muscle memory, times 1.5x"); level rows spoke "level 3 to 5, gained 2 levels". With Reduce Motion the reveal jumped to its final phase and hid the Skip button (`systemReduceMotion`, `reduceMotionOverride`; the app keeps a plain `revealImmediately` flag for tests). At accessibility text sizes the totals stacked vertically and the skills grid had one column. | `Apps/iOS/PhoneWorkoutOutcomeScreen.swift:9, 11, 32, 39-40, 56, 70, 75-76, 90, 116, 151, 225, 394, 440, 444, 501-502, 520, 540-541, 616, 645, 687-701, 726` | dbeb4424 | Workout outcome |
| Banner dismiss label and grouping | Named the dismiss button, grouped the banner and hid its icons. | `Apps/iOS/PhoneOutcomeBanner.swift:114, 117, 235, 249` | dbeb4424 | Outcome banners |
| Receipt grouping | Grouped the receipt and its tiles. | `Apps/iOS/PhoneActivityReceiptView.swift:59, 114, 175` | dbeb4424 | Workout outcome, activity receipt |
| Sync status grouping | Grouped the status lines. | `Apps/iOS/PhoneWorkoutSyncStatusView.swift:44` | dbeb4424 | Workout sync status |
| Read status grouping | Grouped the status lines. | `Apps/iOS/PhoneReadStatusView.swift:24` | dbeb4424 | Read status |
| Tests of the spoken award label and large-text forge | Checked the muscle-memory label text, the forge at accessibility text size, and the skill grid at accessibility size. | `AppsTests/iOS/PhoneOutcomePresentationTests.swift:45, 49, 67, 90, 93-107, 152, 161-192, 222, 259, 409, 566, 571` | dbeb4424 | Workout outcome |
| Reduce Motion reveal policy test | Pinned that Reduce Motion exposes the final phase; the same check now runs under the name `immediateRevealPolicy`. | `AppsTests/iOS/PhoneOutcomeInboxTests.swift:883-884, 887, 891` | dbeb4424 | Workout outcome |
| Accessibility-size lamp recovery render | Rendered the recovery panel at accessibility3. | `AppsTests/iOS/PhoneLampSpendRecoveryTests.swift:174, 177, 183` | dbeb4424 | Lamp recovery |
| Accessibility-size standards render | Rendered the standards report at accessibility3. | `AppsTests/iOS/PhoneStrengthStandardsPresentationTests.swift:10-12, 19, 23-26, 33-34` | dbeb4424 | Strength standards |
| Large-type skill name fit | Measured skill names at extraExtraExtraLarge text. | `AppsTests/iOS/PhoneActivityReceiptPresentationTests.swift:321-324, 330, 335-339` | dbeb4424 | Activity receipt |
| `reduceMotionOverride: false` arguments | Passed the explicit default. | `AppsTests/iOS/PhoneCorrectionPresentationTests.swift:16, 65, 87` | dbeb4424 | Workout outcome |
| `reduceMotionOverride: false` arguments | Passed the explicit default. | `AppsTests/iOS/PhoneLevelUpPresentationTests.swift:18, 41, 65, 82, 99` | dbeb4424 | Level-up outcome |
| `reduceMotionOverride: false` arguments | Passed the explicit default. | `AppsTests/iOS/PhoneOutcomeProgressionPresentationTests.swift:44, 91, 114` | dbeb4424 | Workout outcome |
| `reduceMotionOverride` argument | Asked for the final phase straight away (kept as `revealImmediately: true`). | `AppsTests/iOS/PhoneWorkoutPresentationTests.swift:537` | dbeb4424 | Workout outcome |
