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

## Celebration and reward screens (Task 4)

Stored in `CelebrationScreensAccessibility.swift.txt`. Line numbers are those before the removal, at commit
`058928c8`. The animated variants stay; the Reduce Motion halves, focus handling and labels are here.

| Piece | What it did for the player | Original | Removed in | Screen |
|---|---|---|---|---|
| Diary celebration Reduce Motion path: `reduceMotionOverride`, `reduceMotion`, `fade`, `staticStars`, the static branches of `reveal`, `cardRise`, `crest`, `coinBackdrop`, `heroHeadline`, `typedLine`, `rewardChest`, `heroActions` | Under Reduce Motion or an accessibility text size the page showed everything at once with three short fades and six static gold stars, with no fireworks, rays, bob, glint or pulse. | `Apps/iOS/PhoneDiaryCelebrationView.swift:23-35, 63-64, 101-117, 143, 183, 210-228` and the branches below it | 68401f24 | Diary celebration |
| Diary celebration focus and labels | Moved VoiceOver focus to the chat on each page and labelled the pieces. | `Apps/iOS/PhoneDiaryCelebrationView.swift:46-48, 159` and the label modifiers | 68401f24 | Diary celebration |
| Reward chest screen Reduce Motion path | Opened the lid without a swing, showed rewards without the rise, played the plain claim haptic. | `Apps/iOS/PhoneDiaryRewardChestScreen.swift:27, 77, 94-96, 142-149, 168, 248-249` | 68401f24 | Diary reward chest |
| Reward chest labels and focus | "Reward chest, closed/open", reward name, heading focus. | `Apps/iOS/PhoneDiaryRewardChestScreen.swift:43, 66, 71, 123-124, 179` | 68401f24 | Diary reward chest |
| Random event views: `reduceMotionOverride`, the static stage and scene branches | Showed each stage at once with no arrival slide, stamp thump or casket swing. | `Apps/iOS/PhoneRandomEventViews.swift:72-75, 83, 111-115, 132-139, 161-171` and below | 68401f24 | Roadwarden visit |
| Random event labels | The progress value ("verified" or "N km"), the proof-status label ("Challenge in progress"), the reward heading label and focus, hidden decorations. | `Apps/iOS/PhoneRandomEventViews.swift:93, 144-165, 200, 312, 327` and below | 68401f24 | Roadwarden visit |
| `RoadwardenCharacterRig`, `RoadwardenCasketRig`, `RoadwardenMotes` Reduce Motion parameter | Stopped the cloth shader, lid swing and motes. Motes keep a `still` flag for the board portrait. | `Apps/iOS/PhoneRoadwardenArtwork.swift:9-43, 70, 145-151, 166-211` | 68401f24 | Roadwarden visit |
| Roadwarden proof flags | `--roadwarden-reduce-motion` and `--roadwarden-largest-text`, the text-size override. | `Apps/iOS/PhoneRoadwardenProof.swift:43-60, 97-111` | 68401f24 | Roadwarden proof screen (DEBUG) |
| `RewardLightView.reduceMotion` | Still gold glow with no shimmer or motes. Renamed `still` and kept for list icons of past drops. | `Apps/iOS/RewardLightView.swift:110-148` | 68401f24 | Reward caskets |
| Sealed reward icon | Passed Reduce Motion to the casket icon. | `Apps/iOS/PhoneSealedRewardView.swift:47, 82` | 68401f24 | Workout outcome, sealed reward |
| Forge static presentation | Under Reduce Motion or an accessibility size the forge showed the reward card with a "Continue" button (`phone.forge.continue`) and no strike haptic. | `Apps/iOS/PhoneKineticsForgeView.swift:12-13, 31-32, 44-77, 103` | 68401f24 | Kinetic forge |
| Equipment discovery `stillReveal` | Showed the art at once with no 0.38 s fade (and the `--ironroad-equipment-discovery-reduce-motion` flag). | `Apps/iOS/PhoneEquipmentDiscovery.swift:9-18, 61-65, 109` | 68401f24 | Equipment discovery |
| Diary review screen flag | `IRONROAD_DIARY_CELEBRATION_REVIEW_REDUCE_MOTION`. | `Apps/iOS/PhoneDiaryCelebrationReviewScreen.swift:16-23, 76` | 68401f24 | Diary celebration review (DEBUG) |
| Pause curtain Reduce Motion, proof flags | Skipped the curtain's motion; `--pause-curtain-reduce-motion` and `--pause-curtain-largest-text`. | `Apps/iOS/PhonePauseCurtain.swift:18, 63`; `Apps/iOS/PhonePauseCurtainProof.swift:12, 52-58, 92-95` | 68401f24 | Pause curtain |

Tests changed: `PhoneRoadwardenPresentationTests` lost the reduce-motion and largest-text flag assertions and
the accessibility-size environment on two render tests (renamed, they now check the pinned action at 320 pt and
the challenge page).

Master's loot-screen work (PRs #307 and #310) listed `accessibilityHint` and three `accessibilityLabel(reveal)`
strings again in `SealedRewardRevealCopy.all`, and passed `reduceMotion: false` to `RoadwardenCasketRig` in
`PhoneSealedRewardView`. Both were dropped when this branch merged master after the final review; the spoken
strings they referred to are the ones already stored in `SealedRewardSpokenText.swift.txt`, and the Reduce Motion
parameter is the one in `CelebrationScreensAccessibility.swift.txt`.
