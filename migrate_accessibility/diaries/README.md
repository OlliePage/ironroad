# diaries

Spoken text for the Achievements diary list, the celebration screens and the Log tab's diary mark. Removed on
4 October 2026 (node `sh-remove-accessibility`); stored in `DiarySpokenText.swift.txt`. Line numbers are those
before the removal, at the merge commit `bc8c1cf9`.

| Piece | What it did for the player | Original | Removed in | Screen |
|---|---|---|---|---|
| `DiaryCopy.checklistRowAccessibilityLabel` | Read a checklist row as "task, diary name, tier. Next / Ticked / Ticked just now." | `Sources/IronroadCore/Diaries/DiaryCopy.swift:128-133` | 227d8c88 | Diary celebration, task page |
| `DiaryCopy.claimedAccessibilityLine` | A "Claimed. ... added to your inventory." sentence. It was never called. | `Sources/IronroadCore/Diaries/DiaryCopy.swift:135-137` | 227d8c88 | none (dead) |
| `DiaryCopy.diaryMarkAccessibilityLabel` | Named the scroll glyph in the Lifts list: "Counts towards a diary task". Also a registry string. | `Sources/IronroadCore/Diaries/DiaryCopy.swift:234-236` | 227d8c88 | Log tab, Lifts list |
| `DiaryCopy.tierPhrase` | One tier's clause: "Easy complete", "Medium 3 of 5", "Hard not started". | `Sources/IronroadCore/Diaries/DiaryCopy.swift:238-244` | 227d8c88 | Achievements list, celebration tier bar |
| `DiaryCopy.diaryRowAccessibilityLabel` | The whole list row as one sentence: "Barbell, 12 of 21 tasks; Easy complete, ...". Both helpers also fed sample strings into the display-copy registry. | `Sources/IronroadCore/Diaries/DiaryCopy.swift:246-251` | 227d8c88 | Achievements list |
| `DiaryCelebrationChecklistRow.accessibilityLabel(justTicked:)` | Chose the "Next / Ticked just now / Ticked" wording for a row. | `Apps/Shared/Orchestration/DiaryCelebrationPlan.swift:39-42` | 227d8c88 | Diary celebration, task page |
| `DiaryListRow.accessibilityLabel` (field, init parameter, and the tier clauses `listRow` built for it) | Carried the list row's spoken sentence. | `Apps/Shared/Orchestration/DiariesPresentation.swift:70-72, 212-214, 220-221` | 227d8c88 | Achievements list |
| Celebration row and tier-bar labels | Attached the sentences to the checklist row and to the tier progress bar ("Barbell Diary progress: Easy complete, ..."). | `Apps/iOS/PhoneDiaryCelebrationView.swift:447, 523-525, 804-806, 811` | 227d8c88 | Diary celebration |
| Achievements row label | Attached the row sentence to `DiaryListRowView`. | `Apps/iOS/PhoneDiaryViews.swift:271` | 227d8c88 | Achievements list |
| Lift mark label | Attached the glyph label. | `Apps/iOS/PhoneSkillLiftsSection.swift:147` | 227d8c88 | Log tab, Lifts list |

Tests removed with these: `rowAccessibilityLabel` and the label assertion in `missingTierRendersNoMarker`
(`DiariesPresentationTests`). `DiaryCopy.tierName` and `taskCount` stay: sighted copy uses them.
