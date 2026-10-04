# celebrations

Spoken text for the sealed-reward button, and the Reduce Motion halves of the celebration haptics and the
reward light. Removed on 4 October 2026 (node `sh-remove-accessibility`); stored in
`SealedRewardSpokenText.swift.txt` and `ReduceMotionHaptics.swift.txt`. Line numbers are those before the
removal, at the merge commit `bc8c1cf9`. The normal (non-reduced) beats and light stages stay in the app.

| Piece | What it did for the player | Original | Removed in | Screen |
|---|---|---|---|---|
| `SealedRewardRevealCopy.accessibilityHint` | "Opens this drop and adds it to your inventory", spoken while the button could be tapped. | `Apps/Shared/Orchestration/SealedRewardReveal.swift:78` | 227d8c88 | Workout outcome, sealed reward |
| `SealedRewardRevealCopy.name`, `.accessibilityLabel` | "Sealed / Opening / Opened loot box" or "clue casket". | `Apps/Shared/Orchestration/SealedRewardReveal.swift:87-100` | 227d8c88 | Workout outcome, sealed reward |
| Sealed-reward button modifiers | Attached the label and hint. | `Apps/iOS/PhoneSealedRewardView.swift:117-118` | 227d8c88 | Workout outcome, sealed reward |
| `CelebrationHaptics.beats(for:reduceMotion:)` reduce branch | Under Reduce Motion, one confirming tap at every celebration size. | `Apps/Shared/Orchestration/CelebrationHaptics.swift:19-22` | c75475d0 | Lamp and reward celebrations (PR #284) |
| `DiaryCelebrationHaptics.reduceMotionBeats` and its use in `startPage` | One success tap for a whole diary celebration. | `Apps/Shared/Orchestration/DiaryCelebrationHaptics.swift:136-142`, `Apps/iOS/PhoneDiaryCelebrationView.swift:161-163` | c75475d0, and 227d8c88 for the `startPage` hunk | Diary celebration |
| `CelebrationFeedback` reduce closure and branch | Chose the one-tap haptic and silenced the sound when Reduce Motion or an accessibility text size was on. | `Apps/iOS/CelebrationFeedback.swift:16-19, 34-37` | c75475d0 | Lamp and reward celebrations |
| `RewardLightState.stage` and `contentsHaveRisen` reduce parts | Showed a static gold glow at once, with no rising column or motes. | `Apps/Shared/Orchestration/RewardLightState.swift:34-36, 41-43` | c75475d0 | Reward caskets (Roadwarden, workout drop, diary claim) |

Tests removed with these: the Reduce Motion cases in `CelebrationHapticsTests`, `DiaryCelebrationHapticsTests`,
`RewardLightStateTests` and `CelebrationFeedbackTests`. Still to do in other tasks: the `PhoneEquipmentDiscovery`
celebrate-at-once branch (iPhone tasks).
